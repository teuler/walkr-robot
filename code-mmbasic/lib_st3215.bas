' lib_st3215.bas v0.1.1
' ---------------------
' ST3215 servo library 
' This is a translation of the `Mickael-Roger/python-st3215` package on
' GitHubt. It talks the same binary "STS/SCS" packet protocol as the Python
' library (see st3215/protocol_packet_handler.py and st3215/values.py).
'
' Notes:
' - The servos ship with 1,000,000 as baudrate, which is beyond the range
'   of MMBasic. Further, the `STS_BAUD_RATE` register only accepts an enum
'   index 0-7, selecting one of 1000000, 500000, 250000, 128000, 115200,
'   76800, 57600, and 38400. MMBasic accepts any baudrate below the
'   maximum, hence the servos' baudrate need to be changend to 500,000.
' - Wiring needs to be doe following Waveshare's convention with TX<->TX
'   and RX<->RX.
'
' Copyright (c) 2026 Thomas Euler
' MIT Licence
'
' v0.1.0 (2026-09-19)
' - First version extraced from `hpx_srv.bas`
' v0.1.1 (2026-10-04)
' - Refactored to replace `.` with `_` in variable, constant, and procedure
'   names (to make the job easier for the compiler)
'
' ---------------------------------------------------------------------------
Print "ST3215 servo routines"
Print "| Hardware requirements: COM1"

' ---------------------------------------------------------------------------
' Servo-related definitions
'
Const ST_TIMEOUT_MS           = 50    
Const ST_RES                  = 4096
Const ST_MAX_CORRECTION       = 2047
Const ST_MAX_SPEED            = 3400
Const ST_BROADCAST_ID         = 254
Const ST_INST_PING            = 1
Const ST_INST_READ            = 2
Const ST_INST_WRITE           = 3
Const ST_INST_SYNC_WRITE      = 131
Const ST_INST_SYNC_READ       = 130

Const ST_ADDR_MODEL_L         = 3
Const ST_ADDR_MIN_ANGLE_L     = 9
Const ST_ADDR_MAX_ANGLE_L     = 11
Const ST_ADDR_OFS_L           = 31
Const ST_ADDR_MODE            = 33
Const ST_ADDR_TORQ_ENABLE     = 40
Const ST_ADDR_ACC             = 41
Const ST_ADDR_GOAL_POS_L      = 42
Const ST_ADDR_GOAL_TIME_L     = 44
Const ST_ADDR_GOAL_SPEED_L    = 46
Const ST_ADDR_LOCK            = 55
Const ST_ADDR_PRESENT_POS_L   = 56
Const ST_ADDR_PRESENT_SPEED_L = 58
Const ST_ADDR_PRESENT_LOAD_L  = 60
Const ST_ADDR_PRESENT_VOLT    = 62
Const ST_ADDR_PRESENT_TEMP    = 63
Const ST_ADDR_STATUS          = 65
Const ST_ADDR_MOVING          = 66
Const ST_ADDR_PRESENT_CURR_L  = 69

Dim Integer ST_fnbr
Dim Integer ST_lastOk         ' 1 if the last transaction got a valid reply
Dim Integer ST_lastError      ' Raw servo status/error byte from that reply

' Servo structure
Type STServoT
  ID As Integer               ' ID = index in `ST_srv()` +1
  pos_raw As Integer          ' current servo position, 0 .. 4095
  pos_deg As Float            ' servo position as angle [deg]
  speed As Integer            ' speed, 0 .. 3400 [steps/s]
  accel As Integer            ' acceleration, 0 .. 254 [100 steps/s^2]
  posOffs As Integer          ' zero position offset (-2047 .. 2047)
  lim_raw(1) As Integer       ' limits (0)=min, (1)=max
  lim_deg(1) As Integer       ' Limits as angles [deg]
  U_V As Float                ' voltage [V]
  I_mA As Float               ' current [mA]
  T_deg As Float              ' temperature [deg C]
  load_raw As Integer         ' load, 1023 .. -1024, -9999 on eror
End Type

' =========================================================================
' Open/close serial connection, ping servos
'
' -------------------------------------------------------------------------
Sub ST_open _rx%, _tx%, comspec$, fnbr%
  ' Open serial port to servo driver
  Print "Opening serial connection (`";SRV_PORT$;"`) to servo driver ..."
  ST_fnbr = fnbr%
  SetPin _rx%, _tx%, COM1
  Open comspec$ As ST_fnbr
  Print "| Done."
End Sub

Sub ST_close
  ' Close seral port to servo driver
  Print "Closing serial connection to servo driver."
  Close ST_fnbr
End Sub

Function ST_ping(id%) As Integer
  ' Ping the servo with the ID `id%` and return 1 if servo responded and
  ' returns a meaningful model number
  Local String pkt$ Length 32
  ST_lastOk = 0
  ST_lastError = 0
  If id% >= ST_BROADCAST_ID Or id% =0 Then ST_ping = 0 : Exit Function

  ST_sendPacket id%, ST_INST_PING, ""
  pkt$ = ST_rxPacketFor$(id%, ST_TIMEOUT_MS)
  If Len(pkt$) = 0 Then ST_ping = 0 : Exit Function
  ST_lastError = Peek(Var pkt$, 3)
  If ST_lastError <> 0 Then ST_ping = 0 : Exit Function

  pkt$ = ST_readReg$(id%, ST_ADDR_MODEL_L, 2)
  If Len(pkt$) < 2 Then ST_ping = 0 : Exit Function
  If Peek(Var pkt$, 1) = 0 And Peek(Var pkt$, 2) = 0 Then
    ' No valid model number returned
    ST_ping = 0
    Exit Function
  EndIf
  ST_lastOk = 1
  ST_ping = 1
End Function

' -------------------------------------------------------------------------
' ST3215 - Telemetry-related functions
' Return a property of servo `id%` or -1, if the read fails
' - raw position, 0 .. 4095
' - voltage [V]
' - current [A]
' - temperature [deg C]
' - load as motor duty cycle, 1023 .. -1024, -9999 on outside range error
' - if the servo is moving
' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Function ST_getPos(id%) As Integer
  Local String d$ Length 8
  d$ = ST_readReg$(id%, ST_ADDR_PRESENT_POS_L, 2)
  ST_getPos = -1
  If Len(d$) < 2 Or ST_lastError <> 0 Then Exit Function
  ST_getPos = Peek(Var d$, 1) Or (Peek(Var d$, 2) << 8)
End Function

Function ST_getVoltage(id%) As Float
  Local String d$ Length 8
  ST_getVoltage = -1
  d$ = ST_readReg$(id%, ST_ADDR_PRESENT_VOLT, 1)
  If Len(d$) < 1 Or ST_lastError <> 0 Then Exit Function
  ST_getVoltage = Peek(Var d$, 1) *0.1
End Function

Function ST_getCurrent(id%) As Float
  Local String d$ Length 8
  ST_getCurrent = -1
  d$ = ST_readReg$(id%, ST_ADDR_PRESENT_CURR_L, 1)
  If Len(d$) < 1 Or ST_lastError <> 0 Then Exit Function
  ST_getCurrent = Peek(Var d$, 1) *6.5
End Function

Function ST_getTemp(id%) As Integer
  Local String d$ Length 8
  ST_getTemp = -1
  d$ = ST_readReg$(id%, ST_ADDR_PRESENT_TEMP, 1)
  If Len(d$) < 1 Or ST_lastError <> 0 Then Exit Function
  ST_getTemp = Peek(Var d$, 1)
End Function

Sub ST_getUIT id%, _flag, _U, _I, _T
  Local String d$ Length 8
  If _flag And &H01 Then
    d$ = ST_readReg$(id%, ST_ADDR_PRESENT_VOLT, 1)
    If Len(d$) > 0 And ST_lastError = 0 Then _U = Peek(Var d$, 1) *0.1
  EndIf 
  If _flag And &H02 Then
    d$ = ST_readReg$(id%, ST_ADDR_PRESENT_CURR_L, 1)
    If Len(d$) > 0 And ST_lastError = 0 Then _I = Peek(Var d$, 1) *6.5
  EndIf
  If _flag And &H04 Then
    d$ = ST_readReg$(id%, ST_ADDR_PRESENT_TEMP, 1)
    If Len(d$) > 0 And ST_lastError = 0 Then _T = Peek(Var d$, 1)
  EndIf  
End Sub  

Function ST_getLoad(id%) As Integer
  Local String d$ Length 8
  Local Integer v
  ST_getLoad = -9999
  d$ = ST_readReg$(id%, ST_ADDR_PRESENT_LOAD_L, 2)
  If Len(d$) < 2 Or ST_lastError <> 0 Then Exit Function
  v = Peek(Var d$, 1) Or (Peek(Var d$, 2) << 8)
  If v >= 1024 Then v = 1024 -v
  ST_getLoad = v
End Function

Function ST_isMoving(id%) As Integer
  Local String d$ Length 8
  ST_isMoving = -1
  d$ = ST_readReg$(id%, ST_ADDR_MOVING, 1)
  If Len(d$) < 1 Or ST_lastError <> 0 Then Exit Function
  ST_isMoving = Choice(Peek(Var d$, 1) <> 0, 1, 0)
End Function

' -------------------------------------------------------------------------
' ST3215 - Motion and configuration subroutines
' Set property of servo `id%`; check `ST_lastOk` for success, if needed
' - acceleration, 0 .. 254 [100 steps/s^2]
' - speed, 0 .. 3400 [steps/s]
' - mode, 0=position, 1=constant speed, 2=PWM, 3=step servo
' Note: No in-depth error checking!
' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - 
Sub ST_setAccel id%, acc%
  Local integer res = ST_writeReg(id%, ST_ADDR_ACC, Chr$(acc% And &HFF))
End Sub

Sub ST_setSpeed id%, speed%
  Local String vel$ Length 3
  vel$ = Chr$(speed% And &HFF) +Chr$((speed% >> 8) And &HFF)
  Local integer res = ST_writeReg(id%, ST_ADDR_GOAL_SPEED_L, vel)
End Sub

Sub ST_startServo id%
  Local Integer res = ST_writeReg(id%, ST_ADDR_TORQ_ENABLE, Chr$(1))
End Sub

Sub ST_stopServo id%
  Local Integer res = ST_writeReg(id%, ST_ADDR_TORQ_ENABLE, Chr$(0))
End Sub

Sub ST_setPos id%, _pos%, _wait%
  Local String p$ Length 2
  p$ = Chr$(_pos% And &HFF) + Chr$((_pos% >> 8) And &HFF)
  Local Integer res = ST_writeReg(id%, ST_ADDR_GOAL_POS_L, p)
  If _wait% Then Do While ST_isMoving(id%) : Pause 10 : Loop
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub ST_setAngleLimits id%, _min%, _max%
  ' Restrict servo `id%`'s allowed position range to `min%` .. `max%`
  ' (0 .. 4095). Setting both to 0 disables the limits.
  ' Note: This is an EEPROM setting, so it needs the same 
  ' unlock/write/lock sequence as ChangeId/ChangeBaudrate.
  Local Integer res
  Local Integer mi = MIN(ST_RES -1, MAX(_min%, 0))
  Local Integer ma = MIN(ST_RES -1, MAX(_max%, 0))
  Local String d$
  If mi = 0 And ma = 0 Then
    Print "Removing range restriction from servo #";id%
  Else
    Print "Restricting range of servo #";id%;" to ";mi;" .. ";ma
  EndIf
  res = ST_writeReg(id%, ST_ADDR_LOCK, Chr$(0)) : Pause 50
  d$ = Chr$(mi And &HFF) +Chr$((mi >> 8) And &HFF)
  res = ST_writeReg(id%, ST_ADDR_MIN_ANGLE_L, d$) : Pause 50
  d$ = Chr$(ma And &HFF) +Chr$((ma >> 8) And &HFF)
  res = ST_writeReg(id%, ST_ADDR_MAX_ANGLE_L, d$) : Pause 50
  res = ST_writeReg(id%, ST_ADDR_LOCK, Chr$(1))
  Pause 1000
  Print "| Done."
End Sub

Sub ST_setZeroCorrect id%, _corr%
  ' Shift servo `id%`'s reported/commanded zero point by `_corr%` steps
  ' (-ST_MAX_CORRECTION .. +ST_MAX_CORRECTION), without re-centering the
  ' horn physically. Stored as signed magnitude (not two's
  ' complement): bits 0-10 = |corr|, bit 11 = sign flag.
  Local Integer res, mg = MIN(Abs(_corr%), ST_MAX_CORRECTION)
  Local String d$
  If _corr% < 0 Then mg = mg Or &H800
  Print "Setting zero correction of servo #";id%;" to ";_corr%
  d$ = Chr$(mg And &HFF) +Chr$((mg >> 8) And &HFF)
  res = ST_writeReg(id%, ST_ADDR_LOCK, Chr$(0)) : Pause 50
  res = ST_writeReg(id%, ST_ADDR_OFS_L, d$) : Pause 50
  res = ST_writeReg(id%, ST_ADDR_LOCK, Chr$(1))
  Pause 1000
  Print "| Done."
End Sub

Sub ST_setMode id%, opmode%
  ' Set servo `id%`'s mode (0=position, 1=constant speed, 2=PWM,
  ' 3=step servo). EEPROM setting, so it needs the same unlock/write/lock
  ' sequence as ChangeId/ChangeBaudrate/setAngleLimits.
  Local Integer res
  Print "Setting mode of servo #";id%;" to ";opmode%
  res = ST_writeReg(id%, ST_ADDR_LOCK, Chr$(0)) : Pause 50
  res = ST_writeReg(id%, ST_ADDR_MODE, Chr$(opmode% And &HFF)) : Pause 50
  res = ST_writeReg(id%, ST_ADDR_LOCK, Chr$(1))
  Pause 1000
  Print "| Done."
End Sub

' ---------------------------------------------------------------------------
Sub ST_waitForStop id%, timeout_ms%
  ' Polls `isMoving` until the servo stops or `timeout_ms` elapses
  Local Integer t0 = Timer
  Do While ST_isMoving(id%) = 1
    If Timer -t0 > timeout_ms% Then Exit Sub
    Pause 5
  Loop
End Sub

' ---------------------------------------------------------------------------
' ST3215 - Generic register read/write, used by every function above
' ---------------------------------------------------------------------------
Function ST_readReg$(id%, addr%, nBytes%)
  ' Read register at address `addr%` of servo `id%`
  Local String pkt$
  ST_lastOk = 0
  ST_lastError = 0
  ST_sendPacket id%, ST_INST_READ, Chr$(addr%) +Chr$(nBytes%)
  pkt$ = ST_rxPacketFor$(id%, ST_TIMEOUT_MS)
  If Len(pkt$) = 0 Then ST_readReg$ = "" : Exit Function
  ST_lastError = Peek(Var pkt$, 3)
  ST_lastOk = 1
  ST_readReg$ = Mid$(pkt$, 4, nBytes%)
End Function

/*
Function ST_readRegByte(id%, addr%)
  ' Read a single byte from register at address `addr%` of servo `id%`
  Local String pkt$
  ST_lastOk = 0
  ST_lastError = 0
  ST_sendPacket id%, ST_INST_READ, Chr$(addr%) +"\&01"
  pkt$ = ST_rxPacketFor$(id%, ST_TIMEOUT_MS)
  If Len(pkt$) = 0 Then ST_readRegByte = 0 : Exit Function
  ST_lastError = Peek(Var pkt$, 3)
  ST_lastOk = 1
  ST_readRegByte = Peek(Var pkt$, 5) 'Mid$(pkt$, 4, 1)
End Function
*/

Function ST_writeReg(id%, addr%, payload$) As Integer
  ' Write to register at address `addr%` of servo `id%`
  Local String pkt$
  ST_lastOk = 0
  ST_lastError = 0
  ST_sendPacket id%, ST_INST_WRITE, Chr$(addr%) +payload$
  If id% >= ST_BROADCAST_ID Then
    ' Broadcast: no servo replies
    ST_lastOk = 1
    ST_writeReg = 1
    Exit Function
  EndIf
  pkt$ = ST_rxPacketFor$(id%, ST_TIMEOUT_MS)
  If Len(pkt$) = 0 Then ST_writeReg = 0 : Exit Function
  ST_lastError = Asc(Mid$(pkt$, 3, 1))
  ST_lastOk = 1
  ST_writeReg = (ST_lastError = 0)
End Function

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
' ST3215 - Helper functions
' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Function ST_checksum(id%, plen%, b0%, params$) As Integer
  ' Checksum: ~(id + len + b0 + sum(params)) & 0xFF
  ' b0 is the instruction byte on TX, or the error byte on RX (same formula)
  Local Integer i, sum = id% +plen% +b0%
  For i=1 To Len(params$)
    Inc sum, Peek(Var params$, i)
  Next
  ST_checksum = 255 -(sum Mod 256)
End Function

Sub ST_sendPacket id%, inst%, params$
  ' Send one instruction packet
  Static String cmd$ = Chr$(255) +Chr$(255) +Space$(3)
  Local Integer chk, pLen = Len(params$) +2
  chk = ST_checksum(id%, pLen, inst%, params$)
  Poke Var cmd$, 3, id%
  Poke Var cmd$, 4, plen
  Poke Var cmd$, 5, inst%
  Print #(ST_fnbr), cmd$ +params$ +Chr$(chk);
End Sub

/*
Function ST_readBytes$(n%, timeout_ms%)
  ' Read exactly n bytes from the port, or fewer if `timeout_ms` expires
  Local String buf$ = "", chunk$
  Local Integer t0 = Timer, nBuf = 0, nChu
  Do While nBuf < n%
    chunk$ = Input$(n% -nBuf, ST_fnbr)
    nChu = Len(chunk$)
    If nChu > 0 Then Cat buf$, chunk$ : Inc nBuf, nChu : EndIf
    If Timer -t0 > timeout_ms% Then Exit Do
  Loop
  ST_readBytes$ = buf$
End Function
*/
Function ST_readBytes$(n%, timeout_ms%)
  ' Read exactly n bytes from the port, or fewer if `timeout_ms` expires
  Local String buf$ = "", chunk$
  Local Integer t0 = Timer
  Do While Len(buf$) < n%
    chunk$ = Input$(n% -Len(buf$), ST_fnbr)
    If Len(chunk$) > 0 Then Cat buf$, chunk$
    If Timer -t0 > timeout_ms% Then Exit Do
  Loop
  ST_readBytes$ = buf$
End Function

Function ST_rxPacket$(timeout_ms%) As String
  ' Receive one status packet, any ID. Returns empty string on timeout or
  ' bad checksum. On success returns:
  '   Chr$(id) +Chr$(length) +Chr$(error) +params +Chr$(chk)
  ' i.e. the packet with the &HFFFF header stripped off (positions renumbered
  ' from 1).
  Local String b$, hdr$ = "", rest$
  Local String errByte$ Length 2, paramsOnly$
  Local Integer t0 = Timer, id, plen, chk
  ST_rxPacket$ = ""
  Do
    b$ = ST_readBytes$(1, MAX(timeout_ms% -(Timer -t0), 0))
    If Len(b$) = 0 Then Exit Function
    If Asc(b$) = 255 Then
      Cat hdr$, b$
      If Len(hdr$) >= 2 Then Exit Do
    Else
      hdr$ = ""
    EndIf
    If Timer -t0 > timeout_ms% Then Exit Function
  Loop
  b$ = ST_readBytes$(2, MAX(timeout_ms% -(Timer -t0), 0))
  If Len(b$) < 2 Then Exit Function
  id = Peek(Var b$, 1)
  plen = Peek(Var b$, 2)
  If plen < 2 Then Exit Function

  rest$ = ST_readBytes$(plen, MAX(timeout_ms% -(Timer -t0), 0))
  If Len(rest$) < plen Then Exit Function

  errByte$ = Mid$(rest$, 1, 1)
  paramsOnly$ = Mid$(rest$, 2, plen -2)
  chk = ST_checksum(id, plen, Asc(errByte$), paramsOnly$)
  If chk <> Asc(Mid$(rest$, plen, 1)) Then Exit Function
  ST_rxPacket$ = Chr$(id) +Chr$(plen) +rest$
End Function

Function ST_rxPacketFor$(id%, timeout_ms%)
  ' Like ST_rxPacket$ but discards replies from the wrong ID and keeps
  ' waiting until the overall timeout budget runs out (mirrors txRxPacket's
  ' retry loop in the Python code).
  Local String pkt$
  Local Integer t0 = Timer
  ST_rxPacketFor$ = ""
  Do
    pkt$ = ST_rxPacket$(MAX(timeout_ms% -(Timer -t0), 0))
    If Len(pkt$) > 0 Then
      If Peek(Var pkt$, 1) = id% Then
        ST_rxPacketFor$ = pkt$
        Exit Function
      EndIf
    EndIf
    If Timer -t0 > timeout_ms% Then Exit Function
  Loop
End Function

' ---------------------------------------------------------------------------
