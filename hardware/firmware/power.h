/*
 * power.h - nRF52840 power management and battery monitoring
 *
 * Enables DC-DC converter, provides idle sleep via SoftDevice,
 * and reads battery voltage via the selected board profile.
 */

#ifndef POWER_H
#define POWER_H

#include <stdint.h>

void     power_init(void);
void     power_idle_until_event(void);
uint16_t battery_read_mv(void);
uint8_t  battery_read_encoded(void);

#endif /* POWER_H */
