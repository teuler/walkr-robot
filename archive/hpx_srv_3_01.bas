' hexapod-server extended v0.3.01
' -------------------------------
' Makes the robot move and walk, monitors servo load and voltage.
' ...
'
' Copyright (c) 2023-26 Thomas Euler, w/Claude Code
' MIT Licence
'
' v0.3.00 (2026-09-01)
' - Servo API based on the code for the new ST3215 servos written by Claude
' - `R.servoCalibHelper` to help with understanding and calibrating the servos
' - Needed parts from `hps_srv.bas` copied
' v0.3.01 (2026-09-01)
' -
'
' Options:
'   OPTION COLORCODE ON
'   OPTION DISPLAY 64,80
'   OPTION HEARTBEAT OFF
'   OPTION CPUSPEED 252000
'
' Robot's coordinate system:
'  x-axis points left
'  y-axis points down
'  z-axis points backwards
'
' Hardware (Server):
' - COM1 (tx=GP0, rx=GP1) as device #5 -> Waveshare Servo Controller
' - ...
'
' Required libraries:
' - ...
'
' ---------------------------------------------------------------------------
Option Base 0
Option Explicit
Option Escape
Option Default Float
Option Heartbeat Off

Sub MM.Startup
  Print "`" +MM.Info(Platform) +"` running on " +MM.DEVICE$;
  Print "MMBasic v" +Str$(MM.Info(Version))
End Sub

' ---------------------------------------------------------------------------
' Initialization of global definitions
GoTo Start
Main:

  Dim Integer j, p(SRV_N -1), checkPos
  Dim Float p1(SRV_N -1), _p(SRV_N -1), dff(SRV_N -1)
  R.initServos

  /*
  ST.setPos 1, 2500, 1
  Print ST.getPos(1)
  ST.setPos 1, 500, 1
  Print ST.getPos(1)
  */
  /*
  R.servoCalibHelper
  */

  checkPos = 1
  Math Set 0, p1()
  p() = R.getAllServoPos()

  p1(0) = 0
  p1(1) = 0
  log.array_f "pCurr:", srv.pCurr(), 0
  log.array_f "pTrg :", p1(), 0
  R._moveAllServos p1(), 1000, checkPos, 1
  Do Pause 10 : Loop Until srv.isMoveDone
  Print "Move is done"
  p() = R.getAllServoPos()
  Math Scale p(), 1, _p()
  Math C_Sub p1(), _p(), dff()
  log.array_f "Diff:", dff()
  Print
  Pause 3000

  p1(0) = 300
  p1(1) = 1000
  log.array_f "pCurr:", srv.pCurr(), 0
  log.array_f "pTrg :", p1(), 0
  R._moveAllServos p1(), 1000, checkPos, 1
  Do Pause 10 : Loop Until srv.isMoveDone
  Print "Move is done"
  p() = R.getAllServoPos()
  Math Scale p(), 1, _p()
  Math C_Sub p1(), _p(), dff()
  log.array_f "Diff:", dff()
  Print
  Pause 3000

  p1(0) = 1300
  p1(1) = 2000
  log.array_f "pCurr:", srv.pCurr(), 0
  log.array_f "pTrg :", p1(), 0
  R._moveAllServos p1(), 2000, checkPos, 1
  Do Pause 10 : Loop Until srv.isMoveDone
  Print "Move is done"
  p() = R.getAllServoPos()
  Math Scale p(), 1, _p()
  Math C_Sub p1(), _p(), dff()
  log.array_f "Diff:", dff()
  Print
  Pause 3000


  R.servosOff
  ST.close

  Print "Done."
End

Sub log.array_f s$, p() As Float, nDigits%
  Local Integer i
  Print s$;
  For i=0 To Bound(p(), 1) : Print Str$(p(i), 5, nDigits%);" "; : Next
  Print
End Sub

Sub log.array_i s$, p() As Integer
  Local Integer i
  Print s$;
  For i=0 To Bound(p(), 1) : Print Str$(p(i), 5, 0);" "; : Next
  Print
End Sub

' ===========================================================================
' Start of robot's definitions
' ---------------------------------------------------------------------------
Start:
  ' Set data read pointer here
  StartR: Restore StartR
  Dim Integer _j

  Const R.VERSION$              = "0.3.00"
  Const R.NAME$                 = "walkr|server"
  Const R.CHIP$                 = RIGHT$(MM.Info(Device), 7)
  Option Platform R.NAME$

  ' - - - - - - - - - - - - - - - - - - - - - - - -  - - - - - - - - - - - -
  ' GLOBAL DEFINITIONS
  ' - - - - - - - - - - - - - - - - - - - - - - - -  - - - - - - - - - - - -
  Const DEB_SRV                 = &H01
  Const DEB_VERB                = &H02
  Const DEB_GAIT                = &H04
  Const DEB_INP                 = &H08
  Const DEB_IK                  = &H10
  Const DEB_COM                 = &H40
  Dim integer DEBUG             = 0

  ' Gait generator (GGN) states
  Const GGN_IDLE                = 0
  Const GGN_COMPUTE             = 1
  Const GGN_STAND_BY            = 2
  Const GGN_MOVING              = 3
  Const GGN_DO_SERVOS           = 4
  Const GGN_STATE$              = "Idle,Compute,Standby,Moving,DoServos"

  ' Error codes
  Const ERR_OK                  = 0
  Const ERR_MOVE_OVERDUE        = 1
  Const ERR_STR$                = "Ok,MoveOverdue"

  ' Leg-related definitions
  ' -----------------------
  Const LEG_N                   = 6
  Const COX                     = 0
  Const FEM                     = 1
  Const TIB                     = 2

  ' ==> TODO: ADJUST TO NEW ROBOT
  Const COX_LEN                 = 48
  Const FEM_LEN                 = 47
  Const TIB_LEN                 = 84
  ' <==
  Const FEM2TIB2_DIF            = FEM_LEN^2 -TIB_LEN^2
  Const FEM_2LEN                = FEM_LEN *2
  Const FEMTIB_2LEN             = FEM_LEN *TIB_LEN *2

  ' Body-related definitions
  ' ------------------------
  ' ==> TODO: ADJUST TO NEW ROBOT
  Const TIB_CORR_ANG            = 50
  Const BODY_R                  = 60  ' Body radius [mm]
  Const BODY_COX_ANG            = 60  ' Fixed leg offset angle around body
  ' <==
  Dim Integer COX_OFF_ANG(LEG_N-1)    ' Leg angles (in degree)
  Data  0, 60,120,180,240,300
  Read COX_OFF_ANG()

  Dim Float COX_OFF_XYZ(LEG_N-1, 2)   ' Leg positions relative to body
 'R._calcLegPos BODY_COX_ANG, BODY_R, COX_OFF_XYZ()

  ' Movement-related definitions
  ' ----------------------------
  ' Limits within movements are considered3 finished
  ' ==> TODO: ADJUST TO NEW ROBOT
  Const TRAVEL_DEAD_Z           = 2
  Const LEGS_DOWN_DEAD_Z        = 10
  ' <==

  ' Limits of movement control parameters
  ' (Rotations are in [degree], travel in [mm],
  '  and delays in [ms])
  ' ==> TODO: ADJUST TO NEW ROBOT
  Const BODY_Y_OFFS_MIN         = 0
  Const BODY_Y_OFFS_MAX         = 70
  Const BODY_Y_SHFT_LIM         = 64

  Dim Integer BODY_X_Z_POS_LIM(2)
  Data 15, BODY_Y_OFFS_MAX +BODY_Y_SHFT_LIM, 15
  Read BODY_X_Z_POS_LIM()

  Dim integer BODY_XYZ_ROT_LIM(2) = (8, 20, 8)
  Dim integer TRAVEL_X_Z_LIM(2) = (34, 0, 34)

  Const TRAV_ROT_Y_LIM          = 25
  Const LEG_LIFT_MIN            = 20      ' 40
  Const LEG_LIFT_MAX            = 60      ' 80
  Const DELAY_INPUT_MIN         = 0
  Const DELAY_INPUT_MAX         = 255
  Const DELAY_SPEED_MAX         = 2000

  ' Start position of feet
  ' (Measured from beginning of coxa; leg coordinate system (?))
  Const FEM_STRT_ANG            = -20
  Const TIB_STRT_ANG            = 10
  Const COX_OFFS_FACT           = 1.0
  ' <=
  Dim Float FEET_INIT_XYZ(LEG_N-1, 2)
 'R._calcFootPos FEM_STRT_ANG, TIB_STRT_ANG, BODY_COX_ANG, FEET_INIT_XYZ()

  ' - - - - - - - - - - - - - - - - - - - - - - - -  - - - - - - - - - - - -
  ' SERVER-SPECIFIC DEFINITIONS
  ' - - - - - - - - - - - - - - - - - - - - - - - -  - - - - - - - - - - - -
  ' Pins
  Const PIN_ST_RX               = MM.Info(PinNo GP1)
  Const PIN_ST_TX               = MM.Info(PinNo GP0)

  ' Servo controller-related definitions
  Const SRV_PORT$               = "COM1:500000"
  Const SRV_N                   = 2   '18
  /*
  Const SRV_N_STEPS             = 10
  */
  Const SRV_SPEED_FACTOR        = 2.0
  Const SRV_DT_FACTOR           = 1.2

  Const ST.TIMEOUT_MS           = 50
  Const ST.RES                  = 4096
  Const ST.MAX_CORRECTION       = 2047
  Const ST.MAX_SPEED            = 3400
  Const ST.BROADCAST_ID         = 254
  Const ST.INST_PING            = 1
  Const ST.INST_READ            = 2
  Const ST.INST_WRITE           = 3
  Const ST.INST_SYNC_WRITE      = 131
  Const ST.INST_SYNC_READ       = 130

  Const ST.ADDR_MODEL_L         = 3
  Const ST.ADDR_MIN_ANGLE_L     = 9
  Const ST.ADDR_MAX_ANGLE_L     = 11
  Const ST.ADDR_OFS_L           = 31
  Const ST.ADDR_MODE            = 33
  Const ST.ADDR_TORQ_ENABLE     = 40
  Const ST.ADDR_ACC             = 41
  Const ST.ADDR_GOAL_POS_L      = 42
  Const ST.ADDR_GOAL_TIME_L     = 44
  Const ST.ADDR_GOAL_SPEED_L    = 46
  Const ST.ADDR_LOCK            = 55
  Const ST.ADDR_PRESENT_POS_L   = 56
  Const ST.ADDR_PRESENT_SPEED_L = 58
  Const ST.ADDR_PRESENT_LOAD_L  = 60
  Const ST.ADDR_PRESENT_VOLT    = 62
  Const ST.ADDR_PRESENT_TEMP    = 63
  Const ST.ADDR_STATUS          = 65
  Const ST.ADDR_MOVING          = 66
  Const ST.ADDR_PRESENT_CURR_L  = 69

  ' Definitions for `R.getServoState()`
  Const SRV_STATE_POS           = &H01  ' only position
  Const SRV_STATE_CONF          = &H02  ' offset, limits, speed, acceleration
  Const SRV_STATE_LOAD          = &H04  ' load
  Const SRV_STATE_POWR          = &H08  ' voltage, current
  Const SRV_STATE_TEMP          = &H10  ' temperature

  Dim Integer ST.lastOk         ' 1 if the last transaction got a valid reply
  Dim Integer ST.lastError      ' Raw servo status/error byte from that reply

  ' Servo structure
  Type STServoT
    ID As Integer               ' ID = index in `ST.srv()` +1
    pos_raw As Integer          ' current servo position, 0 .. 4095
    pos_deg As Float            ' servo position as angle [deg]
    speed As Integer            ' speed, 0 .. 3400 [steps/s]
    accel As Integer            ' acceleration, 0 .. 254 [100 steps/s^2]
    posOffs As Integer          ' zero position offset (-2047 .. 2047)
    lim_raw(1) As Integer       ' limits (0)=min, (1)=max
    lim_deg(1) As Integer       ' Limits as angles [deg]
    U_V As Float                ' voltage [V]
    I_A As Float                ' current [A]
    T_deg As Float              ' temperature [deg C]
    load_raw As Integer         ' load, 1023 .. -1024, -9999 on eror
  End Type
  Dim ST.srv(SRV_N -1) As STServoT
  For _j=0 To SRV_N -1 : ST.srv(_j).ID = _j +1 : Next

  ' Leg servos
  ' ----------
  ' Mapping of ST3215 servo IDs to the leg servos
  ' e.g., leg.srv(COX,LEG_RM) -> ST.srv(i) -> servo ID i+1
  Dim Integer leg.srv(2, LEG_N-1)
  ' ==> TODO: CHANGE NUMBERS TO ST SERVO IDS (1 ..)
  Data  4,10,16  ' Leg 0 (RM) right-middle
  Data  5,11,17  ' Leg 1 (RF) right-front
  Data  0, 6,12  ' Leg 2 (LF) left-front
  Data  1, 7,13  ' Leg 3 (LM) left-middle
  Data  2, 8,14  ' Leg 4 (LR) left-rear
  Data  3, 9,15  ' Leg 5 (RR) right-rear
  ' <==
  Read leg.srv()

  Dim Integer srv.dir(SRV_N-1)
  Data -1,-1,-1,  1, 1, 1
  Data  1, 1, 1,  1, 1, 1
  Data  1, 1, 1,  1, 1, 1
  Read srv.dir()

  ' Servo angle direction (by leg and limb)
  Dim Float srv.ang_f(LEG_N-1, 2)
  Data  1, 1, 1, 1, 1, 1
  Data  1, 1, 1, 1, 1, 1
  Data -1,-1,-1,-1,-1,-1
  Read srv.ang_f()

  ' Servo ranges (by servo ID, 0..17, as angle [deg])
  Dim Integer srv.r_deg(1, SRV_N-1)
  Dim Integer srv.da_deg(SRV_N-1)
  Data -45, +45,  -45, +45,  -45, +45
  Data -45, +45,  -45, +45,  -45, +45
  Data -55, +55,  -55, +55,  -55, +55
  Data -55, +55,  -55, +55,  -55, +55
  Data -90, +35,  -90, +35,  -90, +35
  Data -90, +35,  -90, +35,  -90, +35
  Read srv.r_deg()
  For _j=0 To SRV_N-1
    srv.da_deg(_j) = srv.r_deg(1,_j) -srv.r_deg(0,_j)
  Next

  ' Variables for smooth servo movements (all in [ms]):
  Dim float srv.pCurr(SRV_N-1)
  /*
  Dim float srv.pSteps(SRV_N_STEPS-1, SRV_N-1)
  */
  Dim Integer srv.speed(SRV_N-1)
  Dim Integer srv.iStep = 0, srv.isMoveDone
  /*
  Dim Integer srv.nSrv
  Dim Float srv.nStep(SRV_N-1)
  Math Set SRV_N_STEPS, srv.nStep()
  */
  GoTo Main

' ===========================================================================
' High level servo subroutines
' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
' These are used by the robot; they rely on the ST3215 servo library below.
' ---------------------------------------------------------------------------
Sub R.initServos
  ' Checks status of servos and initialises them, if needed
  Local Integer j, id, nOk = 0
  ST.open(SRV_PORT$)

  Print "Initialize servos ..."
  Print "| speed x";Str$(SRV_SPEED_FACTOR);", dt x";Str$(SRV_DT_FACTOR)

  ' Check if all servos respond
  For j=0 To SRV_N -1
    id = ST.srv(j).ID
    If ST.ping(id) Then
      ' Servo responded, so list its properties
      R.getServoState ST.srv(j), &H1F
      R.logServoState ST.srv(j), 1, j=0, "| "
      Inc nOk, 1
    ElseIf id = 0 Then
      Print "Invalid ID"
    Else
      Print "No response (";ST.lastError;")"
    EndIf
  Next
  If nOk < SRV_N Then Print "| ERROR: ";SRV_N -nOk;" servo(s) failed"
  Print "| Done."
End Sub

Sub R.Angles2Pos a_deg(), p()
  ' Converts servo positions from angle (in degree) to position (0 .. 4095).
  ' Note that is `a_deg(iLeg, COX|FEM|TIB)`
  /*
  Local integer i, j, k,  a
  For i=0 To LEG_N-1
    For j=0 To 2
      k = leg.srv(j,i)
      a = Min(srv.r_deg(1,k), Max(srv.r_deg(0,k), a_deg(i,j)))
      p(k) = srv.r_us(0,k) +srv.dt_us(k) *(a -srv.r_deg(0,k)) /srv.da_deg(k)
    Next j
  Next i
  */
  Print "Angles2Pos - NOT YET IMPLEMENTED"
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R._moveAllServos p(), dur_ms%, read_pos_first%, no_steps%
  ' Move all `SRV_N` servos to positions `p%()` such that they arrive at
  ' their targets at the same time (after `dur_ms%` elapsed).
  ' If `dur_ms%` =  0, it it is set to a minimum of 500 ms.
  ' If `read_pos_first%`, current positions are read from the servos and
  ' `srv.pCurr()` is updated before moving.
  Local Float t = Timer
  If DEBUG And DEB_VERB Then Print "R._moveAllServos"
  Static String params$ = Chr$(ST.ADDR_ACC) +Chr$(7), d$ Length 8
  Static Integer pd = 0, i, j, id, dur = MAX(500, dur_ms%)
  Static Integer _p(SRV_N-1), acc% = 0
  Static Float dp(SRV_N-1), w(SRV_N-1), spd(SRV_N-1)
  Local Float dt
  /*
  ' Prepare if first call
  If pd = 0 Then
    d$ = Space$(7)
    pd = Peek(VARADDR d$) +1
  EndIf
  */
  ' Inactivate timer interrupt
  SetTick 0,0,1
  srv.isMoveDone = 1
  srv.iStep = -1
  /*
  srv.nSrv = SRV_N
  */
  ' Read positions from servos, if requested
  If read_pos_first% Then
    _p() = R.getAllServoPos()
  EndIf
  /*
  Print "pC="; : Math V_print srv.pCurr()
  */

  ' If target position is current position then exit
  Math C_Sub p(), srv.pCurr(), dp()
  Math Power dp(), 2, dp()
  Math Power dp(), 0.5, dp()
  If Math(Sum dp()) < 1 Then Exit Sub

  If no_steps% Then
    ' Move in one go
    Math Scale p(), 1, _p()
    srv.pCurr() = p()
    srv.isMoveDone = 0
    dt = Int(dur_ms% *SRV_DT_FACTOR)
  Else
    ' Generate a sequence of steps
    /*
    Math C_Div dp(), srv.nStep(), dp()
    w() = srv.pCurr()
    For i=0 To SRV_N_STEPS-1
      Math C_Add w(), dp(), w()
      Math Insert srv.pSteps(), i,, w()
    Next
    Math Slice srv.pSteps(), 0,, w()
    Math Scale w(), 1, _p()
    srv.iStep = 1
    srv.isMoveDone = 0
    dt = dur_ms% /SRV_N_STEPS
    */
  EndIf

  ' Calculate speed of each servo
  Math Scale dp(), SRV_SPEED_FACTOR *1000/dt, srv.speed()
  For i=0 To SRV_N -1
    If srv.speed(i) > ST.MAX_SPEED Then Print "# E:Speed #";i+1
    srv.speed(i) = MIN(ST.MAX_SPEED, srv.speed(i))
  Next

  ' Assemble command for moving to position `_p()`. If `no_steps%` is true,
  ' it is the end position of the move, otherwise the first step
  params$ = Chr$(ST.ADDR_ACC) +Chr$(7)
  For i=0 To SRV_N-1
    d$ = Chr$(acc% And &HFF) +Chr$(_p(i) And &HFF) +Chr$((_p(i) >> 8) And &HFF)
    Cat d$, Chr$(Int(dt) And &HFF) +Chr$((Int(dt) >> 8) And &HFF)
    Cat d$, Chr$(srv.speed(i) And &HFF) +Chr$((srv.speed(i) >> 8) And &HFF)
    Cat params$, Chr$(ST.srv(i).ID) +d$
    /*
    lhb = (((t(i) >> 7) And &H7F) << 8) Or (t(i) And &H7F)
    Poke SHORT j, lhb : Inc j, 2
    */
  Next
  ST.sendPacket ST.BROADCAST_ID, ST.INST_SYNC_WRITE, params$

  ' Start interrupt routine
  SetTick dt, R._cbServo, 1
  t = Timer -t : Print "R._moveAllServos=";Str$(t, 3, 1);"ms"
End Sub

Sub R._cbServo
  ' INTERNAL: Timer callback to indicate when the move is done and, if
  ' set up, for step-wise servo movements
  If srv.iStep < 0 Then
    ' Time is up, last move should have ended ...
    srv.isMoveDone = 1
    SetTick 0,0,1
    Exit Sub
  EndIf
  /*
  Static integer t(SRV_N-1), i, j, lhb, caddr = 0
  Static String cmd$ length 40
  Static w(SRV_N-1)
  ' Prepare if first call
  If caddr = 0 Then
    cmd$ = "\&9F"+Chr$(SRV_N)+Chr$(0)+Space$(SRV_N*2)
    caddr = Peek(VARADDR cmd$) +4
  EndIf

  ' Get positions and send to servo controller
  Math Slice srv.pSteps(), srv.iStep,, w()
  Math Scale w(), 4, t()
  j = caddr
  For i=0 To srv.nSrv-1
    lhb = (((t(i) >> 7) And &H7F) << 8) Or (t(i) And &H7F)
    Poke SHORT j, lhb : Inc j, 2
  Next
  Print #5, cmd$

  ' Check if move is done ...
  Inc srv.iStep, 1
  If srv.iStep = SRV_N_STEPS Then
    ' Stop timer and set target position as new current position
    SetTick 0,0,1
    Math Slice srv.pSteps(), SRV_N_STEPS-1,, srv.pCurr()
    srv.isMoveDone = 1
    srv.iStep = -1
  EndIf
  */
End Sub

Sub R.servosOff
  ' Switch all servos off
  For j=0 To SRV_N -1
    ST.stopServo ST.srv(j).ID
  Next
  Print "All servos stopped."
End Sub

' ---------------------------------------------------------------------------
' Single-servo methods
' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
/*
Function R._a2t(i%, a_deg%) As integer
  ' Convert for servo `%i` the angle `a_deg%` into the position (in us)
  ' Considers the servo's range in deg and its calibration values
  Local integer t, a = Min(srv.r_deg(1,i%), Max(srv.r_deg(0,i%), a_deg%))
  t = srv.r_us(0,i%) +srv.dt_us(i%) *(a -srv.r_deg(0,i%)) /srv.da_deg(i%)
  R._a2t = t
  If Not(DEBUG And DEB_SRV) Then Exit Function
  Print "Servo #"+Str$(i%)+" "+Str$(a,3,0) +Chr$(186)+" -> ";
  Print Str$(t,4,0)+" us"
End Function
*/
' ---------------------------------------------------------------------------
' Routines to retrieve servo parameters and change them
' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R.getServoState _srv As STServoT, state%
  ' Update servo struct `_srv` by reading the servo's registers.
  ' Bit pattern in `state%` defines what gets updated
  Local String d$ Length 8
  Local Integer id = _srv.ID, raw, corr
  If state% And SRV_STATE_POS Then
    raw = ST.getPos(id)
    If raw < 0 Then
      _srv.pos_raw = -1
      _srv.pos_deg = -1
    Else
      _srv.pos_raw = raw
      _srv.pos_deg = raw /ST.RES *360
    EndIf
    If state% < &H02 Then Exit Sub
  EndIf
  If state% And SRV_STATE_CONF Then
    d$ = ST.readReg$(id, ST.ADDR_MIN_ANGLE_L, 2)
    _srv.lim_raw(0) = Peek(Var d$, 1) Or (Peek(Var d$, 2) << 8)
    d$ = ST.readReg$(id, ST.ADDR_MAX_ANGLE_L, 2)
    _srv.lim_raw(1) = Peek(Var d$, 1) Or (Peek(Var d$, 2) << 8)
    d$ = ST.readReg$(id, ST.ADDR_OFS_L, 2)
    raw = Peek(Var d$, 1) Or (Peek(Var d$, 2) << 8)
    corr = raw And &H7FF
    If raw And &H800 Then corr = -corr
    _srv.posOffs = corr
    d$ = ST.readReg$(id, ST.ADDR_ACC, 1)
    _srv.accel = Peek(Var d$, 1)
    d$ = ST.readReg$(id, ST.ADDR_GOAL_SPEED_L, 2)
    _srv.speed = Peek(Var d$, 1) Or (Peek(Var d$, 2) << 8)
    If state% < &H04 Then Exit Sub
  EndIf
  If state% And SRV_STATE_LOAD Then
    _srv.load_raw = ST.getLoad(id)
    If state% < &H08 Then Exit Sub
  EndIf
  If state% And SRV_STATE_POWR Then
    _srv.U_V = ST.getVoltage(id)
    _srv.I_A = ST.getCurrent(id)
      If state% < &H10 Then Exit Sub
  EndIf
  If state% And SRV_STATE_TEMP Then
    _srv.T_deg = ST.getTemp(id)
  EndIf
End Sub

Sub R.logServoState _srv As STServoT, _all%, firstLn%, pre$, _inv%
  ' Print information in servo structure `_srv`, starting with `_pre$`.
  ' If `_all%` is 0, then only position, offset, and limits are shown.
  ' If `firstLn%` is 1, a table header is printed.
  ' If `_inv%` is 1, the contrast of the line is inverted (highlighted).
  If firstLn% Then
    Print pre$;"#   position offs  limits     speed acc     U    I    ";
    Print "T    load "
    Print pre$;"___ raw_ deg raw__ min_  max_ /s__  100/s^2 V___ A___ ";
    Print Chr$(176)+"C__ _____"
  EndIf
  If _inv% Then Print Chr$(27) +"[7m";
  Print pre$;Str$(_srv.ID, 3, 0, "0");" ";Str$(_srv.pos_raw, 4);" ";
  Print Str$(_srv.pos_deg, 3, 0);" ";Str$(_srv.posOffs, 5, 0);" ";
  Print Str$(_srv.lim_raw(0), 4);"..";Str$(_srv.lim_raw(1), 4);
  If _all% Then
    Print " ";Str$(_srv.speed, 4, 0);"  ";Str$(_srv.accel, 3, 0);"     ";
    Print Str$(_srv.U_V, 2, 1);" ";Str$(_srv.I_A, 2, 1);" ";
    Print Str$(_srv.T_deg, 2, 1);" ";Str$(_srv.load_raw, 5);
  EndIf
  If _inv% Then : Print Chr$(27) +"[27m" : Else : Print : EndIf
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Function R.getAllServoPos(tout_ms%) As Integer(SRV_N -1)
  ' Reads PRESENT_POSITION_L/H for all servos using one SYNC_READ broadcast
  ' request; each servo answers with its own normal status packet. Returns
  ' array with positions (0 .. 4095, or -1 if the servo did not respond) and
  ' updates `ST.srv()`.
  ' `ST.lastOk` is set to the number of servos read o.k.;
  ' `ST.lastError` is set to the number that failed (0 if all succeeded).
  Local Float t = Timer
  Static String params$ Length 20
  Local String pkt$ Length 8
  Local Integer i, _p(SRV_N -1), ok = 0, id
  Local Integer _tout = Choice(tout_ms% > 0, tout_ms%, ST.TIMEOUT_MS)
  If Len(params$) = 0 Then
    params$ = Chr$(ST.ADDR_PRESENT_POS_L) +Chr$(2)
    For i=1 To SRV_N : Cat params$, Chr$(i) : Next
  EndIf
  Math Set -1, _p()

  ' Request the position from all servos via broadcast
  ST.sendPacket ST.BROADCAST_ID, ST.INST_SYNC_READ, params$
  For i=0 To SRV_N -1
    pkt$ = ST.rxPacket$(_tout)
    If Len(pkt$) = 0 Then Exit For
    id = Peek(Var pkt$, 1)
    If Peek(Var pkt$, 3) = 0 Then
      ' No error, store position value
      _p(id -1) = Peek(Var pkt$, 4) Or (Peek(Var pkt$, 5) << 8)
      Inc ok, 1
    EndIf
    ST.srv(id -1).pos_raw = _p(id -1)
  Next
  ST.lastOk = ok
  ST.lastError = SRV_N -ok
  Math Scale _p(), 1, srv.pCurr()
  R.getAllServoPos() = _p()
  t = Timer -t : Print "R.getAllServoPos=";Str$(t, 3, 1);"ms"
End Function

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Function R.isAnyServoMoving(tout_ms%) As Integer
  ' Checks the MOVING register of all servos using one SYNC_READ broadcast
  ' request; each servo answers with its own normal status packet.
  ' Returns 1 if any responding servo reports it is moving, 0 otherwise.
  ' `ST.lastOk` is set to the number of servos read o.k.; `ST.lastError`
  ' is set to the number that failed (0 if all succeeded).
  Local Float t = Timer
  Static String params$ Length 20
  Local String pkt$ Length 5
  Local Integer i, ok = 0, id, anyMove = 0
  Local Integer _tout = Choice(tout_ms% > 0, tout_ms%, ST.TIMEOUT_MS)
  If Len(params$) = 0 Then
    params$ = Chr$(ST.ADDR_MOVING) +Chr$(1)
    For i=1 To SRV_N : Cat params$, Chr$(i) : Next
  EndIf

  ' Request the moving status from all servos via broadcast
  ST.sendPacket ST.BROADCAST_ID, ST.INST_SYNC_READ, params$
  For i=0 To SRV_N -1
    pkt$ = ST.rxPacket$(_tout)
    If Len(pkt$) = 0 Then Exit For
    id = Peek(Var pkt$, 1)
    If Peek(Var pkt$, 3) = 0 Then
      ' No error, check the moving flag
      If Peek(Var pkt$, 4) <> 0 Then anyMove = 1
      Inc ok, 1
    EndIf
  Next
  ST.lastOk = ok
  ST.lastError = SRV_N -ok
  R.isAnyServoMoving = anyMove
  t = Timer -t : Print "R.isAnyServoMoving=";Str$(t, 3, 1);"ms"
End Function

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R.servoCalibHelper
  ' Offers a simple interface to interact with the servos
  Local Integer id = 1, v, p, zoff, lmin, lmax, j
  Local String s$
  Do
    Print Chr$(27) +"[2J" +Chr$(27) +"[H";
    For j=0 To 3
      R.logServoState ST.srv(j), 1, j=0, "", j+1=id
    Next
    Print
    Print "`C`     change servo ID"
    Print "`P`     get position"
    Print "`M`     move to a new position"
    Print "`+`,`-` increase/decrease position by 100"
    Print "`Z`     change zero offset"
    Print "'L`     change angle limits"
    Print "Exit with ESC"
    Do : s$ = UCASE$(Inkey$) : Loop Until Len(s$) > 0
    Select Case s$
      Case "C"
        Print "New ID (1..";SRV_N;")"
        Input v
        id = MIN(SRV_N, MAX(1, v))
        R.getServoState ST.srv(id -1), SRV_STATE_POS

      Case "P"
        R.getServoState ST.srv(id -1), SRV_STATE_POS

      Case "M"
        Print "New position (0..4095)";
        Input v
        v = MIN(ST.RES -1, MAX(0, v))
        ST.setPos id, v, 1
        R.getServoState ST.srv(id -1), SRV_STATE_POS

      Case "+","-"
        p = ST.srv(id -1).pos_raw
        p = MIN(ST.RES -1, MAX(0, Choice(s$ = "+", p +100, p -100)))
        ST.setPos id, p, 1
        R.getServoState ST.srv(id -1), SRV_STATE_POS

      Case "Z"
        Print "New zero offset (0=off, +/-2047)";
        Input zoff
        zoff = MIN(2047, MAX(-2027, zoff))
        ST.setZeroCorrect id, zoff
        R.getServoState ST.srv(id -1), SRV_STATE_POS Or SRV_STATE_CONF

      Case "L"
        Print "New minimum limit (0..4095)";
        Input lmin
        lmin = MIN(ST.RES -1, MAX(0, lmin))
        Print "New maximum limit (0..4095)";
        Input lmax
        lmax = MIN(ST.RES -1, MAX(0, lmax))
        ST.setAngleLimits id, lmin, lmax
        R.getServoState ST.srv(id -1), SRV_STATE_POS Or SRV_STATE_CONF

    End Select
    Pause 100
  Loop Until Asc(LEFT$(s$, 1)) = 27
End Sub

' =========================================================================
' ST3215 servo library
' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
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
' -------------------------------------------------------------------------
Sub ST.open(comspec$)
  ' Open serial port to servo driver
  Print "Opening serial connection (`";SRV_PORT$;"`) to servo driver ..."
  SetPin PIN_ST_RX, PIN_ST_TX, COM1
  Open comspec$ As #5
  Print "| Done."
End Sub

Sub ST.close
  ' Close seral port to servo driver
  Print "Closing serial connection to servo driver."
  Close #5
End Sub

Function ST.ping(id%) As Integer
  ' Ping the servo with the ID `id%` and return 1 if servo responded and
  ' returns a meaningful model number
  Local String pkt$ Length 32
  ST.lastOk = 0
  ST.lastError = 0
  If id% >= ST.BROADCAST_ID Or id% =0 Then ST.ping = 0 : Exit Function

  ST.sendPacket id%, ST.INST_PING, ""
  pkt$ = ST.rxPacketFor$(id%, ST.TIMEOUT_MS)
  If Len(pkt$) = 0 Then ST.ping = 0 : Exit Function
  ST.lastError = Peek(Var pkt$, 3)
  If ST.lastError <> 0 Then ST.ping = 0 : Exit Function

  pkt$ = ST.readReg$(id%, ST.ADDR_MODEL_L, 2)
  If Len(pkt$) < 2 Then ST.ping = 0 : Exit Function
  If Peek(Var pkt$, 1) = 0 And Peek(Var pkt$, 2) = 0 Then
    ' No valid model number returned
    ST.ping = 0
    Exit Function
  EndIf
  ST.lastOk = 1
  ST.ping = 1
End Function
/*
Function ST.listServos(ids%()) As Integer
  ' List the connected servos by scanning IDs from 0 to 252 and filling
  ' `ids()` with the ones found. Returns the number of servos found.
  Local Integer i, n = 0
  Print "Pinging servos ..."
  For i=1 To 252
    If i > 0 Then Print Chr$(27) + "[2K" + Chr$(13);
    Print "|";i;
    If ST.ping(i) Then ids%(n) = i : Inc n, 1 : EndIf
  Next
  Print
  Print "|";n;" servo(s) found."
  ST.listServos = n
End Function
*/
' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
' ST3215 - Telemetry-related functions
' Return a property of servo `id%` or -1, if the read fails
' - raw position, 0 .. 4095
' - voltage [V]
' - current [A]
' - temperature [deg C]
' - load as motor duty cycle, 1023 .. -1024, -9999 on outside range error
' - if the servo is moving
' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Function ST.getPos(id%) As Integer
  Local String d$ Length 8
  d$ = ST.readReg$(id%, ST.ADDR_PRESENT_POS_L, 2)
  ST.getPos = -1
  If Len(d$) < 2 Or ST.lastError <> 0 Then Exit Function
  ST.getPos = Peek(Var d$, 1) Or (Peek(Var d$, 2) << 8)
End Function

Function ST.getVoltage(id%) As Float
  Local String d$ Length 8
  ST.getVoltage = -1
  d$ = ST.readReg$(id%, ST.ADDR_PRESENT_VOLT, 1)
  If Len(d$) < 1 Or ST.lastError <> 0 Then Exit Function
  ST.getVoltage = Peek(Var d$, 1) *0.1
End Function

Function ST.getCurrent(id%) As Float
  Local String d$ Length 8
  ST.getCurrent = -1
  d$ = ST.readReg$(id%, ST.ADDR_PRESENT_CURR_L, 1)
  If Len(d$) < 1 Or ST.lastError <> 0 Then Exit Function
  ST.getCurrent = Peek(Var d$, 1) *6.5
End Function

Function ST.getTemp(id%) As Integer
  Local String d$ Length 8
  ST.getTemp = -1
  d$ = ST.readReg$(id%, ST.ADDR_PRESENT_TEMP, 1)
  If Len(d$) < 1 Or ST.lastError <> 0 Then Exit Function
  ST.getTemp = Peek(Var d$, 1)
End Function

Function ST.getLoad(id%) As Integer
  Local String d$ Length 8
  Local Integer v
  ST.getLoad = -9999
  d$ = st.readReg$(id%, ST.ADDR_PRESENT_LOAD_L, 2)
  If Len(d$) < 2 Or ST.lastError <> 0 Then Exit Function
 'v = (Asc(Mid$(d$, 1, 1)) And 255) Or ((Asc(Mid$(d$, 2, 1)) And 255) << 8)
  v = Peek(Var d$, 1) Or (Peek(Var d$, 2) << 8)
  If v >= 1024 Then v = 1024 -v
  ST.getLoad = v
End Function

Function ST.isMoving(id%) As Integer
  Local String d$ Length 8
  ST.isMoving = -1
  d$ = ST.readReg$(id%, ST.ADDR_MOVING, 1)
  If Len(d$) < 1 Or ST.lastError <> 0 Then Exit Function
  ST.isMoving = Choice(Peek(Var d$, 1) <> 0, 1, 0)
End Function

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
' ST3215 - Motion and configuration subroutines
' Set property of servo `id%`; check `ST.lastOk` for success, if needed
' - acceleration, 0 .. 254 [100 steps/s^2]
' - speed, 0 .. 3400 [steps/s]
' - mode, 0=position, 1=constant speed, 2=PWM, 3=step servo
' Note: No in-depth error checking!
' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub ST.setAccel id%, acc%
  Local integer res = ST.writeReg(id%, ST.ADDR_ACC, Chr$(acc% And &HFF))
End Sub

Sub ST.setSpeed id%, speed%
  Local String vel$ Length 3
  vel$ = Chr$(speed% And &HFF) +Chr$((speed% >> 8) And &HFF)
  Local integer res = ST.writeReg(id%, ST.ADDR_GOAL_SPEED_L, vel)
End Sub

Sub ST.setMode id%, opmode%
  ' Set servo `id%`'s mode (0=position, 1=constant speed, 2=PWM,
  ' 3=step servo). EEPROM setting, so it needs the same unlock/write/lock
  ' sequence as ChangeId/ChangeBaudrate/setAngleLimits.
  Local Integer res
  Print "Setting mode of servo #";id%;" to ";opmode%
  res = ST.writeReg(id%, ST.ADDR_LOCK, Chr$(0)) : Pause 50
  res = ST.writeReg(id%, ST.ADDR_MODE, Chr$(opmode% And &HFF)) : Pause 50
  res = ST.writeReg(id%, ST.ADDR_LOCK, Chr$(1))
  Pause 1000
  Print "| Done."
End Sub

Sub ST.startServo id%
  Local Integer res = ST.writeReg(id%, ST.ADDR_TORQ_ENABLE, Chr$(1))
End Sub

Sub ST.stopServo id%
  Local Integer res = ST.writeReg(id%, ST.ADDR_TORQ_ENABLE, Chr$(0))
End Sub

Sub ST.setPos id%, _pos%, _wait%
  Local String p$ Length 2
  p$ = Chr$(_pos% And &HFF) + Chr$((_pos% >> 8) And &HFF)
  Local Integer res = ST.writeReg(id%, ST.ADDR_GOAL_POS_L, p)
  If _wait% Then Do While ST.isMoving(id%) : Pause 10 : Loop
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub ST.setAngleLimits id%, _min%, _max%
  ' Restrict servo `id%`'s allowed position range to `min%` .. `max%`
  ' (0 .. 4095). Setting both to 0 disables the limits.
  ' Note: This is an EEPROM setting, so it needs the same unlock/write/lock
  ' sequence as ChangeId/ChangeBaudrate.
  Local Integer res
  Local Integer mi = MIN(ST.RES -1, MAX(_min%, 0))
  Local Integer ma = MIN(ST.RES -1, MAX(_max%, 0))
  Local String d$
  If mi = 0 And ma = 0 Then
    Print "Removing range restriction from servo #";id%
  Else
    Print "Restricting range of servo #";id%;" to ";mi;" .. ";ma
  EndIf
  res = ST.writeReg(id%, ST.ADDR_LOCK, Chr$(0)) : Pause 50
  d$ = Chr$(mi And &HFF) +Chr$((mi >> 8) And &HFF)
  res = ST.writeReg(id%, ST.ADDR_MIN_ANGLE_L, d$) : Pause 50
  d$ = Chr$(ma And &HFF) +Chr$((ma >> 8) And &HFF)
  res = ST.writeReg(id%, ST.ADDR_MAX_ANGLE_L, d$) : Pause 50
  res = ST.writeReg(id%, ST.ADDR_LOCK, Chr$(1))
  Pause 1000
  Print "| Done."
End Sub

Sub ST.setZeroCorrect id%, _corr%
  ' Shift servo `id%`'s reported/commanded zero point by `_corr%` steps
  ' (-ST.MAX_CORRECTION .. +ST.MAX_CORRECTION), without re-centering the
  ' horn physically. Stored as signed magnitude (not two's
  ' complement): bits 0-10 = |corr|, bit 11 = sign flag.
  Local Integer res, mg = MIN(Abs(_corr%), ST.MAX_CORRECTION)
  Local String d$
  If _corr% < 0 Then mg = mg Or &H800
  Print "Setting zero correction of servo #";id%;" to ";_corr%
  d$ = Chr$(mg And &HFF) +Chr$((mg >> 8) And &HFF)
  res = ST.writeReg(id%, ST.ADDR_LOCK, Chr$(0)) : Pause 50
  res = ST.writeReg(id%, ST.ADDR_OFS_L, d$) : Pause 50
  res = ST.writeReg(id%, ST.ADDR_LOCK, Chr$(1))
  Pause 1000
  Print "| Done."
End Sub

' ---------------------------------------------------------------------------
/*
Sub ST.moveTo id%, _pos%, speed%, acc%
  ' Move to absolute position (0 .. 4095) at speed in steps/s (0 .. 3400)
  ' and acceleration in 100 steps/s^2 (0 .. 254).
  ' This call is non-blocking; use `ST.waitForStop` to block.
  ST.setMode(id%, 0)
  If acc% >= 0 Then ST.setAccel(id%, acc%)
  If speed% >= 0 Then ST.setSpeed(id%, speed%)
  ST.writePos(id%, _pos%)
End Sub
*/
' ---------------------------------------------------------------------------
/*
Sub ST.syncMoveTo ids%(), pos_raw%(), time_ms%, n%, acc%
  ' Move the first `n%` servos in `ids%()` to their respective target
  ' positions `pos%()` such that they all arrive together after `time_ms%`,
  ' using a single SYNC_WRITE broadcast packet. Speed is left to the control
  ' of the servos; acceleration can be capped by setting `acc%` > 0 at the
  ' risk that the move is not finished in the given time
  Local String params$, d$ Length 7
  Local Integer i, p, t
  params$ = Chr$(ST.ADDR_ACC) +Chr$(7)
  For i=0 To n% -1
    p = pos_raw%(i)
    t = time_ms%
    d$ = Chr$(acc% And &HFF) +Chr$(p And &HFF) +Chr$((p >> 8) And &HFF)
    Cat d$, Chr$(t And &HFF) +Chr$((t >> 8) And &HFF) +Chr$(0) +Chr$(0)
    Cat params$, Chr$(ids%(i)) +d$
  Next
  ST.sendPacket ST.BROADCAST_ID, ST.INST_SYNC_WRITE, params$
End Sub
*/

Sub ST.waitForStop id%, timeout_ms%
  ' Polls `isMoving` until the servo stops or `timeout_ms` elapses
  Local Integer t0 = Timer
  Do While ST.isMoving(id%) = 1
    If Timer -t0 > timeout_ms% Then Exit Sub
    Pause 5
  Loop
End Sub

' ---------------------------------------------------------------------------
' ST3215 - Generic register read/write, used by every function above
' ---------------------------------------------------------------------------
Function ST.readReg$(id%, addr%, nBytes%)
  ' Read register at address `addr%` of servo `id%`
  Local String pkt$
  ST.lastOk = 0
  ST.lastError = 0
  ST.sendPacket id%, ST.INST_READ, Chr$(addr%) +Chr$(nBytes%)
  pkt$ = st.rxPacketFor$(id%, ST.TIMEOUT_MS )
  If Len(pkt$) = 0 Then ST.readReg$ = "" : Exit Function
  ST.lastError = Peek(Var pkt$, 3)
  ST.lastOk = 1
  ST.readReg$ = Mid$(pkt$, 4, nBytes%)
End Function

Function ST.writeReg(id%, addr%, payload$) As Integer
  ' Write to register at address `addr%` of servo `id%`
  Local String pkt$
  ST.lastOk = 0
  ST.lastError = 0
  st.sendPacket id%, ST.INST_WRITE, Chr$(addr%) +payload$
  If id% >= ST.BROADCAST_ID Then
    ' Broadcast: no servo replies
    ST.lastOk = 1
    ST.writeReg = 1
    Exit Function
  EndIf
  pkt$ = ST.rxPacketFor$(id%, ST.TIMEOUT_MS)
  If Len(pkt$) = 0 Then ST.writeReg = 0 : Exit Function
  ST.lastError = Asc(Mid$(pkt$, 3, 1))
  ST.lastOk = 1
  ST.writeReg = (ST.lastError = 0)
End Function

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
' ST3215 - Helper functions
' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Function ST.checksum(id%, plen%, b0%, params$) As Integer
  ' Checksum: ~(id + len + b0 + sum(params)) & 0xFF
  ' b0 is the instruction byte on TX, or the error byte on RX (same formula)
  Local Integer i, sum = id% +plen% +b0%
  For i=1 To Len(params$)
    Inc sum, Peek(Var params$, i)
  Next
  ST.checksum = 255 -(sum Mod 256)
End Function

Sub ST.sendPacket id%, inst%, params$
  ' Send one instruction packet
  Static String cmd$ = Chr$(255) +Chr$(255) +Space$(3)
  Local Integer chk, pLen = Len(params$) +2
  chk = ST.checksum(id%, pLen, inst%, params$)
  Poke Var cmd$, 3, id%
  Poke Var cmd$, 4, plen
  Poke Var cmd$, 5, inst%
  Print #5, cmd$ +params$ +Chr$(chk);
End Sub

Function ST.readBytes$(n%, timeout_ms%)
  ' Read exactly n bytes from the port, or fewer if `timeout_ms` expires
  ' TODO CHANGE TO FOR LOOP
  Local String buf$ = "", chunk$
  Local Integer t0 = Timer
  Do While Len(buf$) < n%
    chunk$ = Input$(n% -Len(buf$), #5)
    If Len(chunk$) > 0 Then Cat buf$, chunk$
    If Timer -t0 > timeout_ms% Then Exit Do
  Loop
  ST.readBytes$ = buf$
End Function

Function ST.rxPacket$(timeout_ms%) As String
  ' Receive one status packet, any ID. Returns empty string on timeout or
  ' bad checksum. On success returns:
  '   Chr$(id) +Chr$(length) +Chr$(error) +params +Chr$(chk)
  ' i.e. the packet with the &HFFFF header stripped off (positions renumbered
  ' from 1).
  Local String b$, hdr$ = "", rest$
  Local String errByte$ Length 2, paramsOnly$
  Local Integer t0 = Timer, id, plen, chk
  ST.rxPacket$ = ""
  Do
    b$ = st.readBytes$(1, MAX(timeout_ms% -(Timer -t0), 0))
    If Len(b$) = 0 Then Exit Function
    If Asc(b$) = 255 Then
      Cat hdr$, b$
      If Len(hdr$) >= 2 Then Exit Do
    Else
      hdr$ = ""
    EndIf
    If Timer -t0 > timeout_ms% Then Exit Function
  Loop

  b$ = ST.readBytes$(2, MAX(timeout_ms% -(Timer -t0), 0))
  If Len(b$) < 2 Then Exit Function
  id = Peek(Var b$, 1)
  plen = Peek(Var b$, 2)
  If plen < 2 Then Exit Function

  rest$ = ST.readBytes$(plen, MAX(timeout_ms% -(Timer -t0), 0))
  If Len(rest$) < plen Then Exit Function

  errByte$ = Mid$(rest$, 1, 1)
  paramsOnly$ = Mid$(rest$, 2, plen -2)
  chk = ST.checksum(id, plen, Asc(errByte$), paramsOnly$)
  If chk <> Asc(Mid$(rest$, plen, 1)) Then Exit Function

  ST.rxPacket$ = Chr$(id) +Chr$(plen) +rest$
End Function

Function ST.rxPacketFor$(id%, timeout_ms%)
  ' Like ST.rxPacket$ but discards replies from the wrong ID and keeps
  ' waiting until the overall timeout budget runs out (mirrors txRxPacket's
  ' retry loop in the Python code).
  Local String pkt$
  Local Integer t0 = Timer
  ST.rxPacketFor$ = ""
  Do
    pkt$ = ST.rxPacket$(MAX(timeout_ms% -(Timer -t0), 0))
    If Len(pkt$) > 0 Then
      If Peek(Var pkt$, 1) = id% Then
        ST.rxPacketFor$ = pkt$
        Exit Function
      EndIf
    EndIf
    If Timer -t0 > timeout_ms% Then Exit Function
  Loop
End Function

' ---------------------------------------------------------------------------
     