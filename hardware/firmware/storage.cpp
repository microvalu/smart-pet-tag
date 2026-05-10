#include <Arduino.h>
#include <Adafruit_LittleFS.h>
#include <InternalFileSystem.h>
#include "storage.h"
#include "globals.h"
#include "config.h"
#include "debug.h"

using namespace Adafruit_LittleFS_Namespace;

#define FS_PROBE_PATH "/fs_probe"

static bool s_full_warned = false;

static bool fs_self_test(void) {
    const uint8_t pattern = 0xA5;
    uint8_t readback = 0;

    File w(FS_PROBE_PATH, FILE_O_WRITE, InternalFS);
    if (!w) return false;
    size_t n = w.write(pattern);
    w.close();
    if (n != 1) return false;

    File r(FS_PROBE_PATH, FILE_O_READ, InternalFS);
    if (!r) return false;
    int v = r.read();
    r.close();
    InternalFS.remove(FS_PROBE_PATH);

    return (v == pattern);
}

bool storage_init(void) {
#if FIRMWARE_FORMAT_FS_ON_BOOT
    /* Bench-only escape hatch: when the LittleFS partition is in a state
     * the existing mount-fail-then-format path can't recover from (corrupt
     * superblock, partial-erase from interrupted write, version mismatch
     * after a partition layout change), this unconditionally formats the
     * partition before any mount attempt. Wipes EVERYTHING — activity log,
     * last-sync, IMU calibration, post-mortem ring. After the one-shot
     * wipe, reflash WITHOUT this flag for normal operation, then re-run
     * IMU calibration. */
    DBG_WARN("Storage: FIRMWARE_FORMAT_FS_ON_BOOT=true — formatting LittleFS unconditionally\n");
    InternalFS.format();
#endif

    if (!InternalFS.begin()) {
        DBG_ERROR("Storage: LittleFS mount failed, formatting...\n");
        InternalFS.format();
        if (!InternalFS.begin()) {
            DBG_ERROR("Storage: LittleFS init failed after format\n");
            return false;
        }
    }

    if (!fs_self_test()) {
        DBG_WARN("Storage: self-test failed, formatting filesystem...\n");
        InternalFS.format();
        if (!InternalFS.begin()) {
            DBG_ERROR("Storage: LittleFS init failed after format\n");
            return false;
        }
        if (!fs_self_test()) {
            DBG_ERROR("Storage: self-test still fails after format — flash hardware issue?\n");
            return false;
        }
        DBG_INFO("Storage: format + self-test OK\n");
    } else {
        DBG_INFO("Storage: LittleFS ready (self-test OK)\n");
    }

    return true;
}

bool storage_append_hour(const HourRecord *rec) {
    File file(HOUR_LOG_PATH, FILE_O_WRITE, InternalFS);
    if (!file) {
        DBG_ERROR("Storage: open %s failed\n", HOUR_LOG_PATH);
        return false;
    }

    uint32_t before = file.size();
    uint32_t max_bytes = (uint32_t)STORAGE_MAX_RECORDS * sizeof(HourRecord);
    if (before + sizeof(HourRecord) > max_bytes) {
        file.close();
        if (!s_full_warned) {
            DBG_WARN("Storage: full (%u records) — sync to free space\n",
                     (unsigned)(before / sizeof(HourRecord)));
            s_full_warned = true;
        }
        return false;
    }

    size_t written = file.write((const uint8_t *)rec, sizeof(HourRecord));
    file.close();

    if (written != sizeof(HourRecord)) {
        DBG_ERROR("Storage: write failed (%u/%u, size %lu)\n",
                  (unsigned)written, (unsigned)sizeof(HourRecord),
                  (unsigned long)before);
        return false;
    }

    DBG_INFO("Storage: appended %uB (size %lu -> %lu)\n",
             (unsigned)sizeof(HourRecord),
             (unsigned long)before, (unsigned long)(before + written));
    return true;
}

int storage_send_all(void) {
    File file(HOUR_LOG_PATH, FILE_O_READ, InternalFS);
    if (!file) return 0;

    int sent = 0;
    HourRecord batch[STORAGE_BATCH_SIZE];

    while (file.available() >= (int)sizeof(HourRecord)) {
        int count = 0;
        while (count < STORAGE_BATCH_SIZE &&
               file.available() >= (int)sizeof(HourRecord)) {
            if (file.read((uint8_t *)&batch[count], sizeof(HourRecord))
                != sizeof(HourRecord))
                break;
            count++;
        }

        for (int i = 0; i < count; i++) {
            if (!Bluefruit.connected()) goto done;
            if (dataChar.notify(&batch[i], sizeof(HourRecord))) {
                sent++;
                delay(SYNC_NOTIFY_DELAY_MS);
            } else {
                DBG_WARN("Storage: notify failed at record %d\n", sent);
                goto done;
            }
        }
    }

done:
    file.close();
    return sent;
}

int storage_count(void) {
    File file(HOUR_LOG_PATH, FILE_O_READ, InternalFS);
    if (!file) return 0;
    int n = file.size() / sizeof(HourRecord);
    file.close();
    return n;
}

void storage_clear(void) {
    InternalFS.remove(HOUR_LOG_PATH);
    s_full_warned = false;
    DBG_INFO("Storage: cleared\n");
}

bool storage_save_last_sync(uint16_t year, uint8_t month, uint8_t day,
                            uint8_t hour, uint8_t minute, uint8_t second) {
    File file(LAST_SYNC_PATH, FILE_O_WRITE, InternalFS);
    if (!file) return false;

    uint8_t buf[7];
    buf[0] = (uint8_t)(year & 0xFF);
    buf[1] = (uint8_t)(year >> 8);
    buf[2] = month;
    buf[3] = day;
    buf[4] = hour;
    buf[5] = minute;
    buf[6] = second;

    size_t written = file.write(buf, sizeof(buf));
    file.close();
    return (written == sizeof(buf));
}

bool storage_load_last_sync(uint16_t *year, uint8_t *month, uint8_t *day,
                            uint8_t *hour, uint8_t *minute, uint8_t *second) {
    File file(LAST_SYNC_PATH, FILE_O_READ, InternalFS);
    if (!file || file.size() < 7) return false;

    uint8_t buf[7];
    if (file.read(buf, sizeof(buf)) != sizeof(buf)) {
        file.close();
        return false;
    }
    file.close();

    *year   = (uint16_t)(buf[0] | (buf[1] << 8));
    *month  = buf[2];
    *day    = buf[3];
    *hour   = buf[4];
    *minute = buf[5];
    *second = buf[6];

    if (*year < 2020 || *year > 2100) return false;
    if (*month < 1 || *month > 12) return false;
    if (*day < 1 || *day > 31) return false;
    if (*hour > 23 || *minute > 59 || *second > 59) return false;

    return true;
}

void storage_factory_reset(void) {
    InternalFS.remove(HOUR_LOG_PATH);
    InternalFS.remove(LAST_SYNC_PATH);
    s_full_warned = false;
    DBG_INFO("Storage: factory reset (kept calibration)\n");
}
