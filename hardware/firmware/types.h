/*
 * types.h - Data structures for PET-TRACKER-ROM firmware
 *
 * HourRecord v1: 14-byte timestamped hourly summary.
 *   Appended to flash every hour, sent on sync, cleared on ACK.
 *   Versioned for forward/backward compatibility during OTA transitions.
 */

#ifndef TYPES_H
#define TYPES_H

#include <stdint.h>
#include "config.h"

/* ── HourRecord v1 (14 bytes, versioned) ─────────────────────────── */

#define HOUR_RECORD_VERSION 1
#define HOUR_RECORD_SIZE   14

struct __attribute__((packed)) HourRecord {
    uint8_t  version;        /* 1B  format version                              */
    uint16_t year;           /* 2B  calendar year                               */
    uint8_t  month;          /* 1B  1-12                                        */
    uint8_t  day;            /* 1B  1-31                                        */
    uint8_t  hour;           /* 1B  0-23                                        */
    uint8_t  sleep_pct;      /* 1B  0-100                                       */
    uint8_t  walk_pct;       /* 1B  0-100                                       */
    uint8_t  run_pct;        /* 1B  0-100 (stored explicitly, no derivation)    */
    uint16_t steps;          /* 2B  0-65535                                     */
    uint8_t  pos_changes;    /* 1B  0-255 (uncapped position changes)           */
    int8_t   temperature;    /* 1B  signed °C (MPU6050 die temperature)         */
    uint8_t  battery;        /* 1B  voltage in 10mV steps above 2.0V            */
};

_Static_assert(sizeof(HourRecord) == HOUR_RECORD_SIZE,
               "HourRecord must be exactly 14 bytes");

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
