# Power-oriented firmware notes

- **`DEBUG_LEVEL`** default `ERROR` is set in `config.h`.

## Implemented: IMU low-power (item 3)

- **`IMU_STILL_ENTER_MS`**: 20 s of stillness (below walk threshold) before entering cycle mode (was 30 s) — faster path to low-power ~1.25 Hz when the pet is idle; raise if you see 25 Hz ↔ LP oscillation.
- **`IMU_LP_WAKE_CTRL`**: remains **0** (slowest cycle rate, best battery). Do not increase for field use unless you accept higher drain.

## Implemented: I2C / INT (item 4)

- In **`imu_data_ready()`** (`imu.cpp`): if the ISR bit is clear and **`MPU_INT_PIN` is LOW**, return false **without** reading `MPU_INT_STATUS` over I2C — avoids spurious I2C on BLE-only CPU wakes. If the pin is high, `INT_STATUS` is still polled as a fallback when the ISR is missed.
