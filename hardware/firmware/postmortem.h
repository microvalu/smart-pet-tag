/*
 * postmortem.h — persistent ring of recent INFO log lines, kept in LittleFS so
 * a hung tag's last-known-alive history survives the battery-pull recovery
 * cycle and can be read back over BLE for #26 forensics.
 *
 * Writes go into a small RAM front buffer; pmlog_poll() flushes it to the
 * file every POSTMORTEM_FLUSH_INTERVAL_MS (or when the front buffer fills).
 * pmlog_send_all() streams the file over a notify callback for BLE retrieval.
 *
 * See docs/postmortem-log-design.md for the wire format and design rationale.
 */

#ifndef POSTMORTEM_H
#define POSTMORTEM_H

#include "config.h"

#if POSTMORTEM_ENABLE

#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Caller-supplied chunk emitter for pmlog_send_all. Returns false to abort
 * (e.g. BLE link dropped). The streamer hands chunks of <= 64 bytes (one
 * header / one entry / one end-marker per call). */
typedef bool (*pmlog_notify_cb)(const uint8_t *data, uint16_t len);

/* Initialize the module:
 *   - capture and clear NRF_POWER->RESETREAS so we know why we last reset;
 *   - open `/postmortem.log`; create + pre-zero if missing or version-mismatched;
 *   - bump boot_count, persist the header;
 *   - emit a boot-marker entry stamped with the prev RESETREAS bits.
 *
 * Call once in setup() AFTER storage_init() succeeds.
 */
void pmlog_init(void);

/* Buffered write, printf-style. Cheap (~µs); may opportunistically flush
 * if the RAM buffer fills. Safe to call from main-loop and BLE-callback
 * contexts (RAM buffer push runs inside a brief `noInterrupts` section).
 *
 * Messages longer than POSTMORTEM_ENTRY_MSG_MAX (54 B) are truncated.
 */
void pmlog_write(const char *fmt, ...) __attribute__((format(printf, 1, 2)));

/* Flush whatever's in the RAM front buffer to flash NOW. Cheap when buffer
 * is empty. Called from pmlog_poll() on a timer; can also be called from
 * a fault handler as a best-effort save before NVIC_SystemReset(). */
void pmlog_flush(void);

/* Periodic tick: emits a 1/min ALIVE heartbeat and runs the flush timer.
 * Call from the main loop. Cheap when nothing's due. */
void pmlog_poll(void);

/* Stream the entire ring file over the notify callback in chronological
 * order: 16-byte header, oldest entry first, ..., newest entry, then a
 * 64-byte end marker (all zeros). Returns true if the full stream landed,
 * false if the callback aborted mid-way (link dropped). The file is NOT
 * cleared after read; the app dedupes by (boot_count, write_index). */
bool pmlog_send_all(pmlog_notify_cb cb);

#ifdef __cplusplus
}
#endif

#else /* POSTMORTEM_ENABLE == false: compile-out path */

static inline void pmlog_init(void) {}
static inline void pmlog_write(const char *fmt, ...) { (void)fmt; }
static inline void pmlog_flush(void) {}
static inline void pmlog_poll(void) {}

#endif /* POSTMORTEM_ENABLE */

#endif /* POSTMORTEM_H */
