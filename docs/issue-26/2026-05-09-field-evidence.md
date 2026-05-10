# Issue #26 — 2026-05-09 field-evidence update

> **Status:** field data captured via the pmlog ring buffer landed in PR #44.
> Updates the verdict in [`investigation.md`](./investigation.md) — does not
> replace it. Two separate user-reported off-events were dumped over BLE.

## What we got

Two `# post-mortem log v1` ring dumps retrieved from the tag after the user
re-seated the CR2477 to recover. The user described the events as "the tag
went off, I had to re-insert the battery to make it live again":

1. **10 AM event** — `boot=75 entries=60/60 write_index=16`
2. **1 AM event** — `boot=18 entries=60/60 write_index=35` (the boot-counter
   regression vs. dump 1 implies a flash/reflash in between; not load-bearing
   for this analysis)

## What the dumps rule out

The pre-bench doc ranked five suspects. The new evidence narrows it sharply.

| # | Suspect (from `investigation.md`)                              | New verdict | Reasoning |
| - | -------------------------------------------------------------- | ----------- | --------- |
| 1 | SoftDevice radio wedge / bare-loop wedge                       | **Ruled out** | Last log line before each silence is a normal `motion=` / `IMU: normal mode` entry, not stale `PWR-AUDIT` cadence. `ALIVE t=15127696 loops=285304138 lp=1` ~10 s before the off-event proves the loop was iterating at full LP cadence (~18.8k iter/s). Nothing was wedged. |
| 2 | `lastRecordedHourIndex` corruption                             | **Not relevant to this off-event** | Loop was running, hour writes would have continued. Kept open as a separate watchdog item but not the cause here. |
| 3 | **Battery rail brown-out** at lower cell state                 | **Ruled in** | See below — the off-event coincides with motion-triggered IMU exit from LP. Reset reason on the recovery boot is `0x00000000` (clean power-on, not WDT, not BOR-flagged-by-software). |
| 4 | Stack overflow in IMU LP path                                  | **Unlikely** | No fault / assert / corrupt log line before silence; clean motion-event log right up to the boundary. |
| 5 | #27 sync-stall propagating                                     | **Not applicable** | `adv=0 conn=1` for the duration of dump 2, no sync was in progress. |

## What the dumps rule in (suspect #3, with detail)

The 1 AM dump's tail captures the failure boundary directly:

```
[T+15145.883s] Rest [LP] A=0s R=2421s     ← still LP, still parked
[T+15152.439s] IMU: normal mode (25 Hz)   ← motion → exit LP
[T+15152.439s] motion=0.96 ... Active     ← sample rate 1.25 Hz → 25 Hz
                                            (log truncates here — POR follows)
…
[T+0.957s f=0x02] BOOT v3.0.0 boot=16 reset=0x00000000   ← cold boot 1
[T+0.831s f=0x02] BOOT v3.0.0 boot=17 reset=0x00000000   ← cold boot 2
[T+0.707s f=0x02] BOOT v3.0.0 boot=18 reset=0x00000000   ← settled
[T+1.181s ] pmlog: ready (boot=18)
[T+10.295s] BLE: connected, battery=1508mV (0%)
```

This signature — `IMU exits LP → 25 Hz sample step → log cuts → multiple cold
power-on resets in quick succession → settle → resume normally` — is the
classic depleted-coin-cell load-step collapse:

1. CR2477 with elevated ESR (whether from depletion, cold, or both) holds VDDH
   adequately at the IMU's 1.25 Hz LP cadence and BLE connected-but-idle load.
2. Motion event drives IMU into 25 Hz normal mode. Sample-rate step + whatever
   incidental radio work (LL maintenance) lands inside the same loop iteration
   pulls a current spike the cell cannot supply at its present ESR.
3. VDDH droops below REG0's hold-up. SoC POR's. RESETREAS records nothing
   because the rail collapsed too fast for the BOR comparator's flag to latch
   reliably (or it latched but was lost when the rail came back too low to
   hold the retention domain).
4. The bypass cap + cell recover briefly, the chip boots, but at near-empty
   cell the same load-step kills it again — hence `boot 16 → 17 → 18` in
   ~ a second.
5. User physically removes the cell (allows the cell + bypass cap a longer
   open-circuit recovery), re-seats. Cold cell delivers enough current for one
   clean boot. The tag survives until the next motion event repeats the cycle.

The 10 AM dump showed the same shape on a more dramatic scale: 43 cold boots
between `boot=32` and `boot=75` in ~130 ms — consistent with cell-holder
spring-contact bounce on physical re-seat, not with a soft fault.

## Why RESET-button doesn't recover but battery-pull does

The hypothesis from `investigation.md` (RESET doesn't fully re-init SoftDevice
from a wedged state) was the right intuition for a **wedge** scenario. For a
**rail-brown-out** scenario the explanation is different:

- RESET button = `SYSRESETREQ` → clean SoftDevice re-init, **but the rail
  state stays as-is**. The depleted cell is right back at its load operating
  point, and the next IMU/radio activity collapses the rail again.
- Battery pull = open-circuit cell rest + bypass cap discharge → cell recovers
  some surface charge → re-seat delivers a fresh inrush capable of carrying
  one clean boot.

This matches what the user reports and what the dumps show.

## Why #44's watchdog didn't save this

PR #44 added the WDT, the SoftDevice fault handler, and the pmlog ring. The
WDT only fires on a **soft hang** (loop stops feeding it). In this failure
mode the loop never hangs — the SoC POR's directly. WDT post-mortem flag
would have been set if WDT had triggered the reset; instead `RESETREAS=0`.
So the WDT is doing its job (the post-mortem ring **did** capture the boot
storm and the pre-failure tail, which is what we wanted for this triage), but
the WDT alone cannot prevent rail-collapse-class events.

## Caveat — the pre-failure voltage trend is unreliable

The PWR-AUDIT lines before the 1 AM event read `vbat=673mV / 664mV / 668mV`,
which is below REG0's hold-up while the SoC is demonstrably running. Those
numbers are a misread, tracked separately on `fix/issue-45-battery-curve`
(see [`docs/issue-45/findings.md`](../issue-45/findings.md)). We therefore
**cannot** use those values to confirm that the cell was at low SoC at
failure time. The structural evidence above (load-step → POR storm → recover
on physical re-seat) is what supports suspect #3, not the voltage numbers.

The same branch adds `raw=` (SAADC count) to PWR-AUDIT. Once that lands and
the next field dump arrives, we will know the actual cell trend across the
~4 h LP-rest window leading into the off-event.

## Proposed next steps (revised from `investigation.md` Mitigation Options)

The original A / B / C menu was scoped for suspect #1. With suspect #3 ruled
in, the cost-effective steps shift:

### Step 1 — confirm the cell's role (cheap, low-risk)

- After #45's `raw=` diagnostic lands and another field session is captured,
  read the actual cell trend across the ~4 h LP-rest window. If raw count is
  trending downward consistent with depletion: confirmed. If it is flat at a
  bogus value: the channel itself is broken and we cannot use this branch as
  a power-rail signal at all.
- Bench: log a fresh CR2477 + a known-depleted CR2477 in an identical tag.
  Trigger an artificial motion event by tapping the case. Compare the IMU LP
  → normal-mode boundary on a scope (VDDH probe, SAADC trigger output, IMU
  INT1) — if the depleted cell shows VDDH dipping below REG0 hold-up at the
  step but the fresh cell does not, suspect #3 is confirmed end-to-end.

### Step 2 — once confirmed, reduce the load-step magnitude

Cheaper than swapping cells / batteries:

- **Don't take the IMU back to 25 Hz immediately.** A two-stage LP-exit
  (1.25 Hz → 6.25 Hz briefly → 25 Hz) lets the cell recover between steps.
  Cost: a fraction of a second of motion-classification lag.
- **Stagger BLE LL maintenance** away from IMU LP-exit. The current loop runs
  IMU classification and BLE work in the same iteration; if motion fires at
  the same wall-tick as a connection event, the load step is double.
- **Inrush limit on coin-cell holder** — if the rail droop is partly from
  the holder's contact resistance + cell ESR, a small cap (already present
  on the schematic? confirm) close to VDDH absorbs the step. This is a
  hardware ECO tracked elsewhere, not a firmware change.

### Step 3 — make the failure visible to the user

Independent of fixing #26:

- When the post-boot battery read is below the curve's "20 % knee"
  (`<=2200 mV` per [`ble_handler.cpp:80`](../../hardware/firmware/ble_handler.cpp#L80)
  on the #45 branch), advertise a "low battery" flag in the manufacturer-data
  payload so the app can warn the user before the tag drops out.
- Track this on a separate issue — keeps #26's scope tight.

### Step 4 — defer (was Mitigation A/B in the original doc)

The WDT and SoftDevice fault handler from #44 stay. We do **not** need to
revisit them for this off-event class. If a future field dump shows a
**soft-hang** signature (last log line is mid-`PWR-AUDIT`, no boot storm, WDT
RESETREAS bit set on recovery boot), suspect #1 is back on the table and the
original A/B/C menu applies.

## Summary

| Question                                          | Pre-bench answer               | After 2026-05-09 dumps |
| ------------------------------------------------- | ------------------------------ | ---------------------- |
| What killed the tag at the 2 h mark?              | "Likely SoftDevice wedge"      | Power-rail collapse on motion-triggered IMU LP-exit, on a near-empty cell |
| Would a watchdog have recovered it?               | "Probably yes"                 | No — `RESETREAS=0` (POR), not WDT-triggered. Chip already POR'd; WDT not in the path |
| Why doesn't RESET button work?                    | "SoftDevice not fully re-init" | Cell is at its load-collapse point; SYSRESETREQ doesn't change rail state, next motion repeats the kill |
| Why does battery-pull work?                       | "Full POR re-inits stack"      | Cell + bypass cap get an open-circuit rest; one re-seat carries one clean boot from inrush |
| Is #26 the same root cause as #19?                | "Possibly, both power-class"   | Stronger now — #19 is "battery depletes within 24 h" — same physics, different observed symptom |
