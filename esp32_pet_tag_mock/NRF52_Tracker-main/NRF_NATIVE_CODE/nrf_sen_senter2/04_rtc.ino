static bool isLeapYear(uint16_t year) {
  return (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0);
}

static uint8_t getDaysInMonth(uint16_t year, uint8_t month) {
  static const uint8_t days[] = { 0, 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 };
  if (month == 2) return isLeapYear(year) ? 29 : 28;
  return (month >= 1 && month <= 12) ? days[month] : 31;
}

static void advanceDateToNextDay() {
  currentDayData.day++;
  if (currentDayData.day > getDaysInMonth(currentDayData.year, currentDayData.month)) {
    currentDayData.day = 1;
    currentDayData.month++;
    if (currentDayData.month > MONTHS_PER_YEAR) {
      currentDayData.month = 1;
      currentDayData.year++;
    }
  }
  currentHourIndex = 0;
  memset(currentDayData.hours, 0, sizeof(currentDayData.hours));
}

void processEndOfDay() {
  printDebug("End of Day: %d-%d-%d\n", currentDayData.year, currentDayData.month, currentDayData.day);
  if (Bluefruit.connected()) {
    dailyChar.notify(&currentDayData, sizeof(currentDayData));
  } else {
    saveToROM(currentDayData);
  }
  advanceDateToNextDay();
}

void triggerNewHour() {
  if (sys.totalS <= 0 || currentHourIndex >= 24) return;
  uint8_t sP = (uint8_t)((sys.cSleep * 100) / sys.totalS);
  uint8_t wP = (uint8_t)((sys.cWalk * 100) / sys.totalS);
  uint8_t turns = (sys.cTurns > 3) ? 3 : (uint8_t)sys.cTurns;
  uint16_t packed = ((uint16_t)(sP & 0x7F) << 9) | ((uint16_t)(wP & 0x7F) << 2) | (turns & 0x03);
  currentDayData.hours[currentHourIndex] = packed;
  printDebug("Logged Hr %d (Time %02d:%02d)\n", currentHourIndex, currentDayData.hour, currentDayData.minute);
  sys.cSleep = 0;
  sys.cWalk = 0;
  sys.cRun = 0;
  sys.cTurns = 0;
  sys.totalS = 0;
  currentHourIndex++;
  if (currentHourIndex >= 24) processEndOfDay();
}

void updateOfflineTime() {
  unsigned long now = millis();
  if (now - lastTick < TICK_MS_SECOND) return;
  lastTick = now;
  currentDayData.second++;
  if (currentDayData.second >= SECONDS_PER_MIN) {
    currentDayData.second = 0;
    currentDayData.minute++;
    if (currentDayData.minute >= MINUTES_PER_HOUR) {
      currentDayData.minute = 0;
      if (!TEST_MODE) {
        triggerNewHour();
        currentDayData.hour++;
        if (currentDayData.hour >= HOURS_PER_DAY) currentDayData.hour = 0;
      }
    }
  }
  printDebug("%02d/%02d/%04d %02d:%02d:%02d\n",
    currentDayData.day, currentDayData.month, currentDayData.year,
    currentDayData.hour, currentDayData.minute, currentDayData.second);
}
