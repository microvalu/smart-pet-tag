# Issue #26 — code-walk investigation (pre-bench)

> **Status:** speculation grounded in code evidence; **bench repro pending**.
> Recorded on branch `docs/issue-26-investigation` so it travels with the
> eventual fix PR. Modeled on [`docs/issue-34/investigation.md`][i34] (currently
> on `fix/issue-34-flash-no-advertise`).

[i34]: ../issue-34/investigation.md

## Field signature (recap)

- Tag runs ~2 h post-power-cycle, then **goes offline**: phone no longer sees
  it advertising and any open connection drops.
- Pressing **RESET does not recover** the tag.
- The **only observed recovery is removing the CR2477 cell** and re-inserting it.
- During the offline window the tag **records nothing** — syncing after the
  battery re-insert shows missing hour rows for the offline period.

## TL;DR

The firmware has **no watchdog**, **no fault handlers**, and the main-loop idle
call is a bare `sd_app_evt_wait()` with **no timeout**. Any stack wedge that
disables BLE/IMU/timer interrupts (most likely a SoftDevice fault inside the
radio or scheduler path) produces all four observed symptoms simultaneously:
no advertising, no record writes, RESET ineffective, only battery-pull
recovers. The fix shape will become clearer with one bench session, but the
direction is some combination of: HW watchdog, SoftDevice fault handler that
resets, and a sleep-with-timeout so the loop wakes defensively.

## Smoking gun #1 — bare `sd_app_evt_wait()`, no timeout

[hardware/firmware/power.cpp:48-71](../../hardware/firmware/power.cpp#L48-L71):

```c
void power_idle_until_event(void) {
#if POWER_USE_SLEEP
    uint8_t sd_en = 0;
    sd_softdevice_is_enabled(&sd_en);
    if (sd_en) {
        sd_app_evt_wait();    // ← blocks forever if no interrupts arrive
    } else {
        __WFE(); __SEV(); __WFE();
    }
#else
    delay(LOOP_DELAY_MS);
#endif
}
```

Called every iteration of `loop()` at
[hardware/firmware/firmware.ino:168](../../hardware/firmware/firmware.ino#L168).
If the SoftDevice's interrupt sources stop firing, the MCU sleeps forever.
There is no defensive periodic wake.

## Smoking gun #2 — no watchdog

A repo-wide grep for `WDT`, `NRF_WDT`, `watchdog`, `wdt_` returns **zero
hits**. The nRF52840 has a hardware WDT available; the firmware does not
configure it. This means a soft hang is permanent — the chip needs a brown-out
to recover. A POR-class reset clears the SoftDevice and SAADC state; the soft
RESET button on the nRF52840 (when not power-cycled) does not reliably re-init
SoftDevice from a wedged state, which matches the field observation that
**RESET doesn't help but battery-pull does**.

## Smoking gun #3 — no fault handlers

A repo-wide grep for `app_error_handler`, `softdevice_assert`,
`SoftDeviceAssertionHandler`, `HardFault_Handler` returns **zero hits**.
SoftDevice-level faults / asserts therefore default to whatever the Bluefruit /
Arduino runtime ships, which on nRF52 typically means "infinite loop with
NVIC disabled." From the outside this is indistinguishable from the wedge in
smoking gun #1.

## Why missing hour rows correlate with the offline window

Hour-row append happens only inside the main loop at
[hardware/firmware/firmware.ino:94](../../hardware/firmware/firmware.ino#L94):

```c
rtc_check_and_write_hours();
```

If `loop()` never iterates again (because `sd_app_evt_wait()` is wedged), no
hour rows are written. The tag's storage post-recovery showing **absent rows
for the offline period** (not zeros, not corrupt records — simply absent) is
exactly what an unreachable main loop produces.

This also distinguishes the failure mode from "tag still running, BLE only is
dead": that variant would still produce hour rows, and the user would only
notice on the next sync attempt. The reported field signature is the harder
case where the entire main loop has stopped.

## Why advertising stops at the same time

[hardware/firmware/ble_handler.cpp:174](../../hardware/firmware/ble_handler.cpp#L174):

```c
Bluefruit.Advertising.start(0);    // 0 = advertise indefinitely
```

Advertising is **not** programmed to stop after any timeout. So
"phone no longer sees the tag advertising" cannot be a programmed event — it
must be a stack wedge. `BLE_ADV_FAST_TIMEOUT_S=10`
([config.h:37-38](../../hardware/firmware/config.h#L37-L38)) only controls the
fast→slow advertising profile transition, not advertising-stop.

## Ranked suspect verdict

| # | Suspect | Confidence | Notes |
|---|---|---|---|
| 1 | **SoftDevice radio wedge** (no IRQs → bare `sd_app_evt_wait()` blocks forever → no advertising, no hour rows) | High | Predicts all four symptoms (no ads / no rows / RESET ineffective / battery-pull recovers) at once; unique among suspects in doing so. Serial log signature: `PWR-AUDIT:` cadence stops, `motion=` log stops, mid-sentence. |
| 2 | **`lastRecordedHourIndex` corruption** silently skipping `rtc_check_and_write_hours()` | Medium | Would explain missing rows but **not** loss of advertising or RESET-ineffective. Worth verifying state of `/last_sync.bin` and `lastRecordedHourIndex` after recovery. See [hardware/firmware/rtc.cpp](../../hardware/firmware/rtc.cpp). |
| 3 | **Battery rail brown-out** at lower cell state, leaving DC-DC/LDO in a stuck state on RESET | Medium | DC-DC is `false` on the custom PCB ([config.h:128-130](../../hardware/firmware/config.h#L128-L130)), so the LDO path is what's in use. A marginal CR2477 dipping below the SoC brown-out threshold for tens of ms could leave the rails in a half-state that survives a soft reset but not a battery pull. Serial-log signature: `PWR: DCDCEN/MAINREG/USBREG` line at boot would show abnormal regulator status if this path is suspect. |
| 4 | **Stack overflow in IMU LP path** corrupting SoftDevice state | Low | LP path is small; hard to overflow. But it is the longest-running code path; worth a `nrfutil` `--ram-check` or a `_Min_Heap_Size` audit. |
| 5 | **#27 sync stall propagating** (tag stuck in `SYNC_WAIT_ACK`, blocking `rtc_check_and_write_hours()`) | Already addressed | `rtc_check_and_write_hours()` runs unconditionally each loop and does not gate on `syncState`, so #27 alone does **not** explain missing rows. But #26 and #27 may share a deeper hang root cause (suspect #1). PR for #27 lands a backstop independently. |

## Bench repro plan

Goal: capture serial output across the moment of failure so we can pick
between suspects #1 and #3 and rule out #2.

### Build

PR 0 (`chore/compile-production-firmware-flags`) lands the flags this depends on.

```bash
scripts/compile-production-firmware.sh bench -p /dev/cu.usbmodemXXXX --debug-level 3
```

This produces a custom-PCB build with `DEBUG_LEVEL=3` (INFO logs), `DC-DC=false`,
production sleep + IMU IRQ on, flashed to a tag in DFU mode.

### Capture

1. Connect a USB-UART cable to UART TX/RX on the tag (CR2477 still seated).
2. [`scripts/monitor-serial.py`](../../scripts/monitor-serial.py) `/dev/cu.usbmodemXXXX` —
   timestamps every line, emits a `[silent for 30s]` heartbeat when the line
   stream goes quiet (so a wedge is visually obvious in the scroll), tees to
   `/tmp/issue26-bench-<UTC-ts>.log` by default, and auto-reconnects when the
   USB endpoint disappears (which it does the moment the tag wedges hard enough
   to drop off the bus, so a single capture session spans failure +
   battery-pull recovery cycles). Requires `pyserial` (`pip install pyserial`).
3. Leave the tag advertising for **≥3 hours** (cell freshly charged).
4. While capturing: do **not** sync from the phone (rules out #27 interaction
   on this run — book a separate bench for the sync-during-runtime variant).
5. Stop capture when the phone reports the tag has gone offline. The heartbeat
   line gives the wall-clock delta between the last real serial line and the
   first `[silent for 30s]` heartbeat — that delta is the failure window.

### Triage from the log

| Last-line signature | Suggests | Next step |
|---|---|---|
| `PWR-AUDIT:` cadence stops mid-stream, no error before | Suspect #1 (SoftDevice / bare-loop wedge) | Land HW watchdog + SoftDevice fault handler in a fix PR |
| `PWR-AUDIT:` continues but `motion=` lines stop | IMU IRQ wedge — not in suspect list yet, add to ranking | Investigate IMU LP transition, MPU6050 stuck slave |
| Last line shows `PWR: DCDCEN/MAINREG/USBREG` with abnormal status after a re-boot we didn't trigger | Suspect #3 (rail brown-out triggering MCU reset that doesn't fully re-init SoftDevice) | Lower brown-out threshold via `POWER->POFCON`; investigate cell ESR |
| Logs show `lastRecordedHourIndex` going backwards or `RTC: restored` mid-runtime | Suspect #2 | Audit `rtc.cpp` index handling |
| Hard fault / Bluefruit assert message before the silence | New suspect (depends on the assert) | Triage from the assert text |

### Belt-and-braces (optional second run)

If suspect #1 looks confirmed, before writing the fix run again with
`--sleep off`. That replaces `sd_app_evt_wait()` with a 10 ms `delay()` busy-wait
([power.cpp:69](../../hardware/firmware/power.cpp#L69)). If the symptom changes
from "permanent silence" to "10 ms-grain log churn after the failure" we have
direct confirmation that the wedge is in `sd_app_evt_wait()` and not upstream.

## Mitigation options (decide AFTER bench)

These are options, not commitments. The bench triage above selects between
them.

### A. Hardware watchdog (suspect #1 mitigation)

- Configure NRF_WDT for a 60 s reload window, fed each `loop()` iteration.
- Symptom changes from "permanent silence" to "≤60 s recovery loop." This is
  mitigation, not a root-cause fix — the bench log can still surface the cause
  if INFO logs are timestamped.
- Caveat: WDT in `WDT_CONFIG_SLEEP_Run` keeps ticking through sleep, so the
  loop must wake at least every 60 s. With BLE advertising at 10 ms intervals,
  this is comfortable; without active BLE the loop must rely on the IMU
  data-ready IRQ at 1.25 Hz minimum. Confirm both before lowering the timeout.
- Was attempted in the reverted [`ad797a7`](#) commit; that implementation is
  reusable. Reflog SHA `f8379829554a61f7fcef8353d6b2fabffd42d7c6` preserves it.

### B. SoftDevice fault / app-error handler that resets

- Override `app_error_handler` (and / or `_Error_Handler`, `HardFault_Handler`)
  to call `NVIC_SystemReset()` after logging the fault PC + context. Replaces
  "permanent infinite loop" with "POR-equivalent reset on a SoftDevice assert."
- Independent of, and complementary to, the WDT.

### C. Sleep-with-timeout

- Replace bare `sd_app_evt_wait()` with `sd_app_evt_wait()` followed by a
  RTC-driven max-sleep of e.g. 5 s. Loop wakes defensively, can re-arm
  advertising or check whether `Bluefruit.Advertising.isRunning()` returned
  false unexpectedly and restart it.
- This is the lightest-touch defensive option but does not address the case
  where the wedge is upstream of the sleep call.

### D. (Discard) Anything that masks the bug before bench data exists

The previous attempt landed all of A in one commit without bench data. That
turns "permanent hang" into "60 s reset loop occasionally yielding successful
operation" — which is **better field UX** but **worse diagnostic posture**:
the bench run that would have caught the root cause now restarts every 60 s
and the log is much harder to read. For the next iteration: bench first, A+B
together, with timestamped logs.

## Relationship to issue #27

Issue #27 (sync stuck on "Transferring data") may share root cause with #26.
The handler for #27's app-side stall and firmware-side `SYNC_ACK_DEADLINE_MS`
backstop is being shipped in PR `fix/issue-27-sync-stall` independently of this
investigation, because:

- The #27 fix is a defensible hardening regardless of #26's outcome.
- If #26 turns out to be SoftDevice-class (suspect #1), the #27 backstop alone
  will not save a tag stuck in suspect #1 — the loop never iterates so the
  deadline timer never fires. This is fine; #27's user-visible value is the
  app-side stall message, which fires regardless.

If the bench session reveals that #26's wedge is specifically inside a sync
state (rare; not currently leading suspect), #26 collapses into "fix #27 plus
WDT" and we re-rank from there.

## Why this is **not** a regression of merged PR #29

PR #29 added IMU LP tuning + Android GATT 133 mitigations + UI work; none of
the touched files contain any of the three smoking guns above. All three
weaknesses pre-date #29 and pre-date the field branch. The field bug is
a pre-existing gap that #29 did not exercise the same way.

## What this doc is **not**

- A fix. No code changes.
- A reason to delay the #27, #28, #30 PRs — those address independent symptoms.
- The final word on the root cause. It's the **map** the bench session needs.
