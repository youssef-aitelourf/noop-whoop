#!/usr/bin/env python3
"""Writes the made-up data the flows start from, into the app's Application Support folder.

Everything here is invented: never put real health data in this public repository.
The dates follow today, the figures never change.
"""
import datetime
import json
import pathlib
import sys
import uuid

from raw_packets import HEAVY, MEMORY, raw_file

folder, server = pathlib.Path(sys.argv[1]), sys.argv[2]
today = datetime.date.today()


def day(ago):
    return (today - datetime.timedelta(days=ago)).isoformat()


def stamp(ago, hour):
    return f"{day(ago)}T{hour:02}:00:00Z"


def at(ago, hour, minute=0):
    """A time on the clock of the Mac, which the simulator shares."""
    moment = datetime.datetime.combine(datetime.date.fromisoformat(day(ago)), datetime.time(hour, minute))
    return moment.astimezone(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def night(ago):
    deep, rem, core = 60 + ago * 7 % 25, 90 + ago * 11 % 20, 250 + ago * 13 % 60
    return {
        "date": day(ago), "asleepMinutes": deep + rem + core, "deepMinutes": deep, "remMinutes": rem,
        "coreMinutes": core, "awakeMinutes": 10 + ago * 3 % 20,
        "asleepAt": at(ago + 1, 23, 10), "wokeAt": at(ago, 7, 10),
        "hrvSdnn": 50 + ago * 5 % 20, "restingHeartRate": 54 + ago * 3 % 7,
    }


def session(ago, sport, minutes):
    return {
        "id": str(uuid.uuid5(uuid.NAMESPACE_URL, f"noop-test-{ago}")).upper(), "date": day(ago),
        "sportId": sport, "start": stamp(ago, 9), "minutes": minutes, "steps": 0,
    }


def points(ago):
    """What the check-in of a past day kept."""
    happened = [("wake", 7, 10, 0), ("session", 10, 40, 3100), ("lunch", 13, 5, 3600), ("end", 22, 10, 8200)]
    return [
        {"moment": m, "happenedAt": at(ago, h, n), "takenAt": at(ago, h, n), "steps": s + ago * 10, "stepGoal": 8000,
         "asleepMinutes": 400, "sessionMinutes": 40, "eatenKcal": 900, "goalKcal": 2150}
        for m, h, n, s in happened
    ]


def fixed_points(ago):
    """And one of the version that had four fixed hours."""
    steps = [1200, 3100, 5600, 8200]
    return [
        {"moment": m, "steps": n, "stepGoal": 8000, "takenAt": stamp(ago, 20)}
        for m, n in zip(["morning", "midday", "afternoon", "evening"], steps)
    ]


state = {
    "mode": "phone", "scenario": "balanced", "aiProvider": "auto", "aiModel": "",
    "whoopRedirectUri": "noop://callback", "journal": {}, "coachMessages": [], "journalEnabled": False,
    "phoneDays": {day(ago): night(ago) for ago in range(120) if ago != 4},
    "stepsByDay": {day(ago): 5000 + ago * 731 % 6000 for ago in range(120)},
    "weights": [{"date": day(ago), "kilograms": round(74 + ago / 70, 1)} for ago in range(112, -1, -7)],
    # Running yesterday, weights before: today starts empty.
    "sessions": [session(8, 45, 50), session(3, 45, 60), session(1, 0, 40)],
    # Today has none: its moments follow from the night.
    "dayPoints": {**{day(ago): points(ago) for ago in range(1, 3)}, **{day(ago): fixed_points(ago) for ago in range(3, 7)}},
    "realDataSince": stamp(130, 8),
}
goal = {"startDate": day(100), "kcal": 2150, "protein": 140, "netCarbs": 240, "fat": 70}
nutrition = {
    "account": {"serverURL": server, "email": "test@example.com"},
    "profile": {"heightCm": 175, "birthDate": "1995-06-15", "sex": "unspecified"},
    "goals": [goal], "days": {}, "setupPostponed": False, "stepsAsked": True,
}

folder.mkdir(parents=True, exist_ok=True)
(folder / "state.json").write_text(json.dumps(state))
(folder / "nutrition.json").write_text(json.dumps(nutrition))
# What the strap sent before the app was killed, not yet in a closed file.
raw = folder / "raw" / "local" / "open"
raw.mkdir(parents=True)
(raw / "strap.raw").write_bytes(raw_file(MEMORY, 1))
(raw / "stream.raw").write_bytes(raw_file(HEAVY, 1_000_000))
