/*
 * ble_handler.h - BLE service and sync protocol
 */

#ifndef BLE_HANDLER_H
#define BLE_HANDLER_H

void        ble_init(void);
void        ble_execute_sync(void);

/// Polled from the main loop. If the FSM has been in SYNC_WAIT_ACK longer than
/// SYNC_ACK_DEADLINE_MS without the phone's trailing time ACK, force SYNC_IDLE
/// without clearing flash. Cheap: an early-out when not armed.
void        ble_sync_poll_deadline(void);

/// Unique BLE name derived from chip ID, e.g. "PET-ROM-A3F7".
const char* ble_get_device_name(void);

/// Full 64-bit chip ID as a hex string, e.g. "1A2B3C4D5E6F7890".
const char* ble_get_serial(void);

#endif /* BLE_HANDLER_H */
