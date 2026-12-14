#!/usr/bin/env python3
"""Capture QEMU HMP CPU registers and the active kernel stack over a Unix socket."""
from __future__ import annotations

import argparse
import re
import socket
import sys
import time
from pathlib import Path

PROMPT = re.compile(rb"\(qemu\)\s*$")
RIP_RE = re.compile(r"\bRIP=([0-9a-fA-F]{8,16})\b")
RBP_RE = re.compile(r"\bRBP=([0-9a-fA-F]{8,16})\b")
KERNEL_BASE = 0xFFFFFF8000000000


def recv_prompt(sock: socket.socket, timeout: float = 2.0) -> str:
    sock.settimeout(timeout)
    data = bytearray()
    last_data = time.monotonic()
    while time.monotonic() - last_data < timeout:
        try:
            chunk = sock.recv(65536)
        except socket.timeout:
            break
        if not chunk:
            break
        data.extend(chunk)
        last_data = time.monotonic()
        if PROMPT.search(data):
            break
    return data.decode("utf-8", errors="replace")


def command(sock: socket.socket, text: str) -> str:
    sock.sendall(text.encode("ascii") + b"\n")
    return recv_prompt(sock)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--socket", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--duration", type=float, default=90.0)
    parser.add_argument("--interval", type=float, default=1.0)
    parser.add_argument("--connect-timeout", type=float, default=15.0)
    args = parser.parse_args()

    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)
    deadline = time.monotonic() + args.duration
    sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    connect_deadline = min(deadline, time.monotonic() + args.connect_timeout)

    while time.monotonic() < connect_deadline:
        try:
            sock.connect(args.socket)
            break
        except (FileNotFoundError, ConnectionRefusedError, socket.timeout):
            time.sleep(0.2)
    else:
        output.write_text("QEMU monitor socket did not become available.\n")
        return 0

    with output.open("w", encoding="utf-8") as log:
        log.write("DebXNU QEMU monitor probe\n")
        log.write(f"Socket: {args.socket}\nDuration: {args.duration}s\n\n")
        log.write("=== HMP GREETING ===\n" + recv_prompt(sock, timeout=5.0) + "\n")
        try:
            log.write("=== SELECT CPU 0 ===\n" + command(sock, "cpu 0") + "\n")
        except (BrokenPipeError, ConnectionResetError, OSError) as exc:
            log.write(f"Monitor closed during CPU selection: {exc}\n")
            return 0

        sample = 0
        last_state = None
        while time.monotonic() < deadline:
            sample += 1
            try:
                registers = command(sock, "info registers")
            except (BrokenPipeError, ConnectionResetError, OSError, socket.timeout) as exc:
                log.write(f"Monitor disconnected: {exc}\n")
                break

            rip_match = RIP_RE.search(registers)
            rbp_match = RBP_RE.search(registers)
            rip = int(rip_match.group(1), 16) if rip_match else None
            rbp = int(rbp_match.group(1), 16) if rbp_match else None
            if rip is not None and rip >= KERNEL_BASE:
                state = (rip, rbp)
                if state != last_state:
                    log.write(f"=== SAMPLE {sample} KERNEL CPU STATE ===\n")
                    log.write(registers + "\n")
                    if rbp is not None and rbp >= KERNEL_BASE:
                        try:
                            stack = command(sock, f"x/16gx 0x{rbp:x}")
                            log.write(f"=== STACK AT RBP 0x{rbp:x} ===\n{stack}\n")
                            match = re.search(
                                r"0x[0-9a-fA-F]+:\s+((?:0x[0-9a-fA-F]+\s*)+)",
                                stack,
                            )
                            if match:
                                values = re.findall(r"0x[0-9a-fA-F]+", match.group(1))
                                if len(values) > 1:
                                    ret = int(values[1], 16)
                                    log.write(
                                        f"Candidate return address [RBP+8]: 0x{ret:016x}\n"
                                    )
                        except (BrokenPipeError, ConnectionResetError, OSError, socket.timeout) as exc:
                            log.write(f"Stack read failed: {exc}\n")
                    log.flush()
                    last_state = state
            time.sleep(max(0.1, args.interval))

    sock.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
