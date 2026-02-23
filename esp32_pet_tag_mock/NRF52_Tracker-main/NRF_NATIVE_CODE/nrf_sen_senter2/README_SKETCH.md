# PET-TRACKER-ROM v2.0.0

nRF52840 + MPU6050 pet activity tracker.

## How it works

```
Every 10 ms  →  measure  →  classify  →  count
Every hour   →  compress  →  append 7 B to /hours.bin  →  clear  →  next
On sync      →  send all records  →  get timestamp ACK  →  delete file  →  continue
```

No daily grouping. No slot limit. Just a growing list of
timestamped hourly records until the app syncs and clears them.

## HourRecord (7 bytes)

```
[ year 2B ][ month 1B ][ day 1B ][ hour 1B ][ packed 2B ]

packed:  15──9  sleep%  │  8──2  walk%  │  1─0  turns
```

## Sync protocol

```
App              Tag
 │                │
 │── 0x01 ──────▶│  send me data
 │◀── 7B ────────│  hour record
 │◀── 7B ────────│  hour record
 │◀── ...        │  ...
 │◀── 7B ────────│  partial hour
 │◀── (year=0) ──│  end marker
 │── 7B time ───▶│  ACK + clock sync
 │                │  → delete /hours.bin, reset counters, keep going
```

## Commands (write to Time characteristic)

| Bytes | Meaning |
|---|---|
| `0x01` | Sync request |
| 7 bytes | Timestamp (+ sync ACK if pending) |
| `0x02` | Realtime ON |
| `0x03` | Realtime OFF |

## Build

Arduino IDE → Adafruit nRF52840 → Upload → 115200 baud.
Set `TEST_MODE false` and `DEBUG_LEVEL DEBUG_LEVEL_NONE` for production.
