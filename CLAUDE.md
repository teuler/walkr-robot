# CLAUDE.md

Hexapod robot (6 legs × 3 ST3215 servos). Firmware in MMBasic
(`code-mmbasic/hpx_srv.bas`) on a WebMite (RP2350) streams state via UDP
to a ROS 2 workspace (`ros2_ws/`) for visualization. See `README.md` for
setup and usage.

## Environment

- Windows host. ROS 2 **Lyrical Luth** runs in WSL distro `Ubuntu-26.04`
  (`/opt/ros/lyrical`). `~/.bashrc` does not source ROS; always run
  `source /opt/ros/lyrical/setup.bash` (and `install/setup.bash`) first.
- Build/test from Windows via
  `wsl.exe -d Ubuntu-26.04 -e bash -lc "cd /mnt/f/Git/walkr-robot/ros2_ws && source /opt/ros/lyrical/setup.bash && colcon build --packages-select <pkg>"`.
  No `--symlink-install`: changes to Python code or config YAMLs need a
  rebuild to reach `install/`.
- Pure-Python tests (no ROS needed), run on Windows:
  `uv run pytest tests/test_protocol.py`. Note `tests/` is gitignored.
- PlotJuggler: only the core `ros-lyrical-plotjuggler` is in apt; the ROS 2
  plugin was built from source in `ros2_ws/src/plotjuggler-ros-plugins`
  (third-party clone, not part of this repo). Its colcon build prints many
  warnings on stderr but succeeds.

## MMBasic firmware (`code-mmbasic/`)

- Runs on WebMite RP2350A, firmware `WebMiteRP2350V8.00.00RC7.uf2`. Manual:
  `datasheets/PicoMite_User_ManualV8.00.00RC7.pdf`. Firmware source:
  https://github.com/UKTailwind/PicoMite (check it when the manual does not
  explain a message). `Str$(MM.Info(VERSION))` truncates; use
  `Str$(MM.Info(VERSION),1,6)` (RC7 = 8.000057, RC6 = 8.000056, b7 = 8.000007).
- `hpx_srv.bas` loads `lib_input.bas` and `lib_st3215.bas` via `Library Load`.
  A thread (`R__taskServoState`, started in `R_Power 1`) polls servo
  U/I/T; servo bus access is guarded by `Thread Lock LCK_ST_ACCESS`
  (always unlock before leaving a routine). Quitting (Esc) exits the main
  loop; `R_Power 0` then does the whole power-down (settle, gait off, move
  to 0°, wait for thread, servos off).
- **Stack:** only FUNCTION calls nest on the processor stack (a nested
  `ExecuteProgram`, ~1.3 KB per level without `OPTION COMPILE ON`); SUB
  calls use none (MMBasic's own `gosubstack`). String variables live on the
  heap, so `Length` does not save stack. The main stack is small (~10 KB on
  this build, RC7 has ~1.2 KB less than RC6). Keep FUNCTION nesting
  shallow: prefer SUBs that return results through a by-reference
  parameter — and the caller's variable must have the parameter's type,
  otherwise MMBasic passes a copy and the result is silently lost.
  `ST_checksum` and `ST_writeReg` are already SUBs; the read chain
  (getter → `ST_readReg$` → `ST_rxPacketFor$` → `ST_rxPacket$` →
  `ST_readBytes$`) is still 5 FUNCTION levels.
- "Warning: the stack came within N bytes of its limit, at depth D" is
  printed at the prompt after a run; it covers the main stack only (not
  threads). D did not reflect FUNCTION nesting in practice (showed 0 while
  the cause was the servo library's FUNCTION chain). Diagnose with
  `MM.Info(STACK FREE)` (current margin) and, on WebMite RP2350,
  `MM.Info(STACKPEAK)`.

## UDP data path

Robot (192.168.178.164) → Windows host (192.168.178.38, `UDP_IP$` in
`hpx_srv.bas`), port 5005 → `udp_wsl_relay.py` (run on Windows with
`uv run .\udp_wsl_relay.py`) → WSL2 IP → `udp_joint_bridge` node.
WSL2 does not receive inbound LAN UDP on its own, hence the relay.

The relay also shows `SRVS` data in a Dear PyGui window
(`servo_status_view.py`; `--no-gui` to disable): per quantity (I, U, T)
one heatmap row per servo, newest column on the left (user's choice),
fixed time steps (`TICK_S`), values held until updated and grayed out
after `--stale-s` (2 s). Network thread forwards first, then feeds the
thread-safe `ServoStatusStore`; the GUI runs in the main thread. Dear
PyGui textures are drawn at native size (no scaling) to avoid blur.

Message types (4-letter ID directly followed by the timestamp, all ints,
servo-ID order):
- `SRVP<t_ms>,<pos_0>..<pos_17>,<dt_move_ms>`: raw servo positions
  (0..4095, 2048 = 0°); sent per move (`R__sendServoPosUDP`).
- `SRVS<t_ms>,<U_0>,<I_0>,<T_0>,..,<U_17>,<I_17>,<T_17>`: servo status,
  per servo a triplet of voltage in V×10, current in mA and temperature
  in °C (`R__sendServoPowUDP`); 1 + 54 fields. Values are read at
  different rates (T slowest, I fastest); the firmware is meant to leave a
  field empty when it has no new reading (the user implements this).
- Obsolete IDs: `P` (positions), then `SPO`/`SUV` (= `SRVP`/`SRVS`
  without temperature). The PC-side code rejects them.

When adding/changing a message type, update together: `udp_wsl_relay.py`
(`MSG_TYPES`, validates field counts and drops anything else),
`walkr_bringup/protocol.py`, `udp_joint_bridge.py`, `tests/test_protocol.py`,
and the README.

Troubleshooting: no packets at all usually means the robot is not moving
(packets are only sent from move execution) — e.g. the servo driver is
not powered.

## ROS 2 packages (`ros2_ws/src`)

- `walkr_description`: URDF (xacro, meters) + `rviz/walkr.rviz`.
  `config/walkr_params.yaml` is the single source of truth for geometry and
  servo mapping and is the only params file loaded (URDF and
  `robot_params.py`). It is currently a copy of
  `walkr_params_v1_hexapod.yaml` (v2 = new leg design, not active).
- `walkr_interfaces`: `msg/ServoPower.msg` (header, `t_ms`, `name[]`,
  `voltage[]` [V], `current[]` [A], `temperature[]` [°C], servo-ID
  order). Name kept from before temperature was added.
- `walkr_bringup`: `udp_joint_bridge` node.
  - `SRVP` → interpolated `sensor_msgs/JointState` on `/joint_states`.
  - `SRVS` → `/servo_power` (`ServoPower`) and `/servo_power_markers`
    (`MarkerArray`): ns `current` = sphere at each joint colored green →
    red up to `current_max_a`, grey if voltage is 0 (no valid data);
    ns `label` = one text label per joint: frame name, voltage, current,
    temperature on four lines. Markers expire after
    `power_marker_lifetime_s`.
  - Parameters in `config/walkr_bridge.yaml` (`current_max_a` is currently
    set low, 0.015 A, for testing).
  - Do not declare `ament_python` as a `buildtool_depend` in package.xml —
    rosdep cannot resolve it.

## RViz gotchas

- Text markers: never use spaces in `TEXT_VIEW_FACING` text at small
  sizes — RViz renders spaces extremely wide, tearing labels apart and
  shifting them off their anchor. Use newlines instead.
- The TF display's own frame names are disabled (`Show Names: false`)
  because the power labels include the frame name. The user preferred one
  combined label over separate name/power namespaces.
- Markers use the joint's child link as frame (its origin is the joint
  axis), zero stamp and `frame_locked: true`.

## Open points

- Servos of legs 0–2 reported 0 V in `SUV` packets; firmware may not read
  `ST_srv(j).U_V` for them.
- `protocol.py` (ROS bridge) rejects `SRVS` packets with empty fields;
  it needs to hold values like `ServoStatusStore` does.
- RC6 → RC7 main-stack reduction (STACK FREE at the main loop 7392 →
  6196) reported on TheBackShed; awaiting answer.
- Optional: convert `ST_readBytes$` and `ST_rxPacket$` (also called
  directly in `R_getAllServoPos`) to SUBs for more stack margin.
- Not yet done: diagnostics (low-voltage / over-current warnings for
  `rqt_robot_monitor`).
