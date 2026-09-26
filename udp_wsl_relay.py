#!/usr/bin/env python3
"""Relays the walkr firmware's UDP move packets from Windows into WSL2.

WSL2 has its own private virtual network; inbound UDP from an external LAN
device (the robot) addressed to the Windows host's LAN IP does not reach a
socket bound inside WSL2 on its own (unlike WSLg's localhost forwarding,
which only covers localhost-directed traffic). This script binds the same
port on Windows that `hpx_srv.bas`'s `UDP_IP$` targets, and forwards every
packet it receives on to `udp_joint_bridge` listening inside WSL2.

Run this on Windows (not inside WSL) alongside `ros2 launch walkr_bringup
walkr_visualize.launch.py` in WSL.

Usage:
    python udp_wsl_relay.py [port] [--wsl-distro NAME]

Defaults to port 5005 and the `DEFAULT_WSL_DISTRO` below. The WSL2 IP is
looked up automatically (via `wsl.exe`) at startup, since it changes across
reboots.

Note: this does NOT rely on `wsl.exe`'s own "default distro" (`wsl
--status`) -- on a machine with Docker Desktop installed, that default is
often `docker-desktop`, an internal distro without a usable `bash`, which
makes the IP lookup fail with a confusing "execvpe(bash) failed" error.
Always pass an explicit distro name (here, via `DEFAULT_WSL_DISTRO` or
`--wsl-distro`).
"""
import argparse
import socket
import subprocess
import sys
from datetime import datetime

DEFAULT_WSL_DISTRO = "Ubuntu-26.04"


def get_wsl_ip(distro: str) -> str:
    cmd = ["wsl.exe", "-d", distro,
           "-e", "bash", "-lc", "ip -4 addr show eth0 | grep -oP '(?<=inet\\s)\\d+(\\.\\d+){3}'"]
    result = subprocess.run(cmd, capture_output=True, text=True, timeout=10)
    ip = result.stdout.strip()
    if not ip:
        raise RuntimeError(
            f"Could not determine WSL2 IP (wsl.exe stdout empty, stderr: {result.stderr!r})"
        )
    return ip


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("port", nargs="?", type=int, default=5005)
    parser.add_argument("--wsl-distro", default=DEFAULT_WSL_DISTRO, help="WSL distro name")
    args = parser.parse_args()

    wsl_ip = get_wsl_ip(args.wsl_distro)
    print(f"Relaying UDP 0.0.0.0:{args.port} (Windows) -> {wsl_ip}:{args.port} (WSL2)")

    listen_sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    listen_sock.bind(("0.0.0.0", args.port))
    forward_sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)

    print("Waiting for packets ... (Ctrl+C to stop)")
    try:
        while True:
            data, addr = listen_sock.recvfrom(4096)
            forward_sock.sendto(data, (wsl_ip, args.port))
            ts = datetime.now().strftime("%H:%M:%S")
            print(f"[{ts}] {addr[0]}:{addr[1]} -> forwarded {len(data)} bytes to {wsl_ip}:{args.port}")
    except KeyboardInterrupt:
        print("\nStopped.")
    finally:
        listen_sock.close()
        forward_sock.close()


if __name__ == "__main__":
    sys.exit(main())
