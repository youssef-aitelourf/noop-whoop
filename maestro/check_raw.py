#!/usr/bin/env python3
"""check_raw.py <raw folder of the test server>: the made-up packets arrived whole, and nothing else was lost."""
import pathlib
import sys

from raw_packets import HEAVY, MEMORY
from read_raw import NOTE, frames, load, write_app_files

folder = pathlib.Path(sys.argv[1])
ordered, damaged = load([folder])
packets = [packet for _, _, packet in frames(ordered)]
problems = []
if damaged:
    problems.append(f"{damaged} damaged files")
if [packet for packet in packets if packet[4] == 0x2F] != MEMORY:
    problems.append("the memory of the strap is not the same")
if [packet for packet in packets if packet[4] == 43] != HEAVY:
    problems.append("the full signal is not the same")
if not any(record.kind == NOTE and b"app-started" in record.payload for record in ordered):
    problems.append("no note of the start of the app")
write_app_files(ordered, folder.parent / "app-files")
for name in ("state.json", "nutrition.json"):
    if not (folder.parent / "app-files" / name).exists():
        problems.append(f"no copy of {name}")
print("; ".join(problems) or "raw data: same bytes on the server")
sys.exit(1 if problems else 0)
