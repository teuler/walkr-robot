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
    python udp_wsl_relay.py [port] [--wsl-distro NAME] [--no-gui] [--stale-s S]

Unless `--no-gui` is given, a window (`servo_status_view.py`, Dear PyGui)
shows the "SRVS" servo status values as live heatmaps; closing it stops
the relay.

Defaults to port 5005 and the `DEFAULT_WSL_DISTRO` below. The WSL2 IP is
looked up automatically (via `wsl.exe`) at startup, since it changes across
reboots.

Note: this does NOT rely on `wsl.exe`'s own "default distro" (`wsl
--status`) -- on a machine with Docker Desktop installed, that default is
often `docker-desktop`, an internal distro without a usable `bash`, which
makes the IP lookup fail with a confusing "execvpe(bash) failed" error.
Always pass an explicit distro name (here, via `DEFAULT_WSL_DISTRO` or
`--wsl-distro`).

Message types (see `hpx_srv.bas`, `R__sendServoPosUDP`/`R__sendServoPowUDP`),
identified by a 4-letter prefix directly followed by the timestamp:
    "SRVP" <t_ms> "," <pos_0> ... "," <pos_17> "," <dt_move_ms>
        servo positions (raw ST3215, 0..4095) and move duration [ms]
    "SRVS" <t_ms> "," <U_0> "," <I_0> "," <T_0> ... "," <U_17> "," <I_17> "," <T_17>
        servo status: voltage [V*10], current [mA] and temperature [deg C]
        per servo; an empty field means "no new value"
Packets with an unknown type or the wrong number of fields are dropped.
"""
import argparse
import socket
import subprocess
import sys
import threading
from datetime import datetime

DEFAULT_WSL_DISTRO = "Ubuntu-26.04"

N_SERVOS = 18

# Message type ID -> (label, expected number of comma-separated fields,
# including the leading timestamp)
MSG_TYPES = {
    "SRVP": ("servo positions", 1 + N_SERVOS + 1),
    "SRVS": ("servo status", 1 + 3 * N_SERVOS),
}


def classify_packet(data: bytes) -> tuple[str | None, str]:
    """Returns (type ID, "") for a valid packet, or (None, reason) if it
    should be dropped.
    """
    try:
        text = data.decode("ascii")
    except UnicodeDecodeError:
        return None, "not ASCII"
    msg_id = text[:4]
    if msg_id not in MSG_TYPES:
        return None, f"unknown type {msg_id!r}"
    _label, n_fields = MSG_TYPES[msg_id]
    fields = text[len(msg_id):].split(",")
    if len(fields) != n_fields:
        return None, f"{msg_id}: {len(fields)} fields, expected {n_fields}"
    return msg_id, ""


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


def relay_loop(listen_sock: socket.socket, forward_sock: socket.socket,
               wsl_ip: str, port: int, status_store=None) -> None:
    """Forwards valid packets to WSL2 forever; "SRVS" packets are also fed
    to `status_store` (if given) for the status window.
    """
    while True:
        try:
            data, addr = listen_sock.recvfrom(4096)
        except OSError:
            # Socket closed on shutdown
            return
        ts = datetime.now().strftime("%H:%M:%S")
        msg_id, reason = classify_packet(data)
        if msg_id is None:
            print(f"[{ts}] {addr[0]}:{addr[1]} -> DROPPED ({reason}): {data[:40]!r}")
            continue
        # Forward first, so the status window can never delay the relay
        forward_sock.sendto(data, (wsl_ip, port))
        if msg_id == "SRVS" and status_store is not None:
            status_store.update_from_packet(data)
        print(f"[{ts}] {addr[0]}:{addr[1]} -> forwarded {msg_id} ({MSG_TYPES[msg_id][0]}, "
              f"{len(data)} bytes) to {wsl_ip}:{port}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("port", nargs="?", type=int, default=5005)
    parser.add_argument("--wsl-distro", default=DEFAULT_WSL_DISTRO, help="WSL distro name")
    parser.add_argument("--no-gui", action="store_true",
                        help="relay only, without the servo status window")
    parser.add_argument("--stale-s", type=float, default=2.0,
                        help="gray out status values not updated for this long [s]")
    args = parser.parse_args()

    wsl_ip = get_wsl_ip(args.wsl_distro)
    print(f"Relaying UDP 0.0.0.0:{args.port} (Windows) -> {wsl_ip}:{args.port} (WSL2)")

    listen_sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    listen_sock.bind(("0.0.0.0", args.port))
    forward_sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)

    try:
        if args.no_gui:
            print("Waiting for packets ... (Ctrl+C to stop)")
            relay_loop(listen_sock, forward_sock, wsl_ip, args.port)
        else:
            from servo_status_view import ServoStatusStore, ServoStatusViewer

            store = ServoStatusStore()
            threading.Thread(
                target=relay_loop,
                args=(listen_sock, forward_sock, wsl_ip, args.port, store),
                daemon=True,
            ).start()
            print("Waiting for packets ... (close the status window to stop)")
            ServoStatusViewer(store, stale_s=args.stale_s).run()
            print("Status window closed, stopped.")
    except KeyboardInterrupt:
        print("\nStopped.")
    finally:
        listen_sock.close()
        forward_sock.close()


if __name__ == "__main__":
    sys.exit(main())
