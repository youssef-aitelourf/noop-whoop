#!/usr/bin/env python3
"""Checks that shards.txt plays every flow exactly once, then prints the matrix of the GitHub jobs.

shards.py [flows folder] [shards file]
"""
import json
import pathlib
import sys

here = pathlib.Path(__file__).parent
folder = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else here / "flows"
plan = pathlib.Path(sys.argv[2]) if len(sys.argv) > 2 else here / "shards.txt"

flows = sorted(path.stem for path in folder.glob("*.yaml"))
lines = [line.split("#")[0].split() for line in plan.read_text(encoding="utf-8").splitlines()]
shards = [words for words in lines if words]
played = dict.fromkeys(flows, 0)
problems = [] if flows else [f"no flow in {folder}"]
for words in shards:
    for word in words:
        # The same rule as run.sh: a word plays every flow whose name contains it.
        matches = [flow for flow in flows if word in flow]
        if matches != [word]:
            problems.append(f"« {word} » must be the full name of one flow, it plays: {', '.join(matches) or 'nothing'}")
        for flow in matches:
            played[flow] += 1
problems += [f"{flow} is played {count} times, not once" for flow, count in played.items() if count != 1]
if problems:
    sys.exit("\n".join([f"{plan.name} is wrong:", *problems]))
# The job names show the numbers of the flows: "4, 6, 7".
print(json.dumps({"include": [
    {"name": ", ".join(word.split("-")[0] for word in words), "flows": " ".join(words)} for words in shards
]}))
