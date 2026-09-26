# walkr-robot

Software for a 6-legged, 3-DOF-per-leg (coxa/femur/tibia) hexapod built on
ST3215 serial servos. The firmware (`__mmbasic/hpx_srv.bas`, running on a
Waveshare RP2350-based board) computes each move's leg kinematics and drives
the servos directly; this repo hosts the PC-side tooling around it.

## Live visualization (ROS 2)

`ros2_ws/` is a ROS 2 colcon workspace that turns the firmware's live UDP
move stream into a 3D visualization in RViz.

### How it works

For every move, the firmware broadcasts one UDP packet
(`R._executeMove` in `hpx_srv.bas`):

```
P<t_ms>,<pos_0>,<pos_1>,...,<pos_17>,<dt_move_ms>
```

- `t_ms`: microcontroller time (ms) when the move was computed
- `pos_0..pos_17`: raw ST3215 target positions for all 18 servos
  (0..4095, 2048 = 0 degrees), in servo-ID order (servo 1 = `pos_0`, etc.)
- `dt_move_ms`: how long the move is meant to take

`udp_receiver.py` at the repo root is a minimal standalone listener useful
for sanity-checking the raw traffic without ROS 2.

The ROS 2 side has two packages:

- **`walkr_description`**: the robot's URDF (built from primitive shapes,
  no CAD meshes yet) and an RViz config.
- **`walkr_bringup`**: `udp_joint_bridge`, an rclpy node that receives the
  UDP packets, converts raw servo positions to joint angles, linearly
  interpolates between the previous and new targets over `dt_move_ms`
  (since the firmware sends only the end target, not intermediate
  positions), and publishes `sensor_msgs/JointState` for
  `robot_state_publisher`/RViz.

### Single source of truth for robot dimensions

All firmware-derived numbers (segment lengths, body geometry, servo
mapping/signs/limits) live in **one file**:
[`ros2_ws/src/walkr_description/config/walkr_params.yaml`](ros2_ws/src/walkr_description/config/walkr_params.yaml).
Both the URDF and the UDP bridge node read this file. **When the physical
robot's dimensions or servo wiring change in `hpx_srv.bas`, update only
this YAML file** — each key is commented with the exact firmware constant
it mirrors, so it's a direct copy of values, not a re-derivation.

### Setup (WSL Ubuntu 26.04 + ROS 2 Lyrical Luth)

ROS 2 Lyrical Luth (the current LTS release) targets Ubuntu 26.04. These
steps assume a WSL Ubuntu-26.04 distro (`wsl --install -d Ubuntu-26.04`).

1. Install ROS 2 Lyrical Luth inside WSL (see the
   [official ROS 2 install docs](https://docs.ros.org/en/lyrical/Installation.html)
   for the current apt-repo setup steps), then:
   ```bash
   sudo apt install ros-lyrical-desktop ros-lyrical-robot-state-publisher \
       ros-lyrical-joint-state-publisher-gui ros-lyrical-xacro \
       python3-colcon-common-extensions
   ```
2. Source ROS 2 and build the workspace:
   ```bash
   source /opt/ros/lyrical/setup.bash
   cd ros2_ws
   colcon build
   source install/setup.bash
   ```
3. Point the firmware at this PC. In `hpx_srv.bas`, set `UDP_IP$` to this
   Windows host's LAN IP (not `127.0.0.1` and not WSL's internal IP — the
   robot is a separate device on the network).

   **Important:** unlike `localhost`-directed traffic, WSL2 does *not*
   automatically forward inbound UDP from an external LAN device (the
   robot) into the WSL2 VM. `netsh interface portproxy` normally bridges
   this, but as of writing it only supports `protocol=tcp` on Windows, not
   UDP. Use the relay script instead (see below).

### Running it

In an Ubuntu shell enter:

```bash
cd /mnt/f/Git/walkr-robot/ros2_ws
source install/setup.bash
```

Standalone URDF check (move joints by hand, no live data):
```bash
ros2 launch walkr_description view_robot.launch.py
```

Live visualization from the robot's UDP stream:
```bash
ros2 launch walkr_bringup walkr_visualize.launch.py
```

**On Windows**, in a separate terminal, run the relay so the robot's UDP
packets (arriving at the Windows host's LAN IP) reach the bridge node
inside WSL2:
```powershell
uv run .\udp_wsl_relay.py
```
This binds the same port as the firmware's `UDP_IP$`/`UDP_PORT` on
Windows and forwards every packet on to WSL2's current internal IP (looked
up automatically each time it starts, since that IP changes across
reboots). Leave it running alongside the WSL launch.

Note: the script targets `Ubuntu-26.04` by default (see
`DEFAULT_WSL_DISTRO` in `udp_wsl_relay.py`), **not** whatever `wsl
--status` reports as your default distro — on a machine with Docker
Desktop installed, that default is often `docker-desktop`, an internal
distro without a usable `bash`, which breaks the relay's WSL2-IP lookup.
Pass `--wsl-distro NAME` to override.

If you see `OSError: ... only one usage of each socket address is
normally permitted` (Windows) when starting the relay, another process is
already bound to port 5005 — likely a previous relay instance or
`udp_receiver.py` still running. Stop it (or find it via
`Get-NetUDPEndpoint -LocalPort 5005` in PowerShell) and try again.

### Tests

The UDP packet parsing and position→angle conversion logic is covered by a
plain pytest suite that runs without ROS 2 installed:
```bash
uv run pytest tests/test_protocol.py
```
