# esp32_pet_tag_mock/ - ESP32 Mock Device

Arduino sketch that simulates a pet activity tag over BLE for testing
the Flutter app without real hardware.

## Quick Start

1. Open `esp32_pet_tag_mock.ino` in Arduino IDE.
2. Board: **ESP32 Dev Module**.
3. Upload and open Serial Monitor at 115200 baud.
4. Scan from the Flutter app - device appears as `smart-pet-tag-ESP32`.

## BLE Interface

| Item | Value |
|---|---|
| Device name | `smart-pet-tag-ESP32` |
| Service UUID | `4fafc201-1fb5-459e-8fcc-c5c9c331914b` |
| Characteristic | `beb5483e-36e1-4688-b7f5-ea07361b26a8` (R/W/N) |

## Commands

| Command | Action |
|---|---|
| `SYNC_START` | Begin streaming 24 hours of mock activity data |
| `SYNC_STOP` | Abort an in-progress sync |

## Data Format

JSON batches sent via BLE notifications:

```json
{"batch":[{"timestamp":1704067200,"activities":{"sleep":0.850,"rest":0.100,"walk":0.000,"run":0.000}}, ...]}
```

Followed by `{"sync_complete":true,"totalRecords":24}`.

## Mock Data Patterns

| Time of day | Sleep | Rest | Walk | Run |
|---|---|---|---|---|
| 22:00 - 06:00 | High | Low | None | None |
| 06:00 - 12:00 | Medium | Medium | Medium | Low |
| 12:00 - 18:00 | Low | Medium | High | Medium |
| 18:00 - 22:00 | Medium | Medium | Low | Low |

Values are normalised so each hour sums to 100%.

## Also In This Directory

`NRF52_Tracker-main/` contains the real nRF52840 pet tracker firmware,
Python gateway scripts, and PCB design files. See its own
`NRF_NATIVE_CODE/nrf_sen_senter2/README_SKETCH.md` for firmware documentation.
