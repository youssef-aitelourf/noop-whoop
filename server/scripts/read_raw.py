#!/usr/bin/env python3
"""Reads raw files back, with nothing but Python: see docs/raw-format.md.

read_raw.py <file or folder>...                      counts what is inside
read_raw.py <file or folder>... --capture out.json   writes the strap's packets for NOOP's `whoop-decode`
read_raw.py <file or folder>... --app-files folder   writes the copies of the app's own files
"""
import argparse
import collections
import dataclasses
import hashlib
import json
import pathlib
import struct
import sys
import zlib

MAGIC = b"NOOPRAW1"
HEADER = struct.Struct("<BBHIQq")
MARKER = 0xA7
RECEIVED, SENT, NOTE, READ, MASKED, APP_FILE = range(1, 7)
KINDS = {RECEIVED: "received", SENT: "sent", NOTE: "note", READ: "read", MASKED: "masked", APP_FILE: "app file"}
MAX_FRAME = 4096


@dataclasses.dataclass(frozen=True)
class Record:
    kind: int
    channel: int
    sequence: int
    phone_ms: int
    payload: bytes


def records(content: bytes) -> list[Record]:
    if not content.startswith(MAGIC):
        raise ValueError("not a raw file")
    found, offset = [], len(MAGIC)
    while offset < len(content):
        marker, kind, channel, length, sequence, phone_ms = HEADER.unpack_from(content, offset)
        end = offset + HEADER.size + length
        if marker != MARKER or zlib.crc32(content[offset:end]) != int.from_bytes(content[end:end + 4], "little"):
            raise ValueError(f"damaged at byte {offset}")
        found.append(Record(kind, channel, sequence, phone_ms, content[offset + HEADER.size:end]))
        offset = end + 4
    return found


def read_file(path: pathlib.Path) -> list[Record]:
    packed = path.read_bytes()
    if hashlib.sha256(packed).hexdigest() != path.stem.rsplit("-", 1)[-1]:
        raise ValueError("does not match the SHA-256 in its name")
    return records(zlib.decompress(packed, wbits=-15))


def crc8(data: bytes) -> int:
    value = 0
    for byte in data:
        value ^= byte
        for _ in range(8):
            value = (value << 1 ^ 0x07 if value & 0x80 else value << 1) & 0xFF
    return value


def frames(ordered: list[Record]) -> list[tuple[int, Record, bytes]]:
    """Puts the pieces of each packet back together: (channel, first piece, packet). Damaged ones are left out."""
    found = []
    waiting: dict[int, tuple[bytearray, Record | None]] = {}
    for record in ordered:
        if record.kind == NOTE and json.loads(record.payload).get("note") in ("connected", "restored", "link-closed"):
            waiting = {}
        if record.kind not in (RECEIVED, MASKED) or not 3 <= record.channel <= 5:
            continue
        buffer, first = waiting.get(record.channel, (bytearray(), None))
        if not buffer:
            first = record
        buffer += record.payload
        while True:
            start = buffer.find(0xAA)
            if start < 0:
                buffer.clear()
                break
            if start:
                del buffer[:start]
                first = record
            if len(buffer) < 4:
                break
            length = int.from_bytes(buffer[1:3], "little")
            if not 7 <= length <= MAX_FRAME or crc8(buffer[1:3]) != buffer[3]:
                del buffer[:1]
                continue
            if len(buffer) < length + 4:
                break
            packet = bytes(buffer[:length + 4])
            is_whole = zlib.crc32(packet[4:length]) == int.from_bytes(packet[length:], "little")
            # Hiding the keys changed the checksum of that one reply.
            is_hello = packet[4] == 0x24 and packet[6] == 35
            if not is_whole and not is_hello:
                del buffer[:1]
                continue
            found.append((record.channel, first, packet))
            del buffer[:length + 4]
            first = record
        waiting[record.channel] = (buffer, first)
    return found


def load(paths: list[pathlib.Path]) -> tuple[list[Record], int]:
    unique, damaged = {}, 0
    for path in paths:
        for file in sorted(path.rglob("*.nraw")) if path.is_dir() else [path]:
            try:
                for record in read_file(file):
                    # The same record can be in two files after a crash.
                    unique[record.sequence, record.phone_ms, record.channel] = record
            except (ValueError, zlib.error, struct.error) as error:
                damaged += 1
                print(f"{file.name}: {error}", file=sys.stderr)
    return sorted(unique.values(), key=lambda record: record.sequence), damaged


def write_app_files(ordered: list[Record], folder: pathlib.Path) -> None:
    folder.mkdir(parents=True, exist_ok=True)
    parts: dict[str, bytearray] = {}
    for record in ordered:
        if record.kind != APP_FILE:
            continue
        line, _, content = record.payload.partition(b"\n")
        about = json.loads(line)
        if about["part"] == 0:
            parts[about["name"]] = bytearray()
        parts.setdefault(about["name"], bytearray()).extend(content)
        if about["part"] == about["parts"] - 1:
            # The last copy of each file wins.
            name = pathlib.PurePath(about["name"]).name
            (folder / name).write_bytes(parts.pop(about["name"]))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("paths", nargs="+", type=pathlib.Path)
    parser.add_argument("--capture", type=pathlib.Path)
    parser.add_argument("--app-files", type=pathlib.Path)
    options = parser.parse_args()
    ordered, damaged = load(options.paths)
    packets = frames(ordered)
    for kind, count in sorted(collections.Counter(record.kind for record in ordered).items()):
        print(f"{KINDS.get(kind, kind)}: {count}")
    for (channel, kind), count in sorted(collections.Counter((c, p[4]) for c, _, p in packets).items()):
        print(f"packets of type {kind} on channel {channel}: {count}")
    if options.capture:
        lines = [
            {"hex": packet.hex(), "char": f"6108000{channel}-8d6d-82b8-614a-1c8cb0f8dcc6", "ts_ms": first.phone_ms}
            for channel, first, packet in packets
        ]
        options.capture.write_text(json.dumps(lines))
    if options.app_files:
        write_app_files(ordered, options.app_files)
    return 1 if damaged else 0


if __name__ == "__main__":
    sys.exit(main())
