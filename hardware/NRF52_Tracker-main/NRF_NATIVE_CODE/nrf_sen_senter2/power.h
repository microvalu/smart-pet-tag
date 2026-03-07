/*
 * power.h - nRF52840 power management
 *
 * Enables DC-DC converter, provides idle sleep via SoftDevice,
 * and tracks wake source for diagnostics.
 */

#ifndef POWER_H
#define POWER_H

void power_init(void);
void power_idle_until_event(void);

#endif /* POWER_H */
