#include <Arduino.h>
#include <string.h>
#include <bluefruit.h>
#include "ble_handler.h"
#include "config.h"
#include "types.h"
#include "globals.h"
#include "rtc.h"
#include "storage.h"
#include "imu.h"
#include "power.h"
#include "debug.h"

/* ── Standard BLE services ───────────────────────────────────────── */

BLEDfu  bledfu;
BLEDis  bledis;
BLEBas  blebas;

/* ── Device unique ID from nRF52 factory registers ───────────────── */

static char deviceName[DEVICE_NAME_LEN];
static char serialStr[17]; /* "XXXXXXXXXXXXXXXX" + NUL (64-bit hex) */

static void build_device_identity(void) {
    uint32_t id0 = NRF_FICR->DEVICEID[0];
    uint32_t id1 = NRF_FICR->DEVICEID[1];

    snprintf(serialStr, sizeof(serialStr), "%08lX%08lX",
             (unsigned long)id1, (unsigned long)id0);

    uint16_t shortId = (uint16_t)(id0 & 0xFFFF);
    snprintf(deviceName, sizeof(deviceName), "%s%04X",
             DEVICE_NAME_PREFIX, shortId);
}
/* ── Connection callbacks ────────────────────────────────────────── */

static void on_connect(uint16_t conn_hdl) {
    BLEConnection *conn = Bluefruit.Connection(conn_hdl);
    if (conn) {
        conn->requestConnectionParameter(
            BLE_CONN_MIN_INTERVAL,
            BLE_CONN_SLAVE_LATENCY,
            BLE_CONN_SUP_TIMEOUT
        );
        conn->requestMtuExchange(247);
        conn->requestDataLengthUpdate();
    }

    /* Report battery level to phone OS: 2000mV = 100%, 1600mV = 0% */
    uint16_t mv = battery_read_mv();
    uint8_t pct = 0;
    if (mv >= 2000) pct = 100;
    else if (mv > 1600) pct = (uint8_t)(((mv - 1600) * 100UL) / 400);
    blebas.write(pct);

    DBG_INFO("BLE: connected (hdl=%u), battery=%umV (%u%%)\n", conn_hdl, mv, pct);
}

static void on_disconnect(uint16_t conn_hdl, uint8_t reason) {
    (void)conn_hdl;
    realtimeActive = false;
    if (syncState == SYNC_WAIT_ACK) {
        syncState = SYNC_IDLE;
        DBG_WARN("BLE: disconnected during sync (reason=0x%02X), reset to idle\n", reason);
    } else {
        DBG_INFO("BLE: disconnected (reason=0x%02X)\n", reason);
    }
}

/* ── Time-characteristic write callback ──────────────────────────── */

static void on_time_write(uint16_t conn_hdl, BLECharacteristic *chr,
                          uint8_t *data, uint16_t len) {
    (void)conn_hdl;
    (void)chr;
    if (len == 0) return;

    DBG_VERBOSE("BLE RX (%u B): ", len);
    if (DEBUG_LEVEL >= DEBUG_LEVEL_VERBOSE) debug_hex_dump(data, len);

    if (len >= BLE_TIME_SYNC_LEN) {
        uint16_t year = (uint16_t)((data[1] << 8) | data[0]);
        uint8_t month = data[2], day = data[3], hour = data[4];
        uint8_t minute = data[5], second = data[6];

        rtc_set_time(year, month, day, hour, minute, second);

        /* Persist so RTC starts correctly after power cycle */
        storage_save_last_sync(year, month, day, hour, minute, second);

        /* Wall time = s_sync_unix_sec + scaled elapsed (see rtc_record_sync_point) */
        rtc_record_sync_point();

        /* Always re-seed hour cursor to match the new wall-clock anchor.
         * If we don't, a sped-up lastRecordedHourIndex from WALL_TIME_SPEEDUP
         * ends up ahead of the freshly-reset wall clock → no hours close. */
        rtc_set_last_recorded_hour(year, month, day, hour);

        if (syncState == SYNC_WAIT_ACK) {
            storage_clear();
            rtc_set_last_recorded_hour(year, month, day, hour);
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
    } else if (cmd == BLE_CMD_CALIBRATE) {
        calibrationRequested = true;
    } else if (cmd == BLE_CMD_FACTORY_RESET) {
        resetRequested = true;
    }
}

/* ── Init ────────────────────────────────────────────────────────── */

void ble_init(void) {
    build_device_identity();

    Bluefruit.begin();
    Bluefruit.setTxPower(BLE_TX_POWER);
    Bluefruit.setName(deviceName);
    Bluefruit.Periph.setConnectCallback(on_connect);
    Bluefruit.Periph.setDisconnectCallback(on_disconnect);

    /* OTA DFU must be started first */
    bledfu.begin();

    /* Device Information Service — serial number is the unique chip ID */
    bledis.setManufacturer("SmartPetTag");
    bledis.setModel("PET-TRACKER-ROM");
    bledis.setSoftwareRev(FW_VERSION_STR);
    bledis.setSerialNum(serialStr);
    bledis.begin();

    /* Battery Service */
    blebas.begin();
    blebas.write(100);

    /* Pet data service */
    petService.begin();

    dataChar.setProperties(CHR_PROPS_NOTIFY | CHR_PROPS_READ);
    dataChar.setFixedLen(sizeof(HourRecord));
    dataChar.begin();

    timeChar.setProperties(CHR_PROPS_WRITE | CHR_PROPS_WRITE_WO_RESP | CHR_PROPS_NOTIFY);
    timeChar.setWriteCallback(on_time_write);
    timeChar.begin();

    Bluefruit.Advertising.addFlags(BLE_GAP_ADV_FLAGS_LE_ONLY_GENERAL_DISC_MODE);
    Bluefruit.Advertising.addService(petService);
    Bluefruit.Advertising.addName();
    Bluefruit.Advertising.restartOnDisconnect(true);
    Bluefruit.Advertising.setInterval(160, 1600);   /* 100 ms fast, 1 s slow */
    Bluefruit.Advertising.setFastTimeout(30);        /* 30 s fast window */
    Bluefruit.Advertising.start(0);

    DBG_INFO("BLE: advertising \"%s\" v%s, TX=%d dBm (serial=%s)\n",
             deviceName, FW_VERSION_STR, BLE_TX_POWER, serialStr);
}

/* ── Sync: send every hour the tag has ───────────────────────────── */

void ble_execute_sync(void) {
    if (!Bluefruit.connected()) {
        syncState = SYNC_IDLE;
        return;
    }

    DBG_INFO("Sync: sending...\n");

    /* Flush any completed hours that the main loop hasn't written yet. */
    rtc_check_and_write_hours();

    int sent = storage_send_all();

    /* Send current in-progress hour so the app always has fresh data,
     * even if no full hour has closed yet. Counters are NOT reset. */
    if (activity.ms_total > 0 && Bluefruit.connected() &&
        rtc_wall_unix_seconds() != 0u) {
        HourRecord current;
        rtc_pack_current_hour(&current);
        dataChar.notify(&current, sizeof(current));
        sent++;
        delay(SYNC_NOTIFY_DELAY_MS);
    }

    /* End marker: 14 zero bytes */
    HourRecord end;
    memset(&end, 0, sizeof(end));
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

/* ── Identity accessors ──────────────────────────────────────────── */

const char* ble_get_device_name(void) { return deviceName; }
const char* ble_get_serial(void)      { return serialStr;  }
