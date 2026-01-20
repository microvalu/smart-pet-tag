/*
  ESP32 Pet Tag Mock Device
  
  This is a mock device that simulates a pet activity tag.
  It stores mock hourly activity data and responds to sync commands.
  
  Uses a simple BLE setup to ensure device name "smart-pet-tag-ESP32" is visible.
  Data Format: JSON with timestamp and activity percentages
  Commands: SYNC_START, SYNC_STOP
*/

#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>

// Device name - MUST match what Flutter app expects
#define DEVICE_NAME "smart-pet-tag-ESP32"

// BLE UUIDs - MUST MATCH FLUTTER APP
#define SERVICE_UUID        "4fafc201-1fb5-459e-8fcc-c5c9c331914b"
#define COMMAND_CHAR_UUID   "beb5483e-36e1-4688-b7f5-ea07361b26a8"
#define DATA_CHAR_UUID      "c4fafc201-1fb5-459e-8fcc-c5c9c331914c"

// Commands
#define CMD_SYNC_START "SYNC_START"
#define CMD_SYNC_STOP  "SYNC_STOP"

// Mock data storage (24 hours)
#define MAX_HOURS 24
struct ActivityHour {
  unsigned long timestamp;
  float sleep;
  float rest;
  float walk;
  float run;
};

// BLE objects - using ONE characteristic for both command and data
BLEServer* pServer = NULL;
BLECharacteristic* pSyncCharacteristic = NULL;  // Combined characteristic
bool deviceConnected = false;

// Mock data
ActivityHour mockData[MAX_HOURS];
int mockDataCount = 0;
bool syncInProgress = false;
bool pendingSyncStart = false;  // Flag for sync command received
String receivedCommand = "";    // Store command from callback

// Connection callbacks
class ServerCallbacks: public BLEServerCallbacks {
  void onConnect(BLEServer* pServer) {
    deviceConnected = true;
    Serial.println("✅ Device connected!");
  }

  void onDisconnect(BLEServer* pServer) {
    deviceConnected = false;
    syncInProgress = false;
    pendingSyncStart = false;
    Serial.println("❌ Device disconnected");
    delay(500);
    BLEDevice::startAdvertising();
  }
};

// Forward declaration
void sendActivityData();
void handleSyncStart();

// Helper function to read characteristic value as String
String readCharacteristicValue(BLECharacteristic* pChar) {
  String result = "";
  size_t len = pChar->getLength();
  uint8_t* data = pChar->getData();
  if (data != nullptr && len > 0) {
    result = String((char*)data);
    result = result.substring(0, len);
  }
  return result;
}

// Combined characteristic callback - LIGHTWEIGHT, NO DELAY
class SyncCallbacks : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic* pCharacteristic) {
    // Only read command and set flag - NO delay, NO heavy work
    String command = readCharacteristicValue(pCharacteristic);
    command.trim();
    
    receivedCommand = command;
    
    if (command == CMD_SYNC_START) {
      pendingSyncStart = true;  // Set flag, handle in loop()
    } else if (command == CMD_SYNC_STOP) {
      syncInProgress = false;
      pendingSyncStart = false;
    }
    
    Serial.println("📨 Command received: " + command);
    // Do NOT send data here, do it in loop()
  }
};

void setup() {
  Serial.begin(115200);
  delay(1000); // Give serial time to initialize
  Serial.println("\n\n=== ESP32 Pet Tag Mock Device ===");
  
  // Generate mock data for last 24 hours
  generateMockData();
  
  // Step 1: Initialize BLE with device name
  // This sets the device name that should appear in scanners
  BLEDevice::init(DEVICE_NAME);
  Serial.println("✅ BLE initialized with name: " + String(DEVICE_NAME));
  
  // Step 2: Create BLE Server
  pServer = BLEDevice::createServer();
  pServer->setCallbacks(new ServerCallbacks());
  Serial.println("✅ BLE Server created");
  
  // Step 3: Create BLE Service with our UUID
  BLEService* pService = pServer->createService(SERVICE_UUID);
  Serial.println("✅ Service created: " + String(SERVICE_UUID));
  
  // Create ONE combined characteristic with WRITE + READ + NOTIFY
  pSyncCharacteristic = pService->createCharacteristic(
    COMMAND_CHAR_UUID,  // Use command UUID for both operations
    BLECharacteristic::PROPERTY_READ | 
    BLECharacteristic::PROPERTY_WRITE | 
    BLECharacteristic::PROPERTY_NOTIFY
  );
  // Add BLE2902 descriptor for NOTIFY (required for iOS/Android)
  pSyncCharacteristic->addDescriptor(new BLE2902());
  pSyncCharacteristic->setCallbacks(new SyncCallbacks());
  pSyncCharacteristic->setValue("{}");
  Serial.println("✅ Combined characteristic created with descriptor: " + String(COMMAND_CHAR_UUID));
  
  // Start the service
  pService->start();
  Serial.println("✅ Service started");
  
  // Step 4: Configure advertising to ensure name is included
  BLEAdvertising* pAdvertising = BLEDevice::getAdvertising();
  pAdvertising->addServiceUUID(SERVICE_UUID);
  pAdvertising->setScanResponse(true);  // Important: makes name visible
  pAdvertising->setMinPreferred(0x06);  // For iOS compatibility
  pAdvertising->setMinPreferred(0x12);
  
  // Step 5: Start advertising
  BLEDevice::startAdvertising();
  
  // Verify name
  Serial.println("===================================");
  Serial.println("Device name: " + String(DEVICE_NAME));
  Serial.println("📡 Broadcasting: '" + String(DEVICE_NAME) + "'");
  Serial.println("Using ONE characteristic (UUID: " + String(COMMAND_CHAR_UUID) + ")");
  Serial.println("Mock data: " + String(mockDataCount) + " hours");
  Serial.println("===================================\n");
}

void loop() {
  // Handle sync start in loop (not in callback)
  if (pendingSyncStart && deviceConnected && !syncInProgress) {
    pendingSyncStart = false;
    handleSyncStart();
  }
  
  // Status print every 3 seconds
  static unsigned long lastPrint = 0;
  unsigned long now = millis();
  
  if (now - lastPrint >= 3000) {
    lastPrint = now;
    if (!deviceConnected) {
      Serial.println("📡 Broadcasting: '" + String(DEVICE_NAME) + "' - Waiting...");
    }
  }
  
  delay(10);
}

// Handle sync start - called from loop(), not callback
void handleSyncStart() {
  syncInProgress = true;
  Serial.println("🔄 Starting sync...");
  
  if (pSyncCharacteristic != NULL && deviceConnected) {
    String startMsg = "{\"sync_start\":true,\"totalRecords\":" + String(mockDataCount) + "}";
    pSyncCharacteristic->setValue(startMsg.c_str());
    pSyncCharacteristic->notify();
    
    delay(100);
    sendActivityData();
  }
}

// Generate realistic mock activity data for last 24 hours
void generateMockData() {
  // Use a fixed base Unix timestamp (e.g., Jan 1, 2024)
  // In production, this would come from real-time clock or NTP
  unsigned long baseTimestamp = 1704067200; // Unix timestamp for Jan 1, 2024 00:00:00
  unsigned long now = baseTimestamp; // For mock, use fixed base time
  unsigned long oneHour = 3600; // 1 hour in seconds
  
  // Start from 24 hours ago
  unsigned long startTime = now - (24 * oneHour);
  
  // Round to nearest hour
  startTime = (startTime / oneHour) * oneHour;
  
  for (int i = 0; i < MAX_HOURS; i++) {
    unsigned long hourTime = startTime + (i * oneHour);
    int hour = (hourTime / 3600) % 24;
    
    mockData[i].timestamp = hourTime;
    
    // Generate realistic patterns based on time of day
    if (hour >= 22 || hour < 6) {
      // Night: More sleep
      mockData[i].sleep = 0.70 + (random(0, 25) / 100.0); // 70-95%
      mockData[i].rest = 0.05 + (random(0, 15) / 100.0);  // 5-20%
      mockData[i].walk = 0.0;
      mockData[i].run = 0.0;
    } else if (hour >= 6 && hour < 12) {
      // Morning: More activity
      mockData[i].sleep = 0.20 + (random(0, 20) / 100.0); // 20-40%
      mockData[i].rest = 0.30 + (random(0, 20) / 100.0);  // 30-50%
      mockData[i].walk = 0.20 + (random(0, 15) / 100.0);  // 20-35%
      mockData[i].run = 0.05 + (random(0, 15) / 100.0);   // 5-20%
    } else if (hour >= 12 && hour < 18) {
      // Afternoon: Active
      mockData[i].sleep = 0.10 + (random(0, 20) / 100.0); // 10-30%
      mockData[i].rest = 0.25 + (random(0, 20) / 100.0);  // 25-45%
      mockData[i].walk = 0.30 + (random(0, 15) / 100.0);  // 30-45%
      mockData[i].run = 0.10 + (random(0, 15) / 100.0);   // 10-25%
    } else {
      // Evening: Winding down
      mockData[i].sleep = 0.30 + (random(0, 20) / 100.0); // 30-50%
      mockData[i].rest = 0.30 + (random(0, 20) / 100.0);  // 30-50%
      mockData[i].walk = 0.15 + (random(0, 15) / 100.0);  // 15-30%
      mockData[i].run = 0.05 + (random(0, 10) / 100.0);   // 5-15%
    }
    
    // Normalize to ensure sum ~= 1.0
    float sum = mockData[i].sleep + mockData[i].rest + mockData[i].walk + mockData[i].run;
    if (sum > 0) {
      mockData[i].sleep /= sum;
      mockData[i].rest /= sum;
      mockData[i].walk /= sum;
      mockData[i].run /= sum;
    }
  }
  
  mockDataCount = MAX_HOURS;
  Serial.println("✅ Generated " + String(mockDataCount) + " hours of mock data");
}

// Send activity data in batches
void sendActivityData() {
  if (!deviceConnected || pSyncCharacteristic == NULL) return;
  
  // Send data in batches of 4 hours
  const int batchSize = 4;
  int batches = (mockDataCount + batchSize - 1) / batchSize;
  
  for (int b = 0; b < batches && syncInProgress; b++) {
    String json = "{\"batch\":[";
    
    int startIdx = b * batchSize;
    int endIdx = min(startIdx + batchSize, mockDataCount);
    
    for (int i = startIdx; i < endIdx; i++) {
      if (i > startIdx) json += ",";
      
      json += "{";
      json += "\"timestamp\":" + String(mockData[i].timestamp) + ",";
      json += "\"activities\":{";
      json += "\"sleep\":" + String(mockData[i].sleep, 3) + ",";
      json += "\"rest\":" + String(mockData[i].rest, 3) + ",";
      json += "\"walk\":" + String(mockData[i].walk, 3) + ",";
      json += "\"run\":" + String(mockData[i].run, 3);
      json += "}";
      json += "}";
    }
    
    json += "]}";
    
    // Send batch
    pSyncCharacteristic->setValue(json.c_str());
    pSyncCharacteristic->notify();
    
    Serial.println("📤 Sent batch " + String(b + 1) + "/" + String(batches));
    delay(100); // Small delay between batches
  }
  
  // Send sync complete message
  if (syncInProgress) {
    String completeMsg = "{\"sync_complete\":true,\"totalRecords\":" + String(mockDataCount) + "}";
    pSyncCharacteristic->setValue(completeMsg.c_str());
    pSyncCharacteristic->notify();
    syncInProgress = false;
    Serial.println("✅ Sync complete! Total records: " + String(mockDataCount));
  }
}
