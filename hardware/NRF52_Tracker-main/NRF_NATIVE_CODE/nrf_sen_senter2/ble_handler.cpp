#include <Arduino.h>
#include <bluefruit.h>
#include "ble_handler.h"
#include "config.h"
#include "types.h"
#include "globals.h"
#include "rtc.h"
#include "storage.h"
#include "imu.h"
#include "debug.h"

/* ── Time-characteristic write callback ──────────────────────────── */

static void on_time_write(uint16_t conn_hdl, BLECharacteristic *chr,
                          uint8_t *data, uint16_t len) {
    (void)conn_hdl;
    (void)chr;
    if (len == 0) return;

    DBG_VERBOSE("BLE RX (%u B): ", len);
    if (DEBUG_LEVEL >= DEBUG_LEVEL_VERBOSE) debug_hex_dump(data, len);

    /* 7-byte timestamp — also serves as sync ACK */
    if (len >= BLE_TIME_SYNC_LEN) {
        uint16_t year = (uint16_t)((data[1] << 8) | data[0]);
        rtc_set_time(year, data[2], data[3], data[4], data[5], data[6]);

        if (syncState == SYNC_WAIT_ACK) {
            storage_clear();
            rtc_reset_counters();
            syncState = SYNC_IDLE;
            DBG_INFO("Sync: ACK, memory cleared, continuing\n");
        }
        return;
    }

    uint8_t cmd = data[0];

    if (cmd == BLE_CMD_SYNC_REQUEST) {
        syncRequested = true;
    } else if (cmd == BLE_CMD_REALTIME_ON || cmd == BLE_CMD_REALTIME_ON_ASCII) {
        realtimeActive = true;
    } else if (cmd == BLE_CMD_REALTIME_OFF || cmd == BLE_CMD_REALTIME_OFF_ASCII) {
        realtimeActive = false;
    }
}

/* ── Init ────────────────────────────────────────────────────────── */

void ble_init(void) {
    Bluefruit.begin();
    Bluefruit.setName(DEVICE_NAME);

    petService.begin();

    dataChar.setProperties(CHR_PROPS_NOTIFY | CHR_PROPS_READ);
    dataChar.setFixedLen(sizeof(HourRecord));
    dataChar.begin();

    timeChar.setProperties(CHR_PROPS_WRITE | CHR_PROPS_WRITE_WO_RESP | CHR_PROPS_NOTIFY);
    timeChar.setWriteCallback(on_time_write);
    timeChar.begin();

    Bluefruit.Advertising.addService(petService);
    Bluefruit.Advertising.addName();
    Bluefruit.Advertising.start(0);

    DBG_INFO("BLE: advertising \"%s\" v%s\n", DEVICE_NAME, FW_VERSION_STR);
}

/* ── Sync: send every hour the tag has ───────────────────────────── */

void ble_execute_sync(void) {
    if (!Bluefruit.connected()) {
        syncState = SYNC_IDLE;
        return;
    }

    DBG_INFO("Sync: sending...\n");

    /* 1. All completed hours from flash */
    int sent = storage_send_all();

    /* 2. The in-progress partial hour */
    HourRecord partial;
    rtc_pack_current_hour(&partial);
    if (Bluefruit.connected() && partial.packed != 0) {
        dataChar.notify(&partial, sizeof(partial));
        sent++;
        delay(SYNC_NOTIFY_DELAY_MS);
    }

    /* 3. End marker (year=0) */
    HourRecord end = { 0, 0, 0, 0, 0 };
    if (Bluefruit.connected()) {
        dataChar.notify(&end, sizeof(end));
    }

    syncState = SYNC_WAIT_ACK;
    DBG_INFO("Sync: %d record(s) sent, waiting for ACK\n", sent);
}

/* ── Realtime stream ─────────────────────────────────────────────── */

void ble_send_realtime(float motion) {
    if (!realtimeActive || !Bluefruit.connected()) return;

    static unsigned long last_send = 0;
    if (millis() - last_send < REALTIME_INTERVAL_MS) return;
    last_send = millis();

    char buf[64];
    int n = snprintf(buf, sizeof(buf), "M:%.2f,S:%s",
                     motion, imu_activity_label(motion, activity.is_sleeping));
    if (n > 0)
        timeChar.notify((uint8_t *)buf, (uint16_t)n);
}
