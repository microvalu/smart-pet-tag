/*
 * types.h - Data structures for PET-TRACKER-ROM firmware
 *
 * HourRecord v4 (MLP): 15-byte timestamped hourly summary —
 *   active_sec / rest_sec / total_sec + on-device activity_index.
 *   No walk, no run, no steps, no sleep on the wire — see docs/mlp-spec.md.
 *   Appended to flash every hour, sent on sync, cleared on ACK.
 *   Versioned for forward/backward compatibility during OTA transitions.
 */

#ifndef TYPES_H
#define TYPES_H

#include <stdint.h>
#include "config.h"

/* ── HourRecord v4 (15 bytes, versioned) ─────────────────────────── */

#define HOUR_RECORD_VERSION 4
#define HOUR_RECORD_SIZE   15

struct __attribute__((packed)) HourRecord {
    uint8_t  version;        /* 1B  format version (= 4)                        */
    uint16_t year;           /* 2B  calendar year                               */
    uint8_t  month;          /* 1B  1-12                                        */
    uint8_t  day;            /* 1B  1-31                                        */
    uint8_t  hour;           /* 1B  0-23                                        */
    uint16_t active_sec;     /* 2B  0-3600 wall-time seconds in ACTIVE          */
    uint16_t rest_sec;       /* 2B  0-3600 wall-time seconds in REST            */
    uint16_t total_sec;      /* 2B  0-3600 sample-weighted wall total           */
    uint8_t  activity_index; /* 1B  0-100, round(active_sec*100/total_sec)      */
    int8_t   temperature;    /* 1B  signed °C (MPU6050 die temperature)         */
    uint8_t  battery;        /* 1B  voltage in 10mV steps above 2.0V            */
};

_Static_assert(sizeof(HourRecord) == HOUR_RECORD_SIZE,
               "HourRecord must be exactly 15 bytes");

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

/* ── Activity counters (reset every hour) ──────────────────────────
 *
 * MLP: motion is binary — ACTIVE vs REST. Real elapsed milliseconds between
 * successful IMU reads are added to ms_active or ms_rest and to ms_total. No
 * walk/run buckets, no step counter, no sleep concept on the wire.
 */
typedef struct {
    float    gravity_avg;
    bool     is_active;
    uint32_t below_threshold_ms;
    uint32_t ms_active;
    uint32_t ms_rest;
    uint32_t ms_total;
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
