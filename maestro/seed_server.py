#!/usr/bin/env python3
"""Gives the local test account its profile and its goals."""
import datetime
import json
import sys
import time
import urllib.request

base, password = sys.argv[1], sys.argv[2]


def call(method, path, body, token=None):
    headers = {"Content-Type": "application/json"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    request = urllib.request.Request(base + path, json.dumps(body).encode(), headers, method=method)
    with urllib.request.urlopen(request, timeout=5) as answer:
        return json.loads(answer.read() or "null")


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
