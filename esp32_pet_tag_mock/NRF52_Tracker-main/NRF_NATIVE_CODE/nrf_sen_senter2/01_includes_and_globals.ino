#include <bluefruit.h>
#include <Wire.h>
#include <Adafruit_LittleFS.h>
#include <InternalFileSystem.h>
#include "config.h"
#include "types.h"

using namespace Adafruit_LittleFS_Namespace;

// Global state
CompactDailyLog currentDayData;
int currentHourIndex = 0;
unsigned long lastTick = 0;
unsigned long lastHourCheck = 0;
bool realtimeActive = false;

SysState sys = { 1.0f, 0, false, 0, 0, 0, 0, 0, 0 };

BLEService petService(SERVICE_UUID_STR);
BLECharacteristic dailyChar(DAILY_UUID_STR);
BLECharacteristic timeChar(TIME_UUID_STR);
