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

/* Dump nRF52 regulator/USB state so we can confirm DC-DC is actually engaged.
 * Only emits at DEBUG_LEVEL >= INFO; safe to call from setup() and from the
 * periodic power-audit log. */
void     power_log_state(void);

#endif /* POWER_H */
