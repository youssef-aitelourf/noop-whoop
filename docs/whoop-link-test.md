# WHOOP 4.0 link — what to keep, what to change, what to export

Planning note for the first real strap.

Fixed on 2026-12-26, before the strap arrived, after comparing with the public byte layouts documented by [ryanbr/noop](https://github.com/ryanbr/noop) v12.0.0 (facts only, no code reused): replies start at frame byte 9 (battery, serial), record versions 5, 7, 9 and 25 are read, every history frame is kept raw for 14 days before the batch is acknowledged, the clock is set at each connection, the memory is read again every 15 minutes, a refused pairing is shown and stops insisting, and no oxygen, breathing or temperature figure is made up from raw sensor values. None of it has run on a real strap yet. The session and radio changes below still wait for the captures.

**Changed on 2026-12-27:** Noop 1 now records everything the strap sends, see `raw-format.md`. The raw stream is still stopped at connection, then started again once the memory is read, if « Signal complet » is on and a Noop account is connected. The app stays connected all day, and the captures asked for below come from the raw files. This replaces the advice below to leave the raw stream off, to read the battery once, and to disconnect.

The morning score does not need a live radio. The strap already stores one record per second of wear, with heart rate and beat intervals. `LocalBiometricScorer` computes rMSSD from those intervals. A 1 Hz stream left on all day wakes the phone and does not add that number.

## Already correct

In `Noop/BLE/Whoop4BLEManager.swift` the handshake is battery, hello, **stop the raw optical stream** (`Whoop4Command.stopRawR10R11`, command 63 with `[0x00]`), then 1 Hz heart rate. History is acknowledged only after the batch is in SQLite. Battery is read once per connect, not on a timer.

Leave these alone: raw-stream off, commit-then-ACK, single battery read. Also leave MTU and connection-interval tuning alone until a capture shows the strap actually speeds up. On the one public 4.0 trace, a larger MTU and a shorter interval did not change a firmware pace of about 10 history records per second.

## Change after the captures, if they match this note

After the history drain, the session stays up: 1 Hz stays enabled and a drop reconnects in 2 s, then 5 s, then 15 s.

Target behavior:

- 1 Hz on only while Aujourd'hui is on screen.
- Otherwise disconnect. Sync when the app opens, and once in the morning, in the foreground.
- A full backlog does not fit an iOS background wake of about 10 seconds. First sync and any long catch-up stay in front.
- If the strap refuses the link, back off much more than 2 seconds. It allows one central. The official WHOOP app holding it will look like a failed connect.

## Export this before deciding

One sitting, strap on, official WHOOP app not connected. Save frames, not only decoded samples. Keep the file on the phone or the Mac. Do not commit it.

| Capture | What to record | Decision it unlocks |
| --- | --- | --- |
| Hello + battery | Command 35 and 26 responses, bond required or not | Whether the custom service talks before bonding |
| Raw stream | Byte rate for ~30 s after connect, then after command 63 `[0x00]`, then after a reconnect | Confirm the off command sticks. If the rate stays near 2 packets/s and ~1.9 KB, the stop command missed |
| History | Packet type, byte at frame[5] (layout version), records per second, bytes per record, the 8-byte ACK token, cursor before and after ACK | The decoder reads versions **5, 7, 9, 12, 24 and 25**. Version 25 has **no heart rate**: if this strap uses it, the 1 Hz stream must stay on at night. Any other version is kept raw in `raw_history` |
| Intervals | For the same minute: RR list on historical records, on custom realtime `0x28`, and on standard Heart Rate `2A37` | If `0x28` has `rr_count = 0` and `2A37` has intervals, live HRV must use `2A37`. The app currently ignores `2A37` for 3 s after any custom sample |
| Duty | Phone battery and strap battery over a night with 1 Hz left on, then a night that connects, drains, and disconnects | Confirms the session change is worth shipping |
| Foreground drain | Wall time for 1 h and for a full night of history, app in front and then locked | How to split a backlog across 10 s wakes |

Minimum useful export per session: timestamp, packet type, layout version, heart rate, `rr_count`, RR milliseconds, and the raw frame hex for 2 minutes of each mode (raw on, raw off, history, `2A37`). A full-night hex dump is unnecessary. Ten historical records of each layout version are enough to retarget the decoder.

## Do not decide from the cloud API

Developer API v2 returns scored summaries (about 4 KB for a simple day) after `score_state` is `SCORED`. It has no continuous heart rate and no RR series. Those scores can sit beside the local ones. They are not a substitute for the export above.
