#include <Arduino.h>
#include "debug.h"

void debug_init(unsigned long baud) {
#if DEBUG_LEVEL == DEBUG_LEVEL_NONE
    /* Production builds emit nothing on UART; skip USB-CDC bring-up entirely
     * to save ~2s of MCU active time on every reset and avoid the USB block
     * spinning up its 48 MHz clock. */
    (void)baud;
#else
    Serial.begin(baud);
    while (!Serial && millis() < 2000) { /* wait up to 2 s for USB CDC */ }
#endif
}

void debug_printf(const char *fmt, ...) {
    char buf[192];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf, sizeof(buf), fmt, ap);
    va_end(ap);
    Serial.print(buf);
}

void debug_hex_dump(const uint8_t *data, uint16_t len) {
    for (uint16_t i = 0; i < len; i++) {
        debug_printf("%02X ", data[i]);
    }
    debug_printf("| ");
    for (uint16_t i = 0; i < len; i++) {
        char c = (data[i] >= 32 && data[i] <= 126) ? (char)data[i] : '.';
        debug_printf("%c", c);
    }
    debug_printf("\n");
}
