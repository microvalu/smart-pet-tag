# PET-TRACKER-ROM v2.1.0

nRF52840 + MPU6050 pet activity tracker.

## How it works

```
Every sample  →  measure  →  classify  →  count
Every hour    →  compress  →  append 7 B to /hours.bin  →  clear  →  next
On sync       →  send all records  →  get timestamp ACK  →  delete file  →  continue
Between reads →  CPU sleeps (~5 µA vs ~3 mA active)
```

No daily grouping. No slot limit. Just a growing list of
timestamped hourly records until the app syncs and clears them.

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
| TEST_MODE | Hardcoded `true` | Default `false`, override via build flag |
| Debug print | Every 1 s | Every 2 s |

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
- `TEST_MODE false` (default)
- `DEBUG_LEVEL DEBUG_LEVEL_NONE`

### Testing

Compile with `-DTEST_MODE=true` or edit `config.h`:
- Hours fire every 1 second instead of every real hour
- Full debug output on serial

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
