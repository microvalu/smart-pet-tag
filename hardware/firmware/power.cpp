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
     * and can cut idle current when the board has the required external
     * inductor network. Feather boards provide this; the custom PCB must keep
     * POWER_DC_DC_ENABLE=false until its DCC/DCCH/VDDH L/C network is verified.
     */
    NRF_POWER->DCDCEN = 1;
    DBG_INFO("PWR: DC-DC converter enabled\n");
#endif

    DBG_INFO("PWR: sleep=%s, IMU-IRQ=%s, board=%d, batt_mode=%d\n",
             POWER_USE_SLEEP ? "on" : "off",
             POWER_IMU_USE_INTERRUPT ? "on" : "off",
             BOARD_PROFILE,
             BATTERY_MONITOR_MODE);

#if BATTERY_MONITOR_MODE == BATTERY_MONITOR_ADC_DIVIDER
    analogReadResolution(BATTERY_ADC_RESOLUTION_BITS);
    pinMode(BATTERY_SENSE_PIN, INPUT);
#endif

    power_log_state();
}

void power_log_state(void) {
    /* Read regulator/USB status registers directly so we can spot a board
     * that booted on the LDO even though POWER_DC_DC_ENABLE was set (e.g.
     * missing inductor) and so the field log includes the rail context. */
    uint32_t dcdcen        = NRF_POWER->DCDCEN;
    uint32_t mainregstatus = NRF_POWER->MAINREGSTATUS;
    uint32_t usbregstatus  = NRF_POWER->USBREGSTATUS;
    DBG_INFO("PWR: DCDCEN=%lu MAINREG=%lu USBREG=0x%08lX\n",
             (unsigned long)dcdcen,
             (unsigned long)mainregstatus,
             (unsigned long)usbregstatus);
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
#if BATTERY_MONITOR_MODE == BATTERY_MONITOR_ADC_DIVIDER
    /*
     * Custom PCB: CR2477/VDDH is divided by R14/R15 before BATTERY_SENSE_PIN
     * (currently mapped to A2 / D28 / P0.28 — see config.h for the schematic
     * vs SAADC discussion) so the SAADC never sees the full coin-cell voltage.
     */
    uint32_t raw = (uint32_t)analogRead(BATTERY_SENSE_PIN);
    uint32_t adc_mv = (raw * BATTERY_ADC_REF_MV + BATTERY_ADC_MAX_COUNT / 2u)
                    / BATTERY_ADC_MAX_COUNT;
    uint32_t vbat_mv = adc_mv *
                       (BATTERY_DIVIDER_TOP_OHMS + BATTERY_DIVIDER_BOTTOM_OHMS);
    vbat_mv = (vbat_mv + BATTERY_DIVIDER_BOTTOM_OHMS / 2u)
            / BATTERY_DIVIDER_BOTTOM_OHMS;
    int32_t calibrated = (int32_t)vbat_mv + (int32_t)BATTERY_ADC_CAL_MV;
    if (calibrated < 0) calibrated = 0;
    return (calibrated > UINT16_MAX) ? UINT16_MAX : (uint16_t)calibrated;
#else
    /*
     * Adafruit BSP provides analogReadVDD() which returns millivolts.
     * Uses the internal 0.6V reference with 1/6 gain to measure
     * the supply rail. One ADC read per hour — negligible power.
     */
    return analogReadVDD();
#endif
}

uint8_t battery_read_encoded(void) {
    uint16_t mv = battery_read_mv();
    if (mv <= BATTERY_MV_OFFSET) return 0;
    uint16_t offset = (mv - BATTERY_MV_OFFSET) / BATTERY_MV_SCALE;
    return (offset > 255) ? 255 : (uint8_t)offset;
}
