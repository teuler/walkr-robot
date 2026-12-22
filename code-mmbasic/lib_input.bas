' lib_input.bas v0.1.4
' --------------------
' Control robot by keyboard via console or gamepad
' (not a stand-alone library, for `hps_cli.bas`)
'
' Copyright (c) 2023-26 Thomas Euler
' MIT Licence
'
' v0.1.2 (2026-09-10)
' - Added structured type for input
' v0.1.3 (2026-10-04)
' - Refactored to replace `.` with `_` in variable, constant, and procedure
'   names (to make the job easier for the compiler)
' v0.1.4 (2026-12-21)
' - Length-limit strings
'
' ---------------------------------------------------------------------------
Print "Keyboard and gamepad input routines in library (not standalone)"
Print "| Hardware requirements: None"

' ---------------------------------------------------------------------------
' Type for the robot's input parameters
Type inputT
  bo_y As Float
  lh As Float
  ps_x As Float
  ps_z As Float
  pr_x As Float
  pr_y As Float
  pr_z As Float
  tl_x As Float
  tl_z As float
  tr_y As Float
  ds As Float
  cmd As Integer
  postureID As Integer
  beepID As Integer
End Type

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub _resetInput _in As inputT
  ' Sets complete input parameter structure back to default
  Struct clear _in
  _in.lh = LEG_LIFT_DEFAULT
  _in.ds = DELAY_SPEED_DEFAULT
End Sub

' ---------------------------------------------------------------------------
Function ctrlByKeyboard(_in As inputT) As Integer
  ' Check for keyboard input and handle if, if possible. Returns
  ' key code or 0, if no key was pressed
  Local string key$ Length 2
  Local integer ch = 0
  Local v1
  _in.cmd = 0
  key$ = Inkey$
  If Len(key$) > 0 Then
    ' Process keyboard input
    ch = Asc(LCASE$(key$))
    Select Case ch
      Case 145     ' F1  - Help
        Print
        Print "  F1          - help"
        Print "Movement\r\n--------"
        Print "  Up,Down     - Forwards/backward (z travel length) "
        Print "  Left,Right  - Sideways (x travel length)"
        Print "  Del,Pg-Down - Turn left/right (y travel rotation)"
        Print "  1,2         - Velocity (delay speed)"
        Print "Body\r\n----"
        Print "  3,4         - y body offset"
        Print "  5,6         - Leg lift height"
        Print "  Q,A         - Lean forward/backward (z body)"
        Print "  W,S         - Pitch (z body rotate)"
        Print "  E,D         - Lean sideways (x body)"
        Print "  R,F         - Roll (x body rotate)"
        Print "  Ins,Pg-Up   - Yaw (y body rotate)"
        Print "  End         - Stop motion "
        Print "Other\r\n-----"
        Print "  F6          - Start ToF calibration"
        Print "  F8          - ToF on/off"
        Print "  F9          - Camera on/off"
        Print "  F12         - Power up/down"
        Print
      Case 146     ' F2  - Status
        R_logStateInfo

      Case 49,50   ' 1,2 - delay speed
        If R_running = 2 Then
          Inc _in.ds, Choice(ch = 49, -10, 10)
          _in.ds = MIN(MAX(_in.ds, 0), DELAY_SPEED_MAX)
          _in.cmd = CMD_MOVE
        EndIf
      Case 51,52   ' 3,4 - body offset
        If R_running = 2 Then
          Inc _in.bo_y, Choice(ch = 51, -5, 5)
          _in.bo_y = MIN(MAX(_in.bo_y, 0), BODY_Y_OFFS_MAX)
          _in.cmd = CMD_BODY
        EndIf
      Case 53,54   ' 5,6 - leg lift height
        If R_running = 2 Then
          Inc _in.lh, Choice(ch = 53, -5, 5)
          _in.lh = MIN(MAX(_in.lh, LEG_LIFT_MIN), LEG_LIFT_MAX)
          _in.cmd = CMD_BODY
        EndIf

      Case 128,129,117,106 ' up,down (u,j) - z travel length
        If R_running = 2 Then
          If ch = 117 Then ch = 128
          Inc _in.tl_z, Choice(ch = 128, -10, 10)
          v1 = TRAVEL_X_Z_LIM(2)
          _in.tl_z = MIN(MAX(_in.tl_z, -v1), v1)
          _in.cmd = CMD_MOVE
        EndIf
      Case 130,131,105,107 ' left,right (i,k) - x travel length
        If R_running = 2 Then
          If ch = 105 Then ch = 130
          Inc _in.tl_x, Choice(ch = 130, -5, 5)
          v1 = TRAVEL_X_Z_LIM(0)
          _in.tl_x = MIN(MAX(_in.tl_x, -v1), v1)
          _in.cmd = CMD_MOVE
        EndIf
      Case 127,137,111,108 ' del,pg-down (o,l) - y travel rotation
        If R_running = 2 Then
          If ch = 111 Then ch = 127
          Inc _in.tr_y, Choice(ch = 127, -5, 5)
          v1 = TRAV_ROT_Y_LIM
          _in.tr_y = MIN(MAX(_in.tr_y, -v1), v1)
          _in.cmd = CMD_MOVE
        EndIf

      Case 113,97   ' q,a - z body (lean forward/backward)
        If R_running = 2 Then
          Inc _in.ps_z, Choice(ch = 113, 5, -5)
          v1 = BODY_X_Z_POS_LIM(2)
          _in.ps_z = MIN(MAX(_in.ps_z, -v1), v1)
          _in.cmd = CMD_BODY
        EndIf
      Case 119,115  ' w,s - z body (rotate) -> pitch
        If R_running = 2 Then
          Inc _in.pr_z, Choice(ch = 119, -5, 5)
          v1 = BODY_XYZ_ROT_LIM(2)
          _in.pr_z = MIN(MAX(_in.pr_z, -v1), v1)
          _in.cmd = CMD_BODY
        EndIf
      Case 101,100  ' e,d - x body (lean sideways)
        If R_running = 2 Then
          Inc _in.ps_x, Choice(ch = 101, -5, 5)
          v1 = BODY_X_Z_POS_LIM(0)
          _in.ps_x = MIN(MAX(_in.ps_x, -v1), v1)
          _in.cmd = CMD_BODY
        EndIf
      Case 114,102  ' r,f - x body (rotate) -> roll
        If R_running = 2 Then
          Inc _in.pr_x, Choice(ch = 114, -5, 5)
          v1 = BODY_XYZ_ROT_LIM(0)
          _in.pr_x = MIN(MAX(_in.pr_x, -v1), v1)
          _in.cmd = CMD_BODY
        EndIf
      Case 132,136  ' ins,pg_up - y body (rotate) -> yaw
        If R_running = 2 Then
          Inc _in.pr_y, Choice(ch = 132, -5, 5)
          v1 = BODY_XYZ_ROT_LIM(1)
          _in.pr_y = MIN(MAX(_in.pr_y, -v1), v1)
          _in.cmd = CMD_BODY
        EndIf
      Case 134     ' reset body position
        If R_running = 2 Then
          _resetInput _in
          _in.cmd = CMD_BODY
        EndIf

      Case 135,109 ' end (m) - stop all motion
        If R_running = 2 Then
          _in.tl_x = 0 : _in.tl_z = 0 : _in.tr_y = 0
          _in.cmd = CMD_STOP
        EndIf
      Case 45      ' `-` - stop turning
        If R_running = 2 Then
          _in.tr_y = 0
          _in.cmd = CMD_MOVE
        EndIf

      Case 150     ' F6  - Trigger ToF calibration
        If USE_TOF Then R_doToFCalib

      Case 152     ' F8  - Toggle ToF on/off
        If USE_TOF Then
          Cam.enableRanging Not(Cam.ranging), TOF_FREQ_HZ, TOF_AVG
        EndIf
      Case 153     ' F9  - Toggle camera on/off
        If USE_CAM Then Cam.enableStream Not(Cam.streaming)

      Case 156     ' F12 - Toggle power up/down
        _resetInput _in
        ' Note: set new running state only for client mode
        If USE_INPUT = 0 Then R_running = Choice(R_running = 2, 1, 2)
        _in.cmd = CMD_POWER
      Case 27      ' ESC, handled outside
      Case Else
        Print "ch=";ch
    End Select
  EndIf
  ctrlByKeyboard = ch
End Function

' ---------------------------------------------------------------------------
Function ctrlByGamepad(_in As inputT) As Integer
  ' Check for gamepad input and handle if, if possible. Returns
  ' key code or 0, if no key was pressed
  Static integer _data(6), _mode(1) = (-1,-1)
  Local string key$ Length 2
  Local integer changed(6), centred(6), i, v1
  Local Float di
  If _mode(0) < 0 Then
    Math Set 0, _mode()
  EndIf
  _in.cmd = 0
  ctrlByGamepad = 0

  key$ = Inkey$
  If Len(key$) > 0 Then
    ' Return keyboard input
    ctrlByGamepad = Asc(LCASE$(key$))
    Exit Function
  EndIf
  If updateGamepad() Then
    ' New gamepad data ...
    If gpad.data(6) And &H0002 Then 'Start/Options
      ' Toggle power up/down
      _resetInput _in
      R_running = Choice(R_running = 2, 1, 2)
      _in.cmd = CMD_POWER
      Exit Function
    EndIf

    If gpad.data(6) And &H0011 Then 'L1 or R1
      ' Trigger posture #1 or #2
      _in.cmd = CMD_SHOW
      _in.postureID = Choice(gpad.data(6) And &H10, 1, 2)
      Exit Function
    EndIf
    If gpad.data(6) And &H0004 Then 'PS
      _in.postureID = 0
      _in.beepID = 1
      _in.cmd = CMD_SHOW
      Exit Function
    EndIf
    If gpad.data(6) And &H0800 Then 'B/Circle
      ' Toggle move<->posture
      _mode(0) = Choice(_mode(0) = 0, 1, 0)
      Print "Mode -> `"+Field$("Move,Posture", _mode(0)+1, ",")+"`"
    EndIf
    If gpad.data(6) And &H0140 Then 'LL/R
      ' Toggle setting
      Inc _mode(1), Choice(gpad.data(6) And &H40, 1, -1)
      If _mode(1) < 0 Then
        _mode(1) = 2
      ElseIf _mode(1) > 2 Then
        _mode(1) = 0
      EndIf
      Print "Setting -> `"+Field$("Delay,LegLift,BodyY", _mode(1)+1, ",")+"`"
    EndIf

    If gpad.data(6) And &H00A0 Then 'LUp/Down
      Select Case _mode(1)
        Case  0 ' Increase/decrease delay speed
          Inc _in.ds, Choice(gpad.data(6) And &H80, -10, 10)
          _in.ds = MIN(MAX(_in.ds, 0), DELAY_SPEED_MAX)
          _in.cmd = CMD_MOVE
        Case 1 ' leg lift height
           Inc _in.lh, Choice(gpad.data(6) And &H80, 5, -5)
           _in.lh = MIN(MAX(_in.lh, LEG_LIFT_MIN), LEG_LIFT_MAX)
           _in.cmd = CMD_BODY
        Case 2 ' body offset
          Inc _in.bo_y, Choice(gpad.data(6) And &H80, 5, -5)
          _in.bo_y = MIN(MAX(_in.bo_y, 0), BODY_Y_OFFS_MAX)
          _in.cmd = CMD_BODY
      End Select
    EndIf

    If gpad.data(6) And &H2000 Then 'A/Cross
      ' Reset input
      _resetInput _in
      _in.cmd = CMD_BODY
    EndIf
    If gpad.data(6) And &H0400 Then 'Y/Triangle
      ' Log state info
      R_logStateInfo
    EndIf

    If R_running = 2 Then
      ' Check if joystick data has changed
      For i=0 To 5
        changed(i) = Abs(gpad.data(i) -_data(i)) > 2
        centred(i) = Abs(gpad.data(i) -127) <= 5
      Next

      If _mode(0) = 0 Then
        ' `_mode(0)`: 0=normal movements, 1=move/rotate body
        If changed(0) Then 'LX changed
          ' x travel length
          di = -TRAVEL_X_Z_LIM(0) /127
          _in.tl_x = Choice(centred(0), 0,Int((gpad.data(0)-127) *di))
          _in.cmd = CMD_MOVE
        EndIf
        If changed(1) Then 'LY changed
          ' z travel length
          di = TRAVEL_X_Z_LIM(2) /127
          _in.tl_z = Choice(centred(1), 0,Int((gpad.data(1)-127) *di))
          _in.cmd = CMD_MOVE
        EndIf
        If changed(2) Then 'RX changed
          ' y travel rotation
          di = -TRAV_ROT_Y_LIM /127
          _in.tr_y = Choice(centred(2), 0,Int((gpad.data(2)-127) *di))
          _in.cmd = CMD_MOVE
        EndIf
        ' ...

      Else
        If changed(0) Then 'LX changed
          ' x body (lean sideways)
          di = BODY_X_Z_POS_LIM(0) /127
          _in.ps_x = Choice(centred(0), 0,Int((gpad.data(0)-127) *di))
          _in.cmd = CMD_BODY
        EndIf
        If changed(1) Then 'LY changed
          ' z body (lean forward/backward)
          di = -BODY_X_Z_POS_LIM(2) /127
          _in.ps_z = Choice(centred(1), 0,Int((gpad.data(1)-127) *di))
          _in.cmd = CMD_BODY
        EndIf
        If changed(2) Then 'RX changed
          ' y body (rotate) -> yaw
          di = -BODY_XYZ_ROT_LIM(1) /127
          _in.pr_y = Choice(centred(2), 0,Int((gpad.data(2)-127) *di))
          _in.cmd = CMD_BODY
        EndIf
        If changed(3) Then 'RY changed
          ' x body (rotate) -> roll
          di = -BODY_XYZ_ROT_LIM(0) /127
          _in.pr_x = Choice(centred(3), 0,Int((gpad.data(3)-127) *di))
          _in.cmd = CMD_BODY
        EndIf
      EndIf
    EndIf
    Math Scale gpad.data(), 1, _data()
  EndIf
  ctrlByGamepad = ch
End Function

' ---------------------------------------------------------------------------
