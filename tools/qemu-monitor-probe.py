#!/usr/bin/env python3
"""Capture QEMU HMP CPU registers, startup table entries, and the active stack."""
from __future__ import annotations

import argparse
import re
import socket
import sys
import time
from pathlib import Path

PROMPT = re.compile(rb"\(qemu\)\s*$")
RIP_RE = re.compile(r"\bRIP=([0-9a-fA-F]{1,16})\b")
RBP_RE = re.compile(r"\bRBP=([0-9a-fA-F]{1,16})\b")
R12_RE = re.compile(r"\bR12=([0-9a-fA-F]{1,16})\b")
R13_RE = re.compile(r"\bR13=([0-9a-fA-F]{1,16})\b")
ADDRESS_VALUE_RE = re.compile(r":\s*(0x[0-9a-fA-F]+)")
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


def parse_register(regex: re.Pattern[str], registers: str) -> int | None:
    match = regex.search(registers)
    return int(match.group(1), 16) if match else None


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--socket", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--duration", type=float, default=90.0)
    parser.add_argument("--interval", type=float, default=0.5)
    parser.add_argument("--connect-timeout", type=float, default=15.0)
    parser.add_argument(
        "--startup-entry-address",
        type=lambda value: int(value, 0),
        default=None,
        help="Address of the startup entry at which the previous QEMU build faulted.",
    )
    parser.add_argument(
        "--startup-entry-cur-address",
        type=lambda value: int(value, 0),
        default=None,
        help="Address of XNU's _startup_entry_cur global for the matching kernel build.",
    )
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
        log.write(f"Socket: {args.socket}\nDuration: {args.duration}s\n")
        if args.startup_entry_cur_address is not None:
            log.write(
                f"_startup_entry_cur address: 0x{args.startup_entry_cur_address:016x}\n"
            )
        log.write("\n=== HMP GREETING ===\n" + recv_prompt(sock, timeout=5.0) + "\n")
        try:
            log.write("=== SELECT CPU 0 ===\n" + command(sock, "cpu 0") + "\n")
        except (BrokenPipeError, ConnectionResetError, OSError) as exc:
            log.write(f"Monitor closed during CPU selection: {exc}\n")
            return 0

        sample = 0
        last_state = None
        startup_pointer_seen = None
        while time.monotonic() < deadline:
            sample += 1
            try:
                registers = command(sock, "info registers")
            except (BrokenPipeError, ConnectionResetError, OSError, socket.timeout) as exc:
                log.write(f"Monitor disconnected: {exc}\n")
                break

            rip = parse_register(RIP_RE, registers)
            rbp = parse_register(RBP_RE, registers)
            r12 = parse_register(R12_RE, registers)
            r13 = parse_register(R13_RE, registers)

            # Include RIP=0 so the original fault state is not silently filtered out.
            if rip is not None and (rip >= KERNEL_BASE or rip == 0):
                state = (rip, rbp, r12, r13)
                if state != last_state:
                    log.write(f"=== SAMPLE {sample} CPU STATE ===\n")
                    log.write(registers + "\n")
                    if r12 is not None and r12 >= KERNEL_BASE:
                        try:
                            entry = command(sock, f"x/6gx 0x{r12:x}")
                            log.write(
                                f"=== STARTUP ENTRY CANDIDATE AT R12 0x{r12:x} ===\n"
                                f"{entry}\n"
                            )
                        except (BrokenPipeError, ConnectionResetError, OSError, socket.timeout) as exc:
                            log.write(f"R12 memory read failed: {exc}\n")

                    if args.startup_entry_address is not None:
                        try:
                            entry = command(sock, f"x/6gx 0x{args.startup_entry_address:x}")
                            log.write(
                                f"=== FIXED STARTUP ENTRY AT 0x{args.startup_entry_address:x} ===\\n"
                                f"{entry}\\n"
                            )
                        except (BrokenPipeError, ConnectionResetError, OSError, socket.timeout) as exc:
                            log.write(f"Fixed startup-entry read failed: {exc}\\n")

                    if args.startup_entry_cur_address is not None:
                        try:
                            current = command(
                                sock, f"x/1gx 0x{args.startup_entry_cur_address:x}"
                            )
                            log.write(
                                "=== _startup_entry_cur GLOBAL ===\n" + current + "\n"
                            )
                            match = ADDRESS_VALUE_RE.search(current)
                            if match:
                                pointer = int(match.group(1), 16)
                                if pointer >= KERNEL_BASE and pointer != startup_pointer_seen:
                                    startup_pointer_seen = pointer
                                    entries = command(sock, f"x/8gx 0x{pointer:x}")
                                    log.write(
                                        f"=== LIVE STARTUP TABLE AT 0x{pointer:x} ===\n"
                                        f"{entries}\n"
                                    )
                        except (BrokenPipeError, ConnectionResetError, OSError, socket.timeout) as exc:
                            log.write(f"Startup-table read failed: {exc}\n")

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
