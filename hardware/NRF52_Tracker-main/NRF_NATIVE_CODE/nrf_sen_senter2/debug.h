/*
 * debug.h - Compile-time filtered debug output
 *
 * Use the DBG_* macros. Messages below the configured DEBUG_LEVEL
 * compile away entirely (zero overhead in production).
 */

#ifndef DEBUG_H
#define DEBUG_H

#include "config.h"

void debug_init(unsigned long baud);
void debug_printf(const char *fmt, ...);
void debug_hex_dump(const uint8_t *data, uint16_t len);

#define DBG_ERROR(fmt, ...) \
    do { if (DEBUG_LEVEL >= DEBUG_LEVEL_ERROR)   debug_printf("[ERR] " fmt, ##__VA_ARGS__); } while (0)

#define DBG_WARN(fmt, ...) \
    do { if (DEBUG_LEVEL >= DEBUG_LEVEL_WARN)    debug_printf("[WRN] " fmt, ##__VA_ARGS__); } while (0)

#define DBG_INFO(fmt, ...) \
    do { if (DEBUG_LEVEL >= DEBUG_LEVEL_INFO)    debug_printf("[INF] " fmt, ##__VA_ARGS__); } while (0)

#define DBG_VERBOSE(fmt, ...) \
    do { if (DEBUG_LEVEL >= DEBUG_LEVEL_VERBOSE) debug_printf("[VRB] " fmt, ##__VA_ARGS__); } while (0)

#endif /* DEBUG_H */
