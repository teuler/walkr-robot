# Per-servo supply voltage, current draw and temperature, decoded from the
# walkr firmware's "SRVS" UDP packets (see `hpx_srv.bas`,
# `R__sendServoPowUDP`). All arrays are in servo-ID order (index 0 = servo
# ID 1), same as the "SRVP" position packets; `name` holds the matching URDF
# joint names.

std_msgs/Header header

# Microcontroller time (ms) when the values were read
uint32 t_ms

string[] name

# Supply voltage at the servo [V]
float32[] voltage

# Current drawn by the servo [A]
float32[] current

# Servo temperature [deg C]
float32[] temperature
