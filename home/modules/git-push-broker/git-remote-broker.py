"""Git remote helper for broker::OWNER/REPO, see gitremote-helpers(7)."""

import os
import socket
import sys
import threading


def read_line():
    # Unbuffered, because the bytes after the last line belong to the push.
    line = b""
    while not line.endswith(b"\n"):
        byte = os.read(0, 1)
        if not byte:
            sys.exit(0)
        line += byte
    return line.strip()


def write(data):
    while data:
        data = data[os.write(1, data):]


def upload(broker):
    while data := os.read(0, 1 << 16):
        broker.sendall(data)
    broker.shutdown(socket.SHUT_WR)


def main():
    while (line := read_line()) != b"connect git-receive-pack":
        if line == b"capabilities":
            write(b"connect\n\n")
        else:
            sys.exit("broker:: remotes support only git push")

    broker = socket.socket(socket.AF_UNIX)
    try:
        broker.connect(os.environ["GIT_PUSH_BROKER"])
    except (KeyError, OSError) as e:
        sys.exit(f"cannot reach the push broker: {e}")
    broker.sendall(sys.argv[2].encode() + b"\n")
    write(b"\n")
    threading.Thread(target=upload, args=(broker,), daemon=True).start()
    while data := broker.recv(1 << 16):
        write(data)


main()
