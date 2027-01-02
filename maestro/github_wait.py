#!/usr/bin/env python3
"""On GitHub only: makes the flows wait for the tab bar after each launch of the app. Nothing else changes in them.

github_wait.py [maestro folder]
Maestro looks for an element for 17 seconds, and no setting changes that. On GitHub's small Macs iOS can take longer
to tell Maestro that the app is in front, above all while Maestro keeps asking: first a pause without any question,
then up to a minute for the tab bar. An app that does not open still fails, here. Written into the files of the job
and not into the repository, so that a slow start stays a failure on a Mac of one's own.
"""
import os
import pathlib
import sys

WAIT = [
    '- evalScript: ${http.get(VIGIE_URL + "/pause/8")}',  # vigie_stub.py answers after 8 seconds.
    '- extendedWaitUntil: { visible: "Barre d.onglets|Tab bar", timeout: 60000 }',
]


def with_waits(text):
    """The flow with the two steps after each launchApp, which may hold several lines."""
    lines, launching = [], False
    for line in text.splitlines():
        if launching and not line.startswith(" "):
            lines += WAIT
            launching = False
        lines.append(line)
        launching = launching or line.startswith("- launchApp")
    return "\n".join(lines + (WAIT if launching else [])) + "\n"


if __name__ == "__main__":
    if os.environ.get("GITHUB_ACTIONS") != "true":
        sys.exit("only on GitHub: it changes the flow files")
    folder = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else pathlib.Path(__file__).parent
    for flow in sorted([*folder.glob("flows/*.yaml"), *folder.glob("parts/*.yaml")]):
        before = flow.read_text(encoding="utf-8")
        after = with_waits(before)
        launches = sum("launchApp" in line.split("#")[0] for line in before.splitlines())
        if after.count(WAIT[1]) != launches or (flow.parent.name == "flows" and not launches):
            sys.exit(f"{flow.name}: a launchApp is not at the start of a line, the wait cannot be added")
        flow.write_text(after, encoding="utf-8")
        print(f"{flow.name}: {launches}")
