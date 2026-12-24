Library Load "lib_vl53.bas"

Option Base 0
Option Explicit
Option Escape

Type TToFParams
  dxy As Integer            ' Size of ToF frame
  freq_Hz As Float          ' Ranging frequency in [Hz]
  i_fr As Integer           ' # of current ToF frame
  is_new_data As Integer    ' New frame available
  is_calibrating As Integer ' Calibration in progress
  is_ranging As Integer     ' Ranging
End Type

Dim tof_params As TToFParams


VL53_test 64, 10

Print "Done"
End
