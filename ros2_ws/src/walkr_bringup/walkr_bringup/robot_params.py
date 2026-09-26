"""Loads `walkr_params.yaml` (the single source of truth mirrored from
`hpx_srv.bas`, shared with the `walkr_description` URDF) and derives the
per-servo lookup tables needed to convert raw ST3215 positions into joint
angles.

Only `load_robot_params`'s default path lookup depends on ROS (via
`ament_index_python`); everything else here is pure and importable without
a ROS 2 installation (see `tests/test_protocol.py` at the repo root).
"""
from dataclasses import dataclass

import yaml


@dataclass(frozen=True)
class ServoInfo:
    joint_name: str
    angle_sign: float
    min_deg: float
    max_deg: float


def _params_yaml_path() -> str:
    from ament_index_python.packages import get_package_share_directory

    share_dir = get_package_share_directory("walkr_description")
    return f"{share_dir}/config/walkr_params.yaml"


def load_robot_params(path: str | None = None) -> dict:
    """Raw parsed content of walkr_params.yaml."""
    with open(path or _params_yaml_path(), "r") as f:
        return yaml.safe_load(f)


def build_servo_table(params: dict) -> list[ServoInfo]:
    """Builds a list of 18 ServoInfo entries, indexed by packet position
    (raw UDP payload index 0..17 == servo ID - 1), matching the order the
    firmware appends servo positions to the UDP packet in `R._executeMove`.
    """
    limb_names = ("coxa", "femur", "tibia")
    sign_table = params["servo_angle_sign"]
    leg_servo_id = params["leg_servo_id"]
    servo_range_deg = params["servo_range_deg"]

    table: list[ServoInfo | None] = [None] * len(servo_range_deg)
    for leg_index, ids in enumerate(leg_servo_id):
        for limb_index, servo_id in enumerate(ids):
            limb = limb_names[limb_index]
            packet_index = servo_id - 1
            lo, hi = servo_range_deg[packet_index]
            table[packet_index] = ServoInfo(
                joint_name=f"leg{leg_index}_{limb}_joint",
                angle_sign=float(sign_table[limb][leg_index]),
                min_deg=float(lo),
                max_deg=float(hi),
            )
    assert all(entry is not None for entry in table), "Incomplete servo table"
    return table  # type: ignore[return-value]
