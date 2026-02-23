# IMU / MPU6050 rule-based activity classification (no ML)

Design notes for **compact, efficient, dynamic rule-based** classification of pet activity (rest / walk / run) from IMU data, aligned with research and current firmware.

---

## 1. Why rule-based (no ML)

- **Firmware constraints:** Limited RAM/CPU on tag MCU (e.g. nRF52, ESP32).
- **Interpretability:** Thresholds can be tuned per pet/mount without retraining.
- **Deployment:** No model weights or inference runtime; just thresholds and simple math.
- **Research:** Thresholding on magnitude is well-established for “Rest vs Active”; with care it can separate Walk vs Run.

---

## 2. Sensor: MPU6050

- **6-axis:** 3-axis accelerometer + 3-axis gyroscope (no magnetometer).
- **Accelerometer:** Linear acceleration (running, resting, posture).
- **Gyroscope:** Angular velocity (head shake, rolling, spinning).
- **I2C**, typical scaling: raw → Gs by dividing by **8192** (±4g) or **16384** (±2g); check datasheet for configured range.
- **DMP (optional):** Can provide quaternions for posture; not required for magnitude-only rules.

---

## 3. Core idea: vector magnitude (ignore orientation)

- **Formula:**  
  `magnitude = sqrt(ax² + ay² + az²)` in Gs (after scaling raw values).
- **Why:** Collar orientation changes; magnitude is orientation-invariant and separates “how much” movement (rest vs walk vs run).
- **Smoothing:** Low-pass to reduce noise, e.g.  
  `smoothMag = (smoothMag * 0.9) + (magnitude * 0.1)`  
  or use magnitude deviation from a running “gravity” baseline:  
  `motion = abs(rawMagnitude - gravityAvg)` with `gravityAvg` updated the same way.

---

## 4. Rule-based classification (pseudo-code)

```text
// Thresholds – tune per pet/sensor mount (e.g. collar vs harness)
THR_REST = 1.2   // max magnitude for “rest” (near 1g)
THR_WALK = 2.5   // above rest, below this = walk; above = run

magnitude = sqrt(ax² + ay² + az²) / scale;   // scale e.g. 8192 or 16384
smoothMag = (smoothMag * 0.9) + (magnitude * 0.1);

if (smoothMag < THR_REST)        → REST / SLEEP
else if (smoothMag < THR_WALK)   → WALK
else                             → RUN
```

**Current firmware alignment:**  
The tag uses **motion = |rawForce − gravityAvg|** with `TH_WALK`, `TH_RUN`, and a **sleep** state (low motion + timer + turn detection). Same idea: magnitude-based thresholds + smoothing; rest/sleep is “low motion,” walk/run are increasing motion bands.

---

## 5. Tips for accuracy (no ML)

| Tip | Description |
|-----|-------------|
| **Windowing** | Don’t label every sample. Over a short window (e.g. 1 s), count classifications; if >70% are “Walk,” treat the window as Walking. Reduces single spikes (e.g. scratch) from flipping state to Run. |
| **Zero-calibration** | At startup, with sensor still, read offsets for ax, ay, az and subtract them from raw values to remove bias. |
| **Scratch / head-shake** | High **gyro** (rotation) but only moderate **accel magnitude** often means scratching or head shake, not running. Optional: if `ω_high && magnitude_moderate` → treat as “other” or keep previous state instead of Run. |
| **Sample rate** | ~40 Hz is much better than 1 Hz for telling run vs walk (faster rhythm). Our tag loop ~50 Hz is adequate. |

---

## 6. Classification signatures (summary)

| State | Typical signature |
|-------|-------------------|
| **Rest** | Magnitude near 1g; little change; gravity dominates. |
| **Walk** | Low–moderate magnitude; steady, low-frequency rhythm. |
| **Run** | High magnitude; rapid, higher-frequency rhythm. |

---

## 7. Current tag firmware mapping

- **Magnitude:** `rawForce = sqrt(fx² + fy² + fz²)`, fx,fy,fz from accel (e.g. `/8192.0`).
- **Smoothing:** `gravityAvg = 0.9*gravityAvg + 0.1*rawForce`.
- **Motion:** `motion = abs(rawForce - gravityAvg)`.
- **Thresholds:** `TH_WALK`, `TH_RUN`; below walk = sleep/idle; turn detection via low motion + accel change `TH_ROLL`.
- **Packing:** Sleep % / Walk % / Run % (run derived as remainder) + turn count per hour, 55-byte daily log.

Possible firmware improvements without ML:

- **Windowing:** Use 1-second (or 500 ms) windows and majority vote before updating state.
- **Startup calibration:** Sample ax,ay,az while still; subtract offset before computing magnitude.
- **Scratch hint:** If gyro available, treat “high gyro + moderate magnitude” differently (e.g. don’t count as Run, or count as “other”).

---

## 8. References (conceptual)

- NIH / research: IMU for pet behavior (accelerometer, gyroscope), behavior recognition, health monitoring.
- MPU6050: 6-axis, I2C, DMP optional; magnitude + thresholds for rest/walk/run.
- Classification: Magnitude + low-pass + thresholds; windowing and calibration improve robustness; gyro can help separate scratch from run.

---

*This doc is for design and tuning. Actual thresholds and scaling live in the tag firmware (e.g. `TH_WALK`, `TH_RUN`, scale factor).*
