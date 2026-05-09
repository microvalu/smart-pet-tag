/*
 * rtc.h - Software clock and hourly packing
 *
 * Every hour: pack counters → append to flash → clear → keep going.
 * No slots, no daily limit.  Hours accumulate until synced.
 */

#ifndef RTC_H
#define RTC_H

#include <stdbool.h>
#include <stdint.h>
#include "types.h"

void rtc_set_time(uint16_t year, uint8_t month, uint8_t day,
                  uint8_t hour, uint8_t minute, uint8_t second);

/* Call after applying phone/stored time: remembers unix at sync + millis() for monotonic wall time. */
void rtc_record_sync_point(void);
void rtc_set_last_recorded_hour(uint16_t year, uint8_t month, uint8_t day,
                                uint8_t hour);
void rtc_check_and_write_hours(void);
void rtc_trigger_hour(void);
void rtc_pack_current_hour(HourRecord *out);
void rtc_reset_counters(void);

/* Wall unix (sync + scaled elapsed via WALL_TIME_SPEEDUP); 0 if clock not valid. */
uint32_t rtc_wall_unix_seconds(void);

/* True once rtc_record_sync_point() has run successfully with year >= 2020
 * (its early-return guard) since boot or factory reset. Used to gate
 * hour-bucket writing so pre-sync activity goes to the back-fill ring
 * instead of being stamped 1970-01-01 hour=N. See docs/issue-50/. */
bool rtc_is_time_synced(void);

/* Call after factory reset: invalidate wall clock, clear hour cursor (RAM).
 * Flash must already have removed /last_sync.bin via storage_factory_reset(). */
void rtc_reset_for_factory_reset(void);

#endif /* RTC_H */
