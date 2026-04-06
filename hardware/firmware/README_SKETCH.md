# PET-TRACKER-ROM v2.2.0

nRF52840 + MPU6050 pet activity tracker.

## How it works

```
Every sample  →  measure  →  classify  →  count steps
Every hour    →  compress  →  append 14 B to /hours.bin  →  clear  →  next
On sync       →  send all records  →  get timestamp ACK  →  delete file  →  continue
Between reads →  CPU sleeps (~5 µA vs ~3 mA active)
```

No daily grouping. No slot limit. Just a growing list of
timestamped hourly records until the app syncs and clears them.

## Wall time and hour rollover (single code path)

Hour boundaries and stored rows are driven by **scaled Unix time**, not a separate “test mode” scheduler.

1. **Phone sets the anchor** — On each 7-byte timestamp write (time characteristic), the tag saves calendar time, calls `rtc_record_sync_point()`, and advances `lastRecordedHourIndex` to match the phone’s current UTC hour. The tag also persists the timestamp to `/last_sync.bin` for boot.
2. **Monotonic wall clock** — After that anchor, tag Unix time is:
   `sync_unix + (elapsed_real_ms × WALL_TIME_SPEEDUP) / 1000`.
   - **`WALL_TIME_SPEEDUP = 1`** (default): real time. One new stored hour per real UTC hour (after time has been synced at least once).
   - **Higher values** (e.g. **3600**): fast bench runs — about **one stored “hour” per `3600 / WALL_TIME_SPEEDUP` real seconds** (3600 ⇒ ~1 real second per tag hour index). Same IMU path: measure → classify → count → close hour → append → clear counters.
3. **No `TEST_MODE` / `TEST_HOUR_MS`** — Those were removed; use **`WALL_TIME_SPEEDUP`** only to control how fast tag time runs relative to wall time.
4. **While syncing** — Hourly flash writes are paused while `syncState != SYNC_IDLE` (data transfer + waiting for ACK).

Flutter app behaviour aligned with this: **time sync to the tag** runs after connection (anchor for hourly data) and **after receiving the end marker** during download (so the tag always gets an ACK even when the log is empty).

### Troubleshooting (field observations)

1. **“First sync shows rows from midnight through noon”**  
   After a phone time sync, the tag advances `lastRecordedHourIndex` to the **current UTC hour** and persists that moment to `/last_sync.bin`. On boot it restores the RTC from that file and seeds the hour cursor. **Gap hours** between the last closed hour and “now” are **backfilled** (mostly zeros) up to 24 rows per wake — that can look like “data from midnight” if the stored anchor was at **00:00** or the tag was off for many hours.  
   **Factory reset** removes `/hours.bin` and `/last_sync.bin` in `storage_factory_reset()`. The firmware also calls `rtc_reset_for_factory_reset()` so **RAM** does not keep a stale wall-clock / hour cursor after reset. **Until the phone sends a 7-byte timestamp**, `rtc_check_and_write_hours` does not advance hours or fabricate calendar time (no autonomous “epoch” rows — avoids bogus 1970 / midnight dates on the first sync).

2. **“Only ~2–3 hours of activity in 6 hours of wall time”**  
   Each IMU sample adds **wall-time milliseconds** `1000 / effective_sample_rate_hz` to the active class (`ms_sleep` / `ms_walk` / `ms_run`) and to `ms_total`. **Normal** mode uses **25 Hz**; **MPU6050 cycle** (low-power) uses the configured cycle rate (e.g. **~1.25 Hz** when `IMU_LP_WAKE_CTRL=0`). Hour packing stores **seconds as measured**: `ms_cat / 1000` per category and `total_sec = ms_total / 1000` (no scaling to force a full 60-minute bucket). The **“sleeping posture”** gate uses **SLEEP_STILL_MS** (2 s wall time) instead of a raw sample count so it behaves the same at 25 Hz and 1.25 Hz.

## v2.2.0 changes (from v2.1.0)

| Area | Before (v2.1) | After (v2.2) |
|---|---|---|
| HourRecord | 7 bytes, packed bitfields | 14 bytes, versioned, explicit fields |
| Activity | sleep% + walk% (run derived) | sleep% + walk% + run% (stored) |
| Steps | Not tracked | Windowed peak detection with dynamic threshold |
| Position | 2-bit turn counter (0-3) | 8-bit position changes (0-255) |
| Temperature | Not tracked | MPU6050 die temperature (signed °C) |
| Battery | Not tracked | SAADC voltage, 10mV steps above 2.0V |
| End marker | 7 zero bytes | 14 zero bytes (version=0) |

## v2.1.0 changes (from v2.0.0)

| Area | Before | After |
|---|---|---|
| Sampling | 100 Hz polling | 25 Hz with data-ready interrupt |
| IMU | Gyro enabled, default clock | Gyro disabled, DLPF on, I2C 400 kHz |
| Power | Busy-wait `delay(10)` | `sd_app_evt_wait()` + DC-DC converter |
| BLE | Default conn params | Negotiated intervals + MTU 247 + DLE |
| Advertising | Fixed interval | Fast 100 ms → slow 1 s after 30 s |
| Sync speed | Read 1 record/cycle | Batch-read 8 records/cycle |
| Notify delay | 100 ms | 50 ms |
| Debug print | Every 1 s | Every 2 s |

## HourRecord v1 (14 bytes)

```
Offset  Size  Field
  0      1    version       (always 1)
  1      2    year          (uint16 LE)
  3      1    month         (1-12)
  4      1    day           (1-31)
  5      1    hour          (0-23)
  6      1    sleep_pct     (0-100)
  7      1    walk_pct      (0-100)
  8      1    run_pct       (0-100)
  9      2    steps         (uint16 LE, 0-65535)
 11      1    pos_changes   (0-255)
 12      1    temperature   (int8, signed °C)
 13      1    battery       (uint8, voltage in 10mV steps above 2.0V)
```

End marker: 14 zero bytes (version=0, detected by `isEndMarkerBytes`).

### Legacy v0 (7 bytes, pre-2.2.0)

```
[ year 2B LE ][ month 1B ][ day 1B ][ hour 1B ][ packed 2B LE ]

packed:  15──9  sleep%  │  8──2  walk%  │  1─0  turns
```

## Sync protocol

```
App              Tag
 │                │
 │── 0x01 ──────▶│  send me data
 │◀── 14B ───────│  hour record (v1)
 │◀── 14B ───────│  hour record (v1)
 │◀── ...        │  ...
 │◀── (all 0) ──│  end marker (14 zero bytes)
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

## Power budget estimate

| State | Current | Duration |
|---|---|---|
| Sleeping (between 25 Hz samples) | ~5 µA | ~97% of time |
| IMU read + classify | ~3 mA | ~1 ms per sample |
| BLE advertising (slow) | ~15 µA avg | continuous |
| BLE connected + sync | ~8 mA | seconds |

With a 200 mAh coin cell, estimated life: **4-6 months**.

## Build

Arduino IDE → Adafruit nRF52840 → Upload → 115200 baud.

### Production

Set in Arduino IDE via build flags, or edit `config.h`:
- `WALL_TIME_SPEEDUP` **1** (default): one stored hour per real UTC hour after time sync
- `DEBUG_LEVEL DEBUG_LEVEL_NONE`

### Testing / bench

**Compressed tag time** — set **`WALL_TIME_SPEEDUP`** (e.g. **3600** in `config.h` or `-DWALL_TIME_SPEEDUP=3600`):
- After the 7-byte clock sync, scaled unix is `(elapsed_real_ms × WALL_TIME_SPEEDUP) / 1000` past the sync instant. **3600** ≈ one UTC hour index per **1** real second (same firmware path as production).

For verbose serial logging, keep or raise `DEBUG_LEVEL` in `config.h`.

## Files

| File | Purpose |
|---|---|
| `config.h` | All compile-time constants |
| `types.h` | `HourRecord`, `ActivityState`, enums |
| `globals.cpp/h` | Shared mutable state |
| `imu.cpp/h` | MPU6050 driver + activity classifier |
| `rtc.cpp/h` | Software clock + hourly packing |
| `storage.cpp/h` | LittleFS flash log |
| `ble_handler.cpp/h` | BLE service + sync + realtime |
| `power.cpp/h` | Sleep, DC-DC, power management |
| `debug.cpp/h` | Filtered serial logging |

## Wiring

| nRF52840 Pin | MPU6050 Pin |
|---|---|
| P0.20 (SDA) | SDA |
| P0.17 (SCL) | SCL |
| P0.15 | INT |
| 3V3 | VCC |
| GND | GND |
