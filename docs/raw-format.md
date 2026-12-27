# Raw files

What Noop 1 records from the strap, written so that another app can read it years later. **Never change this format:** a new one gets a new magic. `server/scripts/read_raw.py` reads it with nothing but Python; `Packages/NoopCore/Sources/NoopCore/Raw/` writes it.

## File

`<lane>-<first ms>-<last ms>-<records>-<sha256>.nraw`

- Lanes: `strap` (memory, heart rate, events, replies), `stream` (optical signal and movement), `app` (copy of the app's files).
- The SHA-256 is the one of the file as stored.
- Content: raw DEFLATE, without a zlib header (`zlib.decompress(data, wbits=-15)`). Then the 8 bytes `NOOPRAW1`, then records one after the other.

## Record, little-endian

| Offset | Size | Field |
| ---: | ---: | --- |
| 0 | 1 | `0xA7` |
| 1 | 1 | kind |
| 2 | 2 | channel |
| 4 | 4 | length of the payload |
| 8 | 8 | sequence |
| 16 | 8 | clock of the iPhone, milliseconds since 1970, signed |
| 24 | length | payload |
| 24 + length | 4 | CRC-32 (zlib) of all that comes before in the record |

| Kind | Payload |
| ---: | --- |
| 1 | A Bluetooth notification, exactly as received |
| 2 | A command, exactly as sent |
| 3 | JSON note of the app: `app-started`, `connected`, `restored`, `link-closed`, `batch-held`, `room-missing`, `room-back` |
| 4 | The value of a characteristic that was read once |
| 5 | A notification with secret bytes replaced by zeros |
| 6 | A part of a file of the app: a JSON line (`name`, `part`, `parts`, `size`), then the bytes |

Channel: 2 to 5 for `61080002` to `61080005`, else the 16-bit number of the characteristic (`0x2A37` heart rate, `0x2A19` battery).

## Reading the strap back

1. Sort **all** records of all lanes by sequence. It grows across files, lanes and launches (launch time in seconds, shifted by 32 bits, plus a counter).
2. For channels 3, 4 and 5, join the payloads of kinds 1 and 5 to rebuild the packets (`AA`, length, CRC-8, …, CRC-32). Start again at each `connected`, `restored` or `link-closed` note.
3. The time of a measure is the one inside the packet. The iPhone's clock tells when it arrived, which helps when the strap's clock is wrong.
4. The strap sends again what was not acknowledged: the same measure can be there twice. Keep one per time and packet.

```bash
python3 server/scripts/read_raw.py <folder> --capture capture.json
swift run --package-path ../noop-base/Packages/WhoopProtocol whoop-decode --family whoop4 capture.json
```

## What is hidden

The reply to command 35 holds a key and a signature of the strap in bytes 33 to 86 of the packet. They are zeros here, so its CRC-32 no longer matches. On channel 3, bytes that belong to no known packet are zeros too: they could be the end of that key. Nothing else is changed.
