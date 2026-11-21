"""Pure parsing/conversion logic for the walkr firmware's UDP packets.

Kept free of any ROS imports so it can be unit-tested without a ROS 2
installation (see `tests/test_protocol.py` at the repo root).

Packet formats (see `hpx_srv.bas`, `R__sendServoPosUDP`/`R__sendServoPowUDP`),
identified by a 4-letter type ID directly followed by the timestamp:
    "SRVP" <t_ms> "," <pos_0> "," <pos_1> ... "," <pos_17> "," <dt_move_ms>
        18 raw ST3215 servo positions (0..4095, 2048 == 0 deg), followed by
        the duration (ms) the move is meant to take.
    "SRVS" <t_ms> "," <U_0> "," <I_0> "," <T_0> ... "," <U_17> "," <I_17> "," <T_17>
        per servo, the supply voltage in V*10, the current drawn in mA and
        the temperature in deg C.
"""
import math

N_SERVOS = 18

MSG_SERVO_POS = "SRVP"
MSG_SERVO_POW = "SRVS"


def packet_type(data: bytes) -> str | None:
    """Returns the packet's 4-letter type ID, or None if it is not ASCII."""
    try:
        return data[:4].decode("ascii")
    except UnicodeDecodeError:
        return None


def _parse_int_fields(data: bytes, msg_id: str, n_fields: int) -> list[int] | None:
    """Splits a packet of type `msg_id` into its `n_fields` integer fields
    (timestamp first), or returns None if it is malformed.
    """
    try:
        text = data.decode("ascii")
    except UnicodeDecodeError:
        return None
    if not text.startswith(msg_id):
        return None
    fields = text[len(msg_id):].split(",")
    if len(fields) != n_fields:
        return None
    try:
        return [int(f) for f in fields]
    except ValueError:
        return None


def parse_pos_packet(data: bytes) -> tuple[int, list[int], int] | None:
    """Parses one "SRVP" payload. Returns (t_ms, [18 raw positions],
    dt_move_ms), or None if the packet is malformed.
    """
    values = _parse_int_fields(data, MSG_SERVO_POS, 1 + N_SERVOS + 1)
    if values is None:
        return None
    t_ms = values[0]
    positions = values[1 : 1 + N_SERVOS]
    dt_move_ms = values[1 + N_SERVOS]
    return t_ms, positions, dt_move_ms


def parse_pow_packet(
    data: bytes,
) -> tuple[int, list[float], list[float], list[float]] | None:
    """Parses one "SRVS" payload. Returns (t_ms, [18 voltages in V],
    [18 currents in A], [18 temperatures in deg C]), or None if the packet
    is malformed.
    """
    values = _parse_int_fields(data, MSG_SERVO_POW, 1 + 3 * N_SERVOS)
    if values is None:
        return None
    t_ms = values[0]
    voltages_v = [v / 10.0 for v in values[1::3]]
    currents_a = [i / 1000.0 for i in values[2::3]]
    temperatures_c = [float(t) for t in values[3::3]]
    return t_ms, voltages_v, currents_a, temperatures_c


def position_to_angle_rad(position: int, angle_sign: float, zero_position: int,
                           resolution: int) -> float:
    """Inverse of the firmware's `R.Angles2Pos`: converts a raw ST3215
    position back to the joint angle (radians) it was commanded from,
    undoing the per-servo sign flip (`srv.ang_f`). Note this intentionally
    does NOT divide out `SRV_OVERSHOOT_F` -- the raw position is exactly
    what is sent to the physical servo, so it is treated as ground truth
    for visualization.
    """
    angle_deg = (position - zero_position) / resolution * 360.0
    return math.radians(angle_deg / angle_sign)


def current_to_rgb(current_a: float, current_max_a: float) -> tuple[float, float, float]:
    """Maps a current onto a green (0 A) -> yellow -> red (>= current_max_a)
    color scale, as (r, g, b) in 0..1.
    """
    f = min(max(current_a / current_max_a, 0.0), 1.0) if current_max_a > 0 else 1.0
    return min(2.0 * f, 1.0), min(2.0 * (1.0 - f), 1.0), 0.0
