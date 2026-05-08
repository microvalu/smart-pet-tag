#include "globals.h"

RtcTime       rtc                   = { 0, 1, 1, 0, 0, 0 };
unsigned long millisAtSync          = 0;
uint32_t      lastRecordedHourIndex = 0;

ActivityState activity = {
    .gravity_avg = 1.0f,
    .is_active          = false,
    .below_threshold_ms = ACTIVITY_REST_CONFIRM_MS,
    .ms_active          = 0,
    .ms_rest            = 0,
    .ms_total           = 0,
};

volatile bool         syncRequested  = false;
volatile sync_state_t syncState      = SYNC_IDLE;
volatile bool calibrationRequested = false;
volatile bool resetRequested       = false;
volatile bool postmortemReadRequested = false;

BLEService        petService(SERVICE_UUID_STR);
BLECharacteristic dataChar(DATA_UUID_STR);
BLECharacteristic timeChar(TIME_UUID_STR);
