/*
 * button_pattern.h — debounced multi-press detector on BOOT_PIN.
 *
 * Counts release edges (one long press == one event), enforces a maximum gap
 * between releases AND a maximum total window. On match, sets the existing
 * `resetRequested` global so the main loop runs the same factory-reset path
 * the BLE_CMD_FACTORY_RESET command takes.
 *
 * Per #30 spec: 3 releases, gaps ≤ 700 ms, total window ≤ 2 s.
 *
 * Custom PCB only (BOOT_PIN defined). Stubs out cleanly on Feather where
 * BOOT_PIN is not in the pin map.
 */

#ifndef BUTTON_PATTERN_H
#define BUTTON_PATTERN_H

#include <stdbool.h>

void button_pattern_init(void);
void button_pattern_poll(void);

#endif /* BUTTON_PATTERN_H */
