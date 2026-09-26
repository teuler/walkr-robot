' hexapod-server extended v0.3.04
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
' - `R._moveAllServos` and related routines implemented
' - All key routines from `hps_srv.bas` integrated
' - `USE_INPUT` as option to directly control the robot via keyboard or
'   gamepad (w/o a client)
' - Seems to generate meaningful servo angles/positions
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
' - `lib_input.bas` if used w/o client for testing reasons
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

Sub stop
  ST.open(SRV_PORT$)
  R.servosOff
  ST.close
End Sub

' ---------------------------------------------------------------------------
' Initialization of global definitions
GoTo Start
Main:
  ' Debug options:
  ' (DEB_SRV, DEB_VERB, DEB_GAIT, DEB_INP, DEB_IK, DEB_COM)
  DEBUG = DEB_SRV Or DEB_VERB Or DEB_GAIT Or DEB_INP Or DEB_IK

  ' Configuration
  Dim Integer USE_TERMINAL = 0
  Dim Integer USE_INPUT    = 1 ' 0=none (client), 1=keyboard, 2=gamepad
  Dim Integer USE_SERVOS   = 0

  ' Control variables
  Dim Integer t_loop, ch
  Dim Float t_term
  Dim String s$ Length 8
  If USE_INPUT > 0 Then
    Dim inp As inputT
    _resetInput inp
  EndIf

  ' Initialize
  R.Init
  R.resetGait
  R.resetInput
  R.resetGaitGen
  Pause 500
  /*
  Print "Start servo calibration (y/n)"; : Input s$
  If UCASE$(s$) = "Y" Then R.servoCalibHelper : End : EndIf
  '/
  ' Set LED pulse color
  /*
  R.RGB_LED RGB_I_PULSE, ,,, 1
  */

  ' Main loop
  ' ---------
  If USE_TERMINAL Then _clr
  Do While R.running > 0
    t_loop = Timer

    ' Keep walk machine running and pulsing ...
    If R.running = 2 Then R.spinGaitGen
    /*
    R.updateHandshake
    R.RGB_LED_pulse

    ' Update sensors ...
    BNO055.getEuler IMU()
    */

    ' If a posture is being assumed, update this
    R.updatePosture

    ' Handle input, exit on ESC
    If USE_INPUT = 0 Then
      ' Client mode
      ' If connected, check for client command and handle it (`handleMsg`
      ' will also deal with status requests). In any case, get key from
      ' the terminal to check for ESC.
      If And R.connected Then
        COM.handleMsg
        If DEBUG And DEB_COM And com.in_res > 0 Then
          Print "Cli-> cmd="+Str$(com.in(0))+" t="+Str$(com.in_t_ms);
          Print " res=&H"+HEX$(com.in_res, 2)
        EndIf
      EndIf
      ch = Asc(Inkey$)
    Else
      ' Direct input mode (for testing); autonomously handle input from
      ' the terminal (keyboard) or a gamepad
      ch = Choice(USE_INPUT = 1, ctrlByKeyboard(inp), ctrlByGamepad(inp))
      If ch > 0 Then
        If inp.cmd = CMD_POWER Then R.power R.running = 1
        R.inputBody inp.bo_y, inp.lh
        R.inputPosition inp.ps_x, inp.ps_z, inp.pr_x, inp.pr_y, inp.pr_z
        R.inputWalk inp.tl_x, inp.tl_z, inp.tr_y, inp.ds
      EndIf
    EndIf
    If ch = 27 Then R.running = 0 : Exit Do

    ' Update information in terminal window, if requested
    If USE_TERMINAL And t_term +200 < t_loop Then
      Terminal.update
      t_term = Timer
    EndIf

    R._timing t_loop
  Loop

  ' End program
  R._timing 0, 1
  R.Power 0
  R.Shutdown
  End


Sub Test
  Dim Integer j, checkPos, p(SRV_N -1)
  Dim Float p1(SRV_N -1)

  checkPos = 1
  Math Set 0, p1()
  R.getAllServoPos p()
  Print

  For j=0 To 2
    p1(0) = 0
    p1(1) = 0
    R._moveAllServos p1(), 5500, checkPos
    Do Pause 10 : Loop Until srv.isMoveDone
    R._moveCheck p1(), 1
    Print

    p1(0) = 300
    p1(1) = 1000
    R._moveAllServos p1(), 1500, checkPos
    Do Pause 10 : Loop Until srv.isMoveDone
    R._moveCheck p1(), 1
    Print

    p1(0) = 1300
    p1(1) = 2000
    R._moveAllServos p1(), 800, checkPos
    Do Pause 10 : Loop Until srv.isMoveDone
    R._moveCheck p1(), 1
    Print
  Next
End Sub

' ===========================================================================
' Start of robot's definitions
' ---------------------------------------------------------------------------
Start:
  ' Set data read pointer here
  StartR: Restore StartR

  Const R.VERSION$              = "0.3.04"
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
  R._calcLegPos BODY_COX_ANG, BODY_R, COX_OFF_XYZ()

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
  Const LEG_LIFT_DEFAULT        = 48
  Const DELAY_INPUT_MIN         = 0
  Const DELAY_INPUT_MAX         = 255
  Const DELAY_SPEED_MAX         = 2000
  Const DELAY_SPEED_DEFAULT     = 150

  ' Start position of feet
  ' (Measured from beginning of coxa; leg coordinate system (?))
  Const FEM_STRT_ANG            = -20
  Const TIB_STRT_ANG            = 10
  Const COX_OFFS_FACT           = 1.0
  ' <=
  Dim Float FEET_INIT_XYZ(LEG_N-1, 2)
  R._calcFootPos FEM_STRT_ANG, TIB_STRT_ANG, BODY_COX_ANG, FEET_INIT_XYZ()

  ' Client-server communication
  ' ---------------------------
  ' Both messages start with:
  '   Byte(s)  0...7 : time since start in [ms] (uint32, hexlified)
  '                8 : command code
  '                9 : n data bytes (following)
  ' Client->server continues with:
  '               10 : bodyYOffs
  '               11 : legLiftH
  '            12,13 : x_zTravL; current travel length X,Z
  '               14 : travRotY; current travel rotation Y
  '               15 : delaySpeed; adjustible delay [ms/10]
  '               16 : buzzer signal (0=none, 1=beep, ...)
  '               17 : command extension (e.g., power on/off)
  '            18,19 : x_zBody
  '            20-22 : xyzBodyRot
  '               23 : unused
  ' Server->Client continues with:
  '               10 : servo battery voltage [V*10]
  '               11 : logic battery voltage [V*10]
  '            12,13 : compass heading [degree] =b(12)*10 +b(13)
  '            14,15 : compass pitch and roll [-90..90, degree]
  '               16 : GGN state
  '          17...24 : servo load for servos #0..7, 0..240 [a.u.]
  '                    WARNING - 1 more than currently reserved
  ' - All single-byte values +COM_DATA_OFFS to avoid that escape characters
  '   (e.g., `\r`) appear in the data section of a package.
  ' - For parameter limits, see `Movement-related definitions`
  '
  Const COM_DATA_OFFS           = 14
  Const COM_N_BYTEVAL           = 16   ' number of single-byte values
  Const COM_MSG_LEN             = 24   ' total length in bytes
  Const COM_I2C_ADDR            = &H42 ' Server address if I2C is used
  Const COM_I2C_SPEED           = 400
  Const COM_I2C_TOUT            = 200  ' ms

  Const CMD_BODY                = 1    ' Commands/message types
  Const CMD_MOVE                = 2
  Const CMD_STOP                = 3
  Const CMD_STATE               = 4
  Const CMD_POWER               = 5
  Const CMD_SHOW                = 6
  Const CMD_STR$                = "Body,Move,Stop,State,Power,Show"

  Const RES_NEW_MSG             = &H01 ' Message handling
  Const RES_HANDLED             = &H02
  Const RES_ERROR               = &H04

  Const HS_TOUT_MS              = 3000 ' Handshake time-out

  Dim integer com.isReady = 0, com.in_res = 0, com.in_t_ms
  Dim integer com.in(COM_N_BYTEVAL -1)
 'Dim integer com.i2cRecv = 0
  Dim string com.i2

  ' - - - - - - - - - - - - - - - - - - - - - - - -  - - - - - - - - - - - -
  ' SERVER-SPECIFIC DEFINITIONS
  ' - - - - - - - - - - - - - - - - - - - - - - - -  - - - - - - - - - - - -
  ' Pins
  Const PIN_ST_RX               = MM.Info(PinNo GP1)
  Const PIN_ST_TX               = MM.Info(PinNo GP0)
  ' ...

  ' Servo controller-related definitions
  Const SRV_PORT$               = "COM1:500000"
  Const SRV_N                   = 18
  Const SRV_N_STEPS             = 10    ' 10
  Const SRV_DT_DELAY_MS         = 10    ' 150, allow servos to settle
  Const SRV_STEP_RATE_MS        = 20    ' 50, callback interval during move
  Const SRV_ZERO_DEG_POS        = 2048

  Const ST.TIMEOUT_MS           = 50    ' 50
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
    I_mA As Float               ' current [mA]
    T_deg As Float              ' temperature [deg C]
    load_raw As Integer         ' load, 1023 .. -1024, -9999 on eror
  End Type

  ' Status
  ' (0=shutdown, 1=idle, 2=running)
  Dim integer R.running = 1, R.connected = 0
  Dim integer R.showingOff = 0

  GoTo Main

' ===========================================================================
' Initialization and shutdown
' ---------------------------------------------------------------------------
Sub R.Init
 ' Prepare handware
  Local integer j
  InitR: Restore InitR
  Print "\n" +R.NAME$+" v"+R.VERSION$
  Print "| running on "+MM.DEVICE$+" MMBasic v"+Str$(MM.Info(VERSION))
  Print "Initializing onboard hardware ..."
  Print "| CPU @ "+Str$(Val(MM.Info(CPUSPEED))/1E6)+" MHz"

  /*
  ' LED
  Print "| yellow LED"
  SetPin PIN_LED, DOUT
  Pin(PIN_LED) = 0

  ' Buzzer
  Print "| Buzzer"
  SetPin PIN_BUZZER, PWM3A

  ' RGB LED
  Print "| RGB LED(s)"
  Dim integer rgb.rgb(N_WS2812-1)
  Dim rgb.pstep(2), rgb.pnow(2), rgb.pcol(2)
  Dim integer rgb.pi = 0, rgb.conn = 0

  ' Setup hardware handshake
  Dim hs.t_last_ms = 0
  SetPin PIN_HS_IN, INTH, R._cbHandshake, PULLDOWN
  SetPin PIN_HS_OUT, DOUT : Pin(PIN_HS_OUT) = 0

  ' Init INU sensor
  Dim IMU(2)
  BNO055.init PIN_SDA, PIN_SCL, I2C_FREQ

  ' ADCs for battery voltages
  Print "Battery status:"
  SetPin PIN_AIN_SRV_BAT, AIN
  Print "| Servo battery V="+Str$(R.servoBattery_V(), 1, 2)+"V"
  SetPin PIN_AIN_LGC_BAT, AIN
  Print "| Logic battery V="+Str$(R.logicBattery_V(), 1, 2)+"V"
  */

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
  For j=0 To SRV_N-1
    srv.da_deg(j) = srv.r_deg(1,j) -srv.r_deg(0,j)
  Next

  ' Variables for smooth servo movements
  ' (Times are in [ms]; positions as raw values)
  Dim Float srv.pCurr(SRV_N-1), srv.tMoveEnd, srv.dtLastMove
  Dim Integer srv.speed(SRV_N-1), srv.iStep = 0, srv.isMoveDone

  ' Populate servo list and initialize servos
  Dim ST.srv(SRV_N -1) As STServoT
  For j=0 To SRV_N -1 : ST.srv(j).ID = j +1 : Next
  R.initServos

  ' Connect to client
  /*
  COM.open
  */

  ' Posture data
  ' `state(postureID, step, i0, nSteps, last_t_ms)`
  /*
  Dim pst.state(3) = (-1, 0,0, 0)
  Dim integer pst.n(1,1)
  Data 0,4, 4,8
  Read pst.n()
  Dim pst.data(11,11)
  ' #1
  '    dt   bo_y, tl_x, tl_z, tr_y, lh, bp_x, bp_z, br_x, br_y, br_z, ds
  Data  500,  10,    0,  -20,    0, 48,    0,   10,   -6,    0,    0,  50
  Data 2000,  15,    0,    0,    0, 48,    0,   15,   -9,    0,    0, 160
  Data  750,   5,    0,    0,    0, 48,    0,    5,   -3,    0,    0, 160
  Data   50,   0,    0,    0,    0, 48,    0,    0,    0,    0,    0, 160
  ' #2
  Data 1000,   0,    0,   25,    0, 48,    0,    0,   -6,    0,    0,  50
  Data 2500,   0,    0,    0,    0, 48,    0,  -15,   -9,    0,    0, 100
  Data 1500,   0,    0,    0,    0, 48,    0,  -10,   -6,    0,    0, 160
  Data  600,   0,    0,    0,    0, 48,    0,   -8,   -5,    0,    0, 160
  Data  400,   0,    0,    0,    0, 48,    0,   -6,   -4,    0,    0, 160
  Data  300,   0,    0,    0,    0, 48,    0,   -4,   -3,    0,    0, 160
  Data  200,   0,    0,    0,    0, 48,    0,   -3,   -1,    0,    0, 160
  Data   50,   0,    0,    0,    0, 48,    0,    0,    0,    0,    0, 160
  Read pst.data()
  */

  Print "Ready."
End Sub


Sub R.Shutdown
  ' Shutdown hardware
  Print "Shutting down ..."
  SetTick 0,0,1
  /*
  Pin(PIN_LED) = 0
  SetPin PIN_LED, Off
  PWM 1, Off
  BNO055.close
  R.RGB_LED 0, 0,0,0
  R.RGB_LED 1, 0,0,0
  */
  R.servosOff
  ST.close
  /*
  COM.close
  */
  Print "| Done."
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R.Power _on
  ' Powers the robot up if `_on` is true, otherwise goes into resting
  Local integer n = 0
  If _on Then
    If R.running = 1 Then
      ' Startup sequence ...
      Print "Powering up ..."
      R.resetGait
      R.resetInput
      R.resetGaitGen
      Pause 500
      R.inputBody 0, LEG_LIFT_DEFAULT
      R.inputWalk 0,0,0, DELAY_SPEED_DEFAULT
      R.switchGaitGen 1
      R.running = 2
      /*
      R.RGB_LED RGB_I_PULSE, ,,, 1
      */
      Print "| Done"
      Exit Sub
    EndIf
  Else
    If R.running = 2 Then
      ' Powering down sequence ...
      R.inputBody 0, LEG_LIFT_DEFAULT
      R.inputPosition 0,0, 0,0,0
      R.inputWalk 0,0,0, DELAY_SPEED_DEFAULT
      Print "Powering down ";
      Do
        R.spinGaitGen
        Print ".";
        Pause 200
        Inc n, Choice(R._areFeetDown(), 1, 0)
      Loop Until n > 10
      Print
      R.switchGaitGen 0
      Pause 500
      R.servosOff
      R.running = 1
      /*
      R.RGB_LED RGB_I_PULSE, ,,, 1
      */
      Print "| Done"
      Exit Sub
    EndIf
  EndIf
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R._timing t_start, _rep
  ' Track and report loop timing
  Static Float dt_ms(499)
  Static Integer p = 0, first = 1, n = 0
  If first Then
    Math Set 0, dt_ms()
    first = 0
  EndIf
  If _rep = 0 Then
    ' Log timing
    dt_ms(p) = Timer -t_start
    Inc p, 1 : If p >= 500 Then p = 0
    Inc n, 1
  Else
    ' Report timing
    Local m = Math(Mean dt_ms()), sd = Math(SD dt_ms())
    Local r0 = Math(Min dt_ms()), r1 = Math(Max dt_ms())
    _print_timing "Loop", m, sd, n, r0, r1, "ms"
    If ggn.nExec > 0 Then
      m = ggn.dtExec(0) /ggn.nExec
      r0 = ggn.dtExec(1) : r1 = ggn.dtExec(2)
      _print_timing "Exec", m, 0, ggn.nExec, r0, r1, "ms"
    EndIf
    If ggn.nMove > 0 Then
      m = ggn.dtMove(0) /ggn.nMove
      r0 = ggn.dtMove(1) : r1 = ggn.dtMove(2)
      _print_timing "Move", m, 0, ggn.nMove, r0, r1, "ms"
    EndIf
  EndIf
End Sub

' ---------------------------------------------------------------------------
Sub R._calcLegPos ac, br, xyz()
  ' Calculate leg positions relative to body
  Local Integer i
  Math Set 0, xyz()
  For i=0 To LEG_N-1
    xyz(i,0) = +Cos(i*Rad(ac)) *br ' new
    xyz(i,2) = -Sin(i*Rad(ac)) *br
  Next
End Sub

Sub R._calcFootPos af, at, ac, xyz()
  ' Calculate starting positions for feet (from angles)
  Local Float rf = Rad(af), rt = Rad(at), rc = Rad(ac), rx
  Local Integer i
  Math Set 0, xyz()
  For i=0 To LEG_N-1
    rx = FEM_LEN *Cos(rf) -TIB_LEN *Sin(rt +rf) +COX_LEN*COX_OFFS_FACT
    xyz(i,0) = rx *Cos(rc *i)
    xyz(i,1) = FEM_LEN *Sin(rf) +TIB_LEN *Cos(rt -rf)
    xyz(i,2) = -rx *Sin(rc *i)
  Next
End Sub

' ===========================================================================
' Postures & moves
' ---------------------------------------------------------------------------
Sub R.updatePosture
  ' Start, update, or finish posture
  If R.showingOff = 0 Then Exit Sub
  If pst.state(2) = 0 Then
    ' Posture sequence has ended
    R.showingOff = 0
    pst.state(0) = 0 ' posture ID
    Print "| Posture done."
    Exit Sub
  EndIf
  Local integer i = pst.state(1), t = pst.state(3)
  Local v(11)
  If t = 0 Or Timer > t Then
    ' Perform next step ...
    ' dt_ms, bo_y, tl_x, tl_z, tr_y, lh, bp_x, bp_z, br_x, br_y, br_z, ds
    Print "step=";i
    Math Slice pst.data(), ,i, v()
    R.inputBody v(1), v(5)
    R.inputPosition v(6), v(7), v(8), v(9), v(10)
    R.inputWalk v(2), v(3), v(4), v(11)
    Inc pst.state(1), 1
    Inc pst.state(2), -1
    pst.state(3) = Timer +pst.data(0,i)
  EndIf
End Sub

' ===========================================================================
' Communication w/ client
' ---------------------------------------------------------------------------
' ...

' ===========================================================================
' Walk engine
' ---------------------------------------------------------------------------
Sub R.resetGaitGen
  ' Reset gait generator (ggn)
  Static Integer first = 1
  If first Then
    ' Allocate variables
    first = 0
    Dim Integer ggn.isOnPrev, ggn.state, ggn.nextState, ggn.feetDown
    Dim Integer ggn.lastErr, ggn.IKErr
    Dim Integer ggn.dtMov, ggn.dtPrevMov, ggn.dtNextMov, ggn.dtLastCalc
    Dim Integer ggn.tWaitUntil, ggn.dtLastSpin, ggn.dtMoveLate
    Dim Integer ggn.tMoveStart
    Dim Float ggn.xyzLeg(LEG_N-1, 2), ggn.xyzFoot(LEG_N-1, 2)
    Dim Float ggn.legAng(LEG_N-1, 2), ggn.srvAng(LEG_N-1, 2)
    Dim Float ggn.srvPos(SRV_N-1)
    Dim Float ggn.dtMove(2), ggn.dtExec(2)
    Dim Integer ggn.nExec = 0, ggn.nMove = 0
  EndIf
  ' Reset GGN control parameters
  ' (all times are in [ms])
  ggn.isOnPrev   = 0         ' Previous state of GGN on/off switch
  ggn.state      = GGN_IDLE  ' Current and next state of GGN
  ggn.nextState  = ggn.state
  ggn.dtMov      = 0         ' Durations [ms] ...
  ggn.dtPrevMov  = 0
  ggn.dtNextMov  = 0
  ggn.dtLastCalc = 0
  ggn.dtLastSpin = 0
  ggn.dtMoveLate = 0
  ggn.tWaitUntil = 0         ' Wait until this time
  ggn.tMoveStart = 0         ' Time when move last was started
  ggn.feetDown   = 1
  ggn.lastErr    = ERR_OK
  ggn.IKErr      = 0
  Math Set 0, ggn.dtMove()
  Math Set 0, ggn.dtExec()

  ' Reset input parameters
  R.resetInput

  ' Current leg (`ggn.xyzLeg`) and foot (`ggn.xyzFoot`) positions
  Math Scale FEET_INIT_XYZ(), 1, ggn.xyzLeg()
  Math Set 0, ggn.xyzFoot()

  ' Current leg angles (`ggn.legAng`, from IK), converted into servo
  ' angles (`ggn.srvAng`) and timing (`ggn.srvPos`)
  Math Set 0, ggn.legAng()
  Math Set 0, ggn.srvAng()
  Math Set 0, ggn.srvPos()
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R.switchGaitGen state%
  ' Start (`state% = 1`) or stop gait generator
  in.doEmergStop = 0
  in.isOn = state% <> 0
  ggn.state = Choice(in.isOn, GGN_COMPUTE, GGN_STAND_BY)
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R.spinGaitGen
  ' Keeps everything running; needs to be called frequencly
  Local Float t = Timer, _t
  If ggn.state = GGN_MOVING Then
    ' Still executing move
    If ggn.tWaitUntil > 0 And t >= ggn.tWaitUntil And srv.isMoveDone  Then
      ' Trigger execution of next move
      ggn.state = GGN_DO_SERVOS
      ggn.tWaitUntil = 0
    EndIf
  ElseIf ggn.state = GGN_DO_SERVOS Then
    ' Previous move is finished, now commit next move
    _t = Timer
    R._executeMove
    _update_timing Timer -_t, ggn.dtExec(), ggn.nExec
  ElseIf ggn.state = GGN_COMPUTE Then
    ' Calculate next move and set timer for move execution
    _t = Timer
    R._computeMove
    _update_timing Timer -_t, ggn.dtMove(), ggn.nMove
  EndIf
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R._computeMove
  ' Compute next move
  Local Float xyz1(2), xyz2(2), xyz3(2)
  Local Integer iL
  Local Float t1, t2, dt, _t = Timer

  ' Initialize
  If DEBUG And DEB_VERB Then Print "R._computeMove["
  /*
  R.LED 1
  R.RGB_LED 1, 10,0,0
  */
  t1 = Timer
  ggn.lastErr = ERR_OK
  ggn.IKErr = 0

  ' Update input parameters (e.g., blending) and legs to their initial
  ' positions
  R.inputUpdate
  Math Scale FEET_INIT_XYZ(), 1, ggn.xyzLeg()

  ' Calculate update of gate sequence
  g.isInMot = R._isGaitInMotion(1)
  R.generateGaitSeq

  ' Do IK for all legs
  '  ggn.xyzLeg(LEG_N-1,2)  (lgxyz)
  '  in.xyzBody_v(2)        (boxyz)
  '  in.xyzBodyRot_v(2)     (brxyz)
  '  g.xyz(LEG_N-1,2)       (gaxyz)
  '  COX_OFF_XYZ(LEG_N-1,2) (coxyz)
  '_t = Timer
  For iL=0 To LEG_N-1
    ' Target foot positions `xyz1()`
    xyz1(0) = -ggn.xyzLeg(iL,0) +in.xyzBody_v(0) +g.xyz(iL,0)
    xyz1(1) =  ggn.xyzLeg(iL,1) +in.xyzBody_v(1) +g.xyz(iL,1)
    xyz1(2) =  ggn.xyzLeg(iL,2) +in.xyzBody_v(2) +g.xyz(iL,2)

    ' Rotation matrix (body) `xyz2()`
    R._bodyIK iL, xyz1(), xyz2()
    ' >==
    'Print "iL=";iL
    'Print "xyz1=";
    'Math V_print xyz1()
    'Print "xyz2=";
    'Math V_print xyz2()
    ' <==

    xyz3(0) =  ggn.xyzLeg(iL,0) -in.xyzBody_v(0) +xyz2(0) -g.xyz(iL,0)
    xyz3(1) =  ggn.xyzLeg(iL,1) +in.xyzBody_v(1) -xyz2(1) +g.xyz(iL,1)
    xyz3(2) =  ggn.xyzLeg(iL,2) +in.xyzBody_v(2) -xyz2(2) +g.xyz(iL,2)
    Math Insert ggn.xyzFoot(), iL,, xyz3()
    R._legIK iL, xyz3()
    ' >==
    'Print "xyz3=";
    'Math V_print xyz3()
    ' <==
  Next
  '_t = Timer -_t : Print "loop="+Str$(_t,0,3)
  ' >==
  'Print "ggn.legAng()="
  'Math M_print ggn.legAng()
  ' <==

  ' Check and report IK errors
  If ggn.IKErr > 0 Then
    If DEBUG And DEB_IK Then Print "ggn.IKErr=";ggn.IKErr
  EndIf

  ' Drive servos, if GGN is on
  If in.isOn Then
    ' Calculate time the next move will take
    If R._isGaitInMotion(2) Then
      ggn.dtNextMov = g.nomSpeed
      Inc ggn.dtNextMov, in.delayInput_v*2 +in.delaySpeed_v
    Else
      ' Movement speed if not walking
      ggn.dtNextMov = 200 +in.delaySpeed_v
    EndIf
    t2 = Timer
    ggn.dtLastCalc = t2 -t1

    ' Send new leg positions to the servo manager
    If (ggn.tMoveStart = 0) Or ((ggn.tMoveStart +ggn.dtMov) < t2) Then
      ' Is first move or next servo update is overdue, in any case execute
      ' the move immediately
      Print ggn.dtNextMov
      R._executeMove
      ggn.lastErr = ERR_MOVE_OVERDUE
    Else
      ' The last move is not yet finished, we need to wait ...
      ' (for this the timer is used, so that other sections of the main
      '  loop get processing time)
      ggn.state = GGN_MOVING
      ggn.nextState = GGN_DO_SERVOS
      ggn.tWaitUntil = Timer +MAX(ggn.dtNextMov -ggn.dtLastCalc, 1)
    EndIf
  Else
    ' Turn GGN off
    If Not(R._areFeetDown()) Then
      ggn.dtMov = 600
      R._executeMove()
    EndIf
  EndIf
  /*
  R.LED 0
  R.RGB_LED 1, 0,0,0
  */
  ' >==
  'Print "#_dtNextMov=";ggn.dtNextMov;" dtMov=";ggn.dtMov;
  'Print " dtLastCalc=";ggn.dtLastCalc;" tMoveStart=";ggn.tMoveStart;
  'Print " tWaitUntil=";ggn.tWaitUntil
  'Print Field$(ERR_STR$, ggn.LastErr+1, ",")
  'Print "inMotion=";R._isGaitInMotion();" feetDown=";R._areFeetDown()
  ' <==
  If DEBUG And DEB_VERB Then _t = Timer -_t : Print "# ";Str$(_t,3,1);"ms]"
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R._bodyIK iL%, xyzIn(), xyzOut()
  ' Calculates IK of the body for leg `iL%`, with foot position(`xyzIn(2)`).
  ' Uses `COX_OFF_XYZ(iL%,2)`, `g.rotY(iL%)`, and `in.xyzBodyRot_v(2)`
  ' -> `xyzOut(2)`
  Local Float d(2), w(2)
  Local Float rx, ry, rz, sx, sy, sz, cx, cy, cz

  ' Calculate total offset between center of body and foot
  d(0) = -COX_OFF_XYZ(iL%,0) +xyzIn(0)
  d(1) =  COX_OFF_XYZ(iL%,1) +xyzIn(1)
  d(2) =  COX_OFF_XYZ(iL%,2) +xyzIn(2)

  ' Calculate sin and cos for each rotation
  rx = Rad(in.xyzBodyRot_v(0))
  ry = Rad(in.xyzBodyRot_v(1) +g.rotY(iL%))
  rz = Rad(in.xyzBodyRot_v(2))
  sx = Sin(rx) : sy = Sin(ry) : sz = Sin(rz)
  cx = Cos(rx) : cy = Cos(ry) : cz = Cos(rz)

  ' Calculate rotation matrix (`xyzOut(2)`)
  w(0) = d(0)*cy*cz -d(2)*cz*sy +xyzIn(1)*sz
  w(1) = d(0)*sy*sx -d(0)*cy*cx*sz +d(2)*cy*sx +d(2)*cx*sy*sz +xyzIn(1)*cz*cx
  w(2) = d(0)*cx*sy +d(0)*cy*sz*sx +d(2)*cy*cx -d(2)*sy*sz*sx -xyzIn(1)*cz*sx
  Math C_Sub d(), w(), xyzOut()
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R._legIK iL%, xyzIn()
  ' Calculates the angles of coxa, femur and tibia (`ggn.legAng(LEG_N-1,2)`)
  ' for the given foot position (`xyzIn(2)`) of leg (`iL%`).
  ' All intermediate angles are in radians.
  ' -> ggn.legAng(iL%, )
  Local Float dCF, aCx, IKSW, IKA1, IKA2, v, w, a, b

  ' Calculate coxa angle
  ' (w/ `dCF` the length between coxa and foot; make sure that angle is
  '  between +/- 180)
  dCF = Sqr(xyzIn(0)^2 +xyzIn(2)^2)
  aCx = Atan2(xyzIn(2), xyzIn(0))
  a = Deg(aCx) +COX_OFF_ANG(iL%)
  ggn.legAng(iL%,COX) = Choice(Abs(a) > 180, a-Sgn(a)*360, a)
  ' >==
  'Print Format$(xyzIn(0),"%8.3f");" ";Format$(xyzIn(2),"%8.3f")
  'Print Format$(dCF,"%8.3f");" ";Format$(aCx,"%8.3f");" ";
  'Print Format$(ggn.legAng(iL%,COX),"%8.3f")
  ' <==

  ' Solving `IKA1`, `IKA2` and `IKSW`
  ' w/ `IKA1` the angle between SW line and the ground in radians
  '    `IKSW` the distance between femur axis and tars
  '    `IKA2` the angle between the line S>W with respect to femur
  b = dCF -COX_LEN
  IKSW = Sqr(xyzIn(1)^2 +b^2)
  IKA1 = Atan2(b, xyzIn(1))
  v = FEM2TIB2_DIF +IKSW^2
  w = v/(FEM_2LEN *IKSW)
  If w < -1 Or w > 1 Then Inc ggn.IKErr, 10 : w = Sgn(w) : EndIf
  IKA2 = ACos(w)
  ' >==
  'Print Format$(xyzIn(1),"%8.3f");" ";Format$(IKSW,"%8.3f");" ";
  'Print Format$(IKA1,"%8.3f");" "
  ' <==

  ' Calculate femur and tibia angles
  ggn.legAng(iL%,FEM) = -Deg(IKA1 +IKA2) +90
  w = v /FEMTIB_2LEN
  If w < -1 Or w > 1 Then Inc ggn.IKErr, 1 : w = Sgn(w) : EndIf
  ggn.legAng(iL%,TIB) = TIB_CORR_ANG -Deg(ACos(w))
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R._executeMove
  ' Executes the move based on leg angles (`ggn.legAng(LEG_N-1, 2)`)
  ' and updates the GGN status and timing parameters
  Local Float t
  If DEBUG And DEB_VERB Then Print "R._executeMove["

  ' Convert leg angles to servo angles and then to positions (in [ms])
  Math C_MULT ggn.legAng(), srv.ang_f(), ggn.srvAng()
  R.Angles2Pos ggn.srvAng(), ggn.srvPos()
  If DEBUG And DEB_SRV Then
    Print "---Servos---"
    _log.mat_f   "#  srvA=", ggn.srvAng(), 4, 0
    _log.array_f "#  srvP=", ggn.srvPos(), 5
  EndIf

  ' Send positions to servos
  ' (duration of move `ggn.dtMov`)
  R._moveAllServos ggn.srvPos(), ggn.dtMov

  ' Keep track of timing
  t = Timer
  ggn.dtMoveLate = t -ggn.tMoveStart -ggn.dtPrevMov
  ggn.tMoveStart = t
  ggn.dtPrevMov = ggn.dtMov
  ggn.dtMov = ggn.dtNextMov
  ggn.state = GGN_COMPUTE

  If DEBUG And DEB_VERB Then
    Print "# _dtMoveLate=";ggn.dtMoveLate;" dtPrevMov=";ggn.dtPrevMov
  EndIf
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Function R._areFeetDown()
  ' Check if all feet are down
  ' (consider body position)
  Local Float v(LEG_N-1, 2), w(LEG_N-1, 2), u(LEG_N-1)
  Math Set 0, w()
  Math Set in.xyzBody_v(0), u()
  Math Insert w(), ,0, u()
  Math Set in.xyzBody_v(1), u()
  Math Insert w(), ,1, u()
  Math Set in.xyzBody_v(2), u()
  Math Insert w(), ,2, u()
  Math C_Sub ggn.xyzFoot(), FEET_INIT_XYZ(), v()
  Math C_Sub v(), w(), v()
  R._areFeetDown = Abs(Math(SUM v())) <= LEGS_DOWN_DEAD_Z
End Function

Function R._isGaitInMotion(zFactor)
  ' Returns True if one of the travel lengths are outside the range
  ' considered as the dead zone, that means basically in motion
  Local Integer res
  res = Abs(in.x_zTravL_v(0)) > TRAVEL_DEAD_Z
  res = res Or (Abs(in.x_zTravL_v(2)) > TRAVEL_DEAD_Z)
  R._isGaitInMotion = res Or (Abs(in.travRotY_v *zFactor) > TRAVEL_DEAD_Z)
End Function

' ===========================================================================
' Input-related routines
' ---------------------------------------------------------------------------
Sub R.resetInput
  ' Define input control variables
  Static Integer first = 1
  ResetIn: Restore ResetIn
  If first Then
    ' Allocate variables
    first = 0
    Dim Integer in.isOn
    Dim Integer in.doEmergStop

    ' Each parameter is described in addition by an array, with:
    ' (target_value, value_inc, n_steps_to_target, min, max)
    ' Note: The first 3 parameters are used for value "blending".
    Dim Float in.bodyYOffs_v, in.bodyYOffs(4)
    Dim Float in.bodyYShft_v, in.bodyYShft(4)
    Dim Float in.x_zTravL_v(2), in.x_zTravL(4,2)
    Dim Float in.travRotY_v, in.travRotY(4)
    Dim Float in.legLiftH_v, in.legLiftH(4)
    Dim Float in.xyzBody_v(2), in.xyzBody(4,2)
    Dim Float in.xyzBodyRot_v(2), in.xyzBodyRot(4,2)
    Dim Float in.delaySpeed_v, in.delaySpeed(4)
    Dim Integer in.delayInput_v, in.delayInput(4)
  EndIf
  ' Status
  in.isOn = 0
  in.doEmergStop = 0

  ' Body offset (0=down, 35=default up) and y-shift
  in.bodyYOffs_v = 0
  Data 0, 0, 0, BODY_Y_OFFS_MIN, BODY_Y_OFFS_MAX
  Read in.bodyYOffs()
  in.bodyYShft_v = g.bodyYOffs
  Data 0, 0, 0, -BODY_Y_SHFT_LIM, BODY_Y_SHFT_LIM
  Read in.bodyYShft()

  ' Current travel length (x,z), rotation (y), and height
  Math Set 0, in.x_zTravL_v()
  Data 0, 0, 0, -TRAVEL_X_Z_LIM(0), TRAVEL_X_Z_LIM(0)
  Data 0, 0, 0, -TRAVEL_X_Z_LIM(1), TRAVEL_X_Z_LIM(1)
  Data 0, 0, 0, -TRAVEL_X_Z_LIM(2), TRAVEL_X_Z_LIM(2)
  Read in.x_zTravL()
  in.travRotY_v = 0
  Data 0, 0, 0, -TRAV_ROT_Y_LIM, TRAV_ROT_Y_LIM
  Read in.travRotY()
  in.legLiftH_v = g.legLiftHDef
  Data 0, 0, 0, LEG_LIFT_MIN, LEG_LIFT_MAX
  Read in.legLiftH()

  ' Global input for body position (xyzBodyPos[1] is calculated),
  ' pitch (x), rotation (y), and roll (z)
  Math Set 0, in.xyzBody_v()
  Data 0, 0, 0, -BODY_X_Z_POS_LIM(0), BODY_X_Z_POS_LIM(0)
  Data 0, 0, 0, -BODY_X_Z_POS_LIM(1), BODY_X_Z_POS_LIM(1)
  Data 0, 0, 0, -BODY_X_Z_POS_LIM(2), BODY_X_Z_POS_LIM(2)
  Read in.xyzBody()
  Math Set 0, in.xyzBodyRot_v()
  Data 0, 0, 0, -BODY_XYZ_ROT_LIM(0), BODY_XYZ_ROT_LIM(0)
  Data 0, 0, 0, -BODY_XYZ_ROT_LIM(1), BODY_XYZ_ROT_LIM(1)
  Data 0, 0, 0, -BODY_XYZ_ROT_LIM(2), BODY_XYZ_ROT_LIM(2)
  Read in.xyzBodyRot()

  ' Movement speed via adjustible delay [ms] and input-depdent delay
  in.delaySpeed_v = DELAY_SPEED_DEFAULT
  Data 0, 0, 0, 0, DELAY_SPEED_MAX
  Read in.delaySpeed()
  in.delayInput_v = 0
  Data 0, 0, 0, DELAY_INPUT_MIN, DELAY_INPUT_MAX
  Read in.delayInput()
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R.inputUpdate
  ' Some input parameters are ramped slowly to their target values; this
  ' is done my frequently calling this routine
  ' TODO: Blending
  ' ...
  in.xyzBody_v(1) = MAX(in.bodyYOffs_v +in.bodyYShft_v, 0)
  If Not(DEBUG And DEB_INP) Then Exit Sub
End Sub

Sub R.inputLog
  ' Log the current input data
  Print "in.bodyYOffs =";Str$(in.bodyYOffs_v)
  Print "in.bodyYShft =";Str$(in.bodyYShft_v)
  Print "in.x_zTravL  =";Str$(in.x_zTravL_v(0));",";Str$(in.x_zTravL_v(2))
  Print "in.travRotY  =";Str$(in.travRotY_v)
  Print "in.legLiftH  =";Str$(in.legLiftH_v)
  Print "in.xyzBody   =";Str$(in.xyzBody_v(0));",";Str$(in.xyzBody_v(1));
  Print ","Str$(in.xyzBody_v(2))
  Print "in.xyzBodyRot=";Str$(in.xyzBodyRot_v(0));",";Str$(in.xyzBodyRot_v(1));
  Print ",";Str$(in.xyzBodyRot_v(2))
  Print "in.delaySpeed=";Str$(in.delaySpeed_v)
  Print "in.delayInput=";Str$(in.delayInput_v)
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R.inputBody bo_y, lh
  ' Change body-related parameters
  '   bo_y := bodyYOffs; 0=down, 35=default up
  '   lh   := legLiftH; current travel height
  ' TODO: Blending
  in.bodyYOffs_v = MIN(MAX(bo_y, in.bodyYOffs(3)), in.bodyYOffs(4))
  in.legLiftH_v = MIN(MAX(lh, in.legLiftH(3)), in.legLiftH(4))
  If Not(DEBUG And DEB_INP) Then Exit Sub
  Print "R.inputBody| ";
  Print "bo_y=";in.bodyYOffs_v;" lh=";in.legLiftH_v
End Sub

Sub R.inputPosition ps_x, ps_z, pr_x, pr_y, pr_z
  ' Change position-related parameters
  '   ps_x, ps_z       := relative body position in the plane
  '   pr_x, pr_y, pr_z := rotation around x,y,z axes
  in.xyzBody_v(0) = MIN(MAX(ps_x, in.xyzBody(3,0)), in.xyzBody(4,0))
  in.xyzBody_v(2) = MIN(MAX(ps_z, in.xyzBody(3,2)), in.xyzBody(4,2))
  in.xyzBodyRot_v(0) = MIN(MAX(pr_x, in.xyzBodyRot(3,0)), in.xyzBodyRot(4,0))
  in.xyzBodyRot_v(1) = MIN(MAX(pr_y, in.xyzBodyRot(3,1)), in.xyzBodyRot(4,1))
  in.xyzBodyRot_v(2) = MIN(MAX(pr_z, in.xyzBodyRot(3,2)), in.xyzBodyRot(4,2))
  If Not(DEBUG And DEB_INP) Then Exit Sub
  Print "R.inputBody| ";
  Print "ps_x,z=";in.xyzbody_v(0);",";in.xyzbody_v(2);" ";
  Print "pr_x,y,z=";in.xyzbodyRot_v(0);",";in.xyzbodyRot_v(1)",";
  Print in.xyzbodyRot_v(2)
End Sub

Sub R.inputWalk tl_x, tl_z, tr_y, ds
  ' Change walking-related parameters
  '   tl_x, tl_z := x_zTravL; current travel length X,Z
  '   tr_y       := travRotY; current travel rotation Y
  '   ds         : delaySpeed; adjustible delay [ms]
  ' TODO: Blending
  in.doEmergStop = 0
  in.x_zTravL_v(0) = MIN(MAX(tl_x, in.x_zTravL(3,0)), in.x_zTravL(4,0))
  in.x_zTravL_v(2) = MIN(MAX(tl_z, in.x_zTravL(3,2)), in.x_zTravL(4,2))
  in.travRotY_v = MIN(MAX(tr_y, in.travRotY(3)), in.travRotY(4))
  in.delaySpeed_v = MIN(MAX(ds, in.delaySpeed(3)), in.delaySpeed(4))
  If Not(DEBUG And DEB_INP) Then Exit Sub
  Print "R.inputWalk| ";
  Print "tl_x_z=";in.x_zTravL_v(0);",";in.x_zTravL_v(2);" ";
  Print "tr_y=";in.travRotY_v;" ds=";in.delaySpeed_v
End Sub

' ===========================================================================
' Gait-related routines
' ---------------------------------------------------------------------------
Sub R.resetGait
  ' Define gait
  Static Integer first = 1
  resetG: Restore resetG
  If first Then
    first = 0
    Dim Integer g.iSt, g.iLegIn, g.isInMot, g.isLastLeg
    Dim Integer g.nSt, g.isHalfLiftH, g.TLDivFact, g.nPosLift
    Dim Float g.legLiftHDef, g.bodyYOffs, g.nomSpeed
    Dim Float g.xyz(LEG_N-1, 2)
    Dim Float g.legNr(LEG_N-1), g.rotY(LEG_N-1)
  EndIf
  ' Control variables
  g.iSt         = 1  ' Index of current gait step
  g.iLegIn      = 0  ' Input number of the leg
  g.isInMot     = 0  ' 1=gait is in motion
  g.isLastLeg   = 0  ' 1=current leg is last leg of sequence

  ' Relative x,y,z positions and y rotations
  Math Set 0, g.xyz()
  Math Set 0, g.rotY()

  ' Gait-specific
  g.nSt         = 8  ' Number of steps in gait
  g.legLiftHDef = 65 ' Default travel height (50)
  g.bodyYOffs   = 10
  g.isHalfLiftH = 1  ' Outer positions of lifted half height
  g.TLDivFact   = 4  ' n steps w/ leg on the floor (walking)
  g.nPosLift    = 3  ' n positions single leg is lifted
  g.nomSpeed    = 70 ' Nominal speed of the gait
  Data 5,1,5, 1,5,1  ' Initial leg positions
  Read g.legNr()
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R.generateGaitSeq
  ' Generate the gait sequence for all legs
  ' Uses `g.xxx`  - gait-related variables
  '      `in.xxx` - input parameters (movement)
  Local Integer iL, lNr, res1, res2, iS, nL, j
  Local Float x, y, z, yr, lh
  Local Integer stopped

  ' If gait is not in motion, reset travel parameters and gait sequence
  stopped = Not(g.isInMot) And R._areFeetDown()
  If stopped  Then
    Math Set 0, in.x_zTravL_v()
    in.travRotY_v = 0
    g.iSt = 1
  EndIf
  iS = g.iSt
  nL = g.nPosLift

  ' Proceed with gait ...
  For iL=0 To LEG_N-1
    x = g.xyz(iL,0)
    y = g.xyz(iL,1)
    z = g.xyz(iL,2)
    yr = g.rotY(iL)
    lNr = g.legNr(iL)

    ' Leg middle up position
    res1 = g.isInMot And (nL=1 Or nL=3) And iS=lNr
    res2 = Not(g.isInMot) And (iS=lNr)
    res2 = res2 And ((Abs(x)>2) Or (Abs(z)>2) Or (Abs(yr)>2))
    If res1 Or res2 Then
      ' Up ...
      g.xyz(iL,0) = 0
      g.xyz(iL,1) = -in.legLiftH_v
      g.xyz(iL,2) = 0
      g.rotY(iL)  = 0
    Else
      ' Optional half heigth rear
      res1 = (nL=2 And iS=lNr) Or (nL=3 And ((iS=lNr-1) Or (iS=lNr+g.nSt-1)))
      If g.isInMot And res1 Then
        lh = in.legLiftH_v
        g.xyz(iL,0) = -in.x_zTravL_v(0) /2
        g.xyz(iL,1) = Choice(g.isHalfLiftH, -lh /2, -lh)
        g.xyz(iL,2) = -in.x_zTravL_v(2) /2
        g.rotY(iL)  = -in.travRotY_v /2
      Else
        ' Optional half heigth front
        If g.isInMot And nL>=2 And ((iS=lNr+1) Or (iS=lNr-(g.nSt-1))) Then
          lh = in.legLiftH_v
          g.xyz(iL,0) = in.x_zTravL_v(0) /2
          g.xyz(iL,1) = Choice(g.isHalfLiftH, -lh /2, -lh)
          g.xyz(iL,2) = in.x_zTravL_v(2) /2
          g.rotY(iL)  = in.travRotY_v /2
        Else
          ' Leg front down position
          If (iS=(lNr+nL) Or iS=(lNr-(g.nSt-nL))) And y<0 Then
            g.xyz(iL,0) = in.x_zTravL_v(0) /2
            g.xyz(iL,1) = 0
            g.xyz(iL,2) = in.x_zTravL_v(2) /2
            g.rotY(iL)  = in.travRotY_v /2
          Else
            ' Move body forward
            g.xyz(iL,0) = x -in.x_zTravL_v(0) /g.TLDivFact
            g.xyz(iL,1) = 0
            g.xyz(iL,2) = z -in.x_zTravL_v(2) /g.TLDivFact
            Inc g.rotY(iL), -in.travRotY_v /g.TLDivFact
          EndIf
        EndIf
      EndIf
    EndIf
  Next
  If Not(stopped) Then
    ' Advance to the next step
    Inc g.iSt, 1
    If g.iSt > g.nSt Then g.iSt = 1
  EndIf

  ' Exit, if debug info is not requested
  If Not(DEBUG And DEB_GAIT) Then Exit Sub
  Print "g.iSt =";g.iSt
  For j=0 To LEG_N-1
    Print "  iLeg=";g.legNr(j);" xyz=";Str$(g.xyz(j,0),3,1);",";
    Print Str$(g.xyz(j,1),3,1);",";Str$(g.xyz(j,2),3,1);" ";
    Print "yrot=";Str$(g.rotY(j),3,1)
  Next j
End Sub

' ===========================================================================
' Walkr board hardware-related routines
' ---------------------------------------------------------------------------
' ...



' ===========================================================================
' High level servo subroutines
' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
' These are used by the robot; they rely on the ST3215 servo library below.
' ---------------------------------------------------------------------------
Sub R.initServos
  ' Checks status of servos and initialises them, if needed
  Local Integer j, id, nOk = 0
  ST.open(SRV_PORT$)
  R.servosOff

  Print "Initialize servos ..."
  Print "| dt_move -";Str$(SRV_DT_DELAY_MS);" ms"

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
  ' Converts servo positions from angle (in degree) to position (0 .. 4095)
  ' with 2048 == 0 deg.
  ' Note that is `a_deg(iLeg, COX|FEM|TIB)`
  Local Float t = Timer
  Local Integer i, j, k
  Local Float a
  For i=0 To LEG_N-1
    For j=0 To 2
      k = leg.srv(j,i)
      a = MIN(srv.r_deg(1,k), MAX(srv.r_deg(0,k), a_deg(i,j)))
      p(k) = a /360 *ST.RES +SRV_ZERO_DEG_POS
    Next
  Next
  t = Timer -t : Print "R.Angles2Pos=";Str$(t,0,1);"ms"
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R._moveAllServos p(), dur_ms%, read_pos_first%
  ' Move all `SRV_N` servos to positions `p%()` such that they arrive at
  ' their targets at the same time (after `dur_ms%` elapsed).
  ' If `dur_ms%` =  0, it it is set to a minimum of 500 ms.
  ' If `read_pos_first%`, current positions are read from the servos and
  ' `srv.pCurr()` is updated before moving.
  Local Float t = Timer
  If DEBUG And DEB_SRV Then Print "# R._moveAllServos["
  Static String params$ = Chr$(ST.ADDR_ACC) +Chr$(7), d$ Length 8
  Static Integer i, id, _p(SRV_N-1), acc% = 0
  Static Float dp(SRV_N-1)
  Local Float dt_step, dt_move

  ' Inactivate timer interrupt
  SetTick 0,0,1
  srv.isMoveDone = 1
  srv.iStep = -1

  ' Read positions from servos, if requested
  If read_pos_first% And USE_SERVOS Then
    R.getAllServoPos srv.pCurr()
  EndIf
  If DEBUG And DEB_SRV Then
    _log.array_i "# pCurr=", _p(), 5
    _log.array_f "# pTarg=", p(), 5, 0
    Print "#   dur=";Str$(dur_ms%, 4,1);" ms"
  EndIf

  ' If target position is current position then exit
  Math C_Sub p(), srv.pCurr(), dp()
  Math Power dp(), 2, dp()
  Math Power dp(), 0.5, dp()
  If Math(Sum dp()) < 1 Then Exit Sub

  ' Prepare one timed move
  Math Scale p(), 1, _p()
  srv.pCurr() = p()
  srv.isMoveDone = 0
  srv.iStep = 1
  dt_step = SRV_STEP_RATE_MS
  dt_move = Choice(dur_ms% = 0, 1500, dur_ms%)

  ' Calculate speed of each servo
  Math Scale dp(), 1000/dt_move, srv.speed()
  Math_MinMax srv.speed(), srv.speed(), 0, ST.MAX_SPEED, SRV_N -1
  Inc dt_move, SRV_DT_DELAY_MS

  ' Assemble command for moving to position `_p()`. If `no_steps%` is true,
  ' it is the end position of the move, otherwise the first step
  params$ = Chr$(ST.ADDR_ACC) +Chr$(7)
  For i=0 To SRV_N-1
    d$ = Chr$(ST.srv(i).ID) +Chr$(acc% And &HFF)
    Cat d$, Chr$(_p(i) And &HFF) +Chr$((_p(i) >> 8) And &HFF)
    Cat d$, Chr$(Int(dt_move) And &HFF) +Chr$((Int(dt_move) >> 8) And &HFF)
    Cat d$, Chr$(srv.speed(i) And &HFF) +Chr$((srv.speed(i) >> 8) And &HFF)
    Cat params$, d$
  Next
  ST.sendPacket ST.BROADCAST_ID, ST.INST_SYNC_WRITE, params$
  srv.tMoveEnd = Timer +dt_move

  ' Start interrupt routine
  SetTick dt_step, R._cbServo, 1
  If DEBUG And DEB_SRV Then t = Timer -t : Print "# ";Str$(t,3,1);"ms]"
End Sub


Sub R._cbServo
  ' INTERNAL: Timer callback to track servo motion after initiating a move
  ' using `_moveAllServos`.
  Local Float dt
  Inc srv.iStep, 1
  /*
  R.getServoState ST.srv(0), SRV_STATE_POWR
  Print "#1_I=";ST.srv(0).I_A
  */
  ' Check if move is done ...
  dt = Timer -srv.tMoveEnd
  If dt >= 0 Then
    SetTick 0,0,1
    srv.isMoveDone = 1
    srv.iStep = -1
    srv.dtLastMove = dt
  EndIf
End Sub


Sub R._moveCheck pTrg(), inDeg%
  ' Log results of last move (precision, timing)
  Local Integer dp(SRV_N -1)
  R.getAllServoPos srv.pCurr()
  Math Scale pTrg(), 1, dp()
  Math C_Sub dp(), srv.pCurr(), dp()
  If inDeg% Then
    Math Scale dp(), 1/ST.RES *350, dp()
    _log.array_i "# dPos  ["+Chr$(176)+"] =", dp(), 4
  Else
    _log.array_i "# dPos  [-] =", dp(), 5
  EndIf
  Print "# dtMov [ms]=";Str$(srv.dtLastMove,3,1)
End Sub


Sub R.servosOff
  ' Switch all servos off
  Local Integer j
  For j=0 To SRV_N -1 : ST.stopServo ST.srv(j).ID : Next
  Print "All servos stopped."
End Sub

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
    _srv.I_mA = ST.getCurrent(id)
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
    Print pre$;"___ raw_ deg raw__ min_  max_ /s__  100/s^2 V___ mA__ ";
    Print Chr$(176)+"C__ _____"
  EndIf
  If _inv% Then Print Chr$(27) +"[7m";
  Print pre$;Str$(_srv.ID, 3, 0, "0");" ";Str$(_srv.pos_raw, 4);" ";
  Print Str$(_srv.pos_deg, 3, 0);" ";Str$(_srv.posOffs, 5, 0);" ";
  Print Str$(_srv.lim_raw(0), 4);"..";Str$(_srv.lim_raw(1), 4);
  If _all% Then
    Print " ";Str$(_srv.speed, 4, 0);"  ";Str$(_srv.accel, 3, 0);"     ";
    Print Str$(_srv.U_V, 2, 1);" ";Str$(_srv.I_mA, 4, 0);" ";
    Print Str$(_srv.T_deg, 2, 1);" ";Str$(_srv.load_raw, 5);
  EndIf
  If _inv% Then : Print Chr$(27) +"[27m" : Else : Print : EndIf
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R.getAllServoPos pCurr(), tout_ms%
  ' Reads PRESENT_POSITION_L/H for all servos using one SYNC_READ broadcast
  ' request; each servo answers with its own normal status packet. Updates
  ' `pCurr()` with positions (0 .. 4095, or -1 if the servo did not respond).
  ' `ST.lastOk` is set to the number of servos read o.k.;
  ' `ST.lastError` is set to the number that failed (0 if all succeeded).
  Local Float t = Timer
  If DEBUG And DEB_SRV Then Print "# R.getAllServoPos["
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
  Math Scale _p(), 1, pCurr()
  If DEBUG And DEB_SRV Then t = Timer -t : Print "# ";Str$(t,3,1);"ms]"
End Sub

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

' ---------------------------------------------------------------------------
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

' ===========================================================================
' General helpers
' ---------------------------------------------------------------------------
Sub _log.mat_f s$, p(), wdth%, dec%
  Local Integer i, j, k = 0, n = Choice(wdth% = 0, 5, wdth%)
  Local Integer bi = Bound(p(), 1), bj = Bound(p(), 2)
  Local Integer nij = (bi +1) *(bj +1)
  Print s$;
  For i=0 To bi
    Print "(";
    For j=0 To bj : Print Str$(p(i, j), n, dec%);" "; : Inc k, 1 : Next
    Print ") ";
    If (i +1) Mod 3 = 0 And k < nij Then Print "\n\r";Space$(Len(s$));
  Next
  Print
End Sub

Sub _log.array_f s$, p(), wdth%, dec%
  Local Integer i, k = 0, n = Choice(wdth% = 0, 5, wdth%)
  Local Integer ni = Bound(p(), 1) +1
  Print s$;
  For i=0 To ni -1
    Print Str$(p(i), n, dec%);" "; : Inc k, 1
    If (i +1) Mod 9 = 0 And k < ni Then Print "\n\r";Space$(Len(s$));
  Next
  Print
End Sub

Sub _log.array_i s$, p%(), wdth%
  Local Integer i, k = 0, n = Choice(wdth% = 0, 5, wdth%)
  Local Integer ni = Bound(p%(), 1) +1
  Print s$;
  For i=0 To ni -1
    Print Str$(p%(i), n, 0);" "; : Inc k, 1
    If (i +1) Mod 9 = 0 And k < ni Then Print "\n\r";Space$(Len(s$));
  Next
  Print
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub _update_timing _dt, _var(), ByRef _n%
  ' Update `_var()` with sum, min, and max, and increments `_n%`
  Inc _var(0), _dt
  _var(1) = Choice(_n% = 0, _dt, MIN(_var(1), _dt))
  _var(2) = MAX(_var(2), _dt)
  Inc _n%, 1
End Sub

Sub _print_timing sVal$, _avg, _sd, _n, _min, _max, sUnit$
  ' Print a line with timing information
  Print sVal$ +" " +Str$(_avg,3,3);
  If _sd > 0 Then
    Print " "+Chr$(177) +" " +Str$(_sd,0,3);
  EndIf
  Print " "  +sUnit$ +" (n=" +Str$(_n);
  If _min = _max Then
    Print ")"
  Else
    Print ", " +Str$(_min,0,3) +".." +Str$(_max,0,3) +")"
  EndIf
End Sub

' ===========================================================================
' Additional math routine(s)
' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
' MATH_MINMAX out(n-1), in(n-1), min, max, n
'   Restricts the values in `in()` to the range min...max and write the
'   result into `out()`
'
CSub Math_MinMax integer, integer, integer, integer, integer
 00000000
 47F0E92D CE00E9D3 6700E9D2 461D2300
 38089C08 E9D43908 454B9800 0208EB75
 2000DB03 E8BD2100 F85187F0 684A4F08
 EB7242B4 DB0C0A07 EB7E45A4 DA010A02
 46724664 4F08F840 60423301 0500F145
 4634E7E3 E7F5463A
End CSub
' ---------------------------------------------------------------------------        