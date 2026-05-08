/*
 * globals.h - Shared mutable state
 */

#ifndef GLOBALS_H
#define GLOBALS_H

#include <bluefruit.h>
#include "config.h"
#include "types.h"

extern RtcTime        rtc;
extern unsigned long  millisAtSync;
extern uint32_t       lastRecordedHourIndex;
extern ActivityState  activity;

extern volatile bool         syncRequested;
extern volatile sync_state_t syncState;
extern volatile bool calibrationRequested;
extern volatile bool resetRequested;
extern volatile bool postmortemReadRequested;

extern BLEService        petService;
extern BLECharacteristic dataChar;
extern BLECharacteristic timeChar;

#endif /* GLOBALS_H */
