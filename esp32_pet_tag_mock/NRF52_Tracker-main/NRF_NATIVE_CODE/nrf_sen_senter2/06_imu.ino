const char* getActivityStateLabel(float motion, bool isSleeping) {
  if (isSleeping) return "Sleep";
  if (motion > TH_RUN) return "Run";
  if (motion > TH_WALK) return "Walk";
  return "Idle";
}

void readMPU6050AndUpdateActivity(float* outMotion) {
  Wire.beginTransmission(MPU_ADDR);
  Wire.write(MPU_ACCEL_REG);
  Wire.endTransmission(false);
  Wire.requestFrom((uint8_t)MPU_ADDR, (uint8_t)6, (uint8_t)true);
  int16_t ax = (Wire.read() << 8) | Wire.read();
  int16_t ay = (Wire.read() << 8) | Wire.read();
  int16_t az = (Wire.read() << 8) | Wire.read();
  float fx = ax / ACCEL_SCALE;
  float fy = ay / ACCEL_SCALE;
  float fz = az / ACCEL_SCALE;
  float rawForce = sqrt(sq(fx) + sq(fy) + sq(fz));
  sys.gravityAvg = (sys.gravityAvg * 0.9f) + (rawForce * 0.1f);
  float motion = fabsf(rawForce - sys.gravityAvg);
  *outMotion = motion;
  sys.totalS++;
  if (motion > TH_RUN) {
    sys.cRun++;
    sys.isSleeping = false;
    sys.sleepTimer = 0;
  } else if (motion > TH_WALK) {
    sys.cWalk++;
    sys.isSleeping = false;
    sys.sleepTimer = 0;
  } else {
    sys.cSleep++;
    sys.sleepTimer++;
    if (sys.sleepTimer >= TIME_SLEEP) {
      if (!sys.isSleeping) {
        sys.isSleeping = true;
        sys.lastStaticX = ax;
      } else if ((float)abs(ax - sys.lastStaticX) / ACCEL_SCALE > TH_ROLL) {
        sys.cTurns++;
        sys.lastStaticX = ax;
      }
    }
  }
}

void sendRealtimeIfNeeded(float motion) {
  if (!realtimeActive || !Bluefruit.connected()) return;
  static unsigned long lastSend = 0;
  if (millis() - lastSend < REALTIME_INTERVAL_MS) return;
  lastSend = millis();
  char buffer[64];
  int n = snprintf(buffer, sizeof(buffer), "M:%.2f,S:%s", motion,
    getActivityStateLabel(motion, sys.isSleeping));
  if (n > 0) timeChar.notify((uint8_t*)buffer, (uint16_t)n);
}
