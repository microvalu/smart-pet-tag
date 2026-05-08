# Post-mortem log — design proposal

> **Status:** design only, **no code yet**. Open for review before implementation.
> Drives field validation for [issue #26](issue-26/investigation.md) and any
> future runtime-hang investigation. Sibling to the [MLP wire spec](mlp-spec.md).

## Why

[Issue #26](issue-26/investigation.md) is intermittent — only triggers ~2 h
after a fresh power cycle, only on a real collar in real conditions. UART
streaming requires a cable a pet can't wear, so the smoking gun for a field
hang is currently unreachable.

Goal: ship a production-posture firmware build that, when a tag wedges, lets
the app read back the **last few minutes of internal logs from before the
wedge** on the next sync after recovery. The post-mortem then tells us:

1. **When** the tag stopped progressing (timestamp of last alive line);
2. **What state** it was in (LP, advertising, connected, mid-sync);
3. **What it was doing** (last classification, last BLE event, last RTC tick);
4. *Maybe*, if a fault handler runs before reset, the **fault context** (PC, LR,
   error code) — see "Out of scope for v1" below for what we punt on.

This doc covers the design decisions. The implementation lands in a separate
PR(s) once the design is reviewed.

## Goals and non-goals

**In scope (v1):**

- Persistent ring-buffered log on the tag, written by a `pmlog_write()` macro.
- Hand-off over BLE to the app on the next sync after recovery.
- Heartbeat lines once per minute so silence-after-X is detectable.
- BLE / IMU / RTC state-transition lines (existing `DBG_INFO` content, routed
  to the ring instead of UART).
- App-side storage of the retrieved log (per-pet, per-session) and a UI to
  share or open it.

**Out of scope (v1):**

- Fault PC + stack trace capture. Adds linker work + assembly. Worth a v2
  once we know the field needs it. v1's silence-after-heartbeat already tells
  us "hung at minute X."
- Streaming logs while the tag is *running* — too much BLE traffic, too much
  battery. Post-mortem retrieval only.
- Structured log records (binary tags, key-value). v1 is plain text entries
  for human reading; we can switch later if it pays off.
- Log levels / filtering. Single level: "things you'd want at INFO."
- Server upload of logs. Local on phone only — pet-collar data is not personal,
  but we don't ship telemetry.

## Storage tier — why flash, not RAM

Three tiers with materially different recovery stories:

| Tier | Survives soft RESET? | Survives battery-pull? | Power cost | Practical size |
|---|---|---|---|---|
| `noinit` RAM region (linker section) | Yes | **No** — power loss zeros it | ~0 | a few KB |
| `NRF_POWER->GPREGRET` / `GPREGRET2` | Yes | No | ~0 | 8 bytes total |
| LittleFS file or dedicated flash sector | Yes | **Yes** | meaningful | up to MBs |

The field signature for #26 is *"only battery-pull recovers"*. RAM-only buffers
vanish at recovery time, which is exactly the moment we want to read them.
Soft RESET (which a frustrated user might press first) also clears RAM on
many fault-state paths.

**Decision: flash-backed ring buffer**, stored as a LittleFS file at
`/postmortem.log`, sibling to `/hours.bin`, `/last_sync.bin`, `/calib.bin`
(see [config.h:312-316](../hardware/firmware/config.h#L312-L316)). LittleFS is
already mounted, already wear-leveled, already used by the firmware — no new
storage subsystem.

Tradeoff accepted: every write is a flash erase/program in the worst case.
Mitigated by the RAM front buffer below.

## Architecture

```
┌────────────────┐  pmlog_write()    ┌─────────────────┐  flush_timer (5min)   ┌──────────────────┐
│ firmware code  │ ───────────────▶  │ RAM front buf   │ ──────────────────▶  │ /postmortem.log  │
│ (any subsystem)│                   │ ~16 entries     │  or buf-half-full    │ ring buffer in   │
└────────────────┘                   │ (~1 KB)         │  or fault handler    │ LittleFS (~32 KB)│
                                     └─────────────────┘                       └──────────────────┘
                                                                                       │
                                                              BLE_CMD_READ_POSTMORTEM  │
                                                              (0x06)                   ▼
                                                                              ┌──────────────────┐
                                                                              │ phone app        │
                                                                              │ - notify stream  │
                                                                              │ - per-pet store  │
                                                                              └──────────────────┘
```

### RAM front buffer

- ~1 KB (16 entries × 64 B). Written by `pmlog_write()` directly.
- Flushed to `/postmortem.log` on whichever fires first:
  - **5-minute periodic timer** (covers happy-path drift),
  - **Half-full threshold** (covers burst writes, e.g. during a sync session),
  - **Best-effort flush from fault / app_error handler** before
    `NVIC_SystemReset()` (so fault context survives).
- On power loss without a flush, the last few minutes of in-RAM entries are
  lost — acceptable trade for ~98% of writes never touching flash.

### Flash ring buffer

- File: `/postmortem.log`. Fixed size: **32 KB** (8 sectors × 4 KB).
- Layout: 16-byte header + N × 64-byte entries.
- `write_index` in the header advances on each flush; oldest entries are
  overwritten when the ring wraps. `entry_count` clamps at the ring size.
- Newest write wins. There is no per-entry CRC in v1 — corruption is rare and
  the cost of one garbled line is acceptable; if field reports show otherwise,
  add CRC in v2.

### Header (16 bytes, little-endian)

```
Offset  Size  Field
  0      4    magic           = 0x504D4C47 ('GLPM')
  4      1    version         = 1
  5      1    entry_size      = 64
  6      2    ring_capacity   = 510 (entries)
  8      2    write_index     0..ring_capacity-1
 10      2    entry_count     0..ring_capacity (saturating)
 12      4    boot_count      uint32 LE — incremented on every boot
```

`boot_count` lets the app distinguish "tag rebooted N times since the last
log read" from "tag has been alive the whole time," which matters for #26
where the user only knows "I battery-pulled it once today."

### Entry (64 bytes, little-endian)

```
Offset  Size  Field
  0      4    millis_at_write   uint32 LE — millis() at the moment the entry
                                  was buffered (NOT at flush)
  4      4    wall_unix         uint32 LE — RTC wall-clock seconds, or 0 if
                                  never synced
  8      1    flags             bit 0 = pre-fault (written from fault handler)
                                  bit 1 = boot marker
                                  bits 2-7 reserved
  9      1    msg_len           1..55
 10     54    msg               UTF-8 bytes, null-padded
```

54 bytes of message is enough for `"PWR-AUDIT: vbat=2950mV LP=1 adv=1 conn=0 still_ms=4123 A=29s R=392s T=422s"`
(72 chars) when minimally trimmed, or for any of the existing `DBG_INFO`
lines if they're shortened by removing duplicated context. The macro will
truncate to fit.

A capacity of 510 entries × 64 B = 32 640 B + 16 B header = 32 656 B
(consumed: ~32 KB; native LittleFS block is 4 KB so 8 blocks).

## What we log

Source-of-truth list — every `pmlog_write()` site planned for v1:

| Origin | Cadence | Example line |
|---|---|---|
| heartbeat (new) | once per minute | `ALIVE t=12345678 loops=1024 lp=1 adv=1 conn=0` |
| boot | once per boot | `BOOT v3.0.0 board=2 prof=custom` (also sets entry flag bit 1) |
| BLE on_connect | per event | `BLE conn hdl=2 batt=2950mV` |
| BLE on_disconnect | per event | `BLE disc reason=0x13` |
| BLE sync start / send / wait / ack / done | per event | `Sync: 14 records sent, waiting ACK` |
| RTC sync from phone | per event | `RTC sync 2026-05-08T11:24:09Z` |
| RTC hour close | per event | `RTC hour close 2026-05-08T11 active=29s rest=3571s` |
| IMU LP enter / exit | per event | `IMU: low-power cycle mode` / `IMU: normal mode (25 Hz) reason=lp_vote` |
| Factory reset | per event | `RST: factory reset` |
| Power audit | once per minute (existing) | `PWR-AUDIT: vbat=... ...` |
| Fault handler (if/when added) | once before reset | `FAULT pc=0x123 lr=0x456 type=hard` (entry flag bit 0) |

These already exist as `DBG_INFO` calls. Implementation pattern is to wrap
`DBG_INFO(fmt, ...)` so it writes both to UART (when `DEBUG_LEVEL >= INFO`)
*and* to the ring (always, when the post-mortem feature is compiled in).
That keeps the diff small and the call sites unchanged.

## Power and wear budget

### Per write

- RAM `pmlog_write()`: a `vsnprintf` + memcpy. Negligible (~10 µs CPU).
- Flush of 16 entries (1 KB) into LittleFS: amortized one 4 KB sector erase
  + one 4 KB program ≈ 50 µA·s on nRF52840 internal flash.
- Pre-fault flush of partial buffer: same cost. One per crash.

### Per day

Cadence assumptions for a typical pet:

| Source | Lines/h | Lines/day |
|---|---|---|
| ALIVE heartbeat | 60 | 1 440 |
| PWR-AUDIT | 60 | 1 440 |
| BLE events (~3 sync sessions/day) | ~5 | ~30 |
| RTC hour close | 1 | 24 |
| IMU LP transitions (~10/h on a moderately active pet) | 10 | 240 |
| **Total** | **~135** | **~3 175** |

3 175 lines × 64 B = ~200 KB written per day → ~200 flush cycles/day to a
32 KB ring → cycle the same logical block ~6×/day → with LittleFS wear
leveling across 8 blocks, ~0.75 erase/block/day.

At 100 000 erase cycles per block lifetime: **~365 years per block**, well
beyond the cell's 6–9-month battery life. Wear is not the binding constraint.

### Battery cost

200 flushes/day × 50 µA·s/flush = 10 mA·s/day = 0.0028 mAh/day. Against a
CR2477's ~120 mAh usable capacity, that's <0.003% per day, or ~0.5%
over a 6-month life. **Acceptable for production.**

If the cadence balloons (e.g. a debug build with 1-second heartbeat), this
math reverses fast — keep heartbeat at 1/min in production.

## BLE retrieval protocol

New command byte on the time characteristic:

```
BLE_CMD_READ_POSTMORTEM = 0x06
```

(Slots in cleanly with the existing list at
[config.h:304-308](../hardware/firmware/config.h#L304-L308): 0x01 sync,
0x04 calibrate, 0x05 factory reset.)

Wire pattern mirrors ROM sync, so the app can reuse most of `BleService.performRomSync`'s
plumbing:

```
App                       Tag
 │                         │
 │── 0x06 ───────────────▶│  read post-mortem
 │◀── 16 B header ────────│
 │◀── 64 B entry ─────────│
 │◀── 64 B entry ─────────│
 │◀── ... ────────────────│
 │◀── 64 zero bytes ──────│  end marker
 │── 7 B time ───────────▶│  ACK (no flash mutation)
```

Differences from ROM sync:

- Tag does **not** clear `/postmortem.log` after retrieval. The ring keeps
  rolling so the next sync can still see recent context. The app dedupes by
  `(boot_count, write_index)`.
- End marker is **64** zero bytes (matches entry size), not 15.
- The 7 B time ACK is reused (consistent with ROM sync), but the firmware
  no longer needs to gate on it for state-machine correctness — keep it
  for protocol uniformity.

## App integration

### When the app reads the post-mortem

1. **Auto-read on every successful connect** if `boot_count` from the most
   recent header in the local store is older than the tag's current. (Cheap;
   reads only what's new.)
2. **Manual button** on the pet detail screen ("Get tag logs") for ad-hoc
   pulls during field debugging.

Both paths converge on the same retrieval routine.

### Where logs land on the phone

- One file per pet, one section per `boot_count`, in app documents
  directory: `pet_logs/<pet_id>/<boot_count>.log`.
- Plain UTF-8, one entry per line:
  `[T+12345s wall=2026-05-08T11:24:09Z f=0] PWR-AUDIT: ...`
- "Share" affordance to export to Files / email / a bug report.

### App-side change surface

- New `BleService.readPostMortem(petId)` method; ~50 lines, mirrors
  `performRomSync` but writes to a file instead of the SQLite activity store.
- New screen / button on `PetDetailScreen` ("Get tag logs"). Optional:
  surface "Tag rebooted N times since last sync" if `boot_count` jumped >1.
- No DB schema changes (logs are flat files).

## Validation plan

Before declaring v1 done:

1. **Unit-ish bench validation.** Build with `--debug-level 3`, run on Feather,
   trigger known events (sync, calibrate, factory reset, manual reboot),
   verify `/postmortem.log` contents match expected order via app retrieval.
2. **Pre-fault flush test.** Trigger a deliberate `app_error_handler` call
   (e.g. via a hidden BLE command that writes 0xDEAD to NVMC), reset, retrieve
   log, confirm the partial-buffer flush captured the last in-RAM entries.
3. **Power audit on bench.** Build with internal log on, no UART, measure idle
   vs a build without internal log. Delta should be within ~5 µA.
4. **Field test for #26.** Hand 3–5 collars to field testers running the
   diagnostic-production build. On any reported hang: battery-pull, sync,
   pull `/postmortem.log` via app, attach to issue. Look for the silence-gap
   signature in the heartbeat sequence.

## Open questions (decide during implementation)

- **Should `boot_count` increment on hard fault → reset, or only on a clean
  reboot?** Argument for "always": app needs to know the ring may have wrapped
  during the crash. Argument for "only clean": clean separation of fault
  cycles. Default proposal: increment on every boot, with a flag in the boot
  marker entry indicating the previous reset reason
  (`NRF_POWER->RESETREAS`).
- **Should the heartbeat interval be a build-time `#define` or runtime-tunable
  via a BLE write?** Build-time is simpler; runtime opens the door to "raise
  to 10/min during a debug session." Default proposal: build-time `#define`
  in `config.h` (`POSTMORTEM_HEARTBEAT_MS`, default 60000).
- **Is 32 KB the right ring size?** At 135 lines/h that's 3.7 h of context.
  More than enough for #26's 2 h pattern. Smaller ring means less retrieval
  time over BLE; larger ring means more context. Default proposal: 32 KB,
  revisit after first field run.
- **Should log retrieval be opt-in per build?** A `POSTMORTEM_ENABLE` flag
  lets us cleanly disable for the absolute-lowest-power production cut. Default
  proposal: on by default once validated; build flag exists as an escape.

## Implementation sketch (for the future PR)

Approximate file/code surface, in order of dependency:

1. New `hardware/firmware/postmortem.cpp` + `.h` — ring buffer, RAM front,
   `pmlog_init()`, `pmlog_write(level, fmt, ...)`, `pmlog_flush()`,
   `pmlog_dump_to_ble(send_chunk_cb)`.
2. `hardware/firmware/debug.h` — wrap `DBG_INFO` so INFO lines also go to the
   ring. (Conditional on `POSTMORTEM_ENABLE`.)
3. `hardware/firmware/config.h` — defaults: `POSTMORTEM_ENABLE=true`,
   `POSTMORTEM_HEARTBEAT_MS=60000UL`, `POSTMORTEM_RING_BYTES=32768UL`,
   `POSTMORTEM_PATH="/postmortem.log"`, `BLE_CMD_READ_POSTMORTEM=0x06`.
4. `hardware/firmware/ble_handler.cpp` — handle 0x06 command, reuse the
   notify path used by ROM sync.
5. `hardware/firmware/firmware.ino` — periodic flush-timer + heartbeat, hook
   into `loop()`. `pmlog_init()` called in `setup()` before `ble_init()`.
6. App: `lib/services/ble_service.dart` — `readPostMortem()`. New file format
   parser. New per-pet log-store path.
7. App: `lib/screens/pet_detail_screen.dart` — "Get tag logs" button +
   share/export.
8. Tests: parser tests for the file format; integration tests for the
   notify-stream consumer; firmware-config asserts for the new knobs.

Total estimated effort (informed guess, not a commitment): **~1 dev-week**
firmware + **~2 dev-days** app, plus bench validation. Larger than a
patch-level fix; smaller than a feature. Ships gated by `POSTMORTEM_ENABLE`
so it can be turned off if the field reveals an issue.

## Forward references

- [docs/issue-26/investigation.md](issue-26/investigation.md) — should add a
  one-paragraph note in its bench plan: "second-stage validation uses the
  post-mortem log proposed here once it lands."
- [docs/mlp-spec.md](mlp-spec.md) — should add the 0x06 command + the
  post-mortem wire format alongside the existing ROM sync section once the
  feature lands.
