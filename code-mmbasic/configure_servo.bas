' configure_servo.bas
' -------------------
' Stand-alone tool to ping, and optionally change ID and/or baud rate of, a
' Waveshare ST3215 servo. MMBasic port of `python-st3215/configure_servo.py`,
' built entirely on the public `ST.*` API of `lib_st3215.bas` (no changes to
' that library).
'
' Wiring: connect the servo bus to COM1 (tx=GP0, rx=GP1), matching
' `lib_st3215.bas`'s expectations.
'
' Usage: edit the CONFIGURATION block below, then run.
'
' Copyright (c) 2026 Thomas Euler
' MIT Licence
'
' ---------------------------------------------------------------------------
Library Load "lib_st3215.bas"

Option Base 0
Option Explicit
Option Default Float

' ===========================================================================
' CONFIGURATION -- edit these, then run
' ---------------------------------------------------------------------------
Const CFG.ID              = 1        ' Current ID of the servo
Const CFG.CURRENT_BAUD    = 1000000  ' Current baud rate (factory default)
Const CFG.NEW_ID          = 0        ' New ID to assign, or 0 = no change
Const CFG.NEW_BAUD        = 0        ' New baud rate to assign, or 0 = no change
Const CFG.DEBUG_LOCK      = 0        ' 1 = run the EEPROM lock diagnostic only

' ===========================================================================
' Register addresses not exported by `lib_st3215.bas` (see values.py:
' STS_ID=5, STS_BAUD_RATE=6)
' ---------------------------------------------------------------------------
Const ADDR_ID              = 5
Const ADDR_BAUD_RATE       = 6

Const SRV_FILE_NUM         = 5
Const SETTLE_DELAY_MS      = 100     ' EEPROM writes are fire-and-forget; give
                                      ' the servo a moment to apply them

Dim Integer BAUD_BPS(7)
Data 1000000, 500000, 250000, 128000, 115200, 76800, 57600, 38400
Read BAUD_BPS()

' ===========================================================================
' Main
' ---------------------------------------------------------------------------
Const PIN_ST_RX = MM.Info(PinNo GP1)
Const PIN_ST_TX = MM.Info(PinNo GP0)
Dim Integer curr_id = CFG.ID

ST.open PIN_ST_RX, PIN_ST_TX, "COM1:" +Str$(CFG.CURRENT_BAUD), SRV_FILE_NUM
Print "Opened COM1 at "; CFG.CURRENT_BAUD; " bps"

If Not(ST.ping(curr_id)) Then
  Print "Error: servo ID "; curr_id; " did not respond at "; CFG.CURRENT_BAUD; " bps"
  ST.close
  End
EndIf
Print "Servo ID "; curr_id; " responded OK"

If CFG.DEBUG_LOCK Then
  _debugLock curr_id
  ST.close
  End
EndIf

If CFG.NEW_ID = 0 And CFG.NEW_BAUD = 0 Then
  ST.close
  End
EndIf

If CFG.NEW_ID <> 0 Then
  curr_id = _changeId(curr_id, CFG.NEW_ID)
  If curr_id = 0 Then ST.close : End
EndIf

If CFG.NEW_BAUD <> 0 Then
  If Not(_changeBaudrate(curr_id, CFG.NEW_BAUD)) Then ST.close : End
EndIf

ST.close
End

' ===========================================================================
' Helper routines
' ---------------------------------------------------------------------------
Sub _unlockEprom id%
  Local Integer res = ST.writeReg(id%, ST.ADDR_LOCK, Chr$(0))
  Pause SETTLE_DELAY_MS
End Sub

Sub _lockEprom id%
  Local Integer res = ST.writeReg(id%, ST.ADDR_LOCK, Chr$(1))
  Pause SETTLE_DELAY_MS
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Sub _debugLock id%
  ' Diagnose ID/baud change failures: read back the STS_LOCK register
  ' before and after unlock/lock to see whether the EEPROM unlock is
  ' actually taking effect, without changing anything else.
  Local String d$
  d$ = ST.readReg$(id%, ST.ADDR_LOCK, 1)
  Print "STS_LOCK before UnLockEprom: "; Choice(Len(d$)>0, Str$(Peek(Var d$,1)), "?")

  _unlockEprom id%
  d$ = ST.readReg$(id%, ST.ADDR_LOCK, 1)
  Print "STS_LOCK after UnLockEprom:  "; Choice(Len(d$)>0, Str$(Peek(Var d$,1)), "?")

  _lockEprom id%
  d$ = ST.readReg$(id%, ST.ADDR_LOCK, 1)
  Print "STS_LOCK after LockEprom:    "; Choice(Len(d$)>0, Str$(Peek(Var d$,1)), "?")
End Sub

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Function _changeId(old_id%, new_id%) As Integer
  ' Returns the servo's new ID on success, or 0 on failure (mirrors
  ' `configure_servo.py`'s ChangeId + verify-by-ping logic). Notes:
  ' - Per the Python `st3215` library this is based on, the EEPROM lock
  '   command after the ID write is addressed to `old_id%`, not `new_id%`;
  '   matched here rather than "corrected", since that's the
  '   known-working sequence.
  ' - Unlike the Python library (which writes the new ID via a
  '   fire-and-forget TxOnly transaction that never waits for a reply),
  '   `ST.writeReg` here waits up to `ST.TIMEOUT_MS` for the servo's ack.
  '   If the servo switches to `new_id%` before that ack is sent/received,
  '   this call may simply time out rather than error immediately; the
  '   settle delay and ping-based verification below make that harmless.
  Local Integer res
  _changeId = 0
  _unlockEprom old_id%
  res = ST.writeReg(old_id%, ADDR_ID, Chr$(new_id% And &HFF))
  Pause SETTLE_DELAY_MS
  _lockEprom old_id%
  Print "ID change sent: "; old_id%; " -> "; new_id%

  If Not(ST.ping(new_id%)) Then
    ' Write only confirms transmission, not that the servo applied it -
    ' check whether it silently stayed at the old ID.
    If ST.ping(old_id%) Then
      Print "Error: servo still responds at old ID "; old_id%;
      Print " - the ID change did not take (EEPROM unlock/write was likely lost)"
    Else
      Print "Error: servo does not respond at either ID "; old_id%; " or "; new_id%
    EndIf
    Exit Function
  EndIf
  Print "Verified: servo now responds at ID "; new_id%
  _changeId = new_id%
End Function

' - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Function _baudToEnum(baud%) As Integer
  ' -1 if `baud%` is not one of the ST3215's supported literal baud rates
  Local Integer i
  _baudToEnum = -1
  For i=0 To 7
    If BAUD_BPS(i) = baud% Then _baudToEnum = i : Exit Function
  Next
End Function

Function _changeBaudrate(id%, new_baud%) As Integer
  ' Returns 1 on success (verified by reopening the port and pinging),
  ' 0 on failure
  Local Integer new_index, res
  _changeBaudrate = 0
  new_index = _baudToEnum(new_baud%)
  If new_index < 0 Then
    Print "Error: unsupported baud rate "; new_baud%
    Exit Function
  EndIf

  _unlockEprom id%
  res = ST.writeReg(id%, ADDR_BAUD_RATE, Chr$(new_index And &HFF))
  Pause SETTLE_DELAY_MS
  _lockEprom id%
  Print "Baud rate change sent: "; new_baud%; " bps (enum index "; new_index; ")"

  Close ST.fnbr
  Open "COM1:" +Str$(new_baud%) As ST.fnbr
  Pause SETTLE_DELAY_MS

  If Not(ST.ping(id%)) Then
    Print "Error: servo ID "; id%; " does not respond at "; new_baud%;
    Print " bps after the baud change"
    Exit Function
  EndIf
  Print "Verified: servo ID "; id%; " responds at "; new_baud%; " bps"
  _changeBaudrate = 1
End Function
