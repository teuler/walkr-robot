#!/usr/bin/env python3
"""Minimal UDP receiver for testing wifi_udp_test.bas.

Usage:
    python udp_receiver.py [port]

Defaults to port 5005 (matching TARGET_PORT in wifi_udp_test.bas).
Press Ctrl+C to stop.
"""

import socket
import sys
from datetime import datetime

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 5005

sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
sock.bind(("0.0.0.0", PORT))

print(f"Listening for UDP messages on 0.0.0.0:{PORT} ... (Ctrl+C to stop)")

try:
    while True:
        data, addr = sock.recvfrom(4096)
        ts = datetime.now().strftime("%H:%M:%S")
        print(f"[{ts}] {addr[0]}:{addr[1]} -> {data.decode('utf-8', errors='replace')}")
except KeyboardInterrupt:
    print("\nStopped.")
finally:
    sock.close()
