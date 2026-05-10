#include <Arduino.h>
#include <Wire.h>
#include <math.h>
#include "imu.h"
#include "config.h"
#include "debug.h"
#include "globals.h"
#include <Adafruit_LittleFS.h>
#include <InternalFileSystem.h>
using namespace Adafruit_LittleFS_Namespace;

static float s_lp_motion_ring[TH_LP_INTEGRATION_SAMPLES];
static uint8_t s_lp_ring_count = 0;

static void imu_lp_integration_reset(void) {
    s_lp_ring_count = 0;
}

/* Push one motion sample; when ring is full, true iff at least
 * TH_LP_INTEGRATION_MIN_ABOVE of TH_LP_INTEGRATION_SAMPLES exceed TH_LP_SAMPLE_G. */
static bool imu_lp_integration_vote(float motion) {
    if (TH_LP_INTEGRATION_SAMPLES == 0 || TH_LP_INTEGRATION_MIN_ABOVE == 0) {
        return false;
    }
    if (s_lp_ring_count < TH_LP_INTEGRATION_SAMPLES) {
        s_lp_motion_ring[s_lp_ring_count++] = motion;
        if (s_lp_ring_count < TH_LP_INTEGRATION_SAMPLES) {
            return false;
        }
    } else {
        for (uint8_t i = 1; i < TH_LP_INTEGRATION_SAMPLES; i++) {
            s_lp_motion_ring[i - 1] = s_lp_motion_ring[i];
        }
        s_lp_motion_ring[TH_LP_INTEGRATION_SAMPLES - 1] = motion;
    }
    uint8_t above = 0;
    for (uint8_t i = 0; i < TH_LP_INTEGRATION_SAMPLES; i++) {
        if (s_lp_motion_ring[i] > TH_LP_SAMPLE_G) {
            above++;
        }
    }
    return above >= TH_LP_INTEGRATION_MIN_ABOVE;
}

static volatile bool _data_ready = false;
static bool          _low_power   = false;
static uint32_t      s_last_activity_sample_ms = 0;

/* LP-exit ramp deadline (#26 mitigation): when non-zero, the IMU is running
 * at IMU_LP_EXIT_RAMP_INTERMEDIATE_HZ rather than IMU_SAMPLE_RATE_HZ, and
 * imu_lp_exit_ramp_finish_if_due() will step it up to full rate at this
 * millis() value or later. Zero means "not in ramp" (the steady state both
 * before the ramp starts and after it completes). */
static uint32_t      _lp_exit_ramp_until_ms = 0;

#if POWER_IMU_USE_INTERRUPT
/* Last successful imu_read_and_classify; drives stall fallback below. */
static uint32_t s_last_imu_ok_ms = 0;
#endif

/* Effective sample rate at this moment (for wall-time weighting per sample). */
static float imu_effective_sample_rate_hz(void) {
#if !POWER_IMU_USE_INTERRUPT
    return (float)IMU_SAMPLE_RATE_HZ;
#else
    if (_low_power) {
        /* Match WAKE_FREQ in imu_enter_low_power: 0=1.25 1=5 2=20 3=40 Hz */
        static const float kCycleHz[] = {
            IMU_CYCLE_SAMPLE_RATE_HZ, 5.0f, 20.0f, 40.0f
        };
        uint8_t idx = IMU_LP_WAKE_CTRL & 3;
        return kCycleHz[idx];
    }
    if (_lp_exit_ramp_until_ms != 0) {
        return (float)IMU_LP_EXIT_RAMP_INTERMEDIATE_HZ;
    }
    return (float)IMU_SAMPLE_RATE_HZ;
#endif
}

static void data_ready_isr(void) {
    _data_ready = true;
}

static void imu_lp_exit_ramp_finish_if_due(void);

/* ── I2C helpers ─────────────────────────────────────────────────── */

static bool mpu_write_reg(uint8_t reg, uint8_t val) {
    Wire.beginTransmission(MPU_ADDR);
    Wire.write(reg);
    Wire.write(val);
    return Wire.endTransmission() == 0;
}

static bool mpu_read_reg(uint8_t reg, uint8_t *val) {
    Wire.beginTransmission(MPU_ADDR);
    Wire.write(reg);
    if (Wire.endTransmission(false) != 0) return false;
    if (Wire.requestFrom((uint8_t)MPU_ADDR, (uint8_t)1, (uint8_t)true) != 1)
        return false;
    *val = Wire.read();
    return true;
}

/* ── Initialisation ──────────────────────────────────────────────── */

imu_err_t imu_init(void) {
    Wire.setPins(SDA_PIN, SCL_PIN);
    Wire.begin();
    Wire.setClock(400000);

    uint8_t who;
    if (!mpu_read_reg(MPU_WHO_AM_I_REG, &who)) {
        DBG_ERROR("IMU: I2C NACK on WHO_AM_I\n");
        return IMU_ERR_COMM;
    }
    if (who != MPU_WHO_AM_I_VAL) {
        DBG_ERROR("IMU: WHO_AM_I 0x%02X, expected 0x%02X\n", who, MPU_WHO_AM_I_VAL);
        return IMU_ERR_WHOAMI;
    }

    /* Wake sensor, use X-axis gyro as clock (more stable) */
    if (!mpu_write_reg(MPU_PWR_REG, 0x01)) {
        DBG_ERROR("IMU: failed to wake sensor\n");
        return IMU_ERR_COMM;
    }

    /* Disable gyroscope to save power — we only need accelerometer */
    mpu_write_reg(MPU_PWR_MGMT_2, 0x07);

    /* Set DLPF for noise filtering */
    mpu_write_reg(MPU_CONFIG_REG, IMU_DLPF_MODE);

    /* Sample rate = 1 kHz / (1 + divider) */
    mpu_write_reg(MPU_SMPLRT_DIV, IMU_SAMPLE_DIV);

    /* Accel range ±4g */
    mpu_write_reg(MPU_ACCEL_CFG, 0x08);

#if POWER_IMU_USE_INTERRUPT
    /* Enable data-ready interrupt on INT pin */
    mpu_write_reg(MPU_INT_ENABLE, 0x01);

    pinMode(MPU_INT_PIN, INPUT_PULLDOWN);
    attachInterrupt(digitalPinToInterrupt(MPU_INT_PIN), data_ready_isr, RISING);
    s_last_imu_ok_ms = millis() - 3000u;
#endif

    DBG_INFO("IMU: MPU6050 ready @ %d Hz, DLPF=%d, gyro off\n",
             IMU_SAMPLE_RATE_HZ, IMU_DLPF_MODE);
    s_last_activity_sample_ms = millis();
    return IMU_OK;
}

/* ── Check if new data is available ──────────────────────────────── */

bool imu_data_ready(void) {
    imu_lp_exit_ramp_finish_if_due();
#if POWER_IMU_USE_INTERRUPT
    if (_data_ready) return true;

    uint32_t now = millis();
    float hz = imu_effective_sample_rate_hz();
    if (hz < 0.5f) hz = 0.5f;
    uint32_t expect_ms = (uint32_t)(1000.0f / hz + 0.5f);
    if (expect_ms < 2u) expect_ms = 2u;
    /* Poll if no good read for ~1.5 sample periods (missed INT / wiring).
     * In low-power cycle mode the nominal rate is ~1.25 Hz, so 1.5x ≈ 1.9 s.
     * That would have us hitting I2C every couple of seconds even when the
     * pet is still — clamp the stall fallback to a longer window so the LP
     * idle path stays cheap.  Real wakes still arrive via the data-ready
     * interrupt; this only governs the missed-INT recovery polling. */
    uint32_t stall_ms = expect_ms + expect_ms / 2u + 50u;
    if (_low_power && stall_ms < 5000u) stall_ms = 5000u;
    if ((uint32_t)(now - s_last_imu_ok_ms) >= stall_ms) {
        return true;
    }

    if (digitalRead(MPU_INT_PIN) == LOW) {
        return false;
    }
    uint8_t status;
    if (mpu_read_reg(MPU_INT_STATUS, &status) && (status & 0x01)) {
        return true;
    }
    return false;
#else
    return true;
#endif
}

/* ── Read accelerometer and classify activity ──────────────────────
 *
 * MLP: gravity-removed motion uses an asymmetric raw threshold classifier.
 * Any sample above TH_ACTIVE marks Active immediately. Rest is accepted only
 * after ACTIVITY_REST_CONFIRM_MS continuous milliseconds below TH_ACTIVE, so
 * brief pauses do not split Active/Rest/Active.
 *
 * In low-power cycle mode (~1.25 Hz), the last TH_LP_INTEGRATION_SAMPLES
 * motion values are tracked; if at least three of five exceed TH_LP_SAMPLE_G
 * (defaults: TH_LP_SAMPLE_G 0.1 g, TH_LP_INTEGRATION_MIN_ABOVE 3), that also
 * marks Active (mitigates undersampling without lowering TH_ACTIVE globally).
 */

imu_err_t imu_read_and_classify(ActivityState *state, float *out_motion) {
    _data_ready = false;

    Wire.beginTransmission(MPU_ADDR);
    Wire.write(MPU_ACCEL_REG);
    if (Wire.endTransmission(false) != 0) {
#if POWER_IMU_USE_INTERRUPT
        s_last_imu_ok_ms = millis();
#endif
        return IMU_ERR_COMM;
    }

    uint8_t got = Wire.requestFrom((uint8_t)MPU_ADDR, (uint8_t)6, (uint8_t)true);
    if (got < 6) {
#if POWER_IMU_USE_INTERRUPT
        s_last_imu_ok_ms = millis();
#endif
        return IMU_ERR_COMM;
    }

    int16_t ax = (Wire.read() << 8) | Wire.read();
    int16_t ay = (Wire.read() << 8) | Wire.read();
    int16_t az = (Wire.read() << 8) | Wire.read();

    float fx = ax / ACCEL_SCALE;
    float fy = ay / ACCEL_SCALE;
    float fz = az / ACCEL_SCALE;

    float raw_force = sqrtf(fx * fx + fy * fy + fz * fz);

    state->gravity_avg = state->gravity_avg * (1.0f - GRAVITY_EMA_ALPHA)
                       + raw_force * GRAVITY_EMA_ALPHA;

    float motion = fabsf(raw_force - state->gravity_avg);
    *out_motion = motion;

    uint32_t now_ms = millis();
    uint32_t dms = (s_last_activity_sample_ms == 0u)
                 ? 0u
                 : (uint32_t)(now_ms - s_last_activity_sample_ms);
    s_last_activity_sample_ms = now_ms;
    if (dms > ACTIVITY_COUNTER_MAX_SAMPLE_MS) {
        dms = ACTIVITY_COUNTER_MAX_SAMPLE_MS;
    }

    bool lp_vote = false;
    if (_low_power) {
        lp_vote = imu_lp_integration_vote(motion);
    }

    if (motion > TH_ACTIVE || lp_vote) {
        state->is_active = true;
        state->below_threshold_ms = 0;
    } else {
        if (state->below_threshold_ms < ACTIVITY_REST_CONFIRM_MS) {
            state->below_threshold_ms += dms;
            if (state->below_threshold_ms > ACTIVITY_REST_CONFIRM_MS) {
                state->below_threshold_ms = ACTIVITY_REST_CONFIRM_MS;
            }
        }
        if (state->below_threshold_ms >= ACTIVITY_REST_CONFIRM_MS) {
            state->is_active = false;
        }
    }

    state->ms_total += dms;
    if (state->is_active) {
        state->ms_active += dms;
    } else {
        state->ms_rest += dms;
    }

#if POWER_IMU_USE_INTERRUPT
    s_last_imu_ok_ms = millis();
#endif
    return IMU_OK;
}

/* ── Read MPU6050 die temperature ────────────────────────────────── */

int8_t imu_read_temperature(void) {
    Wire.beginTransmission(MPU_ADDR);
    Wire.write(MPU_TEMP_REG);
    if (Wire.endTransmission(false) != 0) return IMU_TEMP_ERROR;

    if (Wire.requestFrom((uint8_t)MPU_ADDR, (uint8_t)2, (uint8_t)true) != 2)
        return IMU_TEMP_ERROR;

    int16_t raw = (Wire.read() << 8) | Wire.read();
    float temp_c = (raw / 340.0f) + 36.53f;
    return (int8_t)temp_c;
}

/* ── Low-power cycle mode ─────────────────────────────────────────── */

void imu_enter_low_power(void) {
    if (_low_power) return;

    /*
     * MPU6050 cycle mode: the sensor sleeps and wakes at LP_WAKE_CTRL
     * frequency to take ONE accelerometer sample, then sleeps again.
     * Data-ready interrupt still fires at the reduced rate.
     *
     * PWR_MGMT_1: CYCLE=1 (bit 5), SLEEP=0 (bit 6), CLK_SEL=internal (0)
     * PWR_MGMT_2: LP_WAKE_CTRL (bits 7:6), gyro standby (bits 2:0=0x07)
     */
    mpu_write_reg(MPU_PWR_REG, 0x20);
    mpu_write_reg(MPU_PWR_MGMT_2, (IMU_LP_WAKE_CTRL << 6) | 0x07);

    _low_power = true;
    /* Cancel any pending LP-exit ramp — entering LP this fast means the brief
     * Active spike already ended. Without this clear, a stale deadline could
     * fire mid-cycle-mode and write SMPLRT_DIV unnecessarily. */
    _lp_exit_ramp_until_ms = 0;
    imu_lp_integration_reset();
    _data_ready = false;
    DBG_INFO("IMU: low-power cycle mode\n");
}

void imu_exit_low_power(void) {
    if (!_low_power) return;

    mpu_write_reg(MPU_PWR_REG, 0x01);
    mpu_write_reg(MPU_PWR_MGMT_2, 0x07);
    mpu_write_reg(MPU_CONFIG_REG, IMU_DLPF_MODE);

#if IMU_LP_EXIT_RAMP_MS > 0
    /* Two-stage LP-exit (#26 mitigation): step to an intermediate sample rate
     * for IMU_LP_EXIT_RAMP_MS first, then to the full rate. Halves the MCU
     * wake-and-I2C duty cycle for the first window after motion, which is the
     * exact moment the 2026-05-09 field dump caught the rail collapsing. */
    mpu_write_reg(MPU_SMPLRT_DIV, IMU_LP_EXIT_RAMP_DIV);
    uint32_t until = millis() + IMU_LP_EXIT_RAMP_MS;
    /* 0 is the "not in ramp" sentinel; on the rare millis() rollover where
     * (now + ramp_ms) lands exactly on 0, nudge by 1 ms so the deadline is
     * still observable. */
    _lp_exit_ramp_until_ms = (until == 0) ? 1u : until;
    DBG_INFO("IMU: LP-exit ramp @ %d Hz for %lu ms\n",
             IMU_LP_EXIT_RAMP_INTERMEDIATE_HZ,
             (unsigned long)IMU_LP_EXIT_RAMP_MS);
#else
    mpu_write_reg(MPU_SMPLRT_DIV, IMU_SAMPLE_DIV);
    _lp_exit_ramp_until_ms = 0;
    DBG_INFO("IMU: normal mode (%d Hz)\n", IMU_SAMPLE_RATE_HZ);
#endif

    _low_power = false;
    imu_lp_integration_reset();
    _data_ready = false;
}

/* Finish the LP-exit ramp if its deadline has passed. Cheap to call every
 * loop; no I2C unless the deadline actually elapsed. Called from
 * imu_data_ready() so the rate-step lands at the same checkpoint that the
 * loop is already polling, with no extra wakes. */
static void imu_lp_exit_ramp_finish_if_due(void) {
    if (_lp_exit_ramp_until_ms == 0) return;
    if ((int32_t)(millis() - _lp_exit_ramp_until_ms) < 0) return;
    mpu_write_reg(MPU_SMPLRT_DIV, IMU_SAMPLE_DIV);
    _lp_exit_ramp_until_ms = 0;
    DBG_INFO("IMU: ramp done, normal mode (%d Hz)\n", IMU_SAMPLE_RATE_HZ);
}

bool imu_is_low_power(void) {
    return _low_power;
}

/* ── Human-readable label (debug only) ────────────────────────────── */

const char *imu_activity_label(void) {
    return activity.is_active ? "Active" : "Rest";
}

bool imu_activity_is_active(void) {
    return activity.is_active;
}

/* ── IMU calibration ─────────────────────────────────────────────── */

bool imu_calibrate(void) {
    if (_low_power) imu_exit_low_power();

    float sx = 0, sy = 0, sz = 0;
    int n = 0;
    unsigned long start = millis();
    /* Time-based poll; imu_data_ready() can stay false during cal. */
    uint32_t sampleMs = 1000UL / (uint32_t)IMU_SAMPLE_RATE_HZ;
    if (sampleMs < 1U) sampleMs = 1U;

    while (millis() - start < CALIBRATION_DURATION_MS) {
        delay((unsigned int)sampleMs);
        _data_ready = false;

        Wire.beginTransmission(MPU_ADDR);
        Wire.write(MPU_ACCEL_REG);
        if (Wire.endTransmission(false) != 0) continue;
        if (Wire.requestFrom((uint8_t)MPU_ADDR, (uint8_t)6, (uint8_t)true) < 6) continue;

        int16_t ax = (Wire.read() << 8) | Wire.read();
        int16_t ay = (Wire.read() << 8) | Wire.read();
        int16_t az = (Wire.read() << 8) | Wire.read();

        sx += ax / ACCEL_SCALE;
        sy += ay / ACCEL_SCALE;
        sz += az / ACCEL_SCALE;
        n++;
    }

    if (n < 10) {
        DBG_ERROR("IMU: calibration failed — only %d samples\n", n);
        return false;
    }

    CalibData cal;
    cal.gx = sx / n;
    cal.gy = sy / n;
    cal.gz = sz / n;

    File f(CALIBRATION_PATH, FILE_O_WRITE, InternalFS);
    if (!f) { DBG_ERROR("IMU: can't write %s\n", CALIBRATION_PATH); return false; }
    size_t w = f.write((const uint8_t *)&cal, sizeof(cal));
    f.close();

    if (w != sizeof(cal)) { DBG_ERROR("IMU: calib write short\n"); return false; }

    activity.gravity_avg = sqrtf(cal.gx*cal.gx + cal.gy*cal.gy + cal.gz*cal.gz);
    DBG_INFO("IMU: calibrated gx=%.3f gy=%.3f gz=%.3f (%d samples)\n",
             cal.gx, cal.gy, cal.gz, n);
    return true;
}

bool imu_load_calibration(void) {
    File f(CALIBRATION_PATH, FILE_O_READ, InternalFS);
    if (!f || f.size() < (int)sizeof(CalibData)) return false;

    CalibData cal;
    if (f.read((uint8_t *)&cal, sizeof(cal)) != sizeof(cal)) {
        f.close();
        return false;
    }
    f.close();

    activity.gravity_avg = sqrtf(cal.gx*cal.gx + cal.gy*cal.gy + cal.gz*cal.gz);
    DBG_INFO("IMU: loaded calibration gx=%.3f gy=%.3f gz=%.3f\n",
             cal.gx, cal.gy, cal.gz);
    return true;
}
