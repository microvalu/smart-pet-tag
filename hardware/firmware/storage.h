/*
 * storage.h - Append-only hour log on internal flash
 *
 * Every hour a 14-byte HourRecord is appended to /hours.bin.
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

#endif /* STORAGE_H */
