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

/* Raw SAADC count from the same channel battery_read_mv() consumes. Surfaced
 * in PWR-AUDIT so a field pmlog dump distinguishes a misread count (channel
 * gain/resolution wrong) from a misread scale (BATTERY_ADC_REF_MV math wrong)
 * — see issue #45 follow-up after the 2026-05-09 field dump showed
 * vbat=664-673 mV in LP rest, which is below the regulator's hold-up. */
uint16_t battery_read_raw_count(void);

/* Debug-only: raw analogRead(A2) from the schematic-routed battery divider
 * pin. The "back to basics" probe — bypasses the internal VDDHDIV5 path so
 * we can see what an Arduino-level analogRead returns alongside the
 * VDDHDIV5 read. Surfaced in PWR-AUDIT as a2=. */
uint16_t battery_read_a2_raw(void);

/* Dump nRF52 regulator/USB state so we can confirm DC-DC is actually engaged.
 * Only emits at DEBUG_LEVEL >= INFO; safe to call from setup() and from the
 * periodic power-audit log. */
void     power_log_state(void);

#endif /* POWER_H */
