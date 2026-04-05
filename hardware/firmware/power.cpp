#include <Arduino.h>
#include <nrf_sdm.h>
#include <nrf_soc.h>
#include <nrf_power.h>
#include "power.h"
#include "config.h"
#include "debug.h"

void power_init(void) {
#if POWER_DC_DC_ENABLE
    /*
     * The nRF52840 DC-DC converter (REG1) replaces the default LDO
     * and cuts idle current by ~40%.  Only safe when the board has
     * the required external inductor (all Adafruit nRF52840 boards do).
     */
    NRF_POWER->DCDCEN = 1;
    DBG_INFO("PWR: DC-DC converter enabled\n");
#endif

    DBG_INFO("PWR: sleep=%s, IMU-IRQ=%s\n",
             POWER_USE_SLEEP ? "on" : "off",
             POWER_IMU_USE_INTERRUPT ? "on" : "off");
}

void power_idle_until_event(void) {
#if POWER_USE_SLEEP
    /*
     * sd_app_evt_wait() puts the CPU into System ON sleep.
     * Any pending interrupt (BLE, GPIO, timer) wakes it instantly.
     * Current draw drops from ~3 mA (active) to ~5 uA (idle).
     *
     * When IMU is in low-power cycle mode (pet is still), data-ready
     * interrupts arrive at 1.25 Hz instead of 25 Hz, so the CPU stays
     * asleep ~20x longer between wakes.
     */
    uint8_t sd_en = 0;
    sd_softdevice_is_enabled(&sd_en);
    if (sd_en) {
        sd_app_evt_wait();
    } else {
        __WFE();
        __SEV();
        __WFE();
    }
#else
    delay(LOOP_DELAY_MS);
#endif
}

/* ── Battery voltage via nRF52840 SAADC ──────────────────────────── */

uint16_t battery_read_mv(void) {
    /*
     * Adafruit BSP provides analogReadVDD() which returns millivolts.
     * Uses the internal 0.6V reference with 1/6 gain to measure
     * the supply rail. One ADC read per hour — negligible power.
     */
    return analogReadVDD();
}

uint8_t battery_read_encoded(void) {
    uint16_t mv = battery_read_mv();
    if (mv <= BATTERY_MV_OFFSET) return 0;
    uint16_t offset = (mv - BATTERY_MV_OFFSET) / BATTERY_MV_SCALE;
    return (offset > 255) ? 255 : (uint8_t)offset;
}
