#include <Arduino.h>
#include <string.h>
#include <bluefruit.h>
#include "ble_handler.h"
#include "config.h"
#include "types.h"
#include "globals.h"
#include "rtc.h"
#include "storage.h"
#include "debug.h"
#include "power.h"
#include "postmortem.h"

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

/* MTU/DLE negotiation is several extra link-layer exchanges per connect;
 * skip them on idle reconnects (apps that just keep the link alive) and
 * only run them once we know the user is about to sync. */
static uint16_t s_active_conn_hdl = BLE_CONN_HANDLE_INVALID;
static bool     s_link_upgraded   = false;

static void ble_upgrade_link(uint16_t conn_hdl) {
    if (s_link_upgraded) return;
    BLEConnection *conn = Bluefruit.Connection(conn_hdl);
    if (!conn) return;
    conn->requestMtuExchange(247);
    conn->requestDataLengthUpdate();
    s_link_upgraded = true;
    DBG_INFO("BLE: MTU/DLE upgrade requested\n");
}

static void on_connect(uint16_t conn_hdl) {
    BLEConnection *conn = Bluefruit.Connection(conn_hdl);
    if (conn) {
        conn->requestConnectionParameter(
            BLE_CONN_MIN_INTERVAL,
            BLE_CONN_SLAVE_LATENCY,
            BLE_CONN_SUP_TIMEOUT
        );
    }
    s_active_conn_hdl = conn_hdl;
    s_link_upgraded   = false;

    /* Report battery level to phone OS via the standard Battery Service.
     * Piecewise CR2477 discharge curve (issue #45): the original linear
     * 1600..2000 mV mapping (the SoC's brown-out band, not the cell's
     * capacity range) clamped any voltage above 2.0 V to 100%, leaving
     * the displayed percentage stuck at full for the bulk of the cell's
     * life. Knees: 3000→100, 2700→80, 2500→50, 2200→20, 2000→0; linear
     * interpolation between adjacent knees. **Must agree** with the app
     * mapping at lib/utils/battery_curve.dart — bumping any value here
     * is a coordinated change. */
    uint16_t mv = battery_read_mv();
    uint8_t pct;
    /* Mirror battery_read_encoded()'s artifact handling: when the read is
     * below REG0's hold-up the chip can't actually be running on that
     * voltage, so the SAADC sample is noise. Send 0xFF — the app's
     * readLiveBatteryPercent() returns null for any byte > 100, which
     * lets the pill fall back to the cached value or render "--%". */
    if (mv < BATTERY_MV_ARTIFACT_THRESHOLD) pct = BATTERY_PCT_UNKNOWN;
    else if (mv >= 3000)      pct = 100;
    else if (mv >= 2700) pct = (uint8_t)(80 + ((uint32_t)(mv - 2700) * 20UL) / 300UL);
    else if (mv >= 2500) pct = (uint8_t)(50 + ((uint32_t)(mv - 2500) * 30UL) / 200UL);
    else if (mv >= 2200) pct = (uint8_t)(20 + ((uint32_t)(mv - 2200) * 30UL) / 300UL);
    else if (mv >= 2000) pct = (uint8_t)(0  + ((uint32_t)(mv - 2000) * 20UL) / 200UL);
    else                 pct = 0;
    blebas.write(pct);
    syncState = SYNC_IDLE;
    syncRequested = false;
    DBG_INFO("BLE: connected (hdl=%u), battery=%umV (%u%%)\n", conn_hdl, mv, pct);
}

static void on_disconnect(uint16_t conn_hdl, uint8_t reason) {
    (void)conn_hdl;
    if (syncState == SYNC_WAIT_ACK) {
        syncState = SYNC_IDLE;
    }
    s_active_conn_hdl = BLE_CONN_HANDLE_INVALID;
    s_link_upgraded   = false;
    DBG_INFO("BLE: disconnected (reason=0x%02X)\n", reason);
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
        storage_save_last_sync(year, month, day, hour, minute, second);
        rtc_record_sync_point();

        if (syncState == SYNC_WAIT_ACK) {
            storage_clear();
            rtc_set_last_recorded_hour(year, month, day, hour);
            syncState = SYNC_IDLE;
            DBG_INFO("Sync: ACK, memory cleared, continuing\n");
        } else {
            /* Apply new wall time to any completed hour slots before moving the
             * recording cursor — avoids 1–2 h labeling skew when the tag clock
             * was stale and jumps on phone sync. */
            rtc_check_and_write_hours();
            rtc_set_last_recorded_hour(year, month, day, hour);
        }
        return;
    }

    uint8_t cmd = data[0];

    if (cmd == BLE_CMD_SYNC_REQUEST) {
        syncRequested = true;
    } else if (cmd == BLE_CMD_CALIBRATE) {
        calibrationRequested = true;
    } else if (cmd == BLE_CMD_FACTORY_RESET) {
        resetRequested = true;
    } else if (cmd == BLE_CMD_READ_POSTMORTEM) {
        postmortemReadRequested = true;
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
    /* Variable-length: ROM sync notifies 15-byte HourRecord, post-mortem
     * read (#26) notifies 16-byte header / 64-byte entries / 64-byte end
     * marker. Cap at the post-mortem entry size (64); MTU upgrade after
     * connect raises the link payload to 244 B so the 64-byte notify fits
     * in a single packet. App dispatches on `value.length`. */
#if POSTMORTEM_ENABLE
    dataChar.setMaxLen(POSTMORTEM_ENTRY_SIZE);
#else
    dataChar.setFixedLen(sizeof(HourRecord));
#endif
    dataChar.begin();

    timeChar.setProperties(CHR_PROPS_WRITE | CHR_PROPS_WRITE_WO_RESP | CHR_PROPS_NOTIFY);
    timeChar.setWriteCallback(on_time_write);
    timeChar.begin();

    Bluefruit.Advertising.addFlags(BLE_GAP_ADV_FLAGS_LE_ONLY_GENERAL_DISC_MODE);
    Bluefruit.Advertising.addService(petService);
    Bluefruit.Advertising.addName();
    Bluefruit.Advertising.restartOnDisconnect(true);
    Bluefruit.Advertising.setInterval(160, 1600);   /* 100 ms fast, 1 s slow */
    Bluefruit.Advertising.setFastTimeout(BLE_ADV_FAST_TIMEOUT_S);
    Bluefruit.Advertising.start(0);

    DBG_INFO("BLE: advertising \"%s\" v%s, TX=%d dBm, fast=%us (serial=%s)\n",
             deviceName, FW_VERSION_STR, BLE_TX_POWER,
             (unsigned)BLE_ADV_FAST_TIMEOUT_S, serialStr);
}

/* ── Sync: send every hour the tag has ───────────────────────────── */

void ble_execute_sync(void) {
    if (!Bluefruit.connected()) {
        syncState = SYNC_IDLE;
        return;
    }

    /* Hard contract for issue #50: never stream records before the phone
     * has set wall time this session. The phone's _performRomSyncBody
     * already writes the 7B time packet before the 0x01 sync command, so
     * this branch should be dead in healthy paths. If it ever fires
     * (silent time-write failure, stale syncRequested across a reconnect
     * race), we send the all-zero end marker immediately so the phone's
     * existing ACK path runs — that re-sends time, sets s_time_synced,
     * and the next sync goes through cleanly. No phone-side change. */
    if (!rtc_is_time_synced()) {
        DBG_WARN("Sync: refused — time not set; sending empty end marker\n");
        HourRecord end;
        memset(&end, 0, sizeof(end));
        if (Bluefruit.connected()) {
            (void)dataChar.notify(&end, sizeof(end));
        }
        syncState = SYNC_WAIT_ACK;
        return;
    }

    /* Negotiate larger MTU + extended data length only now, the first time
     * the phone actually asks for data — saves a few link-layer exchanges
     * on every "keep alive" reconnect that never syncs. */
    if (s_active_conn_hdl != BLE_CONN_HANDLE_INVALID) {
        ble_upgrade_link(s_active_conn_hdl);
    }

    DBG_INFO("Sync: sending...\n");
    rtc_check_and_write_hours();
    int sent = storage_send_all();
    HourRecord end;
    memset(&end, 0, sizeof(end));
    if (Bluefruit.connected()) {
        (void)dataChar.notify(&end, sizeof(end));
    }

    syncState = SYNC_WAIT_ACK;
    DBG_INFO("Sync: %d record(s) sent, waiting for ACK\n", sent);
}

/* ── Post-mortem ring streaming ──────────────────────────────────── */

#if POSTMORTEM_ENABLE
/* Adapter callback for pmlog_send_all: notifies one chunk over the data
 * characteristic. Returns false on link drop or notify rejection so the
 * streamer aborts cleanly. SYNC_NOTIFY_DELAY_MS pacing matches the ROM
 * sync path — same radio, same backpressure. */
static bool postmortem_notify_chunk(const uint8_t *data, uint16_t len) {
    if (!Bluefruit.connected()) return false;
    if (!dataChar.notify(data, len)) return false;
    delay(SYNC_NOTIFY_DELAY_MS);
    return true;
}

void ble_send_postmortem(void) {
    if (!Bluefruit.connected()) return;
    /* MTU upgrade — same one ROM sync uses; cheap if already done. */
    if (s_active_conn_hdl != BLE_CONN_HANDLE_INVALID) {
        ble_upgrade_link(s_active_conn_hdl);
    }
    DBG_INFO("Postmortem: streaming...\n");
    bool ok = pmlog_send_all(postmortem_notify_chunk);
    DBG_INFO("Postmortem: stream %s\n", ok ? "complete" : "aborted");
}
#else
void ble_send_postmortem(void) { /* no-op when disabled */ }
#endif

/* ── Identity accessors ──────────────────────────────────────────── */

const char* ble_get_device_name(void) { return deviceName; }
const char* ble_get_serial(void)      { return serialStr;  }
