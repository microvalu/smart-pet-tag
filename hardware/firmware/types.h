/*
 * types.h - Data structures for PET-TRACKER-ROM firmware
 *
 * HourRecord v1: 14-byte timestamped hourly summary (pct fields, pos_changes).
 * HourRecord v2: (transitional, never shipped)
 * HourRecord v3: 18-byte timestamped hourly summary (seconds fields, total_sec).
 *   Appended to flash every hour, sent on sync, cleared on ACK.
 *   Versioned for forward/backward compatibility during OTA transitions.
 */

#ifndef TYPES_H
#define TYPES_H

#include <stdint.h>
#include "config.h"

/* ── HourRecord v3 (18 bytes, versioned) ─────────────────────────── */

#define HOUR_RECORD_VERSION 3
#define HOUR_RECORD_SIZE   18

struct __attribute__((packed)) HourRecord {
    uint8_t  version;        /* 1B  format version                              */
    uint16_t year;           /* 2B  calendar year                               */
    uint8_t  month;          /* 1B  1-12                                        */
    uint8_t  day;            /* 1B  1-31                                        */
    uint8_t  hour;           /* 1B  0-23                                        */
    uint16_t sleep_sec;      /* 2B  0-3600                                      */
    uint16_t walk_sec;       /* 2B  0-3600                                      */
    uint16_t run_sec;        /* 2B  0-3600                                      */
    uint16_t steps;          /* 2B  0-65535                                     */
    uint16_t total_sec;      /* 2B  0-3600                                      */
    int8_t   temperature;    /* 1B  signed °C (MPU6050 die temperature)         */
    uint8_t  battery;        /* 1B  voltage in 10mV steps above 2.0V            */
};

_Static_assert(sizeof(HourRecord) == HOUR_RECORD_SIZE,
               "HourRecord must be exactly 18 bytes");

typedef struct __attribute__((packed)) {
    float gx, gy, gz;
} CalibData;

/* ── Software clock ──────────────────────────────────────────────── */

typedef struct {
    uint16_t year;
    uint8_t  month;
    uint8_t  day;
    uint8_t  hour;
    uint8_t  minute;
    uint8_t  second;
} RtcTime;

/* ── Activity counters (reset every hour) ────────────────────────── */

typedef struct {
    float   gravity_avg;
    int16_t last_static_x;
    bool    is_sleeping;
    int     sleep_timer;
    long    cnt_sleep;
    long    cnt_walk;
    long    cnt_run;
    long    cnt_total;
    long    cnt_turns;

    /* step detection (windowed peak with dynamic threshold) */
    long    cnt_steps;
    float   step_buf[STEP_WINDOW_SAMPLES];
    uint8_t step_buf_idx;
    bool    step_buf_full;
    float   step_dyn_min;
    float   step_dyn_max;
    bool    step_above_threshold;
    int     step_debounce;
} ActivityState;

typedef enum {
    IMU_OK         =  0,
    IMU_ERR_COMM   = -1,
    IMU_ERR_WHOAMI = -2,
} imu_err_t;

typedef enum {
    SYNC_IDLE,
    SYNC_WAIT_ACK,
} sync_state_t;

#endif /* TYPES_H */
