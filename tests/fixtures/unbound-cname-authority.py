#!/usr/bin/env python3
"""Tiny deterministic UDP DNS authority for the Unbound CNAME-chain test."""
import socket
import struct
import sys

port = int(sys.argv[1])
log_path = sys.argv[2]
sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
sock.bind(("127.0.0.1", port))
if len(sys.argv) > 3:
    with open(sys.argv[3], "w", encoding="ascii") as ready:
        ready.write("ready\\n")


def encode_name(name):
    return b"".join(
        bytes([len(label)]) + label.encode("ascii")
        for label in name.rstrip(".").split(".")
    ) + b"\0"


def decode_name(packet, offset):
    labels = []
    while offset < len(packet):
        length = packet[offset]
        offset += 1
        if length == 0:
            break
        if length & 0xC0:
            raise ValueError("compressed question name is not expected")
        labels.append(packet[offset:offset + length].decode("ascii").lower())
        offset += length
    return ".".join(labels) + ".", offset


while True:
    packet, client = sock.recvfrom(2048)
    if len(packet) < 17:
        continue
    try:
        name, end = decode_name(packet, 12)
        qtype, qclass = struct.unpack("!HH", packet[end:end + 4])
        identifier = struct.unpack("!H", packet[:2])[0]
        query_flags = struct.unpack("!H", packet[2:4])[0]
    except (ValueError, UnicodeDecodeError, struct.error):
        continue
    with open(log_path, "a", encoding="ascii") as log:
        log.write(f"{name} {qtype}\n")
    question = packet[12:end + 4]
    answers = b""
    count = 0
    if qclass == 1 and name in ("alias.test.", "safe-alias.test.") and qtype == 1:
        target_name = "blocked.test." if name == "alias.test." else "safe.blocked.test."
        target = encode_name(target_name)
        answers = b"\xc0\x0c" + struct.pack("!HHIH", 5, 1, 60, len(target)) + target
        count = 1
    elif qclass == 1 and name == "probe.test." and qtype == 1:
        address = socket.inet_aton("198.51.100.43")
        answers = b"\xc0\x0c" + struct.pack("!HHIH", 1, 1, 60, len(address)) + address
        count = 1
    elif qclass == 1 and name in ("blocked.test.", "safe.blocked.test.", "child.blocked.test.") and qtype == 1:
        address = socket.inet_aton("198.51.100.42")
        answers = b"\xc0\x0c" + struct.pack("!HHIH", 1, 1, 60, len(address)) + address
        count = 1
    flags = 0x8000 | (query_flags & 0x0100) | 0x0080
    header = struct.pack("!HHHHHH", identifier, flags, 1, count, 0, 0)
    sock.sendto(header + question + answers, client)
