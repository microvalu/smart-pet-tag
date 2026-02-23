/*
 * storage.h - Append-only hour log on internal flash
 *
 * Every hour a 7-byte HourRecord is appended to /hours.bin.
 * On sync the whole file is read and sent.  On ACK it is deleted.
 * No daily grouping.  No limit.  Just hours until synced.
 */

#ifndef STORAGE_H
#define STORAGE_H

#include "types.h"

bool storage_init(void);
bool storage_append_hour(const HourRecord *rec);
int  storage_send_all(void);
void storage_clear(void);

#endif /* STORAGE_H */
