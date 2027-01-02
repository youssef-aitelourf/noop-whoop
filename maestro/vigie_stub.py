#!/usr/bin/env python3
"""The smallest Vigie for the flows: GET /api/v1/days answers with made-up days computed "now".

vigie_stub.py <port>
The days are the synthetic fixture of NoopCore's tests (written by NoopCore itself), moved so that the
last one is today. Nothing here is real data. A request without a Bearer token gets 401, like Vigie.
GET /pause/<seconds> answers after that time: Maestro has no pause of its own (github_wait.py).
"""
import datetime
import http.server
import json
import pathlib
import re
import sys
import time
import urllib.parse

FIXTURE = pathlib.Path(__file__).parent.parent / "Packages/NoopCore/Tests/NoopCoreTests/Fixtures/days.json"
STAMP = re.compile(r"^(\d{4}-\d{2}-\d{2})T")
DATE = re.compile(r"\d{4}-\d{2}-\d{2}")


def moved(value, days, key=""):
    """The same day, `days` later: dates, times, Unix seconds and the ids made of a date."""
    if isinstance(value, dict):
        return {k: moved(v, days, k) for k, v in value.items()}
    if isinstance(value, list):
        return [moved(v, days, key) for v in value]
    if isinstance(value, str):
        return DATE.sub(lambda m: (datetime.date.fromisoformat(m.group()) + datetime.timedelta(days=days)).isoformat(), value)
    if isinstance(value, int) and not isinstance(value, bool):
        if key in ("startUnix", "endUnix"):
            return value + days * 86400
        if key in ("id", "cycleId", "cycle_id") and 19000101 <= value <= 29991231:
            day = datetime.date(value // 10000, value // 100 % 100, value % 100) + datetime.timedelta(days=days)
            return int(day.strftime("%Y%m%d"))
    return value


def days_until(today):
    fixture = json.loads(FIXTURE.read_text())
    last = datetime.date.fromisoformat(fixture[-1]["date"])
    return moved(fixture, (today - last).days)


class Vigie(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        url = urllib.parse.urlsplit(self.path)
        if pause := re.fullmatch(r"/pause/(\d{1,2})", url.path):
            time.sleep(int(pause[1]))
            return self.answer(200, {})
        if url.path != "/api/v1/days":
            return self.answer(404, {"detail": "Not Found"})
        if not (self.headers.get("Authorization") or "").startswith("Bearer ") or len(self.headers["Authorization"]) < 8:
            return self.answer(401, {"detail": "Session terminée."})
        query = urllib.parse.parse_qs(url.query)
        first, last = query.get("from", [""])[0], query.get("to", [""])[0]
        days = [d for d in days_until(datetime.date.today()) if first <= d["date"] <= last]
        # Whole seconds, cut down, as the real Vigie writes them: the app allows for it.
        now = datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z")
        self.answer(200, {"days": days, "computed_at": now, "algo_version": "stub", "stale": False})

    def answer(self, status, body):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, format, *args):
        # The request and its status only, never what was answered.
        sys.stderr.write("%s %s\n" % (datetime.datetime.now().isoformat(timespec="milliseconds"), format % args))


if __name__ == "__main__":
    http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), Vigie).serve_forever()
