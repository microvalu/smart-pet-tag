/*
 * storage.h - Append-only hour log on internal flash
 *
 * Every hour a 15-byte HourRecord (v4 MLP) is appended to /hours.bin.
 * On sync the whole file is batch-read and sent.  On ACK it is deleted.
 */

#ifndef STORAGE_H
#define STORAGE_H

#include "types.h"

bool storage_init(void);
bool storage_append_hour(const HourRecord *rec);
int  storage_send_all(void);
int  storage_count(void);
void storage_clear(void);

/* Last sync timestamp: persisted so RTC starts correctly after power cycle */
bool storage_save_last_sync(uint16_t year, uint8_t month, uint8_t day,
                            uint8_t hour, uint8_t minute, uint8_t second);
bool storage_load_last_sync(uint16_t *year, uint8_t *month, uint8_t *day,
                            uint8_t *hour, uint8_t *minute, uint8_t *second);

void storage_factory_reset(void);

#endif /* STORAGE_H */
