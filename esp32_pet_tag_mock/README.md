# esp32_pet_tag_mock/ - ESP32 Mock Device

Arduino code for ESP32 mock pet tag device.

## Purpose

Simulates pet tag hardware for testing without real hardware.

## Files

### `esp32_pet_tag_mock.ino`

Main Arduino sketch that:

- Initializes BLE with device name "smart-pet-tag-ESP32"
- Advertises with service UUID matching Flutter app
- Responds to SYNC_START/SYNC_STOP commands
- Generates and sends mock activity data in JSON format

## Configuration

**Device Name:** `smart-pet-tag-ESP32`  
**Service UUID:** `4fafc201-1fb5-459e-8fcc-c5c9c331914b`  
**Characteristic UUID:** `beb5483e-36e1-4688-b7f5-ea07361b26a8`

## Usage

1. Open in Arduino IDE
2. Select board: ESP32 Dev Module
3. Upload to ESP32
4. Open Serial Monitor (115200 baud)
5. Scan with Flutter app

## Mock Data

Generates 24 hours of realistic activity data:

- Sleep: Higher at night (22:00-06:00)
- Rest: Throughout day
- Walk: Active hours (08:00-20:00)
- Run: Peak hours (10:00-18:00)

## Commands

- `SYNC_START` - Begin sending activity data
- `SYNC_STOP` - Stop sending data

## Testing

Use this mock device to test:

- BLE scanning
- Connection handling
- Data synchronization
- Error scenarios
