#!/usr/bin/env python3
"""monitor-serial.py — timestamped UART capture for bench sessions (e.g. #26).

Reads lines from a serial port, prints each prefixed with the wall-clock time,
emits a heartbeat after a silence threshold, and tees everything to a log file.
Auto-reconnects when the port disappears (the tag's USB endpoint vanishes
during a hang), so a single session can span the failure + recovery cycle.

Usage:
  scripts/firmware/monitor-serial.py /dev/cu.usbmodem11101
  scripts/firmware/monitor-serial.py /dev/cu.usbmodem11101 --silent-after 60
  scripts/firmware/monitor-serial.py /dev/cu.usbmodem11101 --log /tmp/my-bench.log

Requires: pyserial. Install via `pip install pyserial` or `pip3 install pyserial`.
"""

import argparse
import datetime
import sys
import time

try:
    import serial
except ImportError:
    sys.stderr.write("error: pyserial not installed. `pip install pyserial`\n")
    sys.exit(127)


def stamp() -> str:
    return datetime.datetime.now().strftime("%H:%M:%S")


def iso() -> str:
    return datetime.datetime.now().strftime("%Y%m%dT%H%M%S")


def emit(streams, text: str) -> None:
    line = f"[{stamp()}] {text}"
    if not line.endswith("\n"):
        line += "\n"
    for s in streams:
        s.write(line)
        s.flush()


def main() -> int:
    ap = argparse.ArgumentParser(
        description="Timestamped serial monitor with silence heartbeat + auto-reconnect.",
    )
    ap.add_argument("port", help="serial device, e.g. /dev/cu.usbmodem11101")
    ap.add_argument("--baud", type=int, default=115200)
    ap.add_argument(
        "--silent-after",
        type=float,
        default=30.0,
        help="emit heartbeat after N seconds of no lines (default 30)",
    )
    ap.add_argument(
        "--log",
        default=None,
        help="tee output here (default /tmp/issue26-bench-<UTC-ts>.log)",
    )
    ap.add_argument(
        "--no-reconnect",
        action="store_true",
        help="exit on disconnect instead of waiting for the port to reappear",
    )
    args = ap.parse_args()

    log_path = args.log or f"/tmp/issue26-bench-{iso()}.log"
    try:
        log_f = open(log_path, "w", buffering=1)
    except OSError as e:
        sys.stderr.write(f"error: cannot open log {log_path}: {e}\n")
        return 1

    streams = [sys.stdout, log_f]
    emit(streams, f"[monitor] port={args.port} baud={args.baud} log={log_path}")
    emit(
        streams,
        f"[monitor] silent-after={args.silent_after:g}s "
        f"reconnect={'no' if args.no_reconnect else 'yes'}",
    )

    while True:
        try:
            ser = serial.Serial(args.port, args.baud, timeout=1)
        except (serial.SerialException, OSError) as e:
            if args.no_reconnect:
                emit(streams, f"[monitor] open failed: {e}")
                return 2
            emit(streams, f"[monitor] open failed ({e}); retrying in 2s")
            time.sleep(2)
            continue

        emit(streams, f"[monitor] opened {args.port}")
        last_line_t = time.time()
        try:
            while True:
                try:
                    raw = ser.readline()
                except (serial.SerialException, OSError) as e:
                    emit(streams, f"[disconnect: {e}]")
                    break
                if raw:
                    text = raw.decode("utf-8", "replace").rstrip("\r\n")
                    emit(streams, text)
                    last_line_t = time.time()
                elif time.time() - last_line_t > args.silent_after:
                    emit(streams, f"[silent for {args.silent_after:g}s]")
                    last_line_t = time.time()
        except KeyboardInterrupt:
            emit(streams, "[monitor] interrupted by user")
            try:
                ser.close()
            except Exception:
                pass
            return 0
        finally:
            try:
                ser.close()
            except Exception:
                pass

        if args.no_reconnect:
            return 0
        emit(streams, "[monitor] reconnecting in 1s")
        time.sleep(1)


if __name__ == "__main__":
    sys.exit(main())
