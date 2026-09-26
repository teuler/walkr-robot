"""Live visualization: robot_state_publisher + the UDP-to-JointState bridge
node + rviz2. Point the firmware's `UDP_IP$` (hpx_srv.bas) at this host's
LAN IP so the bridge receives its move packets.
"""
from launch import LaunchDescription
from launch.substitutions import Command, PathJoinSubstitution
from launch_ros.actions import Node
from launch_ros.descriptions import ParameterValue
from launch_ros.substitutions import FindPackageShare


def generate_launch_description():
    urdf_xacro = PathJoinSubstitution(
        [FindPackageShare("walkr_description"), "urdf", "walkr.urdf.xacro"]
    )
    robot_description = {
        "robot_description": ParameterValue(
            Command(["xacro ", urdf_xacro]), value_type=str
        )
    }
    rviz_config = PathJoinSubstitution(
        [FindPackageShare("walkr_description"), "rviz", "walkr.rviz"]
    )
    bridge_config = PathJoinSubstitution(
        [FindPackageShare("walkr_bringup"), "config", "walkr_bridge.yaml"]
    )

    return LaunchDescription([
        Node(
            package="robot_state_publisher",
            executable="robot_state_publisher",
            name="robot_state_publisher",
            output="screen",
            parameters=[robot_description],
        ),
        Node(
            package="walkr_bringup",
            executable="udp_joint_bridge",
            name="udp_joint_bridge",
            output="screen",
            parameters=[bridge_config],
        ),
        Node(
            package="rviz2",
            executable="rviz2",
            name="rviz2",
            output="screen",
            arguments=["-d", rviz_config],
            # WSLg's native Wayland Qt backend fails to create RViz's GLX
            # render window ("Invalid parentWindowHandle"); forcing the
            # X11/XWayland backend works around it.
            additional_env={"QT_QPA_PLATFORM": "xcb"},
        ),
    ])
