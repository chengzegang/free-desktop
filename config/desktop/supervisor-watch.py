#!/usr/bin/env python3
"""Fail the container when a required service exits instead of hiding failure."""

from pathlib import Path
import os
import signal
import sys


RUNTIME = Path("/run/free-desktop")
REQUIRED = {"system-bus", "session-bus", "xvfb", "audio", "xfce", "vnc", "novnc", "web-apps"}


def fields(text: str) -> dict[str, str]:
    """Supervisor event headers use space-separated key:value fields."""
    return dict(item.split(":", 1) for item in text.split() if ":" in item)


def main() -> int:
    while True:
        # stdout is the Supervisor event-listener protocol, never a log sink.
        sys.stdout.write("READY\n")
        sys.stdout.flush()
        header_line = sys.stdin.buffer.readline()
        if not header_line:
            return 0
        header = fields(header_line.decode("utf-8"))
        payload = sys.stdin.buffer.read(int(header["len"]))
        event = fields(payload.decode("utf-8"))
        process = event.get("processname", "unknown")
        should_stop = process in REQUIRED and not (RUNTIME / "shutdown").exists()
        if should_stop:
            message = f"Required desktop service {process} stopped ({header.get('eventname')}).\n"
            (RUNTIME / "failure").write_text(message, encoding="utf-8")
            # Suppress the subsequent service exits caused by this shutdown.
            (RUNTIME / "shutdown").touch()
            sys.stderr.write(message)
            sys.stderr.flush()
        sys.stdout.write("RESULT 2\nOK")
        sys.stdout.flush()
        if should_stop:
            os.kill(os.getppid(), signal.SIGTERM)


if __name__ == "__main__":
    raise SystemExit(main())
