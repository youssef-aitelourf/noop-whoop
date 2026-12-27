"""Made-up packets of a strap, shared by the seed and by the check. None comes from a person's strap."""
import pathlib
import struct
import sys
import zlib

sys.path.insert(0, str(pathlib.Path(__file__).parent.parent / "server" / "scripts"))
from read_raw import HEADER, MAGIC, MARKER, crc8  # noqa: E402

START = 1_790_000_000


def frame(kind, seq, body):
    inner = bytes([kind, seq]) + body
    length = struct.pack("<H", len(inner) + 4)
    return b"\xaa" + length + bytes([crc8(length)]) + inner + struct.pack("<I", zlib.crc32(inner))


def memory(second):
    """One second of the strap's memory, layout 24: heart rate, two intervals, gravity, raw sensors."""
    data = bytearray(96)
    struct.pack_into("<I", data, 11, START + second)
    data[21], data[22] = 58 + second % 5, 2
    struct.pack_into("<HH", data, 23, 1000 + second, 1010 + second)
    struct.pack_into("<fff", data, 40, 0.0, 0.0, 1.0)
    data[55] = 1
    struct.pack_into("<HHH", data, 68, 5000 + second, 6000 + second, 900)
    return frame(0x2F, 24, bytes(data[6:-4]))


def heavy(second):
    return frame(43, second % 256, bytes((second + index * 7) % 251 for index in range(1918)))


MEMORY = [memory(second) for second in range(60)]
HEAVY = [heavy(second) for second in range(5)]


def raw_file(packets, first_sequence, piece=182):
    """An open file, as the app leaves it when it is killed: whole records, then half of one."""
    content, sequence = bytearray(MAGIC), first_sequence
    for number, packet in enumerate(packets):
        for start in range(0, len(packet), piece):
            part = packet[start:start + piece]
            record = HEADER.pack(MARKER, 1, 5, len(part), sequence, (START + 5000 + number) * 1000) + part
            content += record + struct.pack("<I", zlib.crc32(record))
            sequence += 1
    return bytes(content) + bytes([MARKER, 1, 5, 0, 99])
