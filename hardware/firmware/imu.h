/*
 * imu.h - MPU6050 accelerometer driver and activity classifier
 *
 * Configures sample rate, DLPF, and data-ready interrupt.
 * Provides accelerometer reading with I2C error checking,
 * MLP binary classification (active vs rest, single threshold),
 * and die temperature reading.
 */

#ifndef IMU_H
#define IMU_H

#include "types.h"

imu_err_t   imu_init(void);
imu_err_t   imu_read_and_classify(ActivityState *state, float *out_motion);
const char *imu_activity_label(void);
bool        imu_activity_is_active(void);
bool        imu_data_ready(void);
int8_t      imu_read_temperature(void);

void        imu_enter_low_power(void);
void        imu_exit_low_power(void);
bool        imu_is_low_power(void);

bool        imu_calibrate(void);
bool        imu_load_calibration(void);

#endif /* IMU_H */
