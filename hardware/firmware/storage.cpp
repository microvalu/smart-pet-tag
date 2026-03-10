#include <Arduino.h>
#include <Adafruit_LittleFS.h>
#include <InternalFileSystem.h>
#include "storage.h"
#include "globals.h"
#include "config.h"
#include "debug.h"

using namespace Adafruit_LittleFS_Namespace;

bool storage_init(void) {
    if (!InternalFS.begin()) {
        DBG_ERROR("Storage: LittleFS init failed\n");
        return false;
    }
    DBG_INFO("Storage: LittleFS ready\n");
    return true;
}

bool storage_append_hour(const HourRecord *rec) {
    File file(HOUR_LOG_PATH, FILE_O_WRITE, InternalFS);
    if (!file) {
        DBG_ERROR("Storage: open %s failed\n", HOUR_LOG_PATH);
        return false;
    }

    file.seek(file.size());
    size_t written = file.write((const uint8_t *)rec, sizeof(HourRecord));
    file.close();

    return (written == sizeof(HourRecord));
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
    DBG_INFO("Storage: cleared\n");
}
