#include <Arduino.h>
#include <Wire.h>
#include <math.h>
#include "imu.h"
#include "config.h"
#include "debug.h"

/* ── Initialisation ──────────────────────────────────────────────── */

imu_err_t imu_init(void) {
    Wire.setPins(SDA_PIN, SCL_PIN);
    Wire.begin();

    /* Verify device identity */
    Wire.beginTransmission(MPU_ADDR);
    Wire.write(MPU_WHO_AM_I_REG);
    if (Wire.endTransmission(false) != 0) {
        DBG_ERROR("IMU: I2C NACK on WHO_AM_I write\n");
        return IMU_ERR_COMM;
    }
    if (Wire.requestFrom((uint8_t)MPU_ADDR, (uint8_t)1, (uint8_t)true) != 1) {
        DBG_ERROR("IMU: WHO_AM_I read failed\n");
        return IMU_ERR_COMM;
    }
    uint8_t who = Wire.read();
    if (who != MPU_WHO_AM_I_VAL) {
        DBG_ERROR("IMU: WHO_AM_I 0x%02X, expected 0x%02X\n", who, MPU_WHO_AM_I_VAL);
        return IMU_ERR_WHOAMI;
    }

    /* Wake the sensor (clear SLEEP bit in PWR_MGMT_1) */
    Wire.beginTransmission(MPU_ADDR);
    Wire.write(MPU_PWR_REG);
    Wire.write(0x00);
    if (Wire.endTransmission() != 0) {
        DBG_ERROR("IMU: failed to wake sensor\n");
        return IMU_ERR_COMM;
    }

    DBG_INFO("IMU: MPU6050 ready (WHO_AM_I=0x%02X)\n", who);
    return IMU_OK;
}

/* ── Read accelerometer and classify activity ────────────────────── */

imu_err_t imu_read_and_classify(ActivityState *state, float *out_motion) {
    Wire.beginTransmission(MPU_ADDR);
    Wire.write(MPU_ACCEL_REG);
    if (Wire.endTransmission(false) != 0) {
        return IMU_ERR_COMM;
    }

    uint8_t got = Wire.requestFrom((uint8_t)MPU_ADDR, (uint8_t)6, (uint8_t)true);
    if (got < 6) {
        return IMU_ERR_COMM;
    }

    int16_t ax = (Wire.read() << 8) | Wire.read();
    int16_t ay = (Wire.read() << 8) | Wire.read();
    int16_t az = (Wire.read() << 8) | Wire.read();

    float fx = ax / ACCEL_SCALE;
    float fy = ay / ACCEL_SCALE;
    float fz = az / ACCEL_SCALE;

    float raw_force = sqrtf(fx * fx + fy * fy + fz * fz);

    /* Exponential moving average to track gravity baseline */
    state->gravity_avg = state->gravity_avg * (1.0f - GRAVITY_EMA_ALPHA)
                       + raw_force * GRAVITY_EMA_ALPHA;

    float motion = fabsf(raw_force - state->gravity_avg);
    *out_motion = motion;

    /* ── Classify ──────────────────────────────────────────────── */
    state->cnt_total++;

    if (motion > TH_RUN) {
        state->cnt_run++;
        state->is_sleeping = false;
        state->sleep_timer = 0;
    } else if (motion > TH_WALK) {
        state->cnt_walk++;
        state->is_sleeping = false;
        state->sleep_timer = 0;
    } else {
        state->cnt_sleep++;
        state->sleep_timer++;

        if (state->sleep_timer >= SLEEP_SAMPLE_CNT) {
            if (!state->is_sleeping) {
                state->is_sleeping = true;
                state->last_static_x = ax;
            } else if (fabsf((float)(ax - state->last_static_x) / ACCEL_SCALE) > TH_ROLL) {
                state->cnt_turns++;
                state->last_static_x = ax;
            }
        }
    }

    return IMU_OK;
}

/* ── Human-readable label ────────────────────────────────────────── */

const char *imu_activity_label(float motion, bool is_sleeping) {
    if (is_sleeping) return "Sleep";
    if (motion > TH_RUN)  return "Run";
    if (motion > TH_WALK) return "Walk";
    return "Idle";
}
