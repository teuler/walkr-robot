"""ROS 2 node that receives the walkr firmware's UDP packets and republishes
them for visualization:

- "SRVP" (servo position) packets become interpolated
  `sensor_msgs/JointState` messages on `joint_states`. One packet is sent per
  move, with no intermediate positions -- this node linearly interpolates
  between the previous and new targets over `dt_move_ms` (see
  `protocol.py`) so the visualization moves smoothly instead of snapping.
- "SRVS" (servo voltage/current/temperature) packets become
  `walkr_interfaces/ServoPower` messages on `servo_power` (for plotting,
  e.g. in PlotJuggler), plus a `visualization_msgs/MarkerArray` on
  `servo_power_markers` that shows each servo's current as a colored sphere
  at its joint in RViz (namespace "current") and its frame name plus
  voltage/current/temperature as a text label (namespace "label").
"""
import socket
import time

import rclpy
from builtin_interfaces.msg import Duration
from rclpy.node import Node
from sensor_msgs.msg import JointState
from visualization_msgs.msg import Marker, MarkerArray
from walkr_interfaces.msg import ServoPower

from walkr_bringup.protocol import (
    MSG_SERVO_POS, MSG_SERVO_POW, N_SERVOS, current_to_rgb, packet_type,
    parse_pos_packet, parse_pow_packet, position_to_angle_rad,
)
from walkr_bringup.robot_params import build_servo_table, load_robot_params


class UdpJointBridge(Node):
    def __init__(self) -> None:
        super().__init__("udp_joint_bridge")

        self.declare_parameter("udp_port", 5005)
        self.declare_parameter("publish_rate_hz", 50.0)
        self.declare_parameter("current_max_a", 1.0)
        self.declare_parameter("power_marker_lifetime_s", 2.0)

        params = load_robot_params()
        self._servo_table = build_servo_table(params)
        self._zero_position = int(params["servo_zero_position"])
        self._resolution = int(params["servo_resolution"])
        self._joint_names = [s.joint_name for s in self._servo_table]
        # The child link of each joint has its origin at the joint axis
        self._joint_frames = [name.removesuffix("_joint") for name in self._joint_names]

        udp_port = self.get_parameter("udp_port").value
        self._sock = self._open_socket(udp_port)
        self.get_logger().info(f"Listening for walkr UDP packets on 0.0.0.0:{udp_port}")

        self._publisher = self.create_publisher(JointState, "joint_states", 10)
        self._power_publisher = self.create_publisher(ServoPower, "servo_power", 10)
        self._marker_publisher = self.create_publisher(MarkerArray, "servo_power_markers", 10)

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
            msg_id = packet_type(data)
            if msg_id == MSG_SERVO_POS:
                parsed = parse_pos_packet(data)
                if parsed is not None:
                    _t_ms, positions, dt_move_ms = parsed
                    self._start_move(positions, dt_move_ms)
                    continue
            elif msg_id == MSG_SERVO_POW:
                parsed = parse_pow_packet(data)
                if parsed is not None:
                    self._publish_power(*parsed)
                    continue
            self.get_logger().warning(f"Dropping malformed UDP packet: {data!r}")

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

    def _publish_power(self, t_ms: int, voltages_v: list[float], currents_a: list[float],
                       temperatures_c: list[float]) -> None:
        msg = ServoPower()
        msg.header.stamp = self.get_clock().now().to_msg()
        msg.t_ms = t_ms
        msg.name = self._joint_names
        msg.voltage = voltages_v
        msg.current = currents_a
        msg.temperature = temperatures_c
        self._power_publisher.publish(msg)
        self._marker_publisher.publish(
            self._power_markers(voltages_v, currents_a, temperatures_c))

    def _power_markers(self, voltages_v: list[float], currents_a: list[float],
                       temperatures_c: list[float]) -> MarkerArray:
        current_max_a = self.get_parameter("current_max_a").value
        lifetime_s = self.get_parameter("power_marker_lifetime_s").value
        # Markers vanish if no new "SRVS" packet arrives, so stale values are
        # not mistaken for live ones
        lifetime = Duration(sec=int(lifetime_s), nanosec=int((lifetime_s % 1.0) * 1e9))

        markers = MarkerArray()
        for i in range(N_SERVOS):
            if voltages_v[i] > 0:
                r, g, b = current_to_rgb(currents_a[i], current_max_a)
            else:
                # 0 V = servo did not report valid values
                r, g, b = 0.5, 0.5, 0.5

            sphere = Marker()
            # Zero stamp = use the latest transform; `frame_locked` keeps the
            # marker attached to the joint while the leg moves
            sphere.header.frame_id = self._joint_frames[i]
            sphere.ns = "current"
            sphere.id = i
            sphere.type = Marker.SPHERE
            sphere.action = Marker.ADD
            sphere.pose.orientation.w = 1.0
            sphere.scale.x = sphere.scale.y = sphere.scale.z = 0.02
            sphere.color.r, sphere.color.g, sphere.color.b, sphere.color.a = r, g, b, 0.9
            sphere.lifetime = lifetime
            sphere.frame_locked = True
            markers.markers.append(sphere)

            label = Marker()
            label.header.frame_id = self._joint_frames[i]
            label.ns = "label"
            label.id = i
            label.type = Marker.TEXT_VIEW_FACING
            label.action = Marker.ADD
            # Vertically centered: raised by half a line per extra line, so
            # the four-line label starts at the same height as the former
            # three-line one (just above the sphere, radius 0.01)
            label.pose.position.z = 0.02
            label.pose.orientation.w = 1.0
            label.scale.z = 0.01
            label.color.r = label.color.g = label.color.b = label.color.a = 1.0
            # Includes the frame name, so it can replace the TF display's
            # frame labels (disabled in walkr.rviz). No spaces: RViz renders
            # them far too wide at small text sizes, which tears the label
            # apart and shifts it off the joint
            label.text = (f"{self._joint_frames[i]}\n"
                          f"{voltages_v[i]:.1f}V\n{currents_a[i] * 1000:.0f}mA\n"
                          f"{temperatures_c[i]:.0f}C")
            label.lifetime = lifetime
            label.frame_locked = True
            markers.markers.append(label)
        return markers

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
