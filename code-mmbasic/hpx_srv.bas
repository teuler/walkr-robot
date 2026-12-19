' hexapod-server extended v0.3.10
' -------------------------------
' Makes the robot move and walk, monitors servo load and voltage.
' ...
'
' Copyright (c) 2023-26 Thomas Euler, w/Claude Code
' MIT Licence
'
' v0.3.00 (2026-09-01)
' - Servo API based on the code for the new ST3215 servos written by Claude
' - `R_servoCalibHelper` to help with understanding and calibrating the servos
' - Needed parts from `hps_srv.bas` copied
' v0.3.01 (2026-09-01)
' - `R__moveAllServos` and related routines implemented
' - All key routines from `hps_srv.bas` integrated
' - `USE_INPUT` as option to directly control the robot via keyboard or
'   gamepad (w/o a client)
' - Seems to generate meaningful servo angles/positions
' v0.3.06 (2026-10-03)
' - ST3215 routines moved into a library
' - libraries are loaded from within the program
' - Move servos to zero (resting) position when escaping the program
' - If USE_UDP is set and WiFi is enabled, position data is sent to `UDP_IP$`
'   for visualization (e.g., by ROS2)
' v0.3.07 (2026-10-04)
' - Refactored to replace `.` with `_` in variable, constant, and procedure
'   names (to make the job easier for the compiler)
' v0.3.08 (2026-10-31)
' - Change robot dimensions from hexabot to current walkr design
' - Removed /* .. */ comments within functions and subroutines
' v0.3.10 (2026-11-28)
' - Switching to v8 beta 5 with THREADs
' - When powered, a thread is getting temperature, voltage, and current from
'   all servos. To keep the time when the servo bus is occupied as short as
'   possible - not to delay motions - only subsets of servos are addressed
'   in each round of the thread's loop. Voltage and temperature are updates
'   every 45 s; current every 0.3 s
'
' Options:
'   OPTION COLORCODE ON
'   OPTION DISPLAY 64,80
'   OPTION HEARTBEAT OFF
'   OPTION CPUSPEED 315000
'   OPTION WIFI "Elchland3", "..."
'   OPTION F1 R_emergency_stop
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
' - `lib_st3215.bas`
'
' ---------------------------------------------------------------------------
' Load libraries
Library Load "lib_input.bas", "lib_st3215.bas"

' Set Options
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
  ' Debug options:
  ' (DEB_SRV, DEB_VERB, DEB_GAIT, DEB_INP, DEB_IK, DEB_COM, DEB_MOV)
  DEBUG = 0

  ' Configuration
  Dim Integer USE_TERMINAL = 0
  Dim Integer USE_INPUT    = 1 ' 0=none (client), 1=keyboard, 2=gamepad
  Dim Integer USE_UDP      = 1 ' 1=send state data via WiFi
  Dim Integer USE_CALIB    = 0

  ' Control variables
  Dim Integer t_loop, ch, res
  Dim Float t_term
  Dim String s$ Length 8
  If USE_INPUT > 0 Then
    Dim inp As inputT
    _resetInput inp
  EndIf

  ' Initialize
  R_Init
  R_resetGait
  R_resetInput
  R_resetGaitGen
  Pause 500

  If USE_CALIB Then
    Print "Start servo calibration (y/n)"; : Input s$
    If UCASE$(s$) = "Y" Then R_servoCalibHelper
  EndIf

  ' Set LED pulse color
 'R_RGB_LED RGB_I_PULSE, ,,, 1
  Print "Ready."

  ' Main loop
  ' ---------
  If USE_TERMINAL Then _clr
  Do While R_running > 0
    t_loop = Timer

    ' Keep walk machine running and pulsing ...
    If R_running = 2 Then R_spinGaitGen
    /*
    R_updateHandshake
    R_RGB_LED_pulse

    ' Update sensors ...
    BNO055_getEuler IMU()
    */

    ' If a posture is being assumed, update this
    /*
    R_updatePosture
    */
    ' Handle input, exit on ESC
    If USE_INPUT = 0 Then
      ' Client mode
      ' If connected, check for client command and handle it (`handleMsg`
      ' will also deal with status requests). In any case, get key from
      ' the terminal to check for ESC.
      If And R_connected Then
        COM_handleMsg
        If DEBUG And DEB_COM And com_in_res > 0 Then
          Print "Cli-> cmd="+Str$(com_in(0))+" t="+Str$(com_in_t_ms);
          Print " res=&H"+HEX$(com_in_res, 2)
        EndIf
      EndIf
      ch = Asc(Inkey$)
    Else
      ' Direct input mode (for testing); autonomously handle input from
      ' the terminal (keyboard) or a gamepad
      ch = Choice(USE_INPUT = 1, ctrlByKeyboard(inp), ctrlByGamepad(inp))
      If ch > 0 Then
        If inp.cmd = CMD_POWER Then R_Power R_running = 1
        R_inputBody inp.bo_y, inp.lh
        R_inputPosition inp.ps_x, inp.ps_z, inp.pr_x, inp.pr_y, inp.pr_z
        R_inputWalk inp.tl_x, inp.tl_z, inp.tr_y, inp.ds
      EndIf
    EndIf
    If ch = 27 Then
      ' Turn off input and gait generator, move all servos to 0 degrees
      ' and exit loop
      ' TODO: Needs to be done propper
      If R_running = 2 Then
        Print "Moving servos to resting positions ..."
        R_inputToResting
        R_switchGaitGen 0
        Math Set 0, ggn_legAng()
        ggn_dtMov = 1000
        R__executeMove
        res = R_waitForServos(Timer +ggn_dtMov, 2500)
        Print "| "+Choice(res = 1, "Done.", "Time-out")
      EndIf
      R_running = 0
      Exit Do
    EndIf
    /*
    ' TEMPORARY: Test of postures
    If ch = 112 Then
      ' Showing posture
      inp.postureID = 3
      R_showPosture inp.postureID
    EndIf
    */

    ' Update information in terminal window, if requested
    If USE_TERMINAL And t_term +200 < t_loop Then
      Terminal_update
      t_term = Timer
    EndIf

    R__timing t_loop
  Loop

  ' End program
  R__timing 0, 1
  R_Power 0
  R_Shutdown
  End


Sub R_showPosture ip%
  ' Showing posture
  Local Integer j1, nj
  R_showingOff = 1
  pst_state(0) = ip%
  j1 = pst_n(ip% -1, 0)
  nj = pst_n(ip% -1, 1)
  pst_state(1) = j1   ' start row in `pst_data()`
  pst_state(2) = nj   ' n steps
  pst_state(3) = 0    ' time of last step (ms)
  Print "|<Showing #"+Str$(ip%)+" "+Str$(j1)+"..."+Str$(j1+nj-1)
End Sub

' ===========================================================================
' Start of robot's definitions
' ---------------------------------------------------------------------------
Start:
  ' Set data read pointer here
  StartR: Restore StartR

  Const R_VERSION$              = "0.3.09"
  Const R_NAME$                 = "walkr|server"
  Const R_CHIP$                 = RIGHT$(MM.Info(Device), 7)
  Option Platform R_NAME$

  ' - - - - - - - - - - - - - - - - - - - - - - - -  - - - - - - - - - - - -
  ' GLOBAL DEFINITIONS
  ' - - - - - - - - - - - - - - - - - - - - - - - -  - - - - - - - - - - - -
  Const DEB_SRV                 = &H01
  Const DEB_VERB                = &H02
  Const DEB_GAIT                = &H04
  Const DEB_INP                 = &H08
  Const DEB_IK                  = &H10
  Const DEB_COM                 = &H40
  Const DEB_MOV                 = &H80
  Dim integer DEBUG             = 0

  ' Thread ID of servo state task
  Const THR_SERVO               = 1
  Const LCK_ST_ACCESS           = 1
  Const THR_SERVO_WAIT_MS       = 50

  ' Gait generator (GGN) states
  Const GGN_IDLE                = 0
  Const GGN_COMPUTE             = 1
  Const GGN_STAND_BY            = 2
  Const GGN_MOVING              = 3
  Const GGN_DO_SERVOS           = 4
  Const GGN_STATES$             = "Idle,Compute,Standby,Moving,DoServos"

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
  Const COX_LEN                 = 40  ' 48
  Const FEM_LEN                 = 80  ' 47
  Const TIB_LEN                 = 115 ' 84
  ' <==
  Const FEM2TIB2_DIF            = FEM_LEN^2 -TIB_LEN^2
  Const FEM_2LEN                = FEM_LEN *2
  Const FEMTIB_2LEN             = FEM_LEN *TIB_LEN *2

  ' Body-related definitions
  ' ------------------------
  ' ==> TODO: ADJUST TO NEW ROBOT
  Const TIB_CORR_ANG            = 60  ' 65, 50
  Const BODY_R                  = 70  ' 60, Body radius [mm]
  Const BODY_COX_ANG            = 60  ' Fixed leg offset angle around body
  ' <==
  Dim Integer COX_OFF_ANG(LEG_N-1)    ' Leg angles (in degree)
  Data  0, 60,120,180,240,300
  Read COX_OFF_ANG()

  Dim Float COX_OFF_XYZ(LEG_N-1, 2)   ' Leg positions relative to body
  R__calcLegPos BODY_COX_ANG, BODY_R, COX_OFF_XYZ()

  ' Movement-related definitions
  ' ----------------------------
  ' Limits within movements are considered finished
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
  Const BODY_Y_OFFS_DEFAULT     = 10

  Dim Integer BODY_X_Z_POS_LIM(2)
  Data 15, BODY_Y_OFFS_MAX +BODY_Y_SHFT_LIM, 15
  Read BODY_X_Z_POS_LIM()

  Dim integer BODY_XYZ_ROT_LIM(2) = (8, 20, 8)
  Dim integer TRAVEL_X_Z_LIM(2) = (34, 0, 34)

  Const TRAV_ROT_Y_LIM          = 25
  Const LEG_LIFT_MIN            = 20      ' (20)
  Const LEG_LIFT_MAX            = 60      ' (60)
  Const LEG_LIFT_DEFAULT        = 20      ' (48)
  Const DELAY_INPUT_MIN         = 0
  Const DELAY_INPUT_MAX         = 300     '(255)
  Const DELAY_SPEED_MAX         = 2000
  Const DELAY_SPEED_DEFAULT     = 220     '(150)

  ' Start position of feet
  ' (Measured from beginning of coxa; leg coordinate system (?))
  Const FEM_STRT_ANG            = -20
  Const TIB_STRT_ANG            = 10
  Const COX_OFFS_FACT           = 1.0
  ' <=
  Dim Float FEET_INIT_XYZ(LEG_N-1, 2)
  R__calcFootPos FEM_STRT_ANG, TIB_STRT_ANG, BODY_COX_ANG, FEET_INIT_XYZ()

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

  Dim integer com_isReady = 0, com_in_res = 0, com_in_t_ms
  Dim integer com_in(COM_N_BYTEVAL -1)
 'Dim integer com_i2cRecv = 0
  Dim string com_i2

  ' - - - - - - - - - - - - - - - - - - - - - - - -  - - - - - - - - - - - -
  ' SERVER-SPECIFIC DEFINITIONS
  ' - - - - - - - - - - - - - - - - - - - - - - - -  - - - - - - - - - - - -
  ' Pins
  Const PIN_ST_RX               = MM.Info(PinNo GP1)
  Const PIN_ST_TX               = MM.Info(PinNo GP0)
  ' ...

  Const UDP_IP$                 = "192.168.178.38"
  Const UDP_PORT                = 5005

  ' Servo controller-related definitions
  Const SRV_PORT$               = "COM1:500000"
  Const SRV_FILE_NUM            = 5
  Const SRV_N                   = 18
  Const SRV_ZERO_DEG_POS        = 2048
  Const SRV_GET_POS_EVERY_MOVE  = 0
  Const SRV_SMOOTH_F            = 0.85  ' Send servo command earlier
  Const SRV_GET_POS_TOUT_MS     = 5     ' 50
  Const SRV_OVERSHOOT_F         = 1.3
  Const SRV_ACC                 = 30    ' 0

  ' Definitions for `R_getServoState()`
  Const SRV_STATE_POS           = &H01  ' only position
  Const SRV_STATE_CONF          = &H02  ' offset, limits, speed, acceleration
  Const SRV_STATE_LOAD          = &H04  ' load
  Const SRV_STATE_POWR          = &H08  ' voltage, current
  Const SRV_STATE_TEMP          = &H10  ' temperature

  ' Status
  ' (0=shutdown, 1=idle, 2=running)
  Dim integer R_running = 1, R_connected = 0
  Dim integer R_showingOff = 0

  GoTo Main

' ===========================================================================
' Initialization and shutdown
' ---------------------------------------------------------------------------
Sub R_Init
 ' Prepare handware
  Local integer j
  InitR: Restore InitR
  Print "\n" +R_NAME$+" v"+R_VERSION$
  Print "| running on "+MM.DEVICE$+" MMBasic v"+Str$(MM.Info(VERSION))
  Print "Initializing onboard hardware ..."
  Print "| CPU @ "+Str$(Val(MM.Info(CPUSPEED))/1E6)+" MHz"

  ' Check WiFi, if UDP is selected
  If USE_UDP Then
    If Instr(MM.DEVICE$, "Web") > 0 And MM.Info(TCPIP STATUS) = 3 Then
      Print "| Webmite, connected (IP=";MM.Info(IP ADDRESS);")"
    Else
      USE_UDP = 0
    EndIf
  EndIf

  ' LED
 'Print "| yellow LED"
 'SetPin PIN_LED, DOUT
 'Pin(PIN_LED) = 0

  ' Buzzer
 'Print "| Buzzer"
 'SetPin PIN_BUZZER, PWM3A

  ' RGB LED
 'Print "| RGB LED(s)"
 'Dim integer rgb_rgb(N_WS2812-1)
 'Dim rgb_pstep(2), rgb_pnow(2), rgb_pcol(2)
 'Dim integer rgb_pi = 0, rgb_conn = 0

  ' Setup hardware handshake
 'Dim hs_t_last_ms = 0
 'SetPin PIN_HS_IN, INTH, R__cbHandshake, PULLDOWN
 'SetPin PIN_HS_OUT, DOUT : Pin(PIN_HS_OUT) = 0

  ' Init INU sensor
 'Dim IMU(2)
 'BNO055_init PIN_SDA, PIN_SCL, I2C_FREQ

  ' ADCs for battery voltages
 'Print "Battery status:"
 'SetPin PIN_AIN_SRV_BAT, AIN
 'Print "| Servo battery V="+Str$(R_servoBattery_V(), 1, 2)+"V"
 'SetPin PIN_AIN_LGC_BAT, AIN
 'Print "| Logic battery V="+Str$(R_logicBattery_V(), 1, 2)+"V"

  ' Leg servos
  ' ----------
  ' Mapping of ST3215 servo IDs to the leg servos
  ' e.g., leg_srv(COX,LEG_RM) -> ST_srv(i) -> servo ID i+1
  Dim Integer leg_srv(2, LEG_N-1)
  Data  1, 2, 3  ' Leg 0 (RM) right-middle
  Data  4, 5, 6  ' Leg 1 (RF) right-front
  Data  7, 8, 9  ' Leg 2 (LF) left-front
  Data 10,11,12  ' Leg 3 (LM) left-middle
  Data 13,14,15  ' Leg 4 (LR) left-rear
  Data 16,17,18  ' Leg 5 (RR) right-rear
  Read leg_srv()

  Dim Integer srv_dir(SRV_N-1)
  Data  1, 1, 1, 1, 1, 1
  Data -1, 1, 1,-1, 1, 1
  Data -1, 1, 1, 1, 1, 1
  Read srv_dir()

  ' Servo angle direction (by leg and limb)
  Dim Float srv_ang_f(LEG_N-1, 2)
  Data  1, 1, 1, 1, 1, 1
  Data  1, 1, 1, 1, 1, 1
  Data -1,-1,-1,-1,-1,-1
  Read srv_ang_f()

  ' Servo ranges (by servo ID, 0..17, as angle [deg])
  Dim Integer srv_r_deg(1, SRV_N-1)
  Dim Integer srv_da_deg(SRV_N-1)
  Data -45, +45,  -90, +90,  -90, +50
  Data -45, +45,  -90, +90,  -90, +50
  Data -45, +45,  -90, +90,  -90, +50
  Data -45, +45,  -90, +90,  -90, +50
  Data -45, +45,  -90, +90,  -90, +50
  Data -45, +45,  -90, +90,  -90, +50
  Read srv_r_deg()
  For j=0 To SRV_N-1
    srv_da_deg(j) = srv_r_deg(1,j) -srv_r_deg(0,j)
  Next

  ' Variables for smooth servo movements
  ' (Times are in [ms]; positions as raw values)
  Dim Float srv_pCurr(SRV_N-1), srv_tMoveEnd, srv_dtLastMove
  Dim Float srv_pLastTrg(SRV_N-1)
  Dim Integer srv_speed(SRV_N-1)
 'Dim Integer srv_cbTick

  ' Populate servo list and initialize servos
  Dim ST_srv(SRV_N -1) As STServoT
  For j=0 To SRV_N -1 : ST_srv(j).ID = j +1 : Next
  R_initServos

  ' Connect to client
 'COM_open

  ' Posture data
  ' `state(postureID, step, i0, nSteps, last_t_ms)`
  Dim Float pst_state(3)
  Dim Integer pst_n(2, 1)
  Data 0,4, 4,8, 12,2
  Read pst_n()
  Dim Float pst_data(11, 12)
  Data -1, 0, 0, 0
  Read pst_state()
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
  ' #3
  Data 1000,   0,    0,    0,    0, 48,    0,    0,    0,    0,    0, 160
  Data   50,   0,    0,    0,    0, 48,    0,    0,    0,    0,    0, 160
  Read pst_data()
End Sub


Sub R_Shutdown
  ' Shutdown hardware
  Print "Shutting down ..."
  SetTick 0,0,1
 'Pin(PIN_LED) = 0
 'SetPin PIN_LED, Off
 'PWM 1, Off
 'BNO055_close
 'R_RGB_LED 0, 0,0,0
 'R_RGB_LED 1, 0,0,0
  R_servosOff
  ST_close
 'COM_close
  Print "| Done."
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R_Power _on
  ' Powers the robot up if `_on` is true, otherwise goes into resting
  Local integer n = 0
  If _on And R_running = 1 Then
    ' Startup sequence ...
    Print "Powering up ..."

    ' Reset input and gait generator
    R_resetGait
    R_resetInput
    R_resetGaitGen
    Pause 500

    ' Set input parameters to default
    R_inputBody BODY_Y_OFFS_DEFAULT, LEG_LIFT_DEFAULT
    R_inputWalk 0,0,0, DELAY_SPEED_DEFAULT
    R_inputToResting

    ' Turn gait generator on
    R_switchGaitGen 1
    R_running = 2

    ' Start thread that monitors servos
    Thread Start THR_SERVO SIZE 16 LOCALS 42, R__taskServoState

   'R_RGB_LED RGB_I_PULSE, ,,, 1
    Print "| Done"
    Exit Sub
  EndIf

  If Not(_on) And R_running = 2 Then
    ' Powering down sequence ...
    Print "Powering down ";

    ' Set input parameters to resting and wait servos to settle
    R_inputToResting
    Do
      R_spinGaitGen
      Print ".";
      Pause 200
      Inc n, Choice(R__areFeetDown(), 1, 0)
    Loop Until n > 10
    Print

    ' Wait for servo monitoring thread to end
    R_running = 1
    Thread Wait THR_SERVO

    ' Turn gate generator and servos off
     R_switchGaitGen 0
    Pause 500
    R_servosOff

   'R_RGB_LED RGB_I_PULSE, ,,, 1
    Print "| Done"
    Exit Sub
  EndIf
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R__timing t_start, _rep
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
    If ggn_nExec > 0 Then
      m = ggn_dtExec(0) /ggn_nExec
      r0 = ggn_dtExec(1) : r1 = ggn_dtExec(2)
      _print_timing "Exec", m, 0, ggn_nExec, r0, r1, "ms"
    EndIf
    If ggn_nMove > 0 Then
      m = ggn_dtMove(0) /ggn_nMove
      r0 = ggn_dtMove(1) : r1 = ggn_dtMove(2)
      _print_timing "Move", m, 0, ggn_nMove, r0, r1, "ms"
    EndIf
  EndIf
End Sub

' ---------------------------------------------------------------------------
Sub R__calcLegPos ac, br, xyz()
  ' Calculate leg positions relative to body
  Local Integer i
  Math Set 0, xyz()
  For i=0 To LEG_N-1
    xyz(i,0) = +Cos(i*Rad(ac)) *br ' new
    xyz(i,2) = -Sin(i*Rad(ac)) *br
  Next
End Sub

Sub R__calcFootPos af, at, ac, xyz()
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
Sub R_updatePosture
  ' Start, update, or finish posture
  If R_showingOff = 0 Then Exit Sub
  If pst_state(2) = 0 Then
    ' Posture sequence has ended
    R_showingOff = 0
    pst_state(0) = 0 ' posture ID
    Print "| Posture done."
    Exit Sub
  EndIf
  Local Integer i = pst_state(1), t = pst_state(3)
  Local Float v(11)
  If t = 0 Or Timer > t Then
    ' Perform next step ...
    ' dt_ms, bo_y, tl_x, tl_z, tr_y, lh, bp_x, bp_z, br_x, br_y, br_z, ds
    Print "step=";i
    Math Slice pst_data(), ,i, v()
    R_inputBody v(1), v(5)
    R_inputPosition v(6), v(7), v(8), v(9), v(10)
    R_inputWalk v(2), v(3), v(4), v(11)
    Inc pst_state(1), 1
    Inc pst_state(2), -1
    pst_state(3) = Timer +pst_data(0,i)
  EndIf
End Sub

' ===========================================================================
' Communication w/ client
' ---------------------------------------------------------------------------
' ...

' ===========================================================================
' Status data via UDP
' ---------------------------------------------------------------------------
Sub R__sendServoPosUDP
  Local String s$ = "SRVP" +Str$(Int(Timer))
  Local Integer j
  For j=0 To SRV_N -1 : Cat s$, "," +Str$(Int(ggn_srvPos(j))) : Next
  Cat s$, "," +Str$(Int(ggn_dtMov))
  WEB UDP Send UDP_IP$, UDP_PORT, s$
End Sub


Sub R__sendServoPowUDP
  Local String s$ = "SRVS" +Str$(Int(Timer))
  Local Integer j
  For j=0 To SRV_N -1
    Cat s$, "," +Str$(Int(ST_srv(j).U_V *10)) +"," +Str$(Int(ST_srv(j).I_mA))
    Cat s$, "," +Str$(Int(ST_srv(j).T_deg))
  Next
  WEB UDP Send UDP_IP$, UDP_PORT, s$
End Sub

' ===========================================================================
' Walk engine
' ---------------------------------------------------------------------------
Sub R_resetGaitGen
  ' Reset gait generator (ggn)
  Static Integer first = 1
  If first Then
    ' Allocate variables
    first = 0
    Dim Integer ggn_isOnPrev, ggn_state, ggn_nextState, ggn_feetDown
    Dim Integer ggn_lastErr, ggn_IKErr
    Dim Float ggn_dtMov, ggn_dtPrevMov, ggn_dtNextMov, ggn_dtLastCalc
    Dim Float ggn_tWaitUntil, ggn_dtLastSpin, ggn_dtMoveLate
    Dim Float ggn_tMoveStart
    Dim Float ggn_xyzLeg(LEG_N-1, 2), ggn_xyzFoot(LEG_N-1, 2)
    Dim Float ggn_legAng(LEG_N-1, 2), ggn_srvAng(LEG_N-1, 2)
    Dim Float ggn_srvPos(SRV_N-1)
    Dim Float ggn_dtMove(2), ggn_dtExec(2)
    Dim Integer ggn_nExec = 0, ggn_nMove = 0
  EndIf
  ' Reset GGN control parameters
  ' (all times are in [ms])
  ggn_isOnPrev   = 0         ' Previous state of GGN on/off switch
  ggn_state      = GGN_IDLE  ' Current and next state of GGN
  ggn_nextState  = ggn_state
  ggn_dtMov      = 0         ' Durations [ms] ...
  ggn_dtPrevMov  = 0
  ggn_dtNextMov  = 0
  ggn_dtLastCalc = 0
  ggn_dtLastSpin = 0
  ggn_dtMoveLate = 0
  ggn_tWaitUntil = 0         ' Wait until this time
  ggn_tMoveStart = 0         ' Time when move last was started
  ggn_feetDown   = 1
  ggn_lastErr    = ERR_OK
  ggn_IKErr      = 0
  Math Set 0, ggn_dtMove()
  Math Set 0, ggn_dtExec()

  ' Reset input parameters
  R_resetInput

  ' Current leg (`ggn_xyzLeg`) and foot (`ggn_xyzFoot`) positions
  Math Scale FEET_INIT_XYZ(), 1, ggn_xyzLeg()
  Math Set 0, ggn_xyzFoot()

  ' Current leg angles (`ggn_legAng`, from IK), converted into servo
  ' angles (`ggn_srvAng`) and timing (`ggn_srvPos`)
  Math Set 0, ggn_legAng()
  Math Set 0, ggn_srvAng()
  Math Set 0, ggn_srvPos()
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R_switchGaitGen state%
  ' Start (`state% = 1`) or stop gait generator
  in_doEmergStop = 0
  in_isOn = state% <> 0
  ggn_state = Choice(in_isOn, GGN_COMPUTE, GGN_STAND_BY)
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R_spinGaitGen
  ' Keeps everything running; needs to be called frequencly
  Local Float t = Timer, _t
  If ggn_state = GGN_MOVING Then
    ' Still executing move
    If ggn_tWaitUntil > 0 And t >= ggn_tWaitUntil Then
      ' Trigger execution of next move
      If DEBUG And DEB_MOV Then R__moveCheck srv_pLastTrg(), 1
      ggn_state = GGN_DO_SERVOS
      ggn_tWaitUntil = 0
    EndIf
  ElseIf ggn_state = GGN_DO_SERVOS Then
    ' Previous move is finished, now commit next move
    _t = Timer
    R__executeMove
    _update_timing Timer -_t, ggn_dtExec(), ggn_nExec
  ElseIf ggn_state = GGN_COMPUTE Then
    ' Calculate next move and set timer for move execution
    _t = Timer
    R__computeMove
    _update_timing Timer -_t, ggn_dtMove(), ggn_nMove
  EndIf
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R__computeMove
  ' Compute next move
  Local Float xyz1(2), xyz2(2), xyz3(2)
  Local Integer iL
  Local Float t1, t2, _t = Timer, dt

  ' Initialize
  If DEBUG And DEB_VERB Then Print "R__computeMove["
 'R_LED 1
 'R_RGB_LED 1, 10,0,0
  t1 = Timer
  ggn_lastErr = ERR_OK
  ggn_IKErr = 0

  ' Update input parameters (e.g., blending) and move legs to their
  ' initial positions
  R_inputUpdate
  Math Scale FEET_INIT_XYZ(), 1, ggn_xyzLeg()

  ' Calculate update of gate sequence
  g_isInMot = R__isGaitInMotion(1)
  R_generateGaitSeq

  ' Do IK for all legs
  '  ggn_xyzLeg(LEG_N-1,2)  (lgxyz)
  '  in_xyzBody_v(2)        (boxyz)
  '  in_xyzBodyRot_v(2)     (brxyz)
  '  g_xyz(LEG_N-1,2)       (gaxyz)
  '  COX_OFF_XYZ(LEG_N-1,2) (coxyz)
  '_t = Timer
  For iL=0 To LEG_N-1
    ' Target foot positions `xyz1()`
    xyz1(0) = -ggn_xyzLeg(iL,0) +in_xyzBody_v(0) +g_xyz(iL,0)
    xyz1(1) =  ggn_xyzLeg(iL,1) +in_xyzBody_v(1) +g_xyz(iL,1)
    xyz1(2) =  ggn_xyzLeg(iL,2) +in_xyzBody_v(2) +g_xyz(iL,2)

    ' Rotation matrix (body) `xyz2()`
    R__bodyIK iL, xyz1(), xyz2()

    xyz3(0) =  ggn_xyzLeg(iL,0) -in_xyzBody_v(0) +xyz2(0) -g_xyz(iL,0)
    xyz3(1) =  ggn_xyzLeg(iL,1) +in_xyzBody_v(1) -xyz2(1) +g_xyz(iL,1)
    xyz3(2) =  ggn_xyzLeg(iL,2) +in_xyzBody_v(2) -xyz2(2) +g_xyz(iL,2)
    Math Insert ggn_xyzFoot(), iL,, xyz3()
    R__legIK iL, xyz3()
  Next

  ' Check and report IK errors
  If ggn_IKErr > 0 Then
    If DEBUG And DEB_IK Then Print "ggn_IKErr=";ggn_IKErr
  EndIf

  ' Drive servos, if GGN is on
  If in_isOn Then
    ' Calculate time the next move will take
    If R__isGaitInMotion(2) Then
      ggn_dtNextMov = g_nomSpeed
      Inc ggn_dtNextMov, in_delayInput_v*2 +in_delaySpeed_v
    Else
      ' Movement speed if not walking
      ggn_dtNextMov = 200 +in_delaySpeed_v
    EndIf
    t2 = Timer
    ggn_dtLastCalc = t2 -t1

    ' Send new leg positions to the servo manager
    If (ggn_tMoveStart = 0) Or ((ggn_tMoveStart +ggn_dtMov) < t2) Then
      ' Is first move or next servo update is overdue, in any case execute
      ' the move immediately
      R__executeMove
      ggn_lastErr = ERR_MOVE_OVERDUE
    Else
      ' The last move is not yet finished, we need to wait ...
      ' (for this the timer is used, so that other sections of the main
      '  loop get processing time)
      ggn_state = GGN_MOVING
      ggn_nextState = GGN_DO_SERVOS
      dt = (ggn_dtNextMov -ggn_dtLastCalc) *SRV_SMOOTH_F
      ggn_tWaitUntil = Timer +MAX(dt, 1)
    EndIf
  Else
    ' Turn GGN off
    If Not(R__areFeetDown()) Then
      ggn_dtMov = 600
      R__executeMove()
    EndIf
  EndIf
 'R_LED 0
 'R_RGB_LED 1, 0,0,0
  If DEBUG And DEB_VERB Then _t = Timer -_t : Print "# ";Str$(_t,3,1);"ms]"
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R__bodyIK iL%, xyzIn(), xyzOut()
  ' Calculates IK of the body for leg `iL%`, with foot position(`xyzIn(2)`).
  ' Uses `COX_OFF_XYZ(iL%,2)`, `g_rotY(iL%)`, and `in_xyzBodyRot_v(2)`
  ' -> `xyzOut(2)`
  Local Float d(2), w(2)
  Local Float rx, ry, rz, sx, sy, sz, cx, cy, cz

  ' Calculate total offset between center of body and foot
  d(0) = -COX_OFF_XYZ(iL%,0) +xyzIn(0)
  d(1) =  COX_OFF_XYZ(iL%,1) +xyzIn(1)
  d(2) =  COX_OFF_XYZ(iL%,2) +xyzIn(2)

  ' Calculate sin and cos for each rotation
  rx = Rad(in_xyzBodyRot_v(0))
  ry = Rad(in_xyzBodyRot_v(1) +g_rotY(iL%))
  rz = Rad(in_xyzBodyRot_v(2))
  sx = Sin(rx) : sy = Sin(ry) : sz = Sin(rz)
  cx = Cos(rx) : cy = Cos(ry) : cz = Cos(rz)

  ' Calculate rotation matrix (`xyzOut(2)`)
  w(0) = d(0)*cy*cz -d(2)*cz*sy +xyzIn(1)*sz
  w(1) = d(0)*sy*sx -d(0)*cy*cx*sz +d(2)*cy*sx +d(2)*cx*sy*sz +xyzIn(1)*cz*cx
  w(2) = d(0)*cx*sy +d(0)*cy*sz*sx +d(2)*cy*cx -d(2)*sy*sz*sx -xyzIn(1)*cz*sx
  Math C_Sub d(), w(), xyzOut()
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R__legIK iL%, xyzIn()
  ' Calculates the angles of coxa, femur and tibia (`ggn_legAng(LEG_N-1,2)`)
  ' for the given foot position (`xyzIn(2)`) of leg (`iL%`).
  ' All intermediate angles are in radians.
  ' -> ggn_legAng(iL%, )
  Local Float dCF, aCx, IKSW, IKA1, IKA2, v, w, a, b

  ' Calculate coxa angle
  ' (w/ `dCF` the length between coxa and foot; make sure that angle is
  '  between +/- 180)
  dCF = Sqr(xyzIn(0)^2 +xyzIn(2)^2)
  aCx = Atan2(xyzIn(2), xyzIn(0))
  a = Deg(aCx) +COX_OFF_ANG(iL%)
  ggn_legAng(iL%,COX) = Choice(Abs(a) > 180, a-Sgn(a)*360, a)

  ' Solving `IKA1`, `IKA2` and `IKSW`
  ' w/ `IKA1` the angle between SW line and the ground in radians
  '    `IKSW` the distance between femur axis and tars
  '    `IKA2` the angle between the line S>W with respect to femur
  b = dCF -COX_LEN
  IKSW = Sqr(xyzIn(1)^2 +b^2)
  IKA1 = Atan2(b, xyzIn(1))
  v = FEM2TIB2_DIF +IKSW^2
  w = v/(FEM_2LEN *IKSW)
  If w < -1 Or w > 1 Then Inc ggn_IKErr, 10 : w = Sgn(w) : EndIf
  IKA2 = ACos(w)

  ' Calculate femur and tibia angles
  ggn_legAng(iL%,FEM) = -Deg(IKA1 +IKA2) +90
  w = v /FEMTIB_2LEN
  If w < -1 Or w > 1 Then Inc ggn_IKErr, 1 : w = Sgn(w) : EndIf
  ggn_legAng(iL%,TIB) = TIB_CORR_ANG -Deg(ACos(w))
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R__executeMove
  ' Executes the move based on leg angles (`ggn_legAng(LEG_N-1, 2)`)
  ' and updates the GGN status and timing parameters
  ' Timing: R_Angle2Pos ~ 1.7 ms @ 315 MHz
  Local Float t, _t = Timer
  Static Float tmp_srvAng(LEG_N-1, 2)
  If DEBUG And DEB_VERB Then Print "R__executeMove["

  ' Convert leg angles to servo angles and then to positions (in [ms])
  Math C_MULT ggn_legAng(), srv_ang_f(), ggn_srvAng()
  Math Scale ggn_srvAng(), SRV_OVERSHOOT_F, tmp_srvAng()
  R_Angles2Pos tmp_srvAng(), ggn_srvPos()
  If DEBUG And DEB_SRV Then
    Print "---Servos---"
    _log_mat_f   "#  srvA=", ggn_srvAng(), 4, 0
    _log_mat_f   "# srvAx=", tmp_srvAng(), 4, 0
    _log_array_f "#  srvP=", ggn_srvPos(), 5
  EndIf

  ' Send target positions to servos
  ' (duration of move `ggn_dtMov`)
  R__moveAllServos ggn_srvPos(), ggn_dtMov, SRV_GET_POS_EVERY_MOVE

  ' Keep track of timing
  t = Timer
  ggn_dtMoveLate = t -ggn_tMoveStart -ggn_dtPrevMov
  ggn_tMoveStart = t
  ggn_dtPrevMov = ggn_dtMov
  ggn_dtMov = ggn_dtNextMov
  ggn_state = GGN_COMPUTE

  ' If Webmite and UDP is selected, send target servo position info
 'Local Float tt = Timer
  If USE_UDP Then
    R__sendServoPosUDP
    R__sendServoPowUDP
  EndIf
 'tt = Timer -tt : Print tt

  If Not(DEBUG And DEB_VERB) Then Exit Sub
  Print "# _dtMoveLate=";ggn_dtMoveLate;" dtPrevMov=";ggn_dtPrevMov
  _t = Timer -_t : Print "# ";Str$(_t,3,1);"ms]"
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Function R__areFeetDown()
  ' Check if all feet are down
  ' (consider body position)
  Local Float v(LEG_N-1, 2), w(LEG_N-1, 2), u(LEG_N-1)
  Math Set 0, w()
  Math Set in_xyzBody_v(0), u()
  Math Insert w(), ,0, u()
  Math Set in_xyzBody_v(1), u()
  Math Insert w(), ,1, u()
  Math Set in_xyzBody_v(2), u()
  Math Insert w(), ,2, u()
  Math C_Sub ggn_xyzFoot(), FEET_INIT_XYZ(), v()
  Math C_Sub v(), w(), v()
  R__areFeetDown = Abs(Math(SUM v())) <= LEGS_DOWN_DEAD_Z
End Function

Function R__isGaitInMotion(zFactor)
  ' Returns True if one of the travel lengths are outside the range
  ' considered as the dead zone, that means basically in motion
  Local Integer res
  res = Abs(in_x_zTravL_v(0)) > TRAVEL_DEAD_Z
  res = res Or (Abs(in_x_zTravL_v(2)) > TRAVEL_DEAD_Z)
  R__isGaitInMotion = res Or (Abs(in_travRotY_v *zFactor) > TRAVEL_DEAD_Z)
End Function

' ===========================================================================
' Input-related routines
' ---------------------------------------------------------------------------
Sub R_resetInput
  ' Define input control variables
  Static Integer first = 1
  ResetIn: Restore ResetIn
  If first Then
    ' Allocate variables
    first = 0
    Dim Integer in_isOn
    Dim Integer in_doEmergStop

    ' Each parameter is described in addition by an array, with:
    ' (target_value, value_inc, n_steps_to_target, min, max)
    ' Note: The first 3 parameters are used for value "blending".
    Dim Float in_bodyYOffs_v, in_bodyYOffs(4)
    Dim Float in_bodyYShft_v, in_bodyYShft(4)
    Dim Float in_x_zTravL_v(2), in_x_zTravL(4,2)
    Dim Float in_travRotY_v, in_travRotY(4)
    Dim Float in_legLiftH_v, in_legLiftH(4)
    Dim Float in_xyzBody_v(2), in_xyzBody(4,2)
    Dim Float in_xyzBodyRot_v(2), in_xyzBodyRot(4,2)
    Dim Float in_delaySpeed_v, in_delaySpeed(4)
    Dim Integer in_delayInput_v, in_delayInput(4)
  EndIf
  ' Status
  in_isOn = 0
  in_doEmergStop = 0

  ' Body offset (0=down, 35=default up) and y-shift
  in_bodyYOffs_v = 0
  Data 0, 0, 0, BODY_Y_OFFS_MIN, BODY_Y_OFFS_MAX
  Read in_bodyYOffs()
  in_bodyYShft_v = g_bodyYOffs
  Data 0, 0, 0, -BODY_Y_SHFT_LIM, BODY_Y_SHFT_LIM
  Read in_bodyYShft()

  ' Current travel length (x,z), rotation (y), and height
  Math Set 0, in_x_zTravL_v()
  Data 0, 0, 0, -TRAVEL_X_Z_LIM(0), TRAVEL_X_Z_LIM(0)
  Data 0, 0, 0, -TRAVEL_X_Z_LIM(1), TRAVEL_X_Z_LIM(1)
  Data 0, 0, 0, -TRAVEL_X_Z_LIM(2), TRAVEL_X_Z_LIM(2)
  Read in_x_zTravL()
  in_travRotY_v = 0
  Data 0, 0, 0, -TRAV_ROT_Y_LIM, TRAV_ROT_Y_LIM
  Read in_travRotY()
  in_legLiftH_v = g_legLiftHDef
  Data 0, 0, 0, LEG_LIFT_MIN, LEG_LIFT_MAX
  Read in_legLiftH()

  ' Global input for body position (xyzBodyPos[1] is calculated),
  ' pitch (x), rotation (y), and roll (z)
  Math Set 0, in_xyzBody_v()
  Data 0, 0, 0, -BODY_X_Z_POS_LIM(0), BODY_X_Z_POS_LIM(0)
  Data 0, 0, 0, -BODY_X_Z_POS_LIM(1), BODY_X_Z_POS_LIM(1)
  Data 0, 0, 0, -BODY_X_Z_POS_LIM(2), BODY_X_Z_POS_LIM(2)
  Read in_xyzBody()
  Math Set 0, in_xyzBodyRot_v()
  Data 0, 0, 0, -BODY_XYZ_ROT_LIM(0), BODY_XYZ_ROT_LIM(0)
  Data 0, 0, 0, -BODY_XYZ_ROT_LIM(1), BODY_XYZ_ROT_LIM(1)
  Data 0, 0, 0, -BODY_XYZ_ROT_LIM(2), BODY_XYZ_ROT_LIM(2)
  Read in_xyzBodyRot()

  ' Movement speed via adjustible delay [ms] and input-depdent delay
  in_delaySpeed_v = DELAY_SPEED_DEFAULT
  Data 0, 0, 0, 0, DELAY_SPEED_MAX
  Read in_delaySpeed()
  in_delayInput_v = 0
  Data 0, 0, 0, DELAY_INPUT_MIN, DELAY_INPUT_MAX
  Read in_delayInput()
End Sub


Sub R_inputToResting
  ' Quickly sets input to resting
  R_inputBody 0, LEG_LIFT_DEFAULT
  R_inputPosition 0,0, 0,0,0
  R_inputWalk 0,0,0, DELAY_SPEED_DEFAULT
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R_inputUpdate
  ' Some input parameters are ramped slowly to their target values; this
  ' is done my frequently calling this routine
  ' TODO: Blending
  ' ...
  in_xyzBody_v(1) = MAX(in_bodyYOffs_v +in_bodyYShft_v, 0)
  If Not(DEBUG And DEB_INP) Then Exit Sub
End Sub

Sub R_inputLog
  ' Log the current input data
  Print "in_bodyYOffs =";Str$(in_bodyYOffs_v)
  Print "in_bodyYShft =";Str$(in_bodyYShft_v)
  Print "in_x_zTravL  =";Str$(in_x_zTravL_v(0));",";Str$(in_x_zTravL_v(2))
  Print "in_travRotY  =";Str$(in_travRotY_v)
  Print "in_legLiftH  =";Str$(in_legLiftH_v)
  Print "in_xyzBody   =";Str$(in_xyzBody_v(0));",";Str$(in_xyzBody_v(1));
  Print ","Str$(in_xyzBody_v(2))
  Print "in_xyzBodyRot=";Str$(in_xyzBodyRot_v(0));",";Str$(in_xyzBodyRot_v(1));
  Print ",";Str$(in_xyzBodyRot_v(2))
  Print "in_delaySpeed=";Str$(in_delaySpeed_v)
  Print "in_delayInput=";Str$(in_delayInput_v)
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R_inputBody bo_y, lh
  ' Change body-related parameters
  '   bo_y := bodyYOffs; 0=down, 35=default up
  '   lh   := legLiftH; current travel height
  ' TODO: Blending
  in_bodyYOffs_v = MIN(MAX(bo_y, in_bodyYOffs(3)), in_bodyYOffs(4))
  in_legLiftH_v = MIN(MAX(lh, in_legLiftH(3)), in_legLiftH(4))
  If Not(DEBUG And DEB_INP) Then Exit Sub
  Print "R_inputBody| ";
  Print "bo_y=";in_bodyYOffs_v;" lh=";in_legLiftH_v
End Sub

Sub R_inputPosition ps_x, ps_z, pr_x, pr_y, pr_z
  ' Change position-related parameters
  '   ps_x, ps_z       := relative body position in the plane
  '   pr_x, pr_y, pr_z := rotation around x,y,z axes
  in_xyzBody_v(0) = MIN(MAX(ps_x, in_xyzBody(3,0)), in_xyzBody(4,0))
  in_xyzBody_v(2) = MIN(MAX(ps_z, in_xyzBody(3,2)), in_xyzBody(4,2))
  in_xyzBodyRot_v(0) = MIN(MAX(pr_x, in_xyzBodyRot(3,0)), in_xyzBodyRot(4,0))
  in_xyzBodyRot_v(1) = MIN(MAX(pr_y, in_xyzBodyRot(3,1)), in_xyzBodyRot(4,1))
  in_xyzBodyRot_v(2) = MIN(MAX(pr_z, in_xyzBodyRot(3,2)), in_xyzBodyRot(4,2))
  If Not(DEBUG And DEB_INP) Then Exit Sub
  Print "R_inputBody| ";
  Print "ps_x,z=";in_xyzBody_v(0);",";in_xyzBody_v(2);" ";
  Print "pr_x,y,z=";in_xyzbodyRot_v(0);",";in_xyzbodyRot_v(1)",";
  Print in_xyzbodyRot_v(2)
End Sub

Sub R_inputWalk tl_x, tl_z, tr_y, ds
  ' Change walking-related parameters
  '   tl_x, tl_z := x_zTravL; current travel length X,Z
  '   tr_y       := travRotY; current travel rotation Y
  '   ds         : delaySpeed; adjustible delay [ms]
  ' TODO: Blending
  in_doEmergStop = 0
  in_x_zTravL_v(0) = MIN(MAX(tl_x, in_x_zTravL(3,0)), in_x_zTravL(4,0))
  in_x_zTravL_v(2) = MIN(MAX(tl_z, in_x_zTravL(3,2)), in_x_zTravL(4,2))
  in_travRotY_v = MIN(MAX(tr_y, in_travRotY(3)), in_travRotY(4))
  in_delaySpeed_v = MIN(MAX(ds, in_delaySpeed(3)), in_delaySpeed(4))
  If Not(DEBUG And DEB_INP) Then Exit Sub
  Print "R_inputWalk| ";
  Print "tl_x_z=";in_x_zTravL_v(0);",";in_x_zTravL_v(2);" ";
  Print "tr_y=";in_travRotY_v;" ds=";in_delaySpeed_v
End Sub

' ===========================================================================
' Gait-related routines
' ---------------------------------------------------------------------------
Sub R_resetGait
  ' Define gait
  Static Integer first = 1
  resetG: Restore resetG
  If first Then
    first = 0
    Dim Integer g_iSt, g_iLegIn, g_isInMot, g_isLastLeg
    Dim Integer g_nSt, g_isHalfLiftH, g_TLDivFact, g_nPosLift
    Dim Float g_legLiftHDef, g_bodyYOffs, g_nomSpeed
    Dim Float g_xyz(LEG_N-1, 2)
    Dim Float g_legNr(LEG_N-1), g_rotY(LEG_N-1)
  EndIf
  ' Control variables
  g_iSt         = 1  ' Index of current gait step
  g_iLegIn      = 0  ' Input number of the leg
  g_isInMot     = 0  ' 1=gait is in motion
  g_isLastLeg   = 0  ' 1=current leg is last leg of sequence

  ' Relative x,y,z positions and y rotations
  Math Set 0, g_xyz()
  Math Set 0, g_rotY()

  ' Gait-specific
  g_nSt         = 8  ' Number of steps in gait
  g_legLiftHDef = 65 ' Default travel height (50)
  g_bodyYOffs   = 10
  g_isHalfLiftH = 1  ' Outer positions of lifted half height
  g_TLDivFact   = 4  ' n steps w/ leg on the floor (walking)
  g_nPosLift    = 3  ' n positions single leg is lifted
  g_nomSpeed    = 70 ' Nominal speed of the gait
  Data 5,1,5, 1,5,1  ' Initial leg positions
  Read g_legNr()
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R_generateGaitSeq
  ' Generate the gait sequence for all legs
  ' Uses `g_xxx`  - gait-related variables
  '      `in_xxx` - input parameters (movement)
  Local Integer iL, lNr, res1, res2, iS, nL, j
  Local Float x, y, z, yr, lh
  Local Integer stopped

  ' If gait is not in motion, reset travel parameters and gait sequence
  stopped = Not(g_isInMot) And R__areFeetDown()
  If stopped  Then
    Math Set 0, in_x_zTravL_v()
    in_travRotY_v = 0
    g_iSt = 1
  EndIf
  iS = g_iSt
  nL = g_nPosLift

  ' Proceed with gait ...
  For iL=0 To LEG_N-1
    x = g_xyz(iL,0)
    y = g_xyz(iL,1)
    z = g_xyz(iL,2)
    yr = g_rotY(iL)
    lNr = g_legNr(iL)

    ' Leg middle up position
    res1 = g_isInMot And (nL=1 Or nL=3) And iS=lNr
    res2 = Not(g_isInMot) And (iS=lNr)
    res2 = res2 And ((Abs(x)>2) Or (Abs(z)>2) Or (Abs(yr)>2))
    If res1 Or res2 Then
      ' Up ...
      g_xyz(iL,0) = 0
      g_xyz(iL,1) = -in_legLiftH_v
      g_xyz(iL,2) = 0
      g_rotY(iL)  = 0
    Else
      ' Optional half heigth rear
      res1 = (nL=2 And iS=lNr) Or (nL=3 And ((iS=lNr-1) Or (iS=lNr+g_nSt-1)))
      If g_isInMot And res1 Then
        lh = in_legLiftH_v
        g_xyz(iL,0) = -in_x_zTravL_v(0) /2
        g_xyz(iL,1) = Choice(g_isHalfLiftH, -lh /2, -lh)
        g_xyz(iL,2) = -in_x_zTravL_v(2) /2
        g_rotY(iL)  = -in_travRotY_v /2
      Else
        ' Optional half heigth front
        If g_isInMot And nL>=2 And ((iS=lNr+1) Or (iS=lNr-(g_nSt-1))) Then
          lh = in_legLiftH_v
          g_xyz(iL,0) = in_x_zTravL_v(0) /2
          g_xyz(iL,1) = Choice(g_isHalfLiftH, -lh /2, -lh)
          g_xyz(iL,2) = in_x_zTravL_v(2) /2
          g_rotY(iL)  = in_travRotY_v /2
        Else
          ' Leg front down position
          If (iS=(lNr+nL) Or iS=(lNr-(g_nSt-nL))) And y<0 Then
            g_xyz(iL,0) = in_x_zTravL_v(0) /2
            g_xyz(iL,1) = 0
            g_xyz(iL,2) = in_x_zTravL_v(2) /2
            g_rotY(iL)  = in_travRotY_v /2
          Else
            ' Move body forward
            g_xyz(iL,0) = x -in_x_zTravL_v(0) /g_TLDivFact
            g_xyz(iL,1) = 0
            g_xyz(iL,2) = z -in_x_zTravL_v(2) /g_TLDivFact
            Inc g_rotY(iL), -in_travRotY_v /g_TLDivFact
          EndIf
        EndIf
      EndIf
    EndIf
  Next
  If Not(stopped) Then
    ' Advance to the next step
    Inc g_iSt, 1
    If g_iSt > g_nSt Then g_iSt = 1
  EndIf

  ' Exit, if debug info is not requested
  If Not(DEBUG And DEB_GAIT) Then Exit Sub
  Print "g_iSt =";g_iSt
  For j=0 To LEG_N-1
    Print "  iLeg=";g_legNr(j);" xyz=";Str$(g_xyz(j,0),3,1);",";
    Print Str$(g_xyz(j,1),3,1);",";Str$(g_xyz(j,2),3,1);" ";
    Print "yrot=";Str$(g_rotY(j),3,1)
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
Sub R_initServos
  ' Checks status of servos and initialises them, if needed
  Local Integer j, id, nOk = 0

  ' Open COM port and make sure all servos are off
  Print "Initialize servos ..."
  ST_open PIN_ST_RX, PIN_ST_TX, SRV_PORT$, SRV_FILE_NUM
  R_servosOff

  ' Check if all servos respond
  For j=0 To SRV_N -1
    id = ST_srv(j).ID
    If ST_ping(id) Then
      ' Servo responded, so list its properties
      ST_setSpeed id, 150
      R_getServoState ST_srv(j), &H1F
      R_logServoState ST_srv(j), 1, j=0, "| "
      Inc nOk, 1
    ElseIf id = 0 Then
      Print "Invalid ID"
    Else
      Print "No response (";ST_lastError;")"
    EndIf
  Next
  If nOk < SRV_N Then Print "| ERROR: ";SRV_N -nOk;" servo(s) failed"
  Print "| Done."
End Sub

Sub R_Angles2Pos a_deg(), p()
  ' Converts servo positions from angle (in degree) to position (0 .. 4095)
  ' with 2048 == 0 deg.
  ' Note that is `a_deg(iLeg, COX|FEM|TIB)`
  Local Integer i, j, k
  Local Float a
  For i=0 To LEG_N-1
    For j=0 To 2
      k = leg_srv(j,i) -1
      a = MIN(srv_r_deg(1,k), MAX(srv_r_deg(0,k), a_deg(i,j)))
      p(k) = a /360 *ST_RES +SRV_ZERO_DEG_POS
    Next
  Next
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R__moveAllServos p(), dur_ms%, read_pos_first%
  ' Move all `SRV_N` servos to positions `p()` such that they arrive at
  ' their targets at the same time (after `dur_ms%` elapsed).
  ' If `dur_ms%` =  0, it it is set to a minimum of 1000 ms.
  ' If `read_pos_first%`, current positions are read from the servos and
  ' `srv_pCurr()` is updated before moving.
  Local Float _t = Timer
  If DEBUG And DEB_SRV Then Print "# R__moveAllServos["
  Static String params$ = Chr$(ST_ADDR_ACC) +Chr$(7), d$ Length 8
  Static Integer i, id, _p(SRV_N-1), acc% = SRV_ACC
  Static Float dp(SRV_N-1)
  Local Float dt_move

  ' Inactivate timer interrupt
 'SetTick 0,0,1
 'srv_cbTick = 0

  ' Read positions from servos, if requested
  If read_pos_first% Then R_getAllServoPos srv_pCurr()
  If DEBUG And DEB_SRV Then
    _log_array_f "# pCurr=", srv_pCurr(), 5, 0
    _log_array_f "# pTarg=", p(), 5, 0
    Print "#   dur=";Str$(dur_ms%, 4,1);" ms"
  EndIf

  ' If target position is current position then exit
  Math C_Sub p(), srv_pCurr(), dp()
  Math Power dp(), 2, dp()
  Math Power dp(), 0.5, dp()
  If Math(Sum dp()) < 1 Then Exit Sub

  ' Prepare one timed move
  Math Scale p(), 1, _p()
  Math Clamp _p(), 0, ST_RES -1, _p()
  Math Scale _p(), 1, srv_pCurr()
  srv_pLastTrg() = srv_pCurr()
  dt_move = Choice(dur_ms% = 0, 1000, dur_ms%)

  ' Calculate speed of each servo
  Math Scale dp(), 1000/dt_move, srv_speed()
  Math Clamp srv_speed(), 0, ST_MAX_SPEED, srv_speed()U

  ' Assemble command for moving to position `_p()`. If `no_steps%` is true,
  ' it is the end position of the move, otherwise the first step
  params$ = Chr$(ST_ADDR_ACC) +Chr$(7)
  For i=0 To SRV_N-1
    d$ = Chr$(ST_srv(i).ID) +Chr$(acc% And &HFF)
    Cat d$, Chr$(_p(i) And &HFF) +Chr$((_p(i) >> 8) And &HFF)
    Cat d$, Chr$(Int(dt_move) And &HFF) +Chr$((Int(dt_move) >> 8) And &HFF)
    Cat d$, Chr$(srv_speed(i) And &HFF) +Chr$((srv_speed(i) >> 8) And &HFF)
    Cat params$, d$
  Next
  Thread Lock LCK_ST_ACCESS
  ST_sendPacket ST_BROADCAST_ID, ST_INST_SYNC_WRITE, params$
  Thread Unlock LCK_ST_ACCESS
  srv_tMoveEnd = Timer +dt_move

  ' Start interrupt routine
 'SetTick SRV_TICK_RATE_MS, R__cbServo, 1
  If DEBUG And DEB_SRV Then _t = Timer -_t : Print "# ";Str$(_t,3,1);"ms]"
End Sub


Sub R__moveCheck pTrg(), inDeg%
  ' Log results of last move (precision, timing)
  Local Float dp(SRV_N -1)
  R_getAllServoPos srv_pCurr(), SRV_GET_POS_TOUT_MS, 18
  Math Scale pTrg(), 1, dp()
  Math C_Sub dp(), srv_pCurr(), dp()
  If inDeg% Then
    Math Scale dp(), 1/ST_RES *360, dp()
    _log_array_f "# dPos  ["+Chr$(176)+"] =", dp(), 4, 0
  Else
    _log_array_f "# dPos  [-] =", dp(), 5, 0
  EndIf
  Print "# dtMov [ms]=";Str$(srv_dtLastMove,3,1)
End Sub


Function R_waitForServos(t_end_ms, timeout_ms%) As Integer
  ' Waits until `t_end_ms` (the time when the current move is expected to
  ' finish, then checks all servos to confirm they actually stopped moving.
  ' If any are still moving (or not responding), keeps polling until
  ' `timeout_ms%` has elapsed. Returns 1 if all servos are confirmed stopped
  '  in time and 0 on timeout.
  Local Integer i, tRem
  R_waitForServos = 0

  ' Wait until the move is expected to be finished
  tRem = t_end_ms -Timer
  If tRem > 0 Then Pause tRem

  ' Confirm with each servo that it has actually stopped
  Thread Lock LCK_ST_ACCESS
  For i=0 To SRV_N -1
    ST_waitForStop ST_srv(i).ID, MAX(timeout_ms% -(Timer -t_end_ms), 0)
    If ST_isMoving(ST_srv(i).ID) = 1 Then Exit Function
    If Timer -t_end_ms > timeout_ms% Then Exit Function
  Next
  Thread Unlock LCK_ST_ACCESS
  R_waitForServos = 1
End Function

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R_servosOff
  ' Switch all servos off
  Local Integer j
  For j=0 To SRV_N -1 : ST_stopServo ST_srv(j).ID : Next
  Print "All servos stopped."
End Sub

' ---------------------------------------------------------------------------
' Thread that monitors the servos
' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R__taskServoState
  ' Get temperature and voltage of on servo every 5th round (=every 45 s)
  ' otherwise get current of 3 servos per call (=each every 0.3 s)
  Static Integer iCount, iUT = 1, doUT, iI = 1, nIGrp = 3, j
  Do
    ' Request lock for servo access and get selected servo states
    doUT = Not(iCount Mod 5)
    Thread Lock LCK_ST_ACCESS
    If doUT Then
      ST_getUIT iUT, &H5, ST_srv(iUT-1).U_V,, ST_srv(iUT-1).T_deg
    Else
      For j=0 To nIGrp -1 : ST_getUIT iI+j, &H2,, ST_srv(iI+j-1).I_mA : Next
    EndIf
    Thread Unlock LCK_ST_ACCESS

    ' Forward servo counters
    If doUT Then
      If iUT = SRV_N Then iUT = 1 Else Inc iUT
    Else
      Inc iI, nIGrp : If iI > SRV_N Then iI = 1
    EndIf
    Inc iCount
    Pause THR_SERVO_WAIT_MS
  Loop While R_running = 2
End Sub

' ---------------------------------------------------------------------------
' Routines to retrieve servo parameters and change them
' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R_getServoState _srv As STServoT, state%
  ' Update servo struct `_srv` by reading the servo's registers.
  ' Bit pattern in `state%` defines what gets updated
  Local String d$ Length 8
  Local Integer id = _srv.ID, raw, corr

  If state% And SRV_STATE_POS Then
    raw = ST_getPos(id)
    If raw < 0 Then
      _srv.pos_raw = -1
      _srv.pos_deg = -1
    Else
      _srv.pos_raw = raw
      _srv.pos_deg = raw /ST_RES *360
    EndIf
    If state% < &H02 Then Exit Sub
  EndIf
  If state% And SRV_STATE_CONF Then
    d$ = ST_readReg$(id, ST_ADDR_MIN_ANGLE_L, 2)
    _srv.lim_raw(0) = Peek(Var d$, 1) Or (Peek(Var d$, 2) << 8)
    d$ = ST_readReg$(id, ST_ADDR_MAX_ANGLE_L, 2)
    _srv.lim_raw(1) = Peek(Var d$, 1) Or (Peek(Var d$, 2) << 8)
    d$ = ST_readReg$(id, ST_ADDR_OFS_L, 2)
    raw = Peek(Var d$, 1) Or (Peek(Var d$, 2) << 8)
    corr = raw And &H7FF
    If raw And &H800 Then corr = -corr
    _srv.posOffs = corr
    d$ = ST_readReg$(id, ST_ADDR_ACC, 1)
    _srv.accel = Peek(Var d$, 1)
    d$ = ST_readReg$(id, ST_ADDR_GOAL_SPEED_L, 2)
    _srv.speed = Peek(Var d$, 1) Or (Peek(Var d$, 2) << 8)
    If state% < &H04 Then Exit Sub
  EndIf
  If state% And SRV_STATE_LOAD Then
    _srv.load_raw = ST_getLoad(id)
    If state% < &H08 Then Exit Sub
  EndIf
  If state% And SRV_STATE_POWR Then
    _srv.U_V = ST_getVoltage(id)
    _srv.I_mA = ST_getCurrent(id)
      If state% < &H10 Then Exit Sub
  EndIf
  If state% And SRV_STATE_TEMP Then
    _srv.T_deg = ST_getTemp(id)
  EndIf
End Sub


Sub R_logServoState _srv As STServoT, _all%, firstLn%, pre$, _inv%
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
Sub R_getAllServoPos pCurr(), tout_ms%, first_n%
  ' Reads PRESENT_POSITION_L/H for all servos using one SYNC_READ broadcast
  ' request; each servo answers with its own normal status packet. Updates
  ' `pCurr()` with positions (0 .. 4095, or -1 if the servo did not respond).
  ' `ST_lastOk` is set to the number of servos read o.k.;
  ' `ST_lastError` is set to the number that failed (0 if all succeeded).
  Local Float _t = Timer
  If DEBUG And DEB_VERB Then Print "# R_getAllServoPos["
  Static String params$ Length 20
  Local String pkt$ Length 8
  Local Integer i, _p(SRV_N -1), ok = 0, id
  Local Integer _n = Choice(first_n% = 0, SRV_N, first_n%)
  Local Integer _tout = Choice(tout_ms% > 0, tout_ms%, ST_TIMEOUT_MS)
  If (Len(params$) = 0) Or (_n < SRV_N) Then
    params$ = Chr$(ST_ADDR_PRESENT_POS_L) +Chr$(2)
    For i=1 To _n : Cat params$, Chr$(i) : Next
  EndIf
  Math Set -1, _p()

  ' Request the position from all servos via broadcast
  ST_sendPacket ST_BROADCAST_ID, ST_INST_SYNC_READ, params$
  For i=0 To _n -1
    pkt$ = ST_rxPacket$(_tout)
    If Len(pkt$) = 0 Then Exit For
    id = Peek(Var pkt$, 1)
    If Peek(Var pkt$, 3) = 0 Then
      ' No error, store position value
      _p(id -1) = Peek(Var pkt$, 4) Or (Peek(Var pkt$, 5) << 8)
      Inc ok, 1
    EndIf
    ST_srv(id -1).pos_raw = _p(id -1)
  Next
  ST_lastOk = ok
  ST_lastError = SRV_N -ok
  Math Scale _p(), 1, pCurr()
  If DEBUG And DEB_VERB Then _t = Timer -_t : Print "# ";Str$(_t,3,1);"ms]"
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub R_servoCalibHelper
  ' Offers a simple interface to interact with the servos
  Local Integer id = 1, v, p, zoff, lmin, lmax, j, t, nSrv = SRV_N
  Local String s$
  Do
    Print Chr$(27) +"[2J" +Chr$(27) +"[H";
    For j=0 To nSrv -1
      R_logServoState ST_srv(j), 1, j=0, "", j+1=id
    Next
    Print
    Print "`S`     change servo ID"
    Print "`C`     center (goto 2047)"
    Print "`P`     get position"
    Print "`M`     move to a new position"
    Print "`+`,`-` increase/decrease position by 100"
    Print "`Z`     change zero offset"
    Print "'L`     change angle limits"
    Print "'U`     update all"
    Print "Exit with ESC"
    Do : s$ = UCASE$(Inkey$) : Loop Until Len(s$) > 0
    Select Case s$
      Case "S"
        Print "New ID (1..";SRV_N;")"
        Input v
        id = MIN(SRV_N, MAX(1, v))
        R_getServoState ST_srv(id -1), SRV_STATE_POS

      Case "C"
        Print "Centering ..."
        ST_setPos id, 2047, 1
        Pause 1000
        R_getServoState ST_srv(id -1), SRV_STATE_POS

      Case "P"
        R_getServoState ST_srv(id -1), SRV_STATE_POS

      Case "M"
        Print "New position (0..4095)";
        Input v
        v = MIN(ST_RES -1, MAX(0, v))
        ST_setPos id, v, 1
        R_getServoState ST_srv(id -1), SRV_STATE_POS

      Case "+","-"
        p = ST_srv(id -1).pos_raw
        p = MIN(ST_RES -1, MAX(0, Choice(s$ = "+", p +100, p -100)))
        ST_setPos id, p, 1
        R_getServoState ST_srv(id -1), SRV_STATE_POS

      Case "Z"
        Print "New zero offset (0=off, +/-2047)";
        Input zoff
        zoff = MIN(2047, MAX(-2027, zoff))
        ST_setZeroCorrect id, zoff
        R_getServoState ST_srv(id -1), SRV_STATE_POS Or SRV_STATE_CONF

      Case "L"
        Print "New minimum limit (0..4095)";
        Input lmin
        lmin = MIN(ST_RES -1, MAX(0, lmin))
        Print "New maximum limit (0..4095)";
        Input lmax
        lmax = MIN(ST_RES -1, MAX(0, lmax))
        ST_setAngleLimits id, lmin, lmax
        R_getServoState ST_srv(id -1), SRV_STATE_POS Or SRV_STATE_CONF

      Case "U"
        For j=0 To nSrv -1
          R_getServoState ST_srv(id -1), &HFF
        Next
    End Select
    Pause 100
  Loop Until Asc(LEFT$(s$, 1)) = 27
End Sub

' =========================================================================
' ST3215 servo library
' -------------------------------------------------------------------------
' Moved to `lib_st3215.bas`

' ===========================================================================
' General helpers
' ---------------------------------------------------------------------------
Sub _log_mat_f s$, p(), wdth%, dec%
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

Sub _log_array_f s$, p(), wdth%, dec%
  Local Integer i, k = 0, n = Choice(wdth% = 0, 5, wdth%)
  Local Integer ni = Bound(p(), 1) +1
  Print s$;
  For i=0 To ni -1
    Print Str$(p(i), n, dec%);" "; : Inc k, 1
    If (i +1) Mod 9 = 0 And k < ni Then Print "\n\r";Space$(Len(s$));
  Next
  Print
End Sub

Sub _log_array_i s$, p%(), wdth%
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

' ---------------------------------------------------------------------------
