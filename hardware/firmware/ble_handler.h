/*
 * ble_handler.h - BLE service and sync protocol
 */

#ifndef BLE_HANDLER_H
#define BLE_HANDLER_H

void        ble_init(void);
void        ble_execute_sync(void);

/// Streams the post-mortem ring file over the data characteristic in
/// response to BLE_CMD_READ_POSTMORTEM (0x06). Layout matches
/// docs/postmortem-log-design.md: 16-byte header, then chronological
/// 64-byte entries, then a 64-zero end marker. Caller (the main loop)
/// must check Bluefruit.connected() first.
void        ble_send_postmortem(void);

/// Unique BLE name derived from chip ID, e.g. "PET-ROM-A3F7".
const char* ble_get_device_name(void);

/// Full 64-bit chip ID as a hex string, e.g. "1A2B3C4D5E6F7890".
const char* ble_get_serial(void);

#endif /* BLE_HANDLER_H */
