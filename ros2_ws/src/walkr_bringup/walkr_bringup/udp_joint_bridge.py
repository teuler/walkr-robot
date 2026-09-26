"""ROS 2 node that receives the walkr firmware's UDP move packets and
republishes them as interpolated `sensor_msgs/JointState` messages.

One packet is sent per move, with no intermediate positions -- this node
linearly interpolates between the previous and new targets over
`dt_move_ms` (see `protocol.py`) so the visualization moves smoothly
instead of snapping.
"""
import socket
import time

import rclpy
from rclpy.node import Node
from sensor_msgs.msg import JointState

from walkr_bringup.protocol import N_SERVOS, parse_packet, position_to_angle_rad
from walkr_bringup.robot_params import build_servo_table, load_robot_params


class UdpJointBridge(Node):
    def __init__(self) -> None:
        super().__init__("udp_joint_bridge")

        self.declare_parameter("udp_port", 5005)
        self.declare_parameter("publish_rate_hz", 50.0)

        params = load_robot_params()
        self._servo_table = build_servo_table(params)
        self._zero_position = int(params["servo_zero_position"])
        self._resolution = int(params["servo_resolution"])
        self._joint_names = [s.joint_name for s in self._servo_table]

        udp_port = self.get_parameter("udp_port").value
        self._sock = self._open_socket(udp_port)
        self.get_logger().info(f"Listening for walkr UDP packets on 0.0.0.0:{udp_port}")

        self._publisher = self.create_publisher(JointState, "joint_states", 10)

        # Interpolation state
        self._start_angles = [0.0] * N_SERVOS
        self._target_angles = [0.0] * N_SERVOS
        self._move_start_time = time.monotonic()
        self._move_duration_s = 0.0

        publish_rate_hz = self.get_parameter("publish_rate_hz").value
        self._publish_timer = self.create_timer(1.0 / publish_rate_hz, self._on_publish_tick)
        self._recv_timer = self.create_timer(0.005, self._on_recv_tick)

    @staticmethod
    def _open_socket(udp_port: int) -> socket.socket:
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        sock.bind(("0.0.0.0", udp_port))
        sock.setblocking(False)
        return sock

    def _on_recv_tick(self) -> None:
        while True:
            try:
                data, _addr = self._sock.recvfrom(4096)
            except BlockingIOError:
                return
            parsed = parse_packet(data)
            if parsed is None:
                self.get_logger().warning(f"Dropping malformed UDP packet: {data!r}")
                continue
            _t_ms, positions, dt_move_ms = parsed
            self._start_move(positions, dt_move_ms)

    def _start_move(self, positions: list[int], dt_move_ms: int) -> None:
        current = self._current_interpolated_angles()
        self._start_angles = current
        self._target_angles = [
            position_to_angle_rad(
                positions[i], self._servo_table[i].angle_sign,
                self._zero_position, self._resolution,
            )
            for i in range(N_SERVOS)
        ]
        self._move_start_time = time.monotonic()
        self._move_duration_s = max(dt_move_ms, 1) / 1000.0

    def _current_interpolated_angles(self) -> list[float]:
        elapsed = time.monotonic() - self._move_start_time
        fraction = min(max(elapsed / self._move_duration_s, 0.0), 1.0) if self._move_duration_s > 0 else 1.0
        return [
            start + (target - start) * fraction
            for start, target in zip(self._start_angles, self._target_angles)
        ]

    def _on_publish_tick(self) -> None:
        msg = JointState()
        msg.header.stamp = self.get_clock().now().to_msg()
        msg.name = self._joint_names
        msg.position = self._current_interpolated_angles()
        self._publisher.publish(msg)

    def destroy_node(self) -> bool:
        self._sock.close()
        return super().destroy_node()


def main() -> None:
    rclpy.init()
    node = UdpJointBridge()
    try:
        rclpy.spin(node)
    except KeyboardInterrupt:
        pass
    finally:
        node.destroy_node()
        rclpy.shutdown()


if __name__ == "__main__":
    main()
