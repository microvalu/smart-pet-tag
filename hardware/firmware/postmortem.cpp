#include "postmortem.h"

#if POSTMORTEM_ENABLE

#include <Arduino.h>
#include <Adafruit_LittleFS.h>
#include <InternalFileSystem.h>
#include <bluefruit.h>
#include <string.h>
#include <stdarg.h>
#include <stdio.h>

#include "config.h"
#include "globals.h"
#include "rtc.h"
#include "imu.h"
#include "debug.h"

using namespace Adafruit_LittleFS_Namespace;

/* ── On-disk format ───────────────────────────────────────────────── */

#pragma pack(push, 1)
struct pmlog_file_header {
    uint32_t magic;          /* POSTMORTEM_MAGIC */
    uint8_t  version;        /* POSTMORTEM_VERSION */
    uint8_t  entry_size;     /* POSTMORTEM_ENTRY_SIZE */
    uint16_t ring_capacity;  /* POSTMORTEM_RING_CAPACITY */
    uint16_t write_index;    /* next position to write (0..capacity-1) */
    uint16_t entry_count;    /* saturating, 0..capacity */
    uint32_t boot_count;     /* incremented each pmlog_init() */
};

struct pmlog_entry {
    uint32_t millis_at_write;       /* millis() at buffer-push time */
    uint32_t wall_unix;             /* RTC seconds, 0 if never synced */
    uint8_t  flags;                 /* POSTMORTEM_FLAG_* */
    uint8_t  msg_len;               /* 1..POSTMORTEM_ENTRY_MSG_MAX */
    char     msg[POSTMORTEM_ENTRY_MSG_MAX];
};
#pragma pack(pop)

static_assert(sizeof(pmlog_file_header) == 16, "pmlog header must be 16 bytes");
static_assert(sizeof(pmlog_entry) == POSTMORTEM_ENTRY_SIZE,
              "pmlog entry must match POSTMORTEM_ENTRY_SIZE");

#define PMLOG_FILE_BYTES \
    (sizeof(pmlog_file_header) + \
     (uint32_t)POSTMORTEM_RING_CAPACITY * POSTMORTEM_ENTRY_SIZE)

/* ── Module state ─────────────────────────────────────────────────── */

static bool                  s_initialized      = false;
static pmlog_file_header     s_header           = {0};
static pmlog_entry           s_ram[POSTMORTEM_RAM_ENTRIES];
static volatile uint8_t      s_ram_count        = 0;
static volatile uint32_t     s_dropped_count    = 0;
static uint32_t              s_last_flush_ms    = 0;
static uint32_t              s_last_heartbeat_ms = 0;
static uint32_t              s_loop_count       = 0;

/* ── Helpers ──────────────────────────────────────────────────────── */

static uint32_t pmlog_wall_unix_now(void) {
    /* rtc_wall_unix_seconds returns 0 when the clock has never been synced
     * — that's the contract documented in rtc.h. We propagate the 0 so the
     * app knows the timestamp is monotonic-only (millis_at_write only). */
    return rtc_wall_unix_seconds();
}

static void pmlog_buffer_push(const char *msg, uint8_t len, uint8_t flags) {
    if (len > POSTMORTEM_ENTRY_MSG_MAX) len = POSTMORTEM_ENTRY_MSG_MAX;
    /* Capture the wall clock OUTSIDE the critical section — rtc reads
     * may touch the SoftDevice. */
    const uint32_t now_ms   = millis();
    const uint32_t wall_now = pmlog_wall_unix_now();

    noInterrupts();
    if (s_ram_count < POSTMORTEM_RAM_ENTRIES) {
        pmlog_entry *e = &s_ram[s_ram_count++];
        e->millis_at_write = now_ms;
        e->wall_unix       = wall_now;
        e->flags           = flags;
        e->msg_len         = len;
        memcpy(e->msg, msg, len);
        if (len < POSTMORTEM_ENTRY_MSG_MAX) {
            memset(e->msg + len, 0, POSTMORTEM_ENTRY_MSG_MAX - len);
        }
    } else {
        /* Buffer full and flush hasn't run — drop and account. Field
         * signature: a `pmlog: dropped N entries` line in the next
         * successful flush window. */
        s_dropped_count++;
    }
    interrupts();
}

static bool pmlog_write_header(File &f) {
    if (!f.seek(0)) return false;
    return f.write((const uint8_t *)&s_header, sizeof(s_header))
           == sizeof(s_header);
}

static bool pmlog_create_fresh(void) {
    /* Pre-allocate the full ring file (header + zeroed entries) so future
     * flushes can seek-and-write into existing slots instead of growing. */
    File w(POSTMORTEM_PATH, FILE_O_WRITE, InternalFS);
    if (!w) return false;

    memset(&s_header, 0, sizeof(s_header));
    s_header.magic         = POSTMORTEM_MAGIC;
    s_header.version       = POSTMORTEM_VERSION;
    s_header.entry_size    = POSTMORTEM_ENTRY_SIZE;
    s_header.ring_capacity = POSTMORTEM_RING_CAPACITY;
    s_header.write_index   = 0;
    s_header.entry_count   = 0;
    s_header.boot_count    = 0;  /* bumped to 1 below by pmlog_init */

    if (w.write((const uint8_t *)&s_header, sizeof(s_header))
        != sizeof(s_header)) {
        w.close();
        InternalFS.remove(POSTMORTEM_PATH);
        return false;
    }
    uint8_t zeros[POSTMORTEM_ENTRY_SIZE] = {0};
    for (uint16_t i = 0; i < POSTMORTEM_RING_CAPACITY; i++) {
        if (w.write(zeros, sizeof(zeros)) != sizeof(zeros)) {
            w.close();
            InternalFS.remove(POSTMORTEM_PATH);
            return false;
        }
    }
    w.close();
    return true;
}

static bool pmlog_open_existing(void) {
    File r(POSTMORTEM_PATH, FILE_O_READ, InternalFS);
    if (!r) return false;
    if (r.size() != PMLOG_FILE_BYTES) {
        r.close();
        return false;
    }
    if (r.read((uint8_t *)&s_header, sizeof(s_header)) != sizeof(s_header)) {
        r.close();
        return false;
    }
    r.close();

    if (s_header.magic != POSTMORTEM_MAGIC) return false;
    if (s_header.version != POSTMORTEM_VERSION) return false;
    if (s_header.entry_size != POSTMORTEM_ENTRY_SIZE) return false;
    if (s_header.ring_capacity != POSTMORTEM_RING_CAPACITY) return false;
    if (s_header.write_index >= POSTMORTEM_RING_CAPACITY) return false;
    if (s_header.entry_count > POSTMORTEM_RING_CAPACITY) return false;
    return true;
}

/* ── Public API ───────────────────────────────────────────────────── */

void pmlog_init(void) {
    if (s_initialized) return;

    /* Capture the prior reset reason BEFORE anything else can touch the
     * register; write 1s back to clear (RESETREAS is RW1C). */
    uint32_t reset_reason = NRF_POWER->RESETREAS;
    NRF_POWER->RESETREAS = reset_reason;

    if (!pmlog_open_existing()) {
        if (!pmlog_create_fresh()) {
            DBG_ERROR("pmlog: file create failed; module disabled\n");
            return;
        }
    }

    /* Bump boot_count and persist. */
    s_header.boot_count++;
    {
        File w(POSTMORTEM_PATH, FILE_O_WRITE, InternalFS);
        if (!w) {
            DBG_ERROR("pmlog: header reopen failed\n");
            return;
        }
        if (!pmlog_write_header(w)) {
            w.close();
            DBG_ERROR("pmlog: header write failed\n");
            return;
        }
        w.close();
    }

    s_ram_count        = 0;
    s_dropped_count    = 0;
    s_last_flush_ms    = millis();
    s_last_heartbeat_ms = millis();
    s_loop_count       = 0;
    s_initialized      = true;

    /* Boot marker — first entry of this session, stamped with the prev
     * reset reason so the app can distinguish soft RESET / brown-out /
     * watchdog / hard fault recoveries from a clean cold start. */
    char buf[POSTMORTEM_ENTRY_MSG_MAX + 1];
    int n = snprintf(buf, sizeof(buf),
                     "BOOT v%s board=%d boot=%lu reset=0x%08lX",
                     FW_VERSION_STR, (int)BOARD_PROFILE,
                     (unsigned long)s_header.boot_count,
                     (unsigned long)reset_reason);
    if (n < 0) n = 0;
    if (n > POSTMORTEM_ENTRY_MSG_MAX) n = POSTMORTEM_ENTRY_MSG_MAX;
    pmlog_buffer_push(buf, (uint8_t)n, POSTMORTEM_FLAG_BOOT_MARKER);

    /* Push the boot marker straight to flash so it survives an immediate
     * post-init hang. Cheapest possible "I made it this far" record. */
    pmlog_flush();

    DBG_INFO("pmlog: ready (file=%lu B, boot=%lu, reset=0x%08lX)\n",
             (unsigned long)PMLOG_FILE_BYTES,
             (unsigned long)s_header.boot_count,
             (unsigned long)reset_reason);
}

void pmlog_write(const char *fmt, ...) {
    if (!s_initialized) return;
    char buf[POSTMORTEM_ENTRY_MSG_MAX + 1];
    va_list ap;
    va_start(ap, fmt);
    int n = vsnprintf(buf, sizeof(buf), fmt, ap);
    va_end(ap);
    if (n < 0) return;
    /* Strip a trailing newline; the on-disk record has implicit terminator. */
    while (n > 0 && (buf[n - 1] == '\n' || buf[n - 1] == '\r')) n--;
    if (n == 0) return;
    pmlog_buffer_push(buf, (uint8_t)n, 0);
}

void pmlog_flush(void) {
    if (!s_initialized) return;

    /* Snapshot under lock so other contexts can keep buffering during IO. */
    pmlog_entry batch[POSTMORTEM_RAM_ENTRIES];
    uint8_t batch_count;
    uint32_t dropped_snapshot;
    noInterrupts();
    batch_count       = s_ram_count;
    dropped_snapshot  = s_dropped_count;
    if (batch_count > 0) {
        memcpy(batch, s_ram, batch_count * sizeof(pmlog_entry));
    }
    s_ram_count       = 0;
    s_dropped_count   = 0;
    interrupts();

    /* If we lost any entries to a buffer-full event, record it before the
     * batch so the app sees the gap in chronological order. */
    if (dropped_snapshot > 0 && batch_count < POSTMORTEM_RAM_ENTRIES) {
        pmlog_entry *e = &batch[batch_count++];
        char tmp[POSTMORTEM_ENTRY_MSG_MAX + 1];
        int n = snprintf(tmp, sizeof(tmp),
                         "pmlog: dropped %lu entries (buffer full)",
                         (unsigned long)dropped_snapshot);
        if (n < 0) n = 0;
        if (n > POSTMORTEM_ENTRY_MSG_MAX) n = POSTMORTEM_ENTRY_MSG_MAX;
        memset(e, 0, sizeof(*e));
        e->millis_at_write = millis();
        e->wall_unix       = pmlog_wall_unix_now();
        e->flags           = 0;
        e->msg_len         = (uint8_t)n;
        memcpy(e->msg, tmp, n);
    }

    if (batch_count == 0) {
        s_last_flush_ms = millis();
        return;
    }

    File f(POSTMORTEM_PATH, FILE_O_WRITE, InternalFS);
    if (!f) {
        /* Couldn't open. Re-account drops; entries themselves are lost. */
        noInterrupts();
        s_dropped_count += batch_count;
        interrupts();
        return;
    }

    for (uint8_t i = 0; i < batch_count; i++) {
        uint32_t off = (uint32_t)sizeof(pmlog_file_header) +
                       (uint32_t)s_header.write_index *
                       (uint32_t)POSTMORTEM_ENTRY_SIZE;
        if (!f.seek(off)) break;
        if (f.write((const uint8_t *)&batch[i], sizeof(pmlog_entry))
            != sizeof(pmlog_entry)) {
            break;
        }
        s_header.write_index = (uint16_t)((s_header.write_index + 1)
                                          % POSTMORTEM_RING_CAPACITY);
        if (s_header.entry_count < POSTMORTEM_RING_CAPACITY) {
            s_header.entry_count++;
        }
    }
    pmlog_write_header(f);
    f.close();
    s_last_flush_ms = millis();
}

void pmlog_poll(void) {
    if (!s_initialized) return;
    s_loop_count++;

    const uint32_t now = millis();
    if ((uint32_t)(now - s_last_heartbeat_ms) >= POSTMORTEM_HEARTBEAT_MS) {
        s_last_heartbeat_ms = now;
        pmlog_write("ALIVE t=%lu loops=%lu lp=%d adv=%d conn=%d",
                    (unsigned long)now,
                    (unsigned long)s_loop_count,
                    imu_is_low_power() ? 1 : 0,
                    Bluefruit.Advertising.isRunning() ? 1 : 0,
                    Bluefruit.connected() ? 1 : 0);
    }

    if ((uint32_t)(now - s_last_flush_ms) >= POSTMORTEM_FLUSH_INTERVAL_MS) {
        pmlog_flush();
    }
}

bool pmlog_send_all(pmlog_notify_cb cb) {
    if (!s_initialized || cb == NULL) return false;

    /* Make sure RAM-buffered entries land before we read. */
    pmlog_flush();

    /* Send the header first so the app knows boot_count, write_index,
     * entry_count up front. */
    if (!cb((const uint8_t *)&s_header, sizeof(s_header))) return false;

    File r(POSTMORTEM_PATH, FILE_O_READ, InternalFS);
    if (!r) return false;
    if (r.size() < PMLOG_FILE_BYTES) {
        r.close();
        return false;
    }

    /* Stream entries in chronological order:
     *   - if entry_count < capacity: oldest at index 0, newest at index
     *     entry_count-1.
     *   - if entry_count == capacity: oldest at write_index, wrap to
     *     write_index-1. */
    uint16_t total  = s_header.entry_count;
    uint16_t start  = (s_header.entry_count >= POSTMORTEM_RING_CAPACITY)
                      ? s_header.write_index
                      : 0;

    bool ok = true;
    for (uint16_t i = 0; i < total && ok; i++) {
        uint16_t slot = (uint16_t)((start + i) % POSTMORTEM_RING_CAPACITY);
        uint32_t off  = (uint32_t)sizeof(pmlog_file_header) +
                        (uint32_t)slot * (uint32_t)POSTMORTEM_ENTRY_SIZE;
        if (!r.seek(off)) { ok = false; break; }

        pmlog_entry e;
        if (r.read((uint8_t *)&e, sizeof(e)) != sizeof(e)) { ok = false; break; }
        if (!cb((const uint8_t *)&e, sizeof(e))) { ok = false; break; }
    }
    r.close();

    if (!ok) return false;

    /* End marker: one all-zero entry. */
    uint8_t end[POSTMORTEM_ENTRY_SIZE] = {0};
    return cb(end, sizeof(end));
}

#endif /* POSTMORTEM_ENABLE */
