# Issue #45 — battery-read findings (post-merge of VDDH/5 channel switch)

Captured from two BLE-retrieved post-mortem ring dumps after the field session
on 2026-05-08 → 2026-05-09. Branch under test: `fix/issue-45-battery-curve`
with commits `11ea43a` (piecewise CR2477 curve) and `7cc3674` (read VDDH via
internal SAADC channel).

## What the dumps say

| Event              | Source                          | mV reported | Notes |
| ------------------ | ------------------------------- | ----------- | ----- |
| Re-insert (10 AM)  | `BLE: connected` post-boot      | 1560        | Same fresh boot, ~16 s in |
| Re-insert (1 AM)   | `BLE: connected` post-boot      | 1508        | Same path, fresh boot |
| LP rest (T+14529s) | `PWR-AUDIT` mid-run, IMU LP=1   | **673**     | Physically impossible while SoC running |
| LP rest (T+14829s) | `PWR-AUDIT` mid-run, IMU LP=1   | **664**     | Same |
| LP rest (T+15129s) | `PWR-AUDIT` mid-run, IMU LP=1   | **668**     | Same |

Both reads go through the same `battery_read_mv()` → `analogReadVDDHDIV5()`
path in [power.cpp:96-102](../../hardware/firmware/power.cpp#L96-L102), yet
they disagree by 2.4×. nRF52840's REG0 needs VDDH well above ~1.8 V to keep
VDD up; at 670 mV the chip would not be running, so the LP-mode reading is a
**misread**, not a real voltage.

The 1500–1560 mV reading is also suspect for a fresh CR2477 (nominal 3.0 V,
expected ~2.7 V at the SAADC after Q1/D1 drops), but it sits in a plausible
"depleted but alive" range so we cannot tell from the value alone whether the
post-boot path is right or just less wrong.

## Hypothesis

`analogReadVDDHDIV5()` is a one-shot helper that reconfigures the SAADC for
its own channel but inherits the BSP's last-set **resolution** and any
SoftDevice-driven mux state. When the radio is parked (`adv=0 conn=1` idle)
and the IMU is in its 1.25 Hz wake cadence, the SAADC may be returning a
stale latch or running with the wrong full-scale. `power_init()` calls
`analogReadResolution(BATTERY_ADC_RESOLUTION_BITS)` once at boot but nothing
re-asserts it before each LP-time read.

Two competing failure modes fit the data:

- **Count-side bug**: the channel returns a low raw count because gain or
  channel selection regressed; the math in
  [power.cpp:96-99](../../hardware/firmware/power.cpp#L96-L99) is fine. A
  raw count of ~151 → 670 mV after `× 3600 × 5 / 4095`.
- **Scale-side bug**: count is right but `BATTERY_ADC_REF_MV` /
  resolution-bits combination is wrong, and we should be dividing by a
  different full-scale.

We cannot tell which without seeing the raw count alongside vbat.

## What landed on this branch (this commit)

- `battery_read_raw_count()` exposes the SAADC count from the same channel.
- `PWR-AUDIT` now logs `vbat=… raw=…` so the next pmlog dump shows both.
  Cost: one extra SAADC sample per audit (every 5 minutes) and ~10 chars
  per log entry.

This is **diagnostic only** — no behaviour change to the curve or the BLE
report. After the next field session we expect to see one of:

- `raw=151 vbat=670mV` → scaling math is correct, the channel is wrong.
- `raw=343 vbat=670mV` (or similar mismatch) → math is wrong; check
  `BATTERY_ADC_REF_MV` and the resolution active at sample time.

## What is still TODO for #45

- After next dump: pick the correct fix path (re-assert
  `analogReadResolution()` per call vs. switch off `analogReadVDDHDIV5()`).
- Re-evaluate the piecewise curve in
  [ble_handler.cpp:75-83](../../hardware/firmware/ble_handler.cpp#L75-L83) once
  we trust the mV input.
- Sanity-check `lib/utils/battery_curve.dart` matches whichever set of knees
  we keep; the two must agree (per the comment at
  [ble_handler.cpp:73](../../hardware/firmware/ble_handler.cpp#L73)).

## Cross-references

- Related: **#26** — tag goes offline after ~2 h, only battery re-insert
  recovers. The same 2026-05-09 dump that exposed the bogus PWR-AUDIT mV
  reading **also** captured the offline event (motion-triggered IMU exit
  from LP, then power-on reset with `RESETREAS=0x00000000`). That evidence
  is being tracked on `docs/issue-26-investigation`, not here, because it
  is a power-rail story, not a curve-or-channel story.
