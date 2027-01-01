#!/usr/bin/env python3
"""Made-up strap heart rate for the last three hours, for the flows that need a day computed by the iPhone.

seed_strap.py <the app's Application Support/Noop folder>
Only the table the app reads; it adds the rest itself. Everything here is invented.
"""
import pathlib
import sqlite3
import sys
import time

folder = pathlib.Path(sys.argv[1])
folder.mkdir(parents=True, exist_ok=True)
with sqlite3.connect(folder / "noop.sqlite3") as db:
    db.execute("""CREATE TABLE IF NOT EXISTS ble_samples (
        timestamp INTEGER PRIMARY KEY, heart_rate INTEGER NOT NULL, rr_json TEXT NOT NULL, accel_g REAL,
        accel_x REAL, accel_y REAL, accel_z REAL, skin_contact INTEGER NOT NULL, skin_temp_raw INTEGER,
        skin_temp_v24_deci_c INTEGER, spo2_red INTEGER, spo2_ir INTEGER, spo2_candidate_pct INTEGER,
        resp_raw INTEGER, source TEXT NOT NULL, strap_sleep_state INTEGER)""")
    now = int(time.time())
    db.executemany(
        "INSERT OR REPLACE INTO ble_samples (timestamp, heart_rate, rr_json, skin_contact, source) VALUES (?, ?, '[]', 1, 'historical')",
        [(t, 70 + i % 7) for i, t in enumerate(range(now - 3 * 3600, now, 5))],
    )
