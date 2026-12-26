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

folder, server = pathlib.Path(sys.argv[1]), sys.argv[2]
today = datetime.date.today()


def day(ago):
    return (today - datetime.timedelta(days=ago)).isoformat()


def stamp(ago, hour):
    return f"{day(ago)}T{hour:02}:00:00Z"


def night(ago):
    deep, rem, core = 60 + ago * 7 % 25, 90 + ago * 11 % 20, 250 + ago * 13 % 60
    return {
        "date": day(ago), "asleepMinutes": deep + rem + core, "deepMinutes": deep, "remMinutes": rem,
        "coreMinutes": core, "awakeMinutes": 10 + ago * 3 % 20,
        "hrvSdnn": 50 + ago * 5 % 20, "restingHeartRate": 54 + ago * 3 % 7,
    }


def session(ago, sport, minutes):
    return {
        "id": str(uuid.uuid5(uuid.NAMESPACE_URL, f"noop-test-{ago}")).upper(), "date": day(ago),
        "sportId": sport, "start": stamp(ago, 9), "minutes": minutes, "steps": 0,
    }


def points(ago):
    """What the points of a past day kept: the steps at each moment, and one sentence never asked."""
    steps = [1200, 3100, 5600, 8200]
    moments = ["morning", "midday", "afternoon", "evening"]
    return [{"moment": m, "steps": n + ago * 10, "stepGoal": 8000, "takenAt": stamp(ago, 20)} for m, n in zip(moments, steps)]


state = {
    "mode": "phone", "scenario": "balanced", "aiProvider": "auto", "aiModel": "",
    "whoopRedirectUri": "noop://callback", "journal": {}, "coachMessages": [], "journalEnabled": False,
    "phoneDays": {day(ago): night(ago) for ago in range(120) if ago != 4},
    "stepsByDay": {day(ago): 5000 + ago * 731 % 6000 for ago in range(120)},
    "weights": [{"date": day(ago), "kilograms": round(74 + ago / 70, 1)} for ago in range(112, -1, -7)],
    # Running yesterday, weights before: today starts empty.
    "sessions": [session(8, 45, 50), session(3, 45, 60), session(1, 0, 40)],
    # Yesterday and before; today's morning too, midday was missed.
    "dayPoints": {**{day(ago): points(ago) for ago in range(1, 7)}, day(0): points(0)[:1]},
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
