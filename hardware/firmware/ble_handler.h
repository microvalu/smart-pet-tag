/*
 * ble_handler.h - BLE service setup, sync protocol, realtime stream
 */

#ifndef BLE_HANDLER_H
#define BLE_HANDLER_H

void        ble_init(void);
void        ble_execute_sync(void);
void        ble_send_realtime(float motion);

/// Unique BLE name derived from chip ID, e.g. "PET-ROM-A3F7".
const char* ble_get_device_name(void);

/// Full 64-bit chip ID as a hex string, e.g. "1A2B3C4D5E6F7890".
const char* ble_get_serial(void);

#endif /* BLE_HANDLER_H */
