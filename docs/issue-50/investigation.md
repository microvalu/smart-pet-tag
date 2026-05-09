# Issue #50 — Pre-sync hour records bucketed at 1970-01-01

## What was wrong

Field report 2026-05-09 ~22:54 ICT: activity chart showed bars at 12 AM
when local time was 10 PM.

Pipeline trace (phone parser, sync flow, screen tz math, app filters,
`WALL_TIME_SPEEDUP`) — all correct. The bug is in firmware: before the
phone has set wall time at least once, the RTC sits at Unix epoch 0
(`s_sync_unix_sec = 0` in [rtc.cpp](../../hardware/firmware/rtc.cpp)),
so any `HourRecord` written during that window has `year=1970,
month=1, day=1, hour=N` where `N` is elapsed-since-boot. Phone parser
renders them literally → "12 AM Jan 1 1970" → leftmost bucket on the
chart.

The unsynced window opens on:

- First-ever boot.
- `--format-fs` / `--clear-storage` flash (wipes `/last_sync.bin`).
- Brown-out before `/last_sync.bin` is ever written.

A partial implicit guard already shipped earlier (`rtc.year < 2020`
checks in `rtc_wall_unix_now` and `rtc_check_and_write_hours`), so most
fresh records were already protected. The user's symptom was likely
stale 1970 records that pre-dated that guard.

## The fix (three layers, all in PR #51)

| Layer | Where | Guarantees |
|---|---|---|
| 1 — write-time guard | `rtc_check_and_write_hours()` early-returns on `!s_time_synced` | Tag never persists a 1970-stamped record to flash. |
| 2 — wire-time guard | `ble_execute_sync()` returns the all-zero end marker if `!rtc_is_time_synced()` | Tag never streams records over BLE without time set this session. The phone's existing ACK path re-sends time and unlocks the next sync. |
| 3 — pre-sync ring + back-fill | `pre_sync_tick()` (snapshots) + `backfill_pre_sync_records()` (anchors) | Pre-sync activity goes to a 24-entry RAM ring with placeholder y/m/d/h. The first time-sync stamps each entry at `sync_bucket_start - (count - i) × STORE_BUCKET_SECONDS` and persists. No data loss for typical pre-pairing wear. |

`s_time_synced` is set in `rtc_record_sync_point()` (not
`rtc_set_time()`) so it's atomic with `s_sync_unix_sec`. Cleared by
`rtc_reset_for_factory_reset()`.

RAM cost: 24 × 15 B `HourRecord` ≈ 360 bytes. Buffer cap is 24 hours;
beyond that, newer entries are dropped (rare path).

## Bench verification

`flutter test` does **not** compile the sketch. Hardware verification:

1. `scripts/compile-production-firmware.sh prod -p PORT --format-fs` —
   wipes `/last_sync.bin` to reproduce the unsynced window.
2. Wait 30+ min without opening the app.
3. Open the app, sync.
4. Expected: chart shows back-filled records at the correct *real*
   hours that elapsed since boot. Zero records labeled 1970.
5. Regression: re-flash without `--format-fs`, sync, leave for 2 h,
   sync again; the `/last_sync.bin` restore path keeps working.

If the symptom returns after this fix, reopen #50 with the bench log.
