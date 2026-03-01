/*
 * ESP32 Pet Tag Mock Device
 *
 * Simulates a pet activity tag over BLE for testing the Flutter app
 * without real hardware.  Generates 24 hours of time-of-day-aware
 * activity data and streams it as JSON batches on SYNC_START.
 *
 * Board: ESP32 Dev Module
 * BLE  : Single characteristic (read + write + notify)
 */

#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>

/* ── Configuration ───────────────────────────────────────────────── */

#define DEVICE_NAME      "smart-pet-tag-ESP32"
#define SERVICE_UUID     "4fafc201-1fb5-459e-8fcc-c5c9c331914b"
#define COMMAND_CHAR_UUID "beb5483e-36e1-4688-b7f5-ea07361b26a8"

#define CMD_SYNC_START   "SYNC_START"
#define CMD_SYNC_STOP    "SYNC_STOP"

#define MAX_HOURS        24
#define BATCH_SIZE       2          /* Hours per BLE notification */
#define BATCH_DELAY_MS   100
#define STATUS_INTERVAL  3000UL
#define MAX_BLE_MTU      517

/* ── Data types ──────────────────────────────────────────────────── */

struct ActivityHour {
    unsigned long timestamp;
    float sleep;
    float rest;
    float walk;
    float run;
};

/* ── Globals ─────────────────────────────────────────────────────── */

static BLEServer         *pServer            = NULL;
static BLECharacteristic *pSyncChar          = NULL;
static bool               deviceConnected    = false;
static bool               syncInProgress     = false;
static volatile bool      pendingSyncStart   = false;

static ActivityHour       mockData[MAX_HOURS];
static int                mockDataCount      = 0;

/* ── Forward declarations ────────────────────────────────────────── */

static void generateMockData(void);
static void handleSyncStart(void);
static void sendActivityData(void);

/* ── BLE helpers ─────────────────────────────────────────────────── */

static void bleSend(const char *buf, size_t len) {
    pSyncChar->setValue((uint8_t *)buf, len);
    pSyncChar->notify();
}

/* ── Connection callbacks ────────────────────────────────────────── */

class ServerCB : public BLEServerCallbacks {
    void onConnect(BLEServer *) override {
        deviceConnected = true;
        Serial.println("[OK] Device connected");
    }
    void onDisconnect(BLEServer *) override {
        deviceConnected  = false;
        syncInProgress   = false;
        pendingSyncStart = false;
        Serial.println("[--] Device disconnected");
        delay(500);
        BLEDevice::startAdvertising();
    }
};

/* ── Write callback (kept lightweight - no heavy work here) ─────── */

class SyncCB : public BLECharacteristicCallbacks {
    void onWrite(BLECharacteristic *pChar) override {
        size_t   len  = pChar->getLength();
        uint8_t *data = pChar->getData();
        if (!data || len == 0) return;

        char cmd[32];
        size_t clen = (len < sizeof(cmd) - 1) ? len : sizeof(cmd) - 1;
        memcpy(cmd, data, clen);
        cmd[clen] = '\0';

        /* Trim trailing whitespace */
        while (clen > 0 && (cmd[clen - 1] == ' '  || cmd[clen - 1] == '\n' ||
                            cmd[clen - 1] == '\r' || cmd[clen - 1] == '\t')) {
            cmd[--clen] = '\0';
        }

        Serial.printf("[RX] cmd=\"%s\"\n", cmd);

        if (strcmp(cmd, CMD_SYNC_START) == 0) {
            pendingSyncStart = true;
        } else if (strcmp(cmd, CMD_SYNC_STOP) == 0) {
            syncInProgress   = false;
            pendingSyncStart = false;
        }
    }
};

/* ── Setup ───────────────────────────────────────────────────────── */

void setup() {
    Serial.begin(115200);
    delay(500);
    Serial.println("\n=== ESP32 Pet Tag Mock Device ===");

    randomSeed(esp_random());
    generateMockData();

    BLEDevice::init(DEVICE_NAME);
    BLEDevice::setMTU(MAX_BLE_MTU);

    pServer = BLEDevice::createServer();
    pServer->setCallbacks(new ServerCB());

    BLEService *pService = pServer->createService(SERVICE_UUID);

    pSyncChar = pService->createCharacteristic(
        COMMAND_CHAR_UUID,
        BLECharacteristic::PROPERTY_READ  |
        BLECharacteristic::PROPERTY_WRITE |
        BLECharacteristic::PROPERTY_NOTIFY
    );
    pSyncChar->addDescriptor(new BLE2902());
    pSyncChar->setCallbacks(new SyncCB());
    pSyncChar->setValue("{}");

    pService->start();

    BLEAdvertising *pAdv = BLEDevice::getAdvertising();
    pAdv->addServiceUUID(SERVICE_UUID);
    pAdv->setScanResponse(true);
    pAdv->setMinPreferred(0x06);

    BLEDevice::startAdvertising();

    Serial.println("[OK] BLE ready");
    Serial.printf("     Name : %s\n", DEVICE_NAME);
    Serial.printf("     UUID : %s\n", COMMAND_CHAR_UUID);
    Serial.printf("     Data : %d hours\n", mockDataCount);
    Serial.println("================================\n");
}

/* ── Loop ────────────────────────────────────────────────────────── */

void loop() {
    if (pendingSyncStart && deviceConnected && !syncInProgress) {
        pendingSyncStart = false;
        handleSyncStart();
    }

    static unsigned long lastStatus = 0;
    if (!deviceConnected && millis() - lastStatus >= STATUS_INTERVAL) {
        lastStatus = millis();
        Serial.printf("[..] Advertising \"%s\"\n", DEVICE_NAME);
    }

    delay(10);
}

/* ── Sync handler (called from loop context) ─────────────────────── */

static void handleSyncStart(void) {
    syncInProgress = true;
    Serial.println("[TX] Sync start");

    char buf[128];
    int n = snprintf(buf, sizeof(buf),
                     "{\"sync_start\":true,\"totalRecords\":%d}", mockDataCount);
    bleSend(buf, n);
    delay(BATCH_DELAY_MS);

    sendActivityData();
}

/* ── Generate time-of-day-aware mock data ────────────────────────── */

static void generateMockData(void) {
    const unsigned long base  = 1704067200UL; /* 2024-01-01 00:00 UTC */
    const unsigned long start = base - (MAX_HOURS * 3600UL);

    for (int i = 0; i < MAX_HOURS; i++) {
        unsigned long ts = start + (unsigned long)i * 3600UL;
        int hour = (int)((ts / 3600UL) % 24);

        mockData[i].timestamp = ts;

        if (hour >= 22 || hour < 6) {
            mockData[i].sleep = 0.70f + random(0, 25) / 100.0f;
            mockData[i].rest  = 0.05f + random(0, 15) / 100.0f;
            mockData[i].walk  = 0.0f;
            mockData[i].run   = 0.0f;
        } else if (hour < 12) {
            mockData[i].sleep = 0.20f + random(0, 20) / 100.0f;
            mockData[i].rest  = 0.30f + random(0, 20) / 100.0f;
            mockData[i].walk  = 0.20f + random(0, 15) / 100.0f;
            mockData[i].run   = 0.05f + random(0, 15) / 100.0f;
        } else if (hour < 18) {
            mockData[i].sleep = 0.10f + random(0, 20) / 100.0f;
            mockData[i].rest  = 0.25f + random(0, 20) / 100.0f;
            mockData[i].walk  = 0.30f + random(0, 15) / 100.0f;
            mockData[i].run   = 0.10f + random(0, 15) / 100.0f;
        } else {
            mockData[i].sleep = 0.30f + random(0, 20) / 100.0f;
            mockData[i].rest  = 0.30f + random(0, 20) / 100.0f;
            mockData[i].walk  = 0.15f + random(0, 15) / 100.0f;
            mockData[i].run   = 0.05f + random(0, 10) / 100.0f;
        }

        float sum = mockData[i].sleep + mockData[i].rest
                  + mockData[i].walk  + mockData[i].run;
        if (sum > 0.0f) {
            mockData[i].sleep /= sum;
            mockData[i].rest  /= sum;
            mockData[i].walk  /= sum;
            mockData[i].run   /= sum;
        }
    }

    mockDataCount = MAX_HOURS;
    Serial.printf("[OK] Generated %d hours of mock data\n", mockDataCount);
}

/* ── Send activity data in batches ───────────────────────────────── */

static void sendActivityData(void) {
    if (!deviceConnected || pSyncChar == NULL) return;

    int batches = (mockDataCount + BATCH_SIZE - 1) / BATCH_SIZE;
    char buf[512];

    for (int b = 0; b < batches && syncInProgress; b++) {
        int start = b * BATCH_SIZE;
        int end   = start + BATCH_SIZE;
        if (end > mockDataCount) end = mockDataCount;

        int off = snprintf(buf, sizeof(buf), "{\"batch\":[");

        for (int i = start; i < end; i++) {
            if (i > start) buf[off++] = ',';
            off += snprintf(buf + off, sizeof(buf) - off,
                "{\"timestamp\":%lu,\"activities\":"
                "{\"sleep\":%.3f,\"rest\":%.3f,\"walk\":%.3f,\"run\":%.3f}}",
                mockData[i].timestamp,
                mockData[i].sleep, mockData[i].rest,
                mockData[i].walk,  mockData[i].run);
        }

        off += snprintf(buf + off, sizeof(buf) - off, "]}");

        bleSend(buf, off);
        Serial.printf("[TX] Batch %d/%d (%d B)\n", b + 1, batches, off);
        delay(BATCH_DELAY_MS);
    }

    if (syncInProgress) {
        int n = snprintf(buf, sizeof(buf),
                         "{\"sync_complete\":true,\"totalRecords\":%d}",
                         mockDataCount);
        bleSend(buf, n);
        syncInProgress = false;
        Serial.printf("[OK] Sync complete (%d records)\n", mockDataCount);
    }
}
