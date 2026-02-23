/*
 * types.h - Data structures for PET-TRACKER-ROM firmware
 *
 * HourRecord: 7-byte timestamped hourly summary.
 *   Appended to flash every hour, sent on sync, cleared on ACK.
 *   No daily grouping, no slot limit.  Just hours until synced.
 */

#ifndef TYPES_H
#define TYPES_H

#include <stdint.h>
#include "config.h"

/* ── HourRecord (7 bytes) ────────────────────────────────────────
 *
 * [ year 2B ][ month 1B ][ day 1B ][ hour 1B ][ packed 2B ]
 *
 * Packed activity (16 bits):
 *     15 ──── 9 │ 8 ──── 2 │ 1 ─ 0
 *     sleep %   │ walk %   │ turns
 * ─────────────────────────────────────────────────────────────── */

#define HOUR_RECORD_SIZE 7

struct __attribute__((packed)) HourRecord {
    uint16_t year;
    uint8_t  month;
    uint8_t  day;
    uint8_t  hour;
    uint16_t packed;
};

_Static_assert(sizeof(HourRecord) == HOUR_RECORD_SIZE,
               "HourRecord must be exactly 7 bytes");

#define PACK_HOUR(sleep_pct, walk_pct, turns) \
    ((uint16_t)( (((uint16_t)(sleep_pct) & 0x7F) << 9) | \
                 (((uint16_t)(walk_pct)  & 0x7F) << 2) | \
                 ((uint16_t)(turns)      & 0x03) ))

#define UNPACK_SLEEP(packed)    (((packed) >> 9) & 0x7F)
#define UNPACK_WALK(packed)     (((packed) >> 2) & 0x7F)
#define UNPACK_TURNOVER(packed) ((packed) & 0x03)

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
