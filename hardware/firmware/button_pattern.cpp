#include <Arduino.h>
#include "button_pattern.h"
#include "config.h"
#include "globals.h"
#include "debug.h"

#if defined(BOOT_PIN)

/* FSM state: count release edges, enforce both max-gap and window. */
static uint8_t  s_release_count   = 0;
static uint32_t s_window_start_ms = 0;
static uint32_t s_last_release_ms = 0;
static uint32_t s_last_change_ms  = 0;
static bool     s_stable_low      = false;  /* current debounced level (active-low) */
static bool     s_press_pending   = false;  /* armed on falling edge, consumed on rising */

#if defined(LED1_PIN)
/* Brief blink to confirm a button event landed. Cheap; runs while the user is
 * still pressing, so the small blocking delay is fine — the button hardware
 * is bouncing anyway during this window. */
static void led_blink(uint16_t on_ms) {
    pinMode(LED1_PIN, OUTPUT);
    digitalWrite(LED1_PIN, HIGH);
    delay(on_ms);
    digitalWrite(LED1_PIN, LOW);
}
#else
static inline void led_blink(uint16_t /*on_ms*/) { }
#endif

void button_pattern_init(void) {
    pinMode(BOOT_PIN, INPUT_PULLUP);
    s_release_count   = 0;
    s_window_start_ms = 0;
    s_last_release_ms = 0;
    s_last_change_ms  = millis();
    s_stable_low      = (digitalRead(BOOT_PIN) == LOW);
    s_press_pending   = false;
    DBG_INFO("BTN: BOOT pattern on pin %d (%u releases / window=%lums / gap=%lums)\n",
             BOOT_PIN,
             (unsigned)BUTTON_PATTERN_COUNT,
             (unsigned long)BUTTON_PATTERN_WINDOW_MS,
             (unsigned long)BUTTON_PATTERN_MAX_GAP_MS);
}

static void reset_window(void) {
    s_release_count   = 0;
    s_window_start_ms = 0;
    s_last_release_ms = 0;
    s_press_pending   = false;
}

void button_pattern_poll(void) {
    const uint32_t now = millis();
    const bool raw_low = (digitalRead(BOOT_PIN) == LOW);

    /* Edge detected — debounce by requiring stability for DEBOUNCE_MS. */
    if (raw_low != s_stable_low) {
        if ((uint32_t)(now - s_last_change_ms) < BUTTON_DEBOUNCE_MS) return;
        s_last_change_ms = now;
        s_stable_low     = raw_low;

        if (raw_low) {
            /* Falling edge: arm; count is committed on release so a long press
             * still counts as exactly one. */
            s_press_pending = true;
        } else if (s_press_pending) {
            /* Rising edge: one release event. */
            s_press_pending = false;

            const uint32_t since_window_start =
                (uint32_t)(now - s_window_start_ms);
            const uint32_t since_last_release =
                (uint32_t)(now - s_last_release_ms);

            const bool out_of_window =
                (s_release_count > 0) &&
                (since_window_start > BUTTON_PATTERN_WINDOW_MS);
            const bool gap_too_long =
                (s_release_count > 0) &&
                (since_last_release > BUTTON_PATTERN_MAX_GAP_MS);

            if (s_release_count == 0 || out_of_window || gap_too_long) {
                s_release_count   = 1;
                s_window_start_ms = now;
            } else {
                s_release_count++;
            }
            s_last_release_ms = now;

            led_blink(50);  /* short ack blink per accepted release */

            if (s_release_count >= BUTTON_PATTERN_COUNT) {
                DBG_WARN("BTN: pattern matched (%u releases) → factory reset\n",
                         (unsigned)s_release_count);
                /* Visible "destructive action coming" cue before the wipe. */
                led_blink(250);
                resetRequested = true;
                reset_window();
            }
        }
        return;
    }

    /* Idle path: if too long since the last release, abandon the pattern.
     * Cheaper than waiting for the next edge to notice we drifted out. */
    if (s_release_count > 0 && s_last_release_ms != 0 &&
        (uint32_t)(now - s_last_release_ms) > BUTTON_PATTERN_MAX_GAP_MS) {
        reset_window();
    }
}

#else /* BOOT_PIN not defined for this board profile (e.g. Feather). */

void button_pattern_init(void) { }
void button_pattern_poll(void) { }

#endif /* BOOT_PIN */
