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
    /* Set SAADC resolution for analogReadVDDHDIV5() math below. The external
     * R14/R15 divider on BATTERY_SENSE_PIN is intentionally NOT consulted —
     * the schematic routes it to P0.24 which is not a SAADC channel on
     * nRF52840 (#45). We read VDDH internally instead.
     *
     * Acquisition time is the load-bearing knob (#45 follow-up): the BSP
     * default is 3 µs (analogSampleTime not called), which per the nRF52840
     * datasheet supports source impedance up to ~10 kΩ. The chip-internal
     * VDDH/5 divider has higher source impedance than that, especially when
     * the rail is unloaded (LP rest) — the sample-and-hold cap doesn't fully
     * charge in 3 µs and the count comes back low. The 2026-05-09 field dump
     * showed exactly this: vbat=664-673 mV in LP rest, vbat=1508-1560 mV
     * post-boot under load. Bumping to 40 µs (≈ 800 kΩ supported) eliminates
     * the load-dependence. Calibrate the SAADC offset once at boot to remove
     * the 0-count DC offset (chip-and-temperature dependent, typically a few
     * counts). */
    analogReadResolution(BATTERY_ADC_RESOLUTION_BITS);
    analogSampleTime(40);
    analogCalibrateOffset();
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
     * Read VDDH (high-voltage supply rail) via the internal SAADC channel
     * SAADC_CH_PSELP_PSELP_VDDHDIV5. The external divider on BATTERY_SENSE_PIN
     * is bypassed because the schematic routes it to P0.24, which is not
     * one of the chip's 8 SAADC analog channels (P0.02-05 + P0.28-31). See
     * config.h's CUSTOM_PCB_BATTERY_SENSE_PIN block and #45 for the trail.
     *
     * VDDH on this board ≈ Vcell − Q1(PFET) − D1(Schottky 1N5819) drops,
     * typically ~Vcell minus 0.1-0.4 V depending on load and temperature.
     * Curve knees in BatteryCurve are calibrated against VDDH directly.
     *
     * SAADC config (set in power_init()): gain 1/6, ref 0.6 V → full scale
     * 3.6 V at the SAADC input. Internal /5 means VDDH at full scale = 18 V
     * (we never get there). Acquisition time is 40 µs (not the BSP's 3 µs
     * default) so the high-impedance VDDH/5 source charges the sample cap
     * in time even when the rail is unloaded. To recover VDDH:
     *   VDDH_mV = raw × ADC_REF_MV / ADC_MAX_COUNT × 5
     */
    uint32_t raw = analogReadVDDHDIV5();
    uint32_t vddh_mv = (raw * (uint32_t)BATTERY_ADC_REF_MV * 5u
                        + (uint32_t)BATTERY_ADC_MAX_COUNT / 2u)
                     / (uint32_t)BATTERY_ADC_MAX_COUNT;
    int32_t calibrated = (int32_t)vddh_mv + (int32_t)BATTERY_ADC_CAL_MV;
    if (calibrated < 0) calibrated = 0;
    return (calibrated > UINT16_MAX) ? UINT16_MAX : (uint16_t)calibrated;
#else
    /*
     * Feather profile: BSP's analogReadVDD() returns mV directly via the
     * internal 0.6 V reference / 1/6 gain measurement of VDD post-regulator.
     */
    return analogReadVDD();
#endif
}

uint8_t battery_read_encoded(void) {
    uint16_t mv = battery_read_mv();
    /* Below the SoC's regulator hold-up the read must be a SAADC artifact
     * (the chip wouldn't be running otherwise). Emit the wire-format
     * sentinel so the app can render "--%" instead of a misleading "0 %".
     * #45. */
    if (mv < BATTERY_MV_ARTIFACT_THRESHOLD) return BATTERY_ENCODED_UNKNOWN;
    if (mv <= BATTERY_MV_OFFSET) return 0;
    uint16_t offset = (mv - BATTERY_MV_OFFSET) / BATTERY_MV_SCALE;
    /* Clamp to 254 to keep BATTERY_ENCODED_UNKNOWN (255) reserved for the
     * sentinel — at 10 mV/step this caps the high-end encoding at
     * 2000 + 254×10 = 4540 mV, well past any healthy CR2477. */
    if (offset >= BATTERY_ENCODED_UNKNOWN) {
        return (uint8_t)(BATTERY_ENCODED_UNKNOWN - 1);
    }
    return (uint8_t)offset;
}

uint16_t battery_read_raw_count(void) {
#if BATTERY_MONITOR_MODE == BATTERY_MONITOR_ADC_DIVIDER
    uint32_t raw = analogReadVDDHDIV5();
    return (raw > UINT16_MAX) ? UINT16_MAX : (uint16_t)raw;
#else
    return 0;
#endif
}

uint16_t battery_read_a2_raw(void) {
    uint32_t raw = analogRead(A2);
    return (raw > UINT16_MAX) ? UINT16_MAX : (uint16_t)raw;
}
