#include "globals.h"

RtcTime       rtc           = { 0, 1, 1, 0, 0, 0 };
unsigned long lastTick      = 0;
unsigned long lastHourCheck = 0;

ActivityState activity = {
    .gravity_avg   = 1.0f,
    .last_static_x = 0,
    .is_sleeping   = false,
    .sleep_timer   = 0,
    .cnt_sleep     = 0,
    .cnt_walk      = 0,
    .cnt_run       = 0,
    .cnt_total     = 0,
    .cnt_turns     = 0
};

volatile bool         syncRequested  = false;
volatile bool         realtimeActive = false;
volatile sync_state_t syncState      = SYNC_IDLE;

BLEService        petService(SERVICE_UUID_STR);
BLECharacteristic dataChar(DATA_UUID_STR);
BLECharacteristic timeChar(TIME_UUID_STR);
