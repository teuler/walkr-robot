' wifi_udp_test.bas
' -----------------
' Minimal MMBasic test program: connects to a WiFi network and then
' repeatedly sends UDP "ping" messages to a target host.
'
' Requires a WiFi-capable build of the firmware (WebMite / PicoMiteHDMIWEB).
' It will NOT run on a plain PicoMite build.
'
' Edit the four CONSTants below for your network, then upload and run.
' To watch the messages arrive on a PC, e.g. with netcat:
'   ncat -ul 5005
' ---------------------------------------------------------------------------
Option Default Float
Option Explicit

Const TARGET_IP$  = "192.168.1.86"    ' IP address of the PC/receiver
Const TARGET_PORT = 5005              ' UDP port to send to
Const SEND_EVERY  = 1000              ' ms between messages

Dim Integer count
Dim Integer t0

' ---------------------------------------------------------------------------
' Connect to WiFi
t0 = Timer
Do While MM.Info(TCPIP STATUS) <> 3
  If Timer - t0 > 15000 Then
    Print "Failed to connect (status=" + Str$(MM.Info(TCPIP STATUS)) + ")"
    End
  EndIf
  Pause 200
Loop

Print "Connected, IP = " + MM.Info(IP ADDRESS)

' ---------------------------------------------------------------------------
' Main loop: send an incrementing test message every SEND_EVERY ms
count = 0
Do
  count = count + 1
  WEB Udp Send TARGET_IP$, TARGET_PORT, "hello from PicoMite #" + Str$(count)
  Print "Sent #" + Str$(count) + " to " + TARGET_IP$ + ":" + Str$(TARGET_PORT)
  Pause SEND_EVERY
Loop

' ---------------------------------------------------------------------------
