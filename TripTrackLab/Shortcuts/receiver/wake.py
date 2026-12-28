"""Forced command: no shell interpolation, arguments, credentials or Box access."""
import os
import re
import socket
import sys

SOCKET = "/run/tt-inbox.sock"
KEY = re.compile(r"[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}")


def parse(command):
    if not command.startswith("tt1 ") or not KEY.fullmatch(command[4:]):
        raise ValueError("invalid request")
    return command[4:]


def send(command, endpoint=SOCKET):
    with socket.socket(socket.AF_UNIX) as client:
        client.settimeout(4)
        client.connect(endpoint)
        client.sendall(command.encode("ascii"))
        client.shutdown(socket.SHUT_WR)
        return client.recv(160).decode("ascii").strip()


if __name__ == "__main__":
    try:
        raw = os.environ.get("SSH_ORIGINAL_COMMAND", "")
        parse(raw)
        reply = send(raw)
        if reply not in ("queued", "duplicate", "verified"):
            raise ValueError()
        print(reply)
    except (OSError, ValueError):
        print("not queued")
        sys.exit(1)
