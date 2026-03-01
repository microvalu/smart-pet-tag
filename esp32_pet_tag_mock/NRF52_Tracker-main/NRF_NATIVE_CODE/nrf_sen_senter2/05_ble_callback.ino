static void logReceivedData(uint8_t* data, uint16_t len) {
  printDebug("Received (Len %d): ", len);
  for (uint16_t i = 0; i < len; i++) printDebug("%02X ", data[i]);
  printDebug(" | ASCII: ");
  for (uint16_t i = 0; i < len; i++) {
    if (data[i] >= 32 && data[i] <= 126) printDebug("%c", data[i]);
    else printDebug(".");
  }
  printDebug("\n");
}

static void applyTimeSync(uint8_t* data) {
  currentDayData.year   = (uint16_t)((data[1] << 8) | data[0]);
  currentDayData.month  = data[2];
  currentDayData.day    = data[3];
  currentDayData.hour   = data[4];
  currentDayData.minute = data[5];
  currentDayData.second = data[6];
  currentHourIndex = currentDayData.hour;
  lastTick = millis();
  printDebug("Time Synced: %d/%d/%d %02d:%02d\n",
    currentDayData.day, currentDayData.month, currentDayData.year,
    currentDayData.hour, currentDayData.minute);
}

void onTimeReceived(uint16_t conn_hdl, BLECharacteristic* chr, uint8_t* data, uint16_t len) {
  (void)conn_hdl;
  (void)chr;
  logReceivedData(data, len);
  if (len < 7) {
    if (len > 0) {
      printDebug("Command: 0x%02X\n", data[0]);
      if (data[0] == '2' || data[0] == 0x02) {
        realtimeActive = true;
        printDebug("Realtime ON\n");
      } else if (data[0] == '3' || data[0] == 0x03) {
        realtimeActive = false;
        printDebug("Realtime OFF\n");
      } else {
        printDebug("Unknown command\n");
      }
    }
    return;
  }
  applyTimeSync(data);
}
