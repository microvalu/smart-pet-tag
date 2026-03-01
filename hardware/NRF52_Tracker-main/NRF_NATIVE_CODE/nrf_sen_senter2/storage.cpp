#include <Arduino.h>
#include <Adafruit_LittleFS.h>
#include <InternalFileSystem.h>
#include "storage.h"
#include "globals.h"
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
    HourRecord rec;

    while (file.available() >= (int)sizeof(HourRecord)) {
        if (file.read((uint8_t *)&rec, sizeof(rec)) != sizeof(rec)) break;
        if (!Bluefruit.connected()) break;

        if (dataChar.notify(&rec, sizeof(rec))) {
            sent++;
            delay(SYNC_NOTIFY_DELAY_MS);
        } else {
            break;
        }
    }

    file.close();
    return sent;
}

void storage_clear(void) {
    InternalFS.remove(HOUR_LOG_PATH);
    DBG_INFO("Storage: cleared\n");
}
