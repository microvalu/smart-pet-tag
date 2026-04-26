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

static volatile bool _data_ready = false;
static bool _low_power = false;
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
    return (float)IMU_SAMPLE_RATE_HZ;
#endif
}

static void data_ready_isr(void) {
    _data_ready = true;
}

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
    return IMU_OK;
}

/* ── Check if new data is available ──────────────────────────────── */

bool imu_data_ready(void) {
#if POWER_IMU_USE_INTERRUPT
    if (_data_ready) return true;

    uint32_t now = millis();
    float hz = imu_effective_sample_rate_hz();
    if (hz < 0.5f) hz = 0.5f;
    uint32_t expect_ms = (uint32_t)(1000.0f / hz + 0.5f);
    if (expect_ms < 2u) expect_ms = 2u;
    /* No successful read in ~1.5 sample periods: poll anyway (stuck / missed
     * INT, INT not wired) so ms_total still advances. */
    uint32_t stall_ms = expect_ms + expect_ms / 2u + 50u;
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

/* ── Step counter: windowed peak with dynamic threshold ──────────── */

static void step_detect(ActivityState *state, float motion) {
    state->step_buf[state->step_buf_idx] = motion;
    state->step_buf_idx++;
    if (state->step_buf_idx >= STEP_WINDOW_SAMPLES) {
        state->step_buf_idx = 0;
        state->step_buf_full = true;
    }

    if (!state->step_buf_full) return;

    /* Recompute window min/max */
    float wmin = state->step_buf[0];
    float wmax = state->step_buf[0];
    for (int i = 1; i < STEP_WINDOW_SAMPLES; i++) {
        if (state->step_buf[i] < wmin) wmin = state->step_buf[i];
        if (state->step_buf[i] > wmax) wmax = state->step_buf[i];
    }
    state->step_dyn_min = wmin;
    state->step_dyn_max = wmax;

    float threshold = (wmax + wmin) * 0.5f;

    if ((wmax - wmin) < STEP_AMP_GATE) {
        state->step_debounce   = 0;
        state->step_above_threshold = false;
        return;
    }

    bool above = (motion > threshold);

    /* Positive crossing: was below, now above */
    if (above && !state->step_above_threshold) {
        if (state->step_debounce >= STEP_MIN_SAMPLES) {
            state->cnt_steps++;
            state->step_debounce = 0;
        }
    }

    state->step_above_threshold = above;
    state->step_debounce++;
}

/* ── Read accelerometer and classify activity ────────────────────── */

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

    /* Wall-time weight for this sample (normal vs cycle mode differ by ~20×). */
    float hz = imu_effective_sample_rate_hz();
    if (hz < 0.5f) hz = 0.5f;
    uint32_t dms = (uint32_t)(1000.0f / hz + 0.5f);
    if (dms < 1u) dms = 1u;
    if (dms > 2000u) dms = 2000u;

    /* ── Classify ──────────────────────────────────────────────── */
    state->ms_total += dms;

    if (motion > TH_RUN) {
        state->ms_run += dms;
        state->is_sleeping = false;
        state->sleep_timer_ms = 0;
    } else if (motion > TH_WALK) {
        state->ms_walk += dms;
        state->is_sleeping = false;
        state->sleep_timer_ms = 0;
    } else {
        state->ms_sleep += dms;
        state->sleep_timer_ms += dms;

        if (state->sleep_timer_ms >= SLEEP_STILL_MS) {
            if (!state->is_sleeping) {
                state->is_sleeping = true;
                state->last_static_x = ax;
            } else if (fabsf((float)(ax - state->last_static_x) / ACCEL_SCALE) > TH_ROLL) {
                state->cnt_turns++;
                state->last_static_x = ax;
            }
        }
    }

    /* ── Step detection ────────────────────────────────────────── */
    step_detect(state, motion);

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
    _data_ready = false;
    DBG_INFO("IMU: low-power cycle mode\n");
}

void imu_exit_low_power(void) {
    if (!_low_power) return;

    mpu_write_reg(MPU_PWR_REG, 0x01);
    mpu_write_reg(MPU_PWR_MGMT_2, 0x07);
    mpu_write_reg(MPU_CONFIG_REG, IMU_DLPF_MODE);
    mpu_write_reg(MPU_SMPLRT_DIV, IMU_SAMPLE_DIV);

    _low_power = false;
    _data_ready = false;
    DBG_INFO("IMU: normal mode (%d Hz)\n", IMU_SAMPLE_RATE_HZ);
}

bool imu_is_low_power(void) {
    return _low_power;
}

/* ── Human-readable label ────────────────────────────────────────── */

const char *imu_activity_label(float motion, bool is_sleeping) {
    if (is_sleeping) return "Sleep";
    if (motion > TH_RUN)  return "Run";
    if (motion > TH_WALK) return "Walk";
    return "Idle";
}

/* ── IMU calibration ─────────────────────────────────────────────── */

bool imu_calibrate(void) {
    if (_low_power) imu_exit_low_power();

    float sx = 0, sy = 0, sz = 0;
    int n = 0;
    unsigned long start = millis();
    /* Poll at IMU rate — do not use imu_data_ready() here. During a short
     * still period the INT line / ISR gating can stay false, yielding 0
     * samples and failed calibration (see "only 0 samples" in the log). */
    uint32_t sampleMs = 1000UL / (uint32_t)IMU_SAMPLE_RATE_HZ;
    if (sampleMs < 1U) sampleMs = 1U;

    while (millis() - start < CALIBRATION_DURATION_MS) {
        delay((unsigned int)sampleMs);
        _data_ready = false; /* do not let a stale flag confuse the main loop */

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
