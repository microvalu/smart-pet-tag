void saveToROM(CompactDailyLog data) {
  char filename[32];
  sprintf(filename, "/log_%04d%02d%02d.bin", data.year, data.month, data.day);
  File file(filename, FILE_O_WRITE, InternalFS);
  if (file) {
    file.write((uint8_t*)&data, sizeof(data));
    file.close();
    printDebug("Saved to ROM: %s\n", filename);
  }
}

void processROMBacklog() {
  File root("/", FILE_O_READ, InternalFS);
  if (!root || !root.isDirectory()) return;
  File file(InternalFS);
  while ((file = root.openNextFile())) {
    if (strstr(file.name(), "log_") && file.size() == sizeof(CompactDailyLog)) {
      CompactDailyLog tempLog;
      file.read((uint8_t*)&tempLog, sizeof(tempLog));
      if (Bluefruit.connected() && dailyChar.notify(&tempLog, sizeof(tempLog))) {
        InternalFS.remove(file.name());
        delay(100);
      }
    }
    file.close();
  }
  root.close();
}
