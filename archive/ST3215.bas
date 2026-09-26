' ST3215.bas  --  MMBasic (PicoMite) driver for Waveshare ST3215 bus servos
'
' This is a hand translation of the "python-st3215" package to MMBasic so it
' can run directly on a Raspberry Pi Pico / Pico 2 loaded with the PicoMite
' firmware. It talks the same binary "STS/SCS" packet protocol as the Python
' library (see st3215/protocol_packet_handler.py and st3215/values.py).
'
' Naming convention used throughout this file:
'   - const ST.XXX   (all capitals)   -> a constant, never changes
'   - st.xxx         (lower camelCase) -> a variable, sub or function
'   - a trailing $ marks a string; integers/floats carry no marker and are
'     always given an explicit "As Integer" / "As Float" (Option Default
'     None forbids relying on an implicit default type).
'
' Function map (Python method -> MMBasic function), all take the servo ID
' as their first argument, exactly like the Python API:
'
'   PingServo        -> st.ping(id)                    returns 1/0
'   ListServos       -> st.listServos(ids())           returns count found
'   ReadPosition     -> st.readPosition(id)            -1 on error
'   ReadVoltage      -> st.readVoltage(id)              -1 on error (float)
'   ReadCurrent      -> st.readCurrent(id)              -1 on error (float)
'   ReadTemperature  -> st.readTemperature(id)          -1 on error
'   ReadLoad         -> st.readLoad(id)                 -9999 on error
'   IsMoving         -> st.isMoving(id)                 -1 on error, else 0/1
'   SetAcceleration  -> st.setAcceleration(id, acc)
'   SetSpeed         -> st.setSpeed(id, speed)
'   SetMode          -> st.setMode(id, opmode)
'   StartServo       -> st.startServo(id)               torque on
'   StopServo        -> st.stopServo(id)                torque off
'   WritePosition    -> st.writePosition(id, position)
'   MoveTo           -> st.moveTo(id, position, speed, acc)
'   (new, no Python equivalent) st.waitForStop(id, timeoutms)
'
' All the write.../set.../move... functions return 1 on success, 0 on failure
' (mirrors the True/None convention used by the Python code, but MMBasic has
' no None so failure is 0). Check st.lastError after any call for the raw
' servo status/error byte, and st.lastOk for whether a reply was received.
'
' NOT YET PORTED (add later if/when you need them - same pattern as below):
'   ReadSpeed, ReadCorrection, ReadStatus, Rotate, DefineMiddle, TareServo,
'   CorrectPosition, ChangeId, ChangeBaudrate, Lock/UnLockEprom, and the
'   group sync-read/sync-write instructions (INST_SYNC_READ/WRITE) which are
'   worth adding once you are driving all 18 servos, since they let you
'   command every joint with a single broadcast packet instead of 18
'   individual read/write round trips.
'
' ---------------------------------------------------------------------------
' WIRING
' ---------------------------------------------------------------------------
' The ST3215 uses a 3-pin JST bus connector: GND, VIN (6-12.6V servo power -
' do NOT power 18 servos from the Pico's 3.3V/5V pins, use a proper supply
' sized for your servos' stall current) and a single half-duplex SIGNAL line.
' Most people connect via a Waveshare "Bus Servo Adapter"/driver board which
' presents ordinary separate RXD/TXD to the host and converts to the single
' wire bus itself. This code assumes that: it never sees an echo of its own
' transmitted bytes (exactly like the Python library, which does not filter
' one out either). If you instead wire a bare single GPIO half-duplex line
' with no such board, you will receive your own outgoing packet back before
' the servo's real reply and will need to add echo-discarding logic that is
' not included here.
'
' Change ST.RX_PIN$ / ST.TX_PIN$ below to match your wiring. Defaults use
' GP1 (RX) and GP0 (TX), a valid pair for COM1 on every PicoMite build.
'
' ---------------------------------------------------------------------------
' BAUD RATE
' ---------------------------------------------------------------------------
' ST3215 servos ship from the factory at 1,000,000 bps, but the PicoMite's
' Open "COMn:baud" only accepts 1200-921600 (confirmed on hardware: 1000000
' is rejected), so the factory default does not work here. The servo's own
' STS_BAUD_RATE register only accepts an enum index 0-7, selecting one of
' 1000000/500000/250000/128000/115200/76800/57600/38400 - there is no way to
' configure the servo for 921600 or any other arbitrary rate. The fastest
' setting that satisfies both sides is therefore 500000 (enum index 1):
' reconfigure every servo to it with Waveshare's own configuration tool over
' a PC (or ST3215.ChangeBaudrate(id, 1) from the Python library) before
' running this file, and keep ST.BAUD below in sync with whatever you chose.
'
' ---------------------------------------------------------------------------
' USAGE
' ---------------------------------------------------------------------------
' As shipped this file ends with a small DEMO block that opens the port and
' pings one servo, mirroring test/test_01_ping_servo.py. Either:
'   - Run it as-is to smoke-test your wiring, or
'   - delete the DEMO block, paste the rest into your robot's main program,
'     call st.open("COM1:1000000") once at startup, then use the st.xxx
'     functions from your control loop, or
'   - Load this file, Run it once, then Library Save at the command prompt
'     so all the st.xxx functions become permanently available like built
'     in commands (see the "The Library" section of the PicoMite manual).
' ============================================================================

Option Explicit
Option Base 0
Option Escape
Option Default None

' ---- pin / port configuration -----------------------------------------
Const ST.RX_PIN$ = "GP1"
Const ST.TX_PIN$ = "GP0"
Const ST.BAUD = 500000
Const ST.FNBR = 1

' ---- protocol constants (values.py) ------------------------------------
Const ST.BROADCAST_ID = 254

Const ST.INST_PING = 1
Const ST.INST_READ = 2
Const ST.INST_WRITE = 3

Const ST.ADDR_MODEL_L = 3
Const ST.ADDR_OFS_L = 31
Const ST.ADDR_MODE = 33
Const ST.ADDR_TORQUE_ENABLE = 40
Const ST.ADDR_ACC = 41
Const ST.ADDR_GOAL_POSITION_L = 42
Const ST.ADDR_GOAL_SPEED_L = 46
Const ST.ADDR_PRESENT_POSITION_L = 56
Const ST.ADDR_PRESENT_SPEED_L = 58
Const ST.ADDR_PRESENT_LOAD_L = 60
Const ST.ADDR_PRESENT_VOLTAGE = 62
Const ST.ADDR_PRESENT_TEMPERATURE = 63
Const ST.ADDR_STATUS = 65
Const ST.ADDR_MOVING = 66
Const ST.ADDR_PRESENT_CURRENT_L = 69

' ---- global state (set by every transaction, like a "last error") -----
Dim st.lastOk As Integer = 0     ' 1 if the last transaction got a valid reply
Dim st.lastError As Integer = 0  ' raw servo status/error byte from that reply
Dim st.timeout As Integer = 50   ' response timeout in ms, shrink this once your
                                  ' bus is proven reliable to speed up listServos

' ============================================================================
' ==== DEMO -- delete everything from here to "END DEMO" once you have  ====
' ==== copied the library section (below) into your own program.        ====
' ============================================================================
Const ST.DEMO_ID = 1

st.open("COM" + Str$(ST.FNBR) + ":" + Str$(ST.BAUD))

Print "Pinging servo ID"; ST.DEMO_ID; " ..."
If st.ping(ST.DEMO_ID) Then
  Print "  -> responded OK"
Else
  Print "  -> no response (last error byte ="; st.lastError; ")"
EndIf

End
' ============================================================================
' ==== END DEMO ====
' ============================================================================


' ============================================================================
' ==== LIBRARY -- everything below is the actual driver =====================
' ============================================================================

Sub st.open(comspec$)
  Setpin ST.RX_PIN$, ST.TX_PIN$, Com1
  Open comspec$ As #ST.FNBR
End Sub

Sub st.close
  Close #ST.FNBR
End Sub

' ---- low level word/byte helpers (little endian, matches sts_lobyte/hibyte)
Function st.loByte(w As Integer) As Integer
  st.loByte = w And 255
End Function

Function st.hiByte(w As Integer) As Integer
  st.hiByte = (w >> 8) And 255
End Function

Function st.word(lo As Integer, hi As Integer) As Integer
  st.word = (lo And 255) Or ((hi And 255) << 8)
End Function

' ---- checksum: ~(id + len + b0 + sum(params)) & 0xFF -----------------------
' b0 is the instruction byte on TX, or the error byte on RX - same formula.
Function st.checksum(id As Integer, plen As Integer, b0 As Integer, params$) As Integer
  Local Integer sum, i
  sum = id + plen + b0
  For i = 1 To Len(params$)
    sum = sum + Asc(Mid$(params$, i, 1))
  Next i
  st.checksum = 255 - (sum Mod 256)
End Function

' ---- send one instruction packet -------------------------------------------
Sub st.sendPacket(id As Integer, inst As Integer, params$)
  Local Integer plen, chk
  plen = Len(params$) + 2
  chk = st.checksum(id, plen, inst, params$)
  Print #ST.FNBR, Chr$(255) + Chr$(255) + Chr$(id) + Chr$(plen) + Chr$(inst) + params$ + Chr$(chk);
End Sub

' ---- read exactly n bytes from the port, or fewer if timeoutms expires ----
Function st.readBytes$(n As Integer, timeoutms As Integer)
  Local buf$, chunk$
  Local Integer t0
  buf$ = ""
  t0 = Timer
  Do While Len(buf$) < n
    chunk$ = Input$(n - Len(buf$), #ST.FNBR)
    If Len(chunk$) > 0 Then buf$ = buf$ + chunk$
    If Timer - t0 > timeoutms Then Exit Do
  Loop
  st.readBytes$ = buf$
End Function

' ---- receive one status packet, any ID. Returns "" on timeout/bad checksum.
' On success returns Chr$(id) + Chr$(length) + Chr$(error) + params + Chr$(chk)
' i.e. the packet with the FF FF header stripped off (positions renumbered
' from 1), so callers index: id=pos1, length=pos2, error=pos3, params=pos4..
Function st.rxPacket$(timeoutms As Integer)
  Local b$, hdr$, rest$, errbyte$, paramsonly$
  Local Integer t0, id, plen, chk

  t0 = Timer
  hdr$ = ""
  Do
    b$ = st.readBytes$(1, Max(timeoutms - (Timer - t0), 0))
    If Len(b$) = 0 Then st.rxPacket$ = "" : Exit Function
    If Asc(b$) = 255 Then
      hdr$ = hdr$ + b$
      If Len(hdr$) >= 2 Then Exit Do
    Else
      hdr$ = ""
    EndIf
    If Timer - t0 > timeoutms Then st.rxPacket$ = "" : Exit Function
  Loop

  b$ = st.readBytes$(2, Max(timeoutms - (Timer - t0), 0))
  If Len(b$) < 2 Then st.rxPacket$ = "" : Exit Function
  id = Asc(Mid$(b$, 1, 1))
  plen = Asc(Mid$(b$, 2, 1))
  If plen < 2 Then st.rxPacket$ = "" : Exit Function

  rest$ = st.readBytes$(plen, Max(timeoutms - (Timer - t0), 0))
  If Len(rest$) < plen Then st.rxPacket$ = "" : Exit Function

  errbyte$ = Mid$(rest$, 1, 1)
  paramsonly$ = Mid$(rest$, 2, plen - 2)
  chk = st.checksum(id, plen, Asc(errbyte$), paramsonly$)
  If chk <> Asc(Mid$(rest$, plen, 1)) Then st.rxPacket$ = "" : Exit Function

  st.rxPacket$ = Chr$(id) + Chr$(plen) + rest$
End Function

' ---- like st.rxPacket$ but discards replies from the wrong ID and keeps
' waiting until the overall timeout budget runs out (mirrors txRxPacket's
' retry loop in the Python code).
Function st.rxPacketFor$(id As Integer, timeoutms As Integer)
  Local pkt$
  Local Integer t0
  t0 = Timer
  Do
    pkt$ = st.rxPacket$(Max(timeoutms - (Timer - t0), 0))
    If pkt$ <> "" Then
      If Asc(Mid$(pkt$, 1, 1)) = id Then st.rxPacketFor$ = pkt$ : Exit Function
    EndIf
    If Timer - t0 > timeoutms Then st.rxPacketFor$ = "" : Exit Function
  Loop
End Function

' ---- generic register read/write, the workhorses behind every read.../
' set.../write... function below (mirrors readTxRx / writeTxRx). -----------
Function st.readReg$(id As Integer, address As Integer, nbytes As Integer)
  Local pkt$
  st.lastOk = 0
  st.lastError = 0
  st.sendPacket id, ST.INST_READ, Chr$(address) + Chr$(nbytes)
  pkt$ = st.rxPacketFor$(id, st.timeout)
  If pkt$ = "" Then st.readReg$ = "" : Exit Function
  st.lastError = Asc(Mid$(pkt$, 3, 1))
  st.lastOk = 1
  st.readReg$ = Mid$(pkt$, 4, nbytes)
End Function

Function st.writeReg(id As Integer, address As Integer, payload$) As Integer
  Local pkt$
  st.lastOk = 0
  st.lastError = 0
  st.sendPacket id, ST.INST_WRITE, Chr$(address) + payload$

  If id >= ST.BROADCAST_ID Then    ' broadcast: no servo replies
    st.lastOk = 1
    st.writeReg = 1
    Exit Function
  EndIf

  pkt$ = st.rxPacketFor$(id, st.timeout)
  If pkt$ = "" Then st.writeReg = 0 : Exit Function
  st.lastError = Asc(Mid$(pkt$, 3, 1))
  st.lastOk = 1
  st.writeReg = (st.lastError = 0)
End Function

' ---- pingServo --------------------------------------------------------------
Function st.ping(id As Integer) As Integer
  Local pkt$, model$
  st.lastOk = 0
  st.lastError = 0

  If id >= ST.BROADCAST_ID Then st.ping = 0 : Exit Function

  st.sendPacket id, ST.INST_PING, ""
  pkt$ = st.rxPacketFor$(id, st.timeout)
  If pkt$ = "" Then st.ping = 0 : Exit Function

  st.lastError = Asc(Mid$(pkt$, 3, 1))
  If st.lastError <> 0 Then st.ping = 0 : Exit Function

  ' Belt-and-braces check used by the Python library: also read back the
  ' model number and reject a zero reply.
  model$ = st.readReg$(id, ST.ADDR_MODEL_L, 2)
  If Len(model$) < 2 Then st.ping = 0 : Exit Function
  If Asc(Mid$(model$, 1, 1)) = 0 And Asc(Mid$(model$, 2, 1)) = 0 Then
    st.ping = 0
    Exit Function
  EndIf

  st.lastOk = 1
  st.ping = 1
End Function

' ---- listServos: scans IDs 0-252 and fills ids() with the ones found ------
' ids() must be dimensioned with at least 253 elements by the caller.
' Returns the number of servos found (also the number of valid entries
' written into ids()).
Function st.listServos(ids() As Integer) As Integer
  Local Integer i, n
  n = 0
  For i = 0 To 252
    If st.ping(i) Then
      ids(n) = i
      n = n + 1
    EndIf
  Next i
  st.listServos = n
End Function

' ---- telemetry --------------------------------------------------------------
Function st.readPosition(id As Integer) As Integer
  Local d$
  d$ = st.readReg$(id, ST.ADDR_PRESENT_POSITION_L, 2)
  If Len(d$) < 2 Or st.lastError <> 0 Then st.readPosition = -1 : Exit Function
  st.readPosition = st.word(Asc(Mid$(d$, 1, 1)), Asc(Mid$(d$, 2, 1)))
End Function

Function st.readVoltage(id As Integer) As Float
  Local d$
  d$ = st.readReg$(id, ST.ADDR_PRESENT_VOLTAGE, 1)
  If Len(d$) < 1 Or st.lastError <> 0 Then st.readVoltage = -1 : Exit Function
  st.readVoltage = Asc(d$) * 0.1
End Function

Function st.readCurrent(id As Integer) As Float
  Local d$
  d$ = st.readReg$(id, ST.ADDR_PRESENT_CURRENT_L, 1)
  If Len(d$) < 1 Or st.lastError <> 0 Then st.readCurrent = -1 : Exit Function
  st.readCurrent = Asc(d$) * 6.5
End Function

Function st.readTemperature(id As Integer) As Integer
  Local d$
  d$ = st.readReg$(id, ST.ADDR_PRESENT_TEMPERATURE, 1)
  If Len(d$) < 1 Or st.lastError <> 0 Then st.readTemperature = -1 : Exit Function
  st.readTemperature = Asc(d$)
End Function

' Motor duty cycle, +1023 to -1024. Returns -9999 on error (outside that range).
Function st.readLoad(id As Integer) As Integer
  Local d$
  Local Integer v
  d$ = st.readReg$(id, ST.ADDR_PRESENT_LOAD_L, 2)
  If Len(d$) < 2 Or st.lastError <> 0 Then st.readLoad = -9999 : Exit Function
  v = st.word(Asc(Mid$(d$, 1, 1)), Asc(Mid$(d$, 2, 1)))
  If v >= 1024 Then v = 1024 - v
  st.readLoad = v
End Function

Function st.isMoving(id As Integer) As Integer
  Local d$
  d$ = st.readReg$(id, ST.ADDR_MOVING, 1)
  If Len(d$) < 1 Or st.lastError <> 0 Then st.isMoving = -1 : Exit Function
  If Asc(d$) <> 0 Then st.isMoving = 1 Else st.isMoving = 0
End Function

' ---- configuration / motion -------------------------------------------------
Function st.setAcceleration(id As Integer, acc As Integer) As Integer
  st.setAcceleration = st.writeReg(id, ST.ADDR_ACC, Chr$(acc And 255))
End Function

Function st.setSpeed(id As Integer, speed As Integer) As Integer
  st.setSpeed = st.writeReg(id, ST.ADDR_GOAL_SPEED_L, Chr$(st.loByte(speed)) + Chr$(st.hiByte(speed)))
End Function

' opmode: 0=Position, 1=Constant speed, 2=PWM, 3=Step servo
Function st.setMode(id As Integer, opmode As Integer) As Integer
  st.setMode = st.writeReg(id, ST.ADDR_MODE, Chr$(opmode And 255))
End Function

Function st.startServo(id As Integer) As Integer
  st.startServo = st.writeReg(id, ST.ADDR_TORQUE_ENABLE, Chr$(1))
End Function

Function st.stopServo(id As Integer) As Integer
  st.stopServo = st.writeReg(id, ST.ADDR_TORQUE_ENABLE, Chr$(0))
End Function

Function st.writePosition(id As Integer, position As Integer) As Integer
  st.writePosition = st.writeReg(id, ST.ADDR_GOAL_POSITION_L, Chr$(st.loByte(position)) + Chr$(st.hiByte(position)))
End Function

' Move to an absolute position (0-4095). speed in steps/s, acc in
' 100 steps/s^2 units (0-254) - same units and defaults (2400, 50) as the
' Python MoveTo(). This call is non-blocking; use st.waitForStop to block.
Function st.moveTo(id As Integer, position As Integer, speed As Integer, acc As Integer) As Integer
  Local Integer ok
  ok = st.setMode(id, 0)
  ok = ok And st.setAcceleration(id, acc)
  ok = ok And st.setSpeed(id, speed)
  ok = ok And st.writePosition(id, position)
  st.moveTo = ok
End Function

' Polls isMoving until the servo stops or timeoutms elapses. No Python
' equivalent - added because polling from your own control loop is simpler
' and more robust for 18 joints than reproducing MoveTo(..., wait=True)'s
' trapezoidal-profile time estimate.
Sub st.waitForStop(id As Integer, timeoutms As Integer)
  Local Integer t0
  t0 = Timer
  Do While st.isMoving(id) = 1
    If Timer - t0 > timeoutms Then Exit Sub
    Pause 5
  Loop
End Sub
