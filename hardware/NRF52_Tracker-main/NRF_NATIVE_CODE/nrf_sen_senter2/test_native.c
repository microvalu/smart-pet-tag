/*
 * test_native.c - Native unit tests for firmware logic
 *
 * Tests packing/unpacking, calendar math, and classification thresholds
 * WITHOUT any hardware. Compiles and runs as a plain C program in CI.
 *
 * Build:  gcc -Wall -Wextra -o test_native test_native.c -lm && ./test_native
 */

#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <stdbool.h>
#include <string.h>
#include <math.h>

/* ── Minimal test framework ──────────────────────────────────────── */

static int tests_run    = 0;
static int tests_passed = 0;
static int tests_failed = 0;

#define ASSERT(cond, msg) do { \
    tests_run++; \
    if (cond) { tests_passed++; } \
    else { tests_failed++; printf("  FAIL: %s (line %d)\n", msg, __LINE__); } \
} while(0)

#define ASSERT_EQ(a, b, msg)    ASSERT((a) == (b), msg)
#define ASSERT_NEAR(a, b, eps, msg) ASSERT(fabs((double)(a) - (double)(b)) < (eps), msg)

#define TEST(name) static void name(void)
#define RUN(name) do { printf("  %s\n", #name); name(); } while(0)

/* ── Pull in the macros/types we're testing (no Arduino deps) ────── */

#define PACK_HOUR(sleep_pct, walk_pct, turns) \
    ((uint16_t)( (((uint16_t)(sleep_pct) & 0x7F) << 9) | \
                 (((uint16_t)(walk_pct)  & 0x7F) << 2) | \
                 ((uint16_t)(turns)      & 0x03) ))

#define UNPACK_SLEEP(packed)    (((packed) >> 9) & 0x7F)
#define UNPACK_WALK(packed)     (((packed) >> 2) & 0x7F)
#define UNPACK_TURNOVER(packed) ((packed) & 0x03)

#define HOUR_RECORD_SIZE 7

#pragma pack(push, 1)
struct HourRecord {
    uint16_t year;
    uint8_t  month;
    uint8_t  day;
    uint8_t  hour;
    uint16_t packed;
};
#pragma pack(pop)

/* Thresholds from config.h */
#define TH_WALK  0.3f
#define TH_RUN   1.2f
#define TH_ROLL  0.8f

/* Calendar from rtc.cpp */
static bool is_leap_year(uint16_t y) {
    return (y % 4 == 0 && y % 100 != 0) || (y % 400 == 0);
}

static uint8_t days_in_month(uint16_t y, uint8_t m) {
    static const uint8_t lut[] = {
        0, 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31
    };
    if (m == 2) return is_leap_year(y) ? 29 : 28;
    return (m >= 1 && m <= 12) ? lut[m] : 31;
}

/* ── Tests: HourRecord packing ───────────────────────────────────── */

TEST(test_pack_zeros) {
    uint16_t p = PACK_HOUR(0, 0, 0);
    ASSERT_EQ(UNPACK_SLEEP(p), 0, "sleep=0");
    ASSERT_EQ(UNPACK_WALK(p), 0, "walk=0");
    ASSERT_EQ(UNPACK_TURNOVER(p), 0, "turns=0");
}

TEST(test_pack_typical) {
    uint16_t p = PACK_HOUR(70, 20, 2);
    ASSERT_EQ(UNPACK_SLEEP(p), 70, "sleep=70");
    ASSERT_EQ(UNPACK_WALK(p), 20, "walk=20");
    ASSERT_EQ(UNPACK_TURNOVER(p), 2, "turns=2");
}

TEST(test_pack_max_values) {
    uint16_t p = PACK_HOUR(100, 100, 3);
    ASSERT_EQ(UNPACK_SLEEP(p), 100, "sleep=100");
    ASSERT_EQ(UNPACK_WALK(p), 100, "walk=100");
    ASSERT_EQ(UNPACK_TURNOVER(p), 3, "turns=3 (max)");
}

TEST(test_pack_turnover_clamp) {
    uint16_t p = PACK_HOUR(50, 30, 3);
    ASSERT_EQ(UNPACK_TURNOVER(p), 3, "turns clamped at 3");

    /* Values >3 should wrap to 2 bits */
    uint16_t p2 = PACK_HOUR(50, 30, 5);
    ASSERT_EQ(UNPACK_TURNOVER(p2), 1, "turns=5 wraps to 1 (5 & 0x03)");
}

TEST(test_pack_roundtrip_all) {
    for (int s = 0; s <= 100; s += 10) {
        for (int w = 0; w <= (100 - s); w += 10) {
            for (int t = 0; t <= 3; t++) {
                uint16_t p = PACK_HOUR(s, w, t);
                ASSERT_EQ(UNPACK_SLEEP(p), s, "roundtrip sleep");
                ASSERT_EQ(UNPACK_WALK(p), w, "roundtrip walk");
                ASSERT_EQ(UNPACK_TURNOVER(p), t, "roundtrip turns");
            }
        }
    }
}

TEST(test_run_pct_derivation) {
    int sleep = 45, walk = 30;
    int run = 100 - sleep - walk;
    ASSERT_EQ(run, 25, "run derived correctly");

    sleep = 80; walk = 20;
    run = 100 - sleep - walk;
    ASSERT_EQ(run, 0, "run=0 when sleep+walk=100");
}

/* ── Tests: HourRecord struct size ───────────────────────────────── */

TEST(test_record_size) {
    ASSERT_EQ(sizeof(struct HourRecord), (size_t)HOUR_RECORD_SIZE,
              "HourRecord is exactly 7 bytes");
}

TEST(test_record_layout) {
    struct HourRecord rec = { 2026, 3, 15, 14, PACK_HOUR(60, 25, 1) };
    uint8_t *raw = (uint8_t *)&rec;

    /* year is little-endian uint16_t */
    uint16_t year = (uint16_t)(raw[0] | (raw[1] << 8));
    ASSERT_EQ(year, 2026, "year offset correct");
    ASSERT_EQ(raw[2], 3, "month offset correct");
    ASSERT_EQ(raw[3], 15, "day offset correct");
    ASSERT_EQ(raw[4], 14, "hour offset correct");
}

/* ── Tests: Calendar / leap year ─────────────────────────────────── */

TEST(test_leap_years) {
    ASSERT(is_leap_year(2024), "2024 is leap");
    ASSERT(is_leap_year(2000), "2000 is leap");
    ASSERT(!is_leap_year(2023), "2023 is not leap");
    ASSERT(!is_leap_year(1900), "1900 is not leap");
    ASSERT(!is_leap_year(2100), "2100 is not leap");
}

TEST(test_days_in_month) {
    ASSERT_EQ(days_in_month(2026, 1), 31, "Jan=31");
    ASSERT_EQ(days_in_month(2026, 2), 28, "Feb non-leap=28");
    ASSERT_EQ(days_in_month(2024, 2), 29, "Feb leap=29");
    ASSERT_EQ(days_in_month(2026, 4), 30, "Apr=30");
    ASSERT_EQ(days_in_month(2026, 12), 31, "Dec=31");
}

TEST(test_days_in_month_boundary) {
    ASSERT_EQ(days_in_month(2026, 0), 31, "month=0 fallback");
    ASSERT_EQ(days_in_month(2026, 13), 31, "month=13 fallback");
}

/* ── Tests: Activity classification thresholds ───────────────────── */

TEST(test_threshold_order) {
    ASSERT(TH_WALK < TH_RUN, "walk < run threshold");
}

TEST(test_classify_logic) {
    float motion;

    motion = 0.1f;
    ASSERT(motion <= TH_WALK, "0.1g = sleep/idle");

    motion = 0.5f;
    ASSERT(motion > TH_WALK && motion <= TH_RUN, "0.5g = walk");

    motion = 1.5f;
    ASSERT(motion > TH_RUN, "1.5g = run");

    motion = 0.3f;
    ASSERT(!(motion > TH_WALK), "exactly 0.3g is NOT walk (needs > not >=)");

    motion = 1.2f;
    ASSERT(!(motion > TH_RUN), "exactly 1.2g is NOT run (needs > not >=)");
}

/* ── Tests: End marker detection ─────────────────────────────────── */

TEST(test_end_marker) {
    struct HourRecord end = { 0, 0, 0, 0, 0 };
    ASSERT_EQ(end.year, 0, "end marker year=0");
    ASSERT_EQ(end.packed, 0, "end marker packed=0");
}

/* ── Protocol contract tests ─────────────────────────────────────
 *
 * These vectors MUST match test/protocol/hour_record_vectors.json.
 * The Dart app tests validate the same bytes from the parse direction.
 * If the struct layout or packing changes, BOTH sides must be updated.
 * ─────────────────────────────────────────────────────────────────── */

static void assert_bytes_eq(const uint8_t *actual, const uint8_t *expected,
                            size_t len, const char *name) {
    for (size_t i = 0; i < len; i++) {
        if (actual[i] != expected[i]) {
            printf("  FAIL: %s byte[%zu] = 0x%02X, expected 0x%02X\n",
                   name, i, actual[i], expected[i]);
            tests_run++;
            tests_failed++;
            return;
        }
    }
    tests_run++;
    tests_passed++;
}

TEST(test_protocol_typical_hour) {
    struct HourRecord rec = {
        .year = 2026, .month = 3, .day = 15, .hour = 14,
        .packed = PACK_HOUR(60, 25, 2)
    };
    uint8_t expected[] = { 0xea, 0x07, 0x03, 0x0f, 0x0e, 0x66, 0x78 };
    assert_bytes_eq((uint8_t *)&rec, expected, HOUR_RECORD_SIZE,
                    "typical_hour bytes");
}

TEST(test_protocol_end_marker) {
    struct HourRecord rec = { 0, 0, 0, 0, 0 };
    uint8_t expected[] = { 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 };
    assert_bytes_eq((uint8_t *)&rec, expected, HOUR_RECORD_SIZE,
                    "end_marker bytes");
}

TEST(test_protocol_max_sleep) {
    struct HourRecord rec = {
        .year = 2026, .month = 12, .day = 31, .hour = 23,
        .packed = PACK_HOUR(100, 0, 0)
    };
    uint8_t expected[] = { 0xea, 0x07, 0x0c, 0x1f, 0x17, 0x00, 0xc8 };
    assert_bytes_eq((uint8_t *)&rec, expected, HOUR_RECORD_SIZE,
                    "max_sleep bytes");
}

TEST(test_protocol_active_with_turns) {
    struct HourRecord rec = {
        .year = 2026, .month = 6, .day = 1, .hour = 8,
        .packed = PACK_HOUR(10, 30, 3)
    };
    uint8_t expected[] = { 0xea, 0x07, 0x06, 0x01, 0x08, 0x7b, 0x14 };
    assert_bytes_eq((uint8_t *)&rec, expected, HOUR_RECORD_SIZE,
                    "active_with_turns bytes");
}

/* ── Tests: EMA gravity filter ───────────────────────────────────── */

TEST(test_ema_convergence) {
    float alpha = 0.08f;
    float avg = 1.0f;
    float target = 1.0f;

    for (int i = 0; i < 200; i++) {
        avg = avg * (1.0f - alpha) + target * alpha;
    }
    ASSERT_NEAR(avg, 1.0f, 0.001f, "EMA converges to 1g at rest");

    avg = 0.5f;
    for (int i = 0; i < 500; i++) {
        avg = avg * (1.0f - alpha) + target * alpha;
    }
    ASSERT_NEAR(avg, 1.0f, 0.001f, "EMA recovers from bad initial value");
}

/* ── Main ────────────────────────────────────────────────────────── */

int main(void) {
    printf("\n=== PET-TRACKER-ROM Native Tests ===\n\n");

    printf("[Packing]\n");
    RUN(test_pack_zeros);
    RUN(test_pack_typical);
    RUN(test_pack_max_values);
    RUN(test_pack_turnover_clamp);
    RUN(test_pack_roundtrip_all);
    RUN(test_run_pct_derivation);

    printf("\n[Record layout]\n");
    RUN(test_record_size);
    RUN(test_record_layout);

    printf("\n[Calendar]\n");
    RUN(test_leap_years);
    RUN(test_days_in_month);
    RUN(test_days_in_month_boundary);

    printf("\n[Classification]\n");
    RUN(test_threshold_order);
    RUN(test_classify_logic);

    printf("\n[Sync protocol]\n");
    RUN(test_end_marker);

    printf("\n[Protocol contract — must match hour_record_vectors.json]\n");
    RUN(test_protocol_typical_hour);
    RUN(test_protocol_end_marker);
    RUN(test_protocol_max_sleep);
    RUN(test_protocol_active_with_turns);

    printf("\n[Signal processing]\n");
    RUN(test_ema_convergence);

    printf("\n=== Results: %d passed, %d failed, %d total ===\n\n",
           tests_passed, tests_failed, tests_run);

    return tests_failed > 0 ? 1 : 0;
}
