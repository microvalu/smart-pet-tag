/*
 * ble_handler.h - BLE service setup, sync protocol, realtime stream
 */

#ifndef BLE_HANDLER_H
#define BLE_HANDLER_H

void ble_init(void);
void ble_execute_sync(void);
void ble_send_realtime(float motion);

#endif /* BLE_HANDLER_H */
