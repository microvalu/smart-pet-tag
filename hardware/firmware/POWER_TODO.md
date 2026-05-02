# Power-oriented firmware notes

Each entry lists the lever, what it was doing before, what it does now, and
where to look. Keep this in sync when knobs in `config.h` change so the field
log can be cross-referenced.

## Implemented: build-time defaults

- **`DEBUG_LEVEL`** defaults to `DEBUG_LEVEL_ERROR` in `config.h`. Production
  builds should explicitly use `-DDEBUG_LEVEL=DEBUG_LEVEL_NONE` so the
  USB-CDC wait in `debug_init()` is also skipped (`debug.cpp`).
- **`POWER_DC_DC_ENABLE`** now defaults **false** for
  `BOARD_PROFILE_CUSTOM_PCB`. Field bring-up showed BLE advertising works with
  DC-DC disabled and fails when enabled, so keep the LDO path until hardware is
  verified. Override with `-DPOWER_DC_DC_ENABLE=true` only for a validation
  build after checking the nRF52840 `DCC`/`DCCH`/`VDDH` L/C network.
- **`BLE_TX_POWER`** lowered from `0` → `-4` dBm. Plenty for collar-to-phone
  and saves a few mA per radio TX burst.
- **`BLE_CONN_MAX_INTERVAL`** raised from `40` (50 ms) → `60` (75 ms) and
  **`BLE_CONN_SLAVE_LATENCY`** from `4` → `8`. The link can sleep ~600 ms at
  a time when idle while still meeting the 4 s supervision timeout.
- **`BLE_ADV_FAST_TIMEOUT_S`** new knob; defaults to **10 s** (was 30 s in
  `ble_handler.cpp`). Slow advertising at 1 Hz takes over after that.

## Implemented: IMU low-power

- **`IMU_STILL_ENTER_MS`**: lowered to **12 s** (was 20 s, originally 30 s).
  Faster path to ~1.25 Hz cycle mode; raise if you see 25 Hz ↔ LP oscillation
  on a borderline pet.
- **`IMU_LP_WAKE_CTRL`** stays **0** (slowest cycle rate, best battery). Do
  not raise for field use.
- **`imu_data_ready()` stall fallback**: in low-power mode, the missed-INT
  recovery polling window is clamped to ≥ **5 s** so we don't ping I2C every
  ~2 s when the pet is still. Real wakes still arrive via the data-ready ISR.

## Implemented: I2C / INT

- **`imu_data_ready()`** (`imu.cpp`): if the ISR bit is clear and
  **`MPU_INT_PIN` is LOW**, return false **without** reading `MPU_INT_STATUS`
  over I2C — avoids spurious I2C on BLE-only CPU wakes. If the pin is high,
  `INT_STATUS` is still polled as a fallback when the ISR is missed.

## Implemented: BLE link upgrade deferral

- **`on_connect()`** no longer calls `requestMtuExchange(247)` or
  `requestDataLengthUpdate()`. Those run lazily inside `ble_execute_sync()`
  the first time the phone actually requests data (see `s_link_upgraded`),
  so the "keep alive" reconnect path stays cheap.

## Implemented: Power audit log

- **`power_log_state()`** (`power.cpp`) prints `DCDCEN`, `MAINREGSTATUS`,
  and `USBREGSTATUS` once at boot — confirms the DC-DC actually engaged.
- **`PWR-AUDIT:`** line in `firmware.ino` `loop()` runs every
  `POWER_AUDIT_LOG_INTERVAL_MS` (60 s) at `DEBUG_LEVEL >= INFO` and includes
  battery mV, low-power flag, advertising/connected flags, and the active /
  rest / total counters. Production builds (`DEBUG_LEVEL_NONE`) compile this
  away to nothing.

## Implemented: field-hardening (clock, classifier)

- **`TH_ACTIVE`**: **0.24 g** (was **0.3 g**). Lower motion gate so light
  activity registers sooner, including from cycle (LP) mode; raise if idle
  oscillation worsens.
- **7-byte time sync** (`ble_handler.cpp` `on_time_write`): non-ACK path
  calls `rtc_check_and_write_hours()` before `rtc_set_last_recorded_hour(...)`
  so completed hour slots flush when wall time jumps forward on phone sync
  (avoids multi-hour labeling skew).

## Bench measurement runbook

Physical levers can only be validated with a current meter. Use the
checklist in [README_SKETCH.md](README_SKETCH.md) "Power audit run" — the
software side gives you the logs to correlate against.

## TODO: verify nRF52840 DC-DC hardware

Before enabling `POWER_DC_DC_ENABLE=true` on production builds:

- Confirm which schematic part is the nRF52840 DC-DC power inductor, not an
  RF/filter inductor.
- Verify `DCC`, `DCCH`, and `VDDH` connections, inductor value, capacitor
  values, and placement against the Nordic nRF52840 reference design.
- Confirm the assembled PCB actually has the expected L/C values populated.
- Reflash a diagnostic build with `DEBUG_LEVEL=DEBUG_LEVEL_INFO` and
  `POWER_DC_DC_ENABLE=true`; verify BLE advertises and `PWR: DCDCEN=1` appears
  before measuring current.

## TODO: explore MPU6050 wake-on-motion (incremental idle improvement)

Cycle mode (~1.25 Hz) keeps predictable samples but still wakes the IMU on a
fixed schedule when still. **Wake-on-motion** (motion interrupt / minimal
monitoring, then full rate after INT) may shave **a few µA** of average idle
current **if** the MPU share of “LP sleep ~5 µA” is material — often secondary
to BLE advertising/connection, so **measure before investing** (same bench
runbook as above).

Scope when picking it up:

- Datasheet-accurate motion-detect register path vs current `imu_enter_low_power`
  cycle mode; INT pin handling (motion IRQ vs data-ready).
- State machine: idle monitor ↔ full sampling; debounce / false-wake vs missed
  gentle motion; keep hourly activity semantics honest.
- A/B firmware: average µA still, tag on collar, compare to cycle LP baseline.

## TODO: deep-dive field drain (under ~24 h per charge)

Field case: tag battery **runs dry in about a day** — treat as **open** until a
measured breakdown exists. Shorter fast advertising and IMU LP tuning are
**incremental**; they do **not** close this by themselves.

When investigating, split the problem:

- **Instrument** average current by mode (Joulescope / µA meter on coin cell):
  LP still, slow advertising, connected idle (75 ms / latency 8), active sync
  burst — same runbook as [README_SKETCH.md](README_SKETCH.md).
- **Duty cycle** in the wild: fraction of time **connected** vs **advertising**
  only; long connections or chatty phone behavior dominate quickly.
- **IMU path**: % of wall time at **25 Hz** vs **cycle LP**; borderline threshold
  oscillation keeps the tag in high-rate sampling.
- **Cell**: usable mAh above cutoff vs nominal CR2477; self-discharge / cold.
- **Software sanity**: unintentional **debug** builds (CDC wait, verbose logs),
  stuck states that prevent sleep.

Goal: either a **weighted µA budget** that explains the short runtime or a
**targeted P0 fix** (firmware, BLE policy, or hardware) backed by traces.
