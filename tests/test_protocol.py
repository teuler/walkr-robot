"""Tests for the walkr UDP protocol parsing and position->angle conversion.

Run with: uv run pytest tests/test_protocol.py

Only imports pure, ROS-free modules (protocol.py, robot_params.py) so this
runs without a ROS 2 installation.
"""
import math
import sys
from pathlib import Path

sys.path.insert(
    0, str(Path(__file__).resolve().parent.parent / "ros2_ws" / "src" / "walkr_bringup")
)

import pytest

from walkr_bringup.protocol import (
    N_SERVOS, current_to_rgb, packet_type, parse_pos_packet, parse_pow_packet,
    position_to_angle_rad,
)
from walkr_bringup.robot_params import build_servo_table, load_robot_params

PARAMS_YAML = (
    Path(__file__).resolve().parent.parent
    / "ros2_ws" / "src" / "walkr_description" / "config" / "walkr_params.yaml"
)

# Example packet provided by the user for the robot at rest.
EXAMPLE_PACKET = (
    b"SRVP2993452,2048,1752,2303,2047,1752,2303,2048,1752,2303,2048,1752,2303,"
    b"2047,1752,2303,2048,1752,2303,350"
)


def test_parse_pos_packet_example():
    parsed = parse_pos_packet(EXAMPLE_PACKET)
    assert parsed is not None
    t_ms, positions, dt_move_ms = parsed
    assert t_ms == 2993452
    assert len(positions) == N_SERVOS
    assert positions[0] == 2048
    assert positions[1] == 1752
    assert positions[2] == 2303
    assert dt_move_ms == 350


@pytest.mark.parametrize(
    "data",
    [
        b"X2993452,2048,350",  # wrong leading char
        b"P2993452," + b",".join([b"2048"] * 18) + b",350",  # old "P" type ID
        b"SPO2993452," + b",".join([b"2048"] * 18) + b",350",  # old "SPO" type ID
        b"SRVP2993452,2048",  # too few fields
        b"SRVP2993452," + b",".join([b"2048"] * 18) + b",abc",  # non-integer
        b"\xff\xfe not ascii",
    ],
)
def test_parse_pos_packet_malformed(data):
    assert parse_pos_packet(data) is None


# Status packet: servo i reports 7.4 V, (100 + i) mA and (30 + i) deg C
EXAMPLE_POW_PACKET = b"SRVS2993500," + b",".join(
    f"74,{100 + i},{30 + i}".encode() for i in range(N_SERVOS)
)


def test_packet_type():
    assert packet_type(EXAMPLE_PACKET) == "SRVP"
    assert packet_type(EXAMPLE_POW_PACKET) == "SRVS"
    assert packet_type(b"\xff\xfe not ascii") is None


def test_parse_pow_packet_example():
    parsed = parse_pow_packet(EXAMPLE_POW_PACKET)
    assert parsed is not None
    t_ms, voltages_v, currents_a, temperatures_c = parsed
    assert t_ms == 2993500
    assert len(voltages_v) == len(currents_a) == len(temperatures_c) == N_SERVOS
    assert voltages_v[0] == pytest.approx(7.4)
    assert currents_a[0] == pytest.approx(0.100)
    assert currents_a[17] == pytest.approx(0.117)
    assert temperatures_c[0] == pytest.approx(30.0)
    assert temperatures_c[17] == pytest.approx(47.0)


@pytest.mark.parametrize(
    "data",
    [
        EXAMPLE_PACKET,  # position packet, not status
        b"SUV2993500," + b",".join([b"74,100"] * 18),  # old "SUV" type ID/format
        b"SRVS2993500," + b",".join([b"74,100"] * 18),  # no temperatures
        b"SRVS2993500," + b",".join([b"74,100,30"] * 17),  # too few fields
        b"SRVS2993500," + b",".join([b"74,100,30"] * 18) + b",1",  # too many fields
        b"SRVS2993500," + b",".join([b"74,100,abc"] * 18),  # non-integer
    ],
)
def test_parse_pow_packet_malformed(data):
    assert parse_pow_packet(data) is None


def test_current_to_rgb_scale():
    assert current_to_rgb(0.0, 1.0) == (0.0, 1.0, 0.0)  # green
    assert current_to_rgb(0.5, 1.0) == (1.0, 1.0, 0.0)  # yellow
    assert current_to_rgb(2.0, 1.0) == (1.0, 0.0, 0.0)  # red, clipped


def test_position_to_angle_rad_zero_position_is_zero_angle():
    assert position_to_angle_rad(2048, angle_sign=1.0, zero_position=2048, resolution=4096) == 0.0


def test_position_to_angle_rad_matches_hand_computed_example():
    # From the example packet, servo index 1 (leg0 femur) = 1752
    angle = position_to_angle_rad(1752, angle_sign=1.0, zero_position=2048, resolution=4096)
    assert angle == pytest.approx(math.radians(-26.015625))

    # servo index 2 (leg0 tibia) = 2303, tibia has angle_sign = -1
    angle = position_to_angle_rad(2303, angle_sign=-1.0, zero_position=2048, resolution=4096)
    assert angle == pytest.approx(math.radians(-22.412109375))


def test_build_servo_table_matches_firmware_leg_servo_mapping():
    params = load_robot_params(str(PARAMS_YAML))
    table = build_servo_table(params)
    assert len(table) == N_SERVOS

    # Servo ID 1 (packet index 0) is leg0's coxa per `leg.srv` Data in hpx_srv.bas
    assert table[0].joint_name == "leg0_coxa_joint"
    assert table[0].angle_sign == 1.0
    assert table[0].min_deg == -45
    assert table[0].max_deg == 45

    # Servo ID 3 (packet index 2) is leg0's tibia, sign flipped
    assert table[2].joint_name == "leg0_tibia_joint"
    assert table[2].angle_sign == -1.0

    # Servo ID 18 (packet index 17) is leg5's tibia, wide range
    assert table[17].joint_name == "leg5_tibia_joint"
    assert table[17].min_deg == -90
    assert table[17].max_deg == 35


def test_full_example_packet_decodes_to_expected_joint_angles():
    params = load_robot_params(str(PARAMS_YAML))
    table = build_servo_table(params)
    zero = params["servo_zero_position"]
    resolution = params["servo_resolution"]

    _t_ms, positions, dt_move_ms = parse_pos_packet(EXAMPLE_PACKET)
    assert dt_move_ms == 350

    angles_deg = [
        math.degrees(position_to_angle_rad(positions[i], table[i].angle_sign, zero, resolution))
        for i in range(N_SERVOS)
    ]

    # All 6 legs are near-symmetric in the example packet: coxa ~ 0 deg
    # (legs 1 and 4 are off by one raw unit, i.e. ~0.09 deg), femur ~ -26
    # deg, tibia ~ -22.4 deg after undoing the tibia sign flip.
    expected_coxa_deg = [0.0, -0.087890625, 0.0, 0.0, -0.087890625, 0.0]
    for leg in range(6):
        cox, fem, tib = angles_deg[leg * 3 : leg * 3 + 3]
        assert cox == pytest.approx(expected_coxa_deg[leg], abs=1e-6)
        assert fem == pytest.approx(-26.015625, abs=1e-6)
        assert tib == pytest.approx(-22.412109375, abs=1e-6)
