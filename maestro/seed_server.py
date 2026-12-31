#!/usr/bin/env python3
"""Gives the local test account its profile, its goals, and a full day of meals yesterday."""
import datetime
import json
import sys
import time
import urllib.parse
import urllib.error
import urllib.request
import uuid

base, password = sys.argv[1], sys.argv[2]


def call(method, path, body, token=None):
    headers = {"Content-Type": "application/json"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    request = urllib.request.Request(base + path, json.dumps(body).encode(), headers, method=method)
    try:
        with urllib.request.urlopen(request, timeout=5) as answer:
            return json.loads(answer.read() or "null")
    except urllib.error.HTTPError as error:
        sys.exit(f"{method} {path}: {error.code} {error.read().decode()}")


for attempt in range(60):
    try:
        token = call("POST", "/v1/auth/login", {"email": "test@example.com", "password": password})["token"]
        break
    except OSError:
        if attempt == 59:
            raise
        time.sleep(1)

call("PUT", "/v1/profile", {"height_cm": 175, "birth_date": "1995-06-15", "sex": "unspecified"}, token)
call("PUT", "/v1/goals", {"start_date": datetime.date.today().isoformat(), "protein": 140, "net_carbs": 240, "fat": 70}, token)

# Yesterday, enough foods for the Nutrition page to scroll: its summary then turns into a band (flow 6).
yesterday = datetime.date.today() - datetime.timedelta(days=1)
request = urllib.request.Request(
    base + "/v1/foods/search?" + urllib.parse.urlencode({"q": "banane", "limit": 1}),
    headers={"Authorization": f"Bearer {token}"},
)
with urllib.request.urlopen(request, timeout=5) as answer:
    food = json.loads(answer.read())[0]
for index, meal in enumerate(["breakfast"] * 4 + ["lunch"] * 4 + ["dinner"] * 4):
    call("POST", "/v1/entries", {
        "id": str(uuid.uuid5(uuid.NAMESPACE_URL, f"noop-maestro-{yesterday}-{index}")),
        "date": yesterday.isoformat(),
        "meal": meal,
        "eaten_at": f"{yesterday.isoformat()}T{8 + index:02d}:00:00Z",
        "food_id": food["id"],
        "quantity": 100,
        "portion_label": "g",
        "grams": 100,
    }, token)
