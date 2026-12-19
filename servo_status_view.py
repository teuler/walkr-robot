"""Live overview of the walkr firmware's "SRVS" (servo status) packets,
shown by `udp_wsl_relay.py` independent of the ROS 2 side.

One panel each for current (I), voltage (U) and temperature (T). In each
panel, every row is one servo: on the left its latest value, next to it a
heatmap of its history that scrolls to the right (newest column on the
left), and a color bar on the right.

The firmware updates the three quantities at different rates and may send
an empty field for a value it has no new reading for. So every value is
held until its next update, and is grayed out (label and heatmap) once it
has not been updated for `stale_s` seconds. The heatmap advances in fixed
time steps (`TICK_S`), so its horizontal axis is real time regardless of
how irregularly values arrive.

`ServoStatusStore` is thread-safe: the relay's network thread feeds it,
the GUI (Dear PyGui, main thread) reads it.
"""
import threading
import time
from dataclasses import dataclass
from pathlib import Path

import numpy as np
import yaml

N_SERVOS = 18

PARAMS_YAML = (
    Path(__file__).resolve().parent
    / "ros2_ws" / "src" / "walkr_description" / "config" / "walkr_params.yaml"
)

TICK_S = 0.1        # time per heatmap column [s]
HISTORY_S = 60.0    # time span shown by the heatmap [s]
N_COLS = int(HISTORY_S / TICK_S)

# Layout [px]
ROW_PX = 14         # height of one servo row (incl. 1 px separator)
COL_PX = 1          # width of one heatmap column
LABEL_W = 190
GAP = 8
CBAR_W = 14
CBAR_TEXT_W = 60
AXIS_H = 16         # time axis text below the heatmap
IMG_W = N_COLS * COL_PX
IMG_H = N_SERVOS * ROW_PX
PANEL_W = LABEL_W + GAP + IMG_W + GAP + CBAR_W + 4 + CBAR_TEXT_W

GREY = np.array([0.35, 0.35, 0.35], dtype=np.float32)
SEPARATOR = np.array([0.12, 0.12, 0.12], dtype=np.float32)

# Viridis, sampled at 0, 0.25, 0.5, 0.75 and 1
_CMAP_X = np.array([0.0, 0.25, 0.5, 0.75, 1.0])
_CMAP_RGB = np.array([
    [0.267, 0.005, 0.329],
    [0.230, 0.322, 0.546],
    [0.128, 0.567, 0.551],
    [0.369, 0.789, 0.383],
    [0.993, 0.906, 0.144],
])


@dataclass(frozen=True)
class Quantity:
    key: str
    title: str
    unit: str
    fmt: str          # format of the value label
    scale: float      # raw packet value * scale = displayed value
    vmin: float       # color scale range (displayed units)
    vmax: float


# Order of the values within each servo's triplet in "SRVS" packets is
# U, I, T; panels are shown in the order of this tuple.
QUANTITIES = (
    Quantity("I", "Current", "mA", "{:5.0f}", 1.0, 0.0, 100.0),
    Quantity("U", "Voltage", "V", "{:5.1f}", 0.1, 11, 13.0),
    Quantity("T", "Temperature", "C", "{:5.0f}", 1.0, 20.0, 70.0),
)
TRIPLET_INDEX = {"U": 0, "I": 1, "T": 2}


def load_servo_names() -> list[str]:
    """Joint names per servo (index = servo ID - 1) from walkr_params.yaml,
    or generic names if it cannot be read.
    """
    names = [f"servo{i + 1}" for i in range(N_SERVOS)]
    try:
        params = yaml.safe_load(PARAMS_YAML.read_text(encoding="utf-8"))
        for leg, ids in enumerate(params["leg_servo_id"]):
            for limb, servo_id in zip(("coxa", "femur", "tibia"), ids):
                names[servo_id - 1] = f"leg{leg}_{limb}"
    except (OSError, KeyError, TypeError, IndexError, yaml.YAMLError):
        pass
    return names


class ServoStatusStore:
    """Latest value and PC-side update time per quantity and servo."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._value = {q.key: np.full(N_SERVOS, np.nan) for q in QUANTITIES}
        self._t_upd = {q.key: np.full(N_SERVOS, -np.inf) for q in QUANTITIES}

    def update_from_packet(self, data: bytes) -> None:
        """Takes an "SRVS" packet (field count already validated by the
        relay). Empty or non-integer fields leave the held value unchanged.
        """
        fields = data.decode("ascii").split(",")[1:]
        now = time.monotonic()
        with self._lock:
            for q in QUANTITIES:
                offset = TRIPLET_INDEX[q.key]
                for i in range(N_SERVOS):
                    try:
                        raw = int(fields[3 * i + offset])
                    except (ValueError, IndexError):
                        continue
                    self._value[q.key][i] = raw * q.scale
                    self._t_upd[q.key][i] = now

    def snapshot(self, stale_s: float) -> dict[str, tuple[np.ndarray, np.ndarray]]:
        """Per quantity: (held values, mask of values updated within
        `stale_s`).
        """
        now = time.monotonic()
        with self._lock:
            return {
                key: (self._value[key].copy(), (now - self._t_upd[key]) <= stale_s)
                for key in self._value
            }


def _colorize(values: np.ndarray, vmin: float, vmax: float) -> np.ndarray:
    """Maps values (any shape) to RGB (shape + (3,)); NaN becomes grey."""
    norm = np.clip((values - vmin) / (vmax - vmin), 0.0, 1.0)
    rgb = np.stack([np.interp(norm, _CMAP_X, _CMAP_RGB[:, c]) for c in range(3)], axis=-1)
    rgb[np.isnan(values)] = GREY
    return rgb.astype(np.float32)


def _to_texture(rgb: np.ndarray, row_px: int = 1, col_px: int = 1,
                separator: bool = False) -> np.ndarray:
    """Scales an (rows, cols, 3) RGB image up to (rows * row_px) x
    (cols * col_px) pixels, optionally with a separator line below each
    row, and returns it flattened as RGBA for a Dear PyGui texture.
    """
    img = np.repeat(np.repeat(rgb, row_px, axis=0), col_px, axis=1)
    if separator:
        img[row_px - 1::row_px] = SEPARATOR
    alpha = np.ones(img.shape[:2] + (1,), dtype=np.float32)
    return np.concatenate([img, alpha], axis=-1).ravel()


class ServoStatusViewer:
    def __init__(self, store: ServoStatusStore, stale_s: float = 2.0) -> None:
        self._store = store
        self._stale_s = stale_s
        self._names = load_servo_names()
        # Heatmap history per quantity; column 0 = newest
        self._history = {q.key: np.full((N_SERVOS, N_COLS), np.nan) for q in QUANTITIES}

    def run(self) -> None:
        """Opens the window and blocks until it is closed."""
        import dearpygui.dearpygui as dpg

        self._dpg = dpg
        dpg.create_context()
        self._build(dpg)
        dpg.create_viewport(title="walkr servo status", width=PANEL_W + 40,
                            height=len(QUANTITIES) * (IMG_H + AXIS_H + 40) + 30)
        dpg.setup_dearpygui()
        dpg.show_viewport()
        dpg.set_primary_window("main", True)

        next_tick = time.monotonic()
        while dpg.is_dearpygui_running():
            now = time.monotonic()
            if now >= next_tick:
                self._tick()
                # Catch up without drifting, but don't burst after a stall
                next_tick = max(next_tick + TICK_S, now)
            dpg.render_dearpygui_frame()
        dpg.destroy_context()

    def _build(self, dpg) -> None:
        with dpg.texture_registry():
            for q in QUANTITIES:
                dpg.add_dynamic_texture(IMG_W, IMG_H, self._heatmap(q), tag=f"tex_{q.key}")
                # Color bar: vmax at the top, vmin at the bottom
                ramp = np.linspace(q.vmax, q.vmin, IMG_H)[:, None]
                dpg.add_static_texture(
                    CBAR_W, IMG_H, _to_texture(_colorize(ramp, q.vmin, q.vmax), col_px=CBAR_W),
                    tag=f"cbar_{q.key}")

        x_img = LABEL_W + GAP
        x_cbar = x_img + IMG_W + GAP
        with dpg.window(tag="main"):
            for q in QUANTITIES:
                dpg.add_text(f"{q.title} [{q.unit}]  ({q.vmin:g} .. {q.vmax:g})")
                with dpg.drawlist(width=PANEL_W, height=IMG_H + AXIS_H):
                    for i in range(N_SERVOS):
                        dpg.draw_text((0, i * ROW_PX), "", size=13,
                                      tag=f"label_{q.key}_{i}")
                    dpg.draw_image(f"tex_{q.key}", (x_img, 0), (x_img + IMG_W, IMG_H))
                    dpg.draw_image(f"cbar_{q.key}", (x_cbar, 0), (x_cbar + CBAR_W, IMG_H))
                    dpg.draw_text((x_cbar + CBAR_W + 4, 0), f"{q.vmax:g}", size=13)
                    dpg.draw_text((x_cbar + CBAR_W + 4, IMG_H - 13), f"{q.vmin:g}", size=13)
                    dpg.draw_text((x_img, IMG_H + 2), "now", size=13)
                    dpg.draw_text((x_img + IMG_W - 40, IMG_H + 2),
                                  f"-{HISTORY_S:g}s", size=13)

    def _heatmap(self, q: Quantity) -> np.ndarray:
        rgb = _colorize(self._history[q.key], q.vmin, q.vmax)
        return _to_texture(rgb, ROW_PX, COL_PX, separator=True)

    def _tick(self) -> None:
        dpg = self._dpg
        snapshot = self._store.snapshot(self._stale_s)
        for q in QUANTITIES:
            values, fresh = snapshot[q.key]
            hist = self._history[q.key]
            hist[:, 1:] = hist[:, :-1]
            hist[:, 0] = np.where(fresh, values, np.nan)
            dpg.set_value(f"tex_{q.key}", self._heatmap(q))

            for i in range(N_SERVOS):
                if np.isnan(values[i]):
                    text, color = "--", (110, 110, 110, 255)
                else:
                    text = q.fmt.format(values[i])
                    color = (255, 255, 255, 255) if fresh[i] else (110, 110, 110, 255)
                dpg.configure_item(f"label_{q.key}_{i}",
                                   text=f"{i + 1:2d} {self._names[i]:<11} {text} {q.unit}",
                                   color=color)
