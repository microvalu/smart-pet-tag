# Issue #50 — Pre-sync hour records bucketed at 1970-01-01 00:00

> Field-reported by the user 2026-05-09 ~22:54 ICT: the activity chart was
> showing bars at 12 AM when local time was 10 PM. Investigation traces
> the symptom to firmware bucketing activity from Unix epoch zero before
> the phone has set wall time at least once. This doc records the
> evidence so the next person doesn't re-derive it from scratch.

## TL;DR

The 15-byte `HourRecord` carries `year/month/day/hour` bytes that the
firmware writes literally from its internal RTC. Before the first
time-sync packet arrives from the phone, the firmware's RTC is `0` (Unix
epoch), so records get stamped `1970-01-01 hour=N` where `N` is the
elapsed-since-boot hour. The phone's parser is correct; it renders the
record exactly as written. The bug is the firmware logging records
before it knows wall time.

The fix has three layers (see "Fix outline" below). Briefly: pre-sync
activity is captured into a 24-entry RAM ring with placeholder
year/month/day/hour, and the first time-sync derives each entry's
absolute wall time from `sync_unix - hours_before × 3600` and persists
the records to flash. Brown-out before sync still loses the ring —
acceptable; the bug only happens on first-ever boot or post-clear-storage,
both rare paths.

## Symptom

- Phone chart shows activity bars at hour `0` (12 AM in the legend).
- Real local time at the moment of observation: ~22:00 ICT.
- Records do **not** show a 7-hour skew (would have been the UTC bug
  — see suspect 2 below; ruled out).
- Skew is exactly the elapsed-since-boot hour, not a fixed offset.

## Smoking gun (and the partial guard already in place)

[hardware/firmware/rtc.cpp:11-12](../../hardware/firmware/rtc.cpp#L11-L12):

```cpp
/* Monotonic unix: s_sync_unix_sec + (elapsed_ms × WALL_TIME_SPEEDUP) / 1000 */
static uint32_t s_sync_unix_sec = 0;
```

Default value is `0` — Unix epoch (1970-01-01 00:00 UTC). The wall-clock
helper at [rtc.cpp:72-83](../../hardware/firmware/rtc.cpp#L72-L83) **does**
already gate this:

```cpp
static uint32_t rtc_wall_unix_now(void) {
    if (rtc.year < 2020) return 0;
    /* … */
}
```

And [rtc_check_and_write_hours()](../../hardware/firmware/rtc.cpp#L267-L269)
returns early when `current_unix == 0`. So once PR #10's
restructuring shipped this guard, **fresh** records during the unsynced
window are already dropped silently.

So why did the user see hour=0 records at 22:54 ICT today? The most
likely explanation:

- **Stale `/hours.bin`** from before the guard was tightened (PR #10
  / `eb711c5` or earlier), persisting because today's flashes used
  `--clear-storage` (which **does** wipe LittleFS) but the records the
  user saw might be from a flash earlier in the cycle that did **not**
  use `--clear-storage` and let pre-guard records survive.
- The "show only selected day" filter from PR #43 hides 1970 records
  in the per-day view but a wider/all-time view leaks them through.

The current implicit guard works, but it's brittle — `rtc.year < 2020`
is an indirect proxy for "time has been set". Direct intent is clearer
and defends against subtle regressions if someone changes the BSS init
of `rtc` or adds a path that bumps `rtc.year` independently of
`s_sync_unix_sec`.

`s_sync_unix_sec` is **only** assigned in two places:

1. [rtc.cpp:92](../../hardware/firmware/rtc.cpp#L92) — `rtc_set_time()`,
   called from `on_time_write` ([ble_handler.cpp:103](../../hardware/firmware/ble_handler.cpp#L103))
   when the phone writes a 7-byte time-sync packet, **and** from
   [firmware.ino:62-64](../../hardware/firmware/firmware.ino#L62-L64) at
   boot when `storage_load_last_sync()` succeeds.
2. [rtc.cpp:304](../../hardware/firmware/rtc.cpp#L304) — reset to 0 (e.g.
   on a state-machine resync).

So the unsynced window opens whenever:

- **First-ever boot** — no `/last_sync.bin` to restore from.
- **`--format-fs` or `--clear-storage` flash** — wipes
  `/last_sync.bin`. (We used both today during PR #44 / #47 testing.)
- **Brown-out before first save** — the firmware saves last-sync to
  flash on every successful sync ACK, so this is rare but possible.

## Ranked suspect table (post-investigation)

| # | Suspect | Confidence | Status |
|---|---------|------------|--------|
| 1 | Firmware logs `HourRecord` with epoch-derived stamps before first time-sync | **High** | Confirmed — see smoking gun above. |
| 2 | App parses records as UTC instead of local | Low | Ruled out. [`hour_record_parser.dart`](../../lib/services/hour_record_parser.dart) uses local-time `DateTime` constructor. Would manifest as 7-hour skew (UTC+7), not 2 hours. |
| 3 | `WALL_TIME_SPEEDUP > 1` leaked from bench profile | Low | Ruled out. [config.h:231-233](../../hardware/firmware/config.h#L231-L233) defaults to `1`; production profile does not override. |
| 4 | Phone sends UTC instead of local | Low | Ruled out. [`BleService.syncTimeToTag()`](../../lib/services/ble_service.dart) uses `DateTime.now()` (local). |
| 5 | PR #43 "show only selected day" filter shifts hour buckets | Low | Ruled out. PR #43 only filters by date; doesn't transform hour values. |
| 6 | `pet_detail_screen.dart` does timezone math | Low | Ruled out. All `DateTime` constructions in the screen are local. |

The 2-hour observed skew at the user's report wasn't 7 hours, so suspect
1 is the only consistent fit: the tag had been running for ~2 hours
since boot when the user observed the chart, and pre-sync records were
sitting at hour `0`, `1` (still rendered as the `1970-01-01` row,
displayed at the leftmost bucket which is "12 AM" in the legend).

## Why the bug went unnoticed before today

- `firmware.ino:62-69` restores RTC from `/last_sync.bin` at boot, which
  is on every normal reboot path.
- The `--format-fs` / `--clear-storage` script flag has only been
  routinely used during the PR #44 / #47 / #48 development cycle today —
  before that, fresh-flash + cleared-storage was rare.
- Records dated `1970-01-01` would normally be filtered out of the
  per-day chart added in PR #43, masking the visible symptom.
- The user happened to view a surface (or had storage in a state) where
  the 1970 records broke through to a visible bucket.

## Fix outline (three layers, defense-in-depth)

**Layer 1 — write-time guard (the fix below):** firmware doesn't bucket
activity directly into `/hours.bin` until time is set.

**Layer 2 — wire-time guard (added on the same PR):** firmware refuses
to stream records over BLE until time is set this session. Even if a
malformed sync flow somehow writes `0x01` to the time characteristic
without first sending a valid 7-byte time packet, [`ble_execute_sync()`](../../hardware/firmware/ble_handler.cpp)
short-circuits to "send empty end marker", which lets the phone's existing
ACK path re-send time and unlock the next sync. Hard contract: **no
records leave the tag until wall time is known**. The phone's
[`BleService._performRomSyncBody`](../../lib/services/ble_service.dart)
already does time-then-sync ordering; the firmware-side guard is for
silent time-write failures and stale-flag reconnect races, not for
fixing the phone flow.

**Layer 3 — pre-sync hour ring + back-fill on time-sync (added on the
same PR):** instead of dropping pre-sync activity, the firmware buffers
a `HourRecord` snapshot at every elapsed-hour boundary into a 24-entry
RAM ring with placeholder `year/month/day/hour`. The first time-sync
that flips `s_time_synced` calls `backfill_pre_sync_records()`, which
derives each entry's wall-clock time from `sync_unix - hours_before_last
× STORE_BUCKET_SECONDS`, fixes up the placeholders, and persists them.
RAM cost: ~360 bytes (24 × 15 B HourRecord) plus a few state words.
Buffer cap is 24 hours; pre-sync wear beyond that drops newer entries
(rare in practice — first-contact pairing closes the unsynced window
within minutes for typical users).

### Layer 1: write-time guard

Two firmware changes in [rtc.cpp](../../hardware/firmware/rtc.cpp). The
flag flip lives in `rtc_record_sync_point()`, **not** `rtc_set_time()`,
so that `s_time_synced=true` is atomic with `s_sync_unix_sec` being
populated — the bucket-writer guard reads both, and flipping the flag
in `rtc_set_time()` would open a window of inconsistent state:

```cpp
static bool s_time_synced = false;

void rtc_record_sync_point(void) {
    if (rtc.year < 2020) return;          // existing guard
    millisAtSync = millis();
    s_sync_unix_sec = rtc_to_unix_seconds(&rtc);
    s_time_synced = true;                 // ← new (atomic with s_sync_unix_sec)
    /* layer-3 back-fill call goes here */
}

bool rtc_is_time_synced(void) {
    return s_time_synced;
}
```

Then gate the bucket-writing call in `rtc_check_and_write_hours()`:

```cpp
void rtc_check_and_write_hours(void) {
    if (!s_time_synced) return;     // ← new guard
    /* … existing body … */
}
```

`storage_load_last_sync()` at boot calls `rtc_set_time()` then
`rtc_record_sync_point()` ([firmware.ino:63-64](../../hardware/firmware/firmware.ino#L63-L64)),
so the flag is set on the post-reboot path automatically. The unsynced
window only stays open for first-ever-boot and post-clear-storage paths,
until the phone connects and writes the 7-byte time packet.

**Pre-sync activity is captured into a 24-entry RAM ring** and back-filled
when the first time-sync arrives — see Layer 3 above. We don't drop the
activity outright; the ring lets us recover it once we know wall time.

## Tests / verification

1. **Firmware-config test** — assert `rtc_is_time_synced()` exists and
   is `false` at module init. Add to
   [test/firmware/firmware_config_test.dart](../../test/firmware/firmware_config_test.dart)
   if a runtime assertion already exists nearby; otherwise this fix is
   firmware-only and `flutter test` won't exercise it.
2. **Bench repro** —
   `scripts/compile-production-firmware.sh prod -p PORT --format-fs`,
   wait 30 min without opening the app, then sync. Expect zero records
   labeled 1970 (vs the pre-fix behavior of N records, where N =
   elapsed hours since boot).
3. **Regression check** — confirm normal flow still works: flash without
   `--format-fs`, sync, leave for 2 h, sync again; expect the
   `last_sync.bin`-restored RTC path to keep working unchanged.

`flutter test` does **not** compile the firmware; collar / bench
verification is required before declaring this fixed.
