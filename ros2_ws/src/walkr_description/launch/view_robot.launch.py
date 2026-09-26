"""Standalone visual sanity-check: robot_state_publisher + joint_state_publisher_gui
+ rviz2, without the live UDP bridge. Lets you move each joint by hand to
verify the URDF geometry/limits before wiring up the real data feed.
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

    return LaunchDescription([
        Node(
            package="robot_state_publisher",
            executable="robot_state_publisher",
            name="robot_state_publisher",
            output="screen",
            parameters=[robot_description],
        ),
        Node(
            package="joint_state_publisher_gui",
            executable="joint_state_publisher_gui",
            name="joint_state_publisher_gui",
            output="screen",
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
