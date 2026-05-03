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
   Each successful IMU read adds the **real elapsed milliseconds since the previous read** to the active class (`ms_active` or `ms_rest`) and to `ms_total`. Normal mode and MPU6050 cycle/low-power mode therefore advance counters at the same real-world rate. Hour packing stores **seconds as measured**: `ms_cat / 1000` per category and `total_sec = ms_total / 1000` (no scaling to force a full 60-minute bucket).

## v3.0.0 changes (from v2.2.0)

| Area | Before (v2.2) | After (v3.0 — MLP) |
|---|---|---|
| HourRecord | 18 B v3, sleep/walk/run/steps | **15 B v4** — `active_sec`, `rest_sec`, `total_sec`, `activity_index`, °C, mV |
| Classifier | `TH_WALK` + `TH_RUN` + sleep posture | **raw `TH_ACTIVE` (0.24 g)**: active sooner on light motion; rest only after 3 continuous seconds below threshold |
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

These are the targets after the heavy power optimization (DC-DC on, IMU
low-power after 12 s of stillness, BLE TX -4 dBm, slave latency 8). Use the
"Power audit run" runbook below to verify on a board.

| State | Current (target) | Duration |
|---|---|---|
| Sleeping in IMU low-power (~1.25 Hz cycle) | ~5 µA | ~99% of time when still |
| Sleeping between 25 Hz samples | ~50 µA | only while pet is moving |
| IMU read + classify | ~3 mA | ~1 ms per sample |
| BLE advertising (fast, first 15 s after disconnect) | ~150 µA avg | bounded |
| BLE advertising (slow, 1 Hz) | ~15 µA avg | continuous between connections |
| BLE connected, idle (75 ms / latency 8) | ~30 µA avg | seconds–minutes |
| BLE connected + sync | ~8 mA | seconds |

With a CR2477 (~1000 mAh nominal, ~600 mAh usable above 2.4 V) the projected
lifetime is **6–9 months** of mostly-idle pet, falling toward 4 months under
heavy daily activity. Validate against the runbook before committing to a
spec.

## Build

Arduino IDE → Adafruit nRF52840 → Upload → 115200 baud.

### Board profiles

`config.h` defaults to the Feather nRF52840 profile for the existing dev-board
setup. The custom PCB schematic nets are represented by the custom profile:

```text
-DBOARD_PROFILE=BOARD_PROFILE_CUSTOM_PCB
```

The current custom profile follows the board designer's bring-up sketch on the
`pca10056` / nRF52840 DK-style variant. If the custom board later uses a
different bootloader or custom BSP, override the `*_PIN` values at build time
and rerun the firmware pin-map tests.

| Schematic net | nRF52840 GPIO | Arduino pin |
|---|---:|---:|
| `MU_SDA` | `P0.17` | `D17` |
| `MU_SCL` | `P0.20` | `D20` |
| `MP_INT` | `P0.15` | `D15` |
| `LED1` | `P1.00` | `D32` |
| Battery divider | `P0.28` | `A2` / `D28` |
| `BOOT` | `P0.13` | `D13` |

### Production

From repo root, CLI (matches **custom PCB**, `DEBUG_LEVEL_NONE`; sets UTF-8 locale
for the nRF52 toolchain):

```bash
scripts/compile-production-firmware.sh custom
# Feather nRF52840 dev board:
scripts/compile-production-firmware.sh feather
```

Flash over USB (pick the correct `/dev/cu.usbmodem*`; double-tap **RESET** for
bootloader if the port does not appear). `arduino-cli upload` does not take
`--build-property`, so compile + flash in one step:

```bash
LC_ALL=C.UTF-8 LANG=C.UTF-8 arduino-cli compile --upload \
  -p /dev/cu.usbmodemXXXX --fqbn adafruit:nrf52:pca10056 \
  --build-property "compiler.cpp.extra_flags=-DDEBUG_LEVEL=0 -DBOARD_PROFILE=2" \
  hardware/firmware/firmware.ino
```

(Omit `-DBOARD_PROFILE=2` for the default Feather profile.)

Set in Arduino IDE via build flags, or edit `config.h`:

```text
-DBOARD_PROFILE=BOARD_PROFILE_CUSTOM_PCB
-DDEBUG_LEVEL=DEBUG_LEVEL_NONE
-DPOWER_USE_SLEEP=true
-DPOWER_IMU_USE_INTERRUPT=true
-DPOWER_DC_DC_ENABLE=false
-DBATTERY_ADC_CAL_MV=<measured>
```

Notes:

- `WALL_TIME_SPEEDUP` defaults to **1** (one stored hour per real UTC hour
  after the first phone time sync).
- `DEBUG_LEVEL_NONE` also short-circuits the 2 s USB-CDC wait in
  `debug_init()`, saving boot energy and avoiding the USB clock on every reset.
- `BLE_TX_POWER` defaults to **-4** dBm; raise only if range tests show
  drops at the user's typical phone-to-collar distance.
- `POWER_DC_DC_ENABLE` stays **false** on the current custom PCB until the
  nRF52840 `DCC`/`DCCH`/`VDDH` inductor-capacitor network is verified against
  the Nordic reference design and the populated BOM. Field bring-up showed BLE
  advertising works with DC-DC disabled and fails when enabled.
- `BATTERY_ADC_CAL_MV` is a signed offset measured against a multimeter on a
  known-good board; bake it in once per hardware revision.

### Testing / bench

For first custom-PCB bring-up, keep the CPU awake and poll the IMU before
turning interrupts and sleep back on:

```text
-DBOARD_PROFILE=BOARD_PROFILE_CUSTOM_PCB
-DDEBUG_LEVEL=3
-DPOWER_USE_SLEEP=false
-DPOWER_IMU_USE_INTERRUPT=false
-DPOWER_DC_DC_ENABLE=false
-DWALL_TIME_SPEEDUP=3600
-DSTORE_BUCKET_SECONDS=60
```

**Compressed tag time** — set **`WALL_TIME_SPEEDUP`** (e.g. **3600** in `config.h` or `-DWALL_TIME_SPEEDUP=3600`):
- After the 7-byte clock sync, scaled unix is `(elapsed_real_ms × WALL_TIME_SPEEDUP) / 1000` past the sync instant.

For verbose serial logging, keep or raise `DEBUG_LEVEL` in `config.h`.

After the board proves USB serial, I2C, and BLE sync, test the production power
path by removing the `POWER_USE_SLEEP=false` and `POWER_IMU_USE_INTERRUPT=false`
overrides.

### Custom PCB staged bring-up checklist

1. **Electrical sanity before upload**
   - USB-C enumerates as `/dev/cu.usbmodem*`.
   - `V_USB`, regulator output, `VDDH`, MPU6050 VDD, and CR2477 voltage are in range.
   - `RESET`, `BOOT`, and `SW1` pull their nets low when pressed.

2. **Serial boot check**
   - Upload the bring-up build flags above.
   - Open serial at 115200 baud.
   - Expected logs include firmware version, board profile, battery mV, IMU ready,
     BLE device name, wall-time scale, bucket size, and record count.

3. **Pin-map / I2C check**
   - Firmware config tests must pass:
     `flutter test test/firmware/ --reporter expanded`.
   - Serial must show `IMU: MPU6050 ready`.
   - If `WHO_AM_I` fails, check `MU_SDA`, `MU_SCL`, MPU power, and pull-ups.

4. **Motion check**
   - Move the PCB and watch `motion=... low=...ms Active/Rest` logs.
   - Stillness should trend to `Rest`; movement should cross `TH_ACTIVE`.

5. **Battery check**
   - Compare `PWR: battery=...mV` with a multimeter on the coin-cell rail.
   - Apply `BATTERY_ADC_CAL_MV` if the reading has a consistent offset.

6. **BLE sync check**
   - Confirm the app discovers `PET-XXXX`.
   - Sync once, then verify v4 records appear with Motion Index, Active, Rest,
     temperature, and battery.

7. **Interrupt and power check**
   - Re-enable `POWER_IMU_USE_INTERRUPT=true`; verify samples continue.
   - Re-enable `POWER_USE_SLEEP=true`; verify BLE still connects and records sync.
   - TODO: enable `POWER_DC_DC_ENABLE=true` only after confirming the PCB has
     the required nRF52840 DC-DC network: correct `DCC`/`DCCH`/`VDDH`
     connections, L/C values, layout, and populated parts per Nordic reference
     design.
   - Measure current in idle, motion sampling, advertising, and connected sync.

### Power audit run

The firmware emits two audit signals at `DEBUG_LEVEL >= INFO`:

1. **Boot** — `PWR: DCDCEN=1 MAINREG=N USBREG=0x...` from `power_log_state()`.
   `DCDCEN=1` confirms the DC-DC engaged; `MAINREG` indicates which regulator
   stage actually started; `USBREG` flags VBUS presence so you don't confuse
   "USB plugged" with "battery only".
2. **Every 60 s** — `PWR-AUDIT: vbat=NNNNmV LP=N adv=N conn=N still_ms=NNN
   A=Nds R=Nds T=Nds`. Trend `vbat` and `LP` to confirm the IMU drops to
   cycle mode after 12 s of stillness.

Procedure:

1. Build instrumented: `-DBOARD_PROFILE=BOARD_PROFILE_CUSTOM_PCB
   -DDEBUG_LEVEL=3` (everything else at defaults). Capture serial.
2. **30 min idle** — set the board down, do not move it. Confirm:
   - `LP=1` within ~12 s of stillness;
   - `vbat` essentially flat;
   - `adv=1` and the fast window stops at 15 s.
3. **30 min motion** — strap to a moving platform / pet. Confirm:
   - `LP=0` while motion is detected;
   - `A` counter increases in ~real time, `R` counter pauses.
4. **One BLE sync** — pair, send sync, disconnect. Confirm:
   - MTU/DLE upgrade message appears only on the first sync, not on
     subsequent reconnects;
   - `vbat` dips a few mV during sync, recovers afterward.
5. **Overnight idle** — leave instrumented build running, capture the log,
   compute the slope of `vbat` vs time as a coarse drain rate.
6. **Production rebuild** — switch to `-DDEBUG_LEVEL=DEBUG_LEVEL_NONE` and
   measure with a Joulescope or µA meter inline with the coin cell. Record:
   - LP idle current
   - Slow-advertising current
   - Connected-idle current (75 ms interval, latency 8)
   - Connected sync current
7. **Lifetime projection** — divide CR2477 usable capacity (~600 mAh above
   2.4 V) by the weighted average of the four currents above (assume e.g.
   90 % LP idle / 10 % everything else for a typical pet).

### Battery calibration

The custom PCB bring-up sketch reads battery on `A2` (`D28` / `P0.28` on the
`pca10056` variant). Compare one firmware-reported voltage with a multimeter and
adjust:

```text
-DBATTERY_ADC_CAL_MV=<signed offset>
```

For example, if firmware reports 2920 mV and the multimeter reads 3000 mV, use
`-DBATTERY_ADC_CAL_MV=80`.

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
