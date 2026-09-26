"""Pure parsing/conversion logic for the walkr firmware's UDP move packets.

Kept free of any ROS imports so it can be unit-tested without a ROS 2
installation (see `tests/test_protocol.py` at the repo root).

Packet format (see `hpx_srv.bas`, `R._executeMove`):
    "P" <t_ms> "," <pos_0> "," <pos_1> ... "," <pos_17> "," <dt_move_ms>
18 raw ST3215 servo positions (0..4095, 2048 == 0 deg), followed by the
duration (ms) the move is meant to take.
"""
import math

N_SERVOS = 18


def parse_packet(data: bytes) -> tuple[int, list[int], int] | None:
    """Parses one UDP payload. Returns (t_ms, [18 raw positions], dt_move_ms),
    or None if the packet is malformed.
    """
    try:
        text = data.decode("ascii")
    except UnicodeDecodeError:
        return None
    if not text.startswith("P"):
        return None
    fields = text[1:].split(",")
    if len(fields) != 1 + N_SERVOS + 1:
        return None
    try:
        values = [int(f) for f in fields]
    except ValueError:
        return None
    t_ms = values[0]
    positions = values[1 : 1 + N_SERVOS]
    dt_move_ms = values[1 + N_SERVOS]
    return t_ms, positions, dt_move_ms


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
