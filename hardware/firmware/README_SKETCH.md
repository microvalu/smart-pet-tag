# PET-TRACKER-ROM v3.0.0 (MLP)

nRF52840 + MPU6050 pet activity tracker. See `docs/mlp-spec.md` for the
binding wire-format and product spec.

## How it works

```
Every sample  →  measure  →  classify (active vs rest, single threshold)
Every hour    →  pack  →  append 15 B v4 record to /hours.bin  →  clear
On sync       →  send all records  →  end marker  →  timestamp ACK  →  clear
Between reads →  CPU sleeps (~5 µA vs ~3 mA active)
```

No daily grouping. No slot limit. No walk, run, steps, or sleep on the
wire — just a growing list of `(time, active_sec, rest_sec, total_sec,
activity_index, °C, mV)` rows until the app syncs and clears them.

## Wall time and hour rollover (single code path)

Hour boundaries and stored rows are driven by **scaled Unix time**, not a separate "test mode" scheduler.

1. **Phone sets the anchor** — On each 7-byte timestamp write (time characteristic), the tag saves calendar time, calls `rtc_record_sync_point()`, and advances `lastRecordedHourIndex` to match the phone's current UTC hour. The tag also persists the timestamp to `/last_sync.bin` for boot.
2. **Monotonic wall clock** — After that anchor, tag Unix time is:
   `sync_unix + (elapsed_real_ms × WALL_TIME_SPEEDUP) / 1000`.
   - **`WALL_TIME_SPEEDUP = 1`** (default): real time. One new stored hour per real UTC hour (after time has been synced at least once).
   - **Higher values** (e.g. **3600**): fast bench runs — about **one stored "hour" per `3600 / WALL_TIME_SPEEDUP` real seconds**.
3. **No `TEST_MODE` / `TEST_HOUR_MS`** — Use **`WALL_TIME_SPEEDUP`** only.
4. **While syncing** — Hourly flash writes are paused while `syncState != SYNC_IDLE` (data transfer + waiting for ACK).

Flutter app behaviour: **time sync to the tag** runs after connection
(anchor for hourly data) and **after receiving the end marker** during
download (so the tag always gets an ACK even when the log is empty).

### Troubleshooting (field observations)

1. **"First sync shows rows from midnight through noon"**
   After a phone time sync, the tag advances `lastRecordedHourIndex` to the **current UTC hour** and persists that moment to `/last_sync.bin`. On boot it restores the RTC from that file and seeds the hour cursor. **Gap hours** between the last closed hour and "now" are **backfilled** (mostly zeros) up to 24 rows per wake.
   **Factory reset** removes `/hours.bin` and `/last_sync.bin` in `storage_factory_reset()` and calls `rtc_reset_for_factory_reset()` so RAM does not keep a stale wall-clock / hour cursor. Until the phone sends a 7-byte timestamp, `rtc_check_and_write_hours` does not advance hours or fabricate calendar time.

2. **"Only ~2–3 hours of activity in 6 hours of wall time"**
   Each IMU sample adds **wall-time milliseconds** `1000 / effective_sample_rate_hz` to the active class (`ms_active` or `ms_rest`) and to `ms_total`. **Normal** mode uses **25 Hz**; **MPU6050 cycle** (low-power) uses the configured cycle rate (e.g. **~1.25 Hz** when `IMU_LP_WAKE_CTRL=0`). Hour packing stores **seconds as measured**: `ms_cat / 1000` per category and `total_sec = ms_total / 1000` (no scaling to force a full 60-minute bucket).

## v3.0.0 changes (from v2.2.0)

| Area | Before (v2.2) | After (v3.0 — MLP) |
|---|---|---|
| HourRecord | 18 B v3, sleep/walk/run/steps | **15 B v4** — `active_sec`, `rest_sec`, `total_sec`, `activity_index`, °C, mV |
| Classifier | `TH_WALK` + `TH_RUN` + sleep posture | **single `TH_ACTIVE` (0.3 g)** — binary active vs rest |
| Step counter | Windowed peak with dynamic threshold | **removed** |
| Turn counter | `cnt_turns` | **removed** |
| Sleep posture | `is_sleeping`, `SLEEP_STILL_MS` | **removed** (folded into rest) |
| Activity index | n/a | uint8 0..100, computed on-device, packed in record |
| End marker | 18 zero bytes | 15 zero bytes |

## HourRecord v4 (15 bytes, packed, little-endian)

```
Offset  Size  Field
  0      1    version          (= 4)
  1      2    year             uint16 LE
  3      1    month            1..12
  4      1    day              1..31
  5      1    hour             0..23
  6      2    active_sec       uint16 LE, 0..3600
  8      2    rest_sec         uint16 LE, 0..3600
 10      2    total_sec        uint16 LE, 0..3600
 12      1    activity_index   uint8, 0..100 (round(active*100/total))
 13      1    temperature      int8, signed °C
 14      1    battery          uint8, 10 mV steps above 2.0 V
```

End marker: 15 zero bytes (version=0).

## Sync protocol

```
App              Tag
 │                │
 │── 0x01 ──────▶│  send me data
 │◀── 15B ───────│  hour record (v4)
 │◀── 15B ───────│  hour record (v4)
 │◀── ...        │  ...
 │◀── (all 0) ──│  end marker (15 zero bytes)
 │── 7B time ───▶│  ACK + clock sync
 │                │  → delete /hours.bin, reset counters, keep going
```

## Commands (write to Time characteristic)

| Bytes | Meaning |
|---|---|
| `0x01` | Sync request |
| 7 bytes | Timestamp (+ sync ACK if pending) |
| `0x04` | Calibrate |
| `0x05` | Factory reset |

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
- After the 7-byte clock sync, scaled unix is `(elapsed_real_ms × WALL_TIME_SPEEDUP) / 1000` past the sync instant.

For verbose serial logging, keep or raise `DEBUG_LEVEL` in `config.h`.

## Files

| File | Purpose |
|---|---|
| `config.h` | All compile-time constants |
| `types.h` | `HourRecord` v4, `ActivityState`, enums |
| `globals.cpp/h` | Shared mutable state |
| `imu.cpp/h` | MPU6050 driver + binary active/rest classifier |
| `rtc.cpp/h` | Software clock + hourly packing |
| `storage.cpp/h` | LittleFS flash log |
| `ble_handler.cpp/h` | BLE service + sync |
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
