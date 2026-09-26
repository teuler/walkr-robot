#!/usr/bin/env python3
"""
Stand-alone tool to ping, and optionally change ID and/or baud rate of, a
Waveshare ST3215 servo.

Examples:
    python configure_servo.py COM6 3 --current-baud 500000
    python configure_servo.py COM6 1 --new-baud 500000
    python configure_servo.py COM6 1 --new-id 5
    python configure_servo.py COM6 1 --current-baud 500000 --new-id 5 --new-baud 250000
"""

import argparse
import sys
import time

from st3215 import ST3215
from st3215.values import STS_LOCK

BAUD_RATES = [1000000, 500000, 250000, 128000, 115200, 76800, 57600, 38400]

# ChangeId/ChangeBaudrate write to the servo's EEPROM via fire-and-forget
# (TxOnly) transactions - the library only confirms the bytes were sent, not
# that the servo actually applied them. Give it a moment to commit before
# checking.
SETTLE_DELAY_S = 0.1


def reopen(servo, baud):
    servo.portHandler.closePort()
    servo.portHandler.baudrate = baud
    servo.portHandler.openPort()


def drain_input(servo):
    # UnLockEprom/LockEprom/ChangeId/ChangeBaudrate all write via TxOnly,
    # which never reads the servo's own ack reply to a normal (non-broadcast)
    # write. That reply doesn't vanish - it sits in the input buffer and
    # desyncs every subsequent read/ping by one, which reads as garbage or
    # stale data. Call this after any TxOnly write, once its ack(s) have had
    # time to arrive, to discard them before trusting the next read.
    servo.portHandler.ser.reset_input_buffer()


def safe_ping(servo, id_):
    # st3215's PingServo() can raise IndexError if a garbled/truncated reply
    # arrives with a valid ID and checksum but fewer data bytes than
    # expected (e.g. bus noise, or right as a servo's ID is transitioning) -
    # treat that the same as "no response" instead of crashing.
    try:
        return servo.PingServo(id_)
    except IndexError:
        return False


def read_lock(servo, id_):
    data, result, _error = servo.read1ByteTxRx(id_, STS_LOCK)
    if result != 0:
        return None
    return data


def debug_lock(servo, id_):
    print(f"STS_LOCK before UnLockEprom: {read_lock(servo, id_)}")
    status = servo.UnLockEprom(id_)
    print(f"UnLockEprom() write result: {status} (0 = bytes transmitted OK, transport-level only)")
    time.sleep(SETTLE_DELAY_S)
    drain_input(servo)
    print(f"STS_LOCK after UnLockEprom:  {read_lock(servo, id_)}")

    status = servo.LockEprom(id_)
    print(f"LockEprom() write result:   {status} (0 = bytes transmitted OK, transport-level only)")
    time.sleep(SETTLE_DELAY_S)
    drain_input(servo)
    print(f"STS_LOCK after LockEprom:    {read_lock(servo, id_)}")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("port", help="Serial port the servo is connected to (e.g. COM6 or /dev/ttyUSB0)")
    parser.add_argument("id", type=int, help="Current ID of the servo")
    parser.add_argument("--current-baud", type=int, default=1000000, choices=BAUD_RATES,
                         help="Current baud rate of the servo (default: 1000000, the factory default)")
    parser.add_argument("--new-id", type=int, metavar="ID",
                         help="New ID to assign to the servo (0-253)")
    parser.add_argument("--new-baud", type=int, choices=BAUD_RATES, metavar="BAUD",
                         help=f"New baud rate to assign to the servo, one of {BAUD_RATES}")
    parser.add_argument("--debug-lock", action="store_true",
                         help="Diagnose ID/baud change failures: read back the STS_LOCK register "
                              "before and after UnLockEprom()/LockEprom() to see whether the EEPROM "
                              "unlock is actually taking effect, without changing anything else")
    args = parser.parse_args()

    servo = ST3215(args.port)
    reopen(servo, args.current_baud)
    print(f"Opened {args.port} at {args.current_baud} bps")

    if not safe_ping(servo, args.id):
        print(f"Error: servo ID {args.id} did not respond at {args.current_baud} bps", file=sys.stderr)
        sys.exit(1)
    print(f"Servo ID {args.id} responded OK")

    if args.debug_lock:
        debug_lock(servo, args.id)
        servo.portHandler.closePort()
        return

    if args.new_id is None and args.new_baud is None:
        servo.portHandler.closePort()
        return

    current_id = args.id

    if args.new_id is not None:
        old_id = current_id
        status = servo.ChangeId(old_id, args.new_id)
        if status is not None:
            print(f"Error changing ID: {status}", file=sys.stderr)
            sys.exit(1)
        print(f"ID change sent: {old_id} -> {args.new_id}")
        time.sleep(SETTLE_DELAY_S)
        drain_input(servo)
        current_id = args.new_id

        if not safe_ping(servo, current_id):
            # ChangeId only confirms the write was transmitted, not applied -
            # check whether the servo silently stayed at its old ID.
            if safe_ping(servo, old_id):
                print(f"Error: servo still responds at old ID {old_id} - the ID change did not "
                      f"take (EEPROM unlock/write was likely lost)", file=sys.stderr)
            else:
                print(f"Error: servo does not respond at either ID {old_id} or {current_id}", file=sys.stderr)
            sys.exit(1)
        print(f"Verified: servo now responds at ID {current_id}")

    if args.new_baud is not None:
        new_index = BAUD_RATES.index(args.new_baud)
        status = servo.ChangeBaudrate(current_id, new_index)
        if status is not None:
            print(f"Error changing baud rate: {status}", file=sys.stderr)
            sys.exit(1)
        print(f"Baud rate change sent: {args.new_baud} bps (enum index {new_index})")
        time.sleep(SETTLE_DELAY_S)
        reopen(servo, args.new_baud)
        drain_input(servo)

        if not safe_ping(servo, current_id):
            print(f"Error: servo ID {current_id} does not respond at {args.new_baud} bps "
                  f"after the baud change", file=sys.stderr)
            sys.exit(1)
        print(f"Verified: servo ID {current_id} responds at {args.new_baud} bps")

    servo.portHandler.closePort()


if __name__ == "__main__":
    main()
