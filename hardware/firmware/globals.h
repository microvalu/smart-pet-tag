/*
 * globals.h - Shared mutable state
 */

#ifndef GLOBALS_H
#define GLOBALS_H

#include <bluefruit.h>
#include "config.h"
#include "types.h"

extern RtcTime        rtc;
extern unsigned long  lastTick;
extern unsigned long  lastHourCheck;
extern unsigned long  lastImuMillis;
extern ActivityState  activity;

extern volatile bool         syncRequested;
extern volatile bool         realtimeActive;
extern volatile sync_state_t syncState;

extern BLEService        petService;
extern BLECharacteristic dataChar;
extern BLECharacteristic timeChar;

#endif /* GLOBALS_H */
