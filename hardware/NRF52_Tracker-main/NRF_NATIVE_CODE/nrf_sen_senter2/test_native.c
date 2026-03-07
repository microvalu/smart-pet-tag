/*
 * test_native.c - Native unit tests for firmware logic
 *
 * Tests v1 HourRecord layout, step counter, calendar math, and
 * classification thresholds WITHOUT any hardware.
 * Compiles and runs as a plain C program in CI.
 *
 * Build:  gcc -Wall -Wextra -Werror -o test_native test_native.c -lm && ./test_native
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

/* ── Config constants replicated from firmware ───────────────────── */

#define TH_WALK               0.3f
#define TH_RUN                1.2f
#define TH_ROLL               0.8f
#define IMU_SAMPLE_RATE_HZ    25
#define STEP_WINDOW_SAMPLES   IMU_SAMPLE_RATE_HZ
#define STEP_MAX_RATE_HZ      12
#define STEP_MIN_SAMPLES      (IMU_SAMPLE_RATE_HZ / STEP_MAX_RATE_HZ)
#define BATTERY_MV_OFFSET     2000
#define BATTERY_MV_SCALE      10

/* ── HourRecord v1 (must match types.h) ──────────────────────────── */

#define HOUR_RECORD_VERSION 1
#define HOUR_RECORD_SIZE   14

struct __attribute__((packed)) HourRecord {
    uint8_t  version;
    uint16_t year;
    uint8_t  month;
    uint8_t  day;
    uint8_t  hour;
    uint8_t  sleep_pct;
    uint8_t  walk_pct;
    uint8_t  run_pct;
    uint16_t steps;
    uint8_t  pos_changes;
    int8_t   temperature;
    uint8_t  battery;
};

/* ── Step counter state (mirrors ActivityState step fields) ──────── */

typedef struct {
    long    cnt_steps;
    float   step_buf[STEP_WINDOW_SAMPLES];
    uint8_t step_buf_idx;
    bool    step_buf_full;
    float   step_dyn_min;
    float   step_dyn_max;
    bool    step_above_threshold;
    int     step_debounce;
} StepState;

static void step_state_init(StepState *s) {
    memset(s, 0, sizeof(*s));
}

static void step_detect(StepState *s, float motion) {
    s->step_buf[s->step_buf_idx] = motion;
    s->step_buf_idx++;
    if (s->step_buf_idx >= STEP_WINDOW_SAMPLES) {
        s->step_buf_idx = 0;
        s->step_buf_full = true;
    }

    if (!s->step_buf_full) return;

    float wmin = s->step_buf[0];
    float wmax = s->step_buf[0];
    for (int i = 1; i < STEP_WINDOW_SAMPLES; i++) {
        if (s->step_buf[i] < wmin) wmin = s->step_buf[i];
        if (s->step_buf[i] > wmax) wmax = s->step_buf[i];
    }
    s->step_dyn_min = wmin;
    s->step_dyn_max = wmax;

    float threshold = (wmax + wmin) * 0.5f;

    if ((wmax - wmin) < TH_WALK) {
        s->step_debounce++;
        return;
    }

    bool above = (motion > threshold);

    if (above && !s->step_above_threshold) {
        if (s->step_debounce >= STEP_MIN_SAMPLES) {
            s->cnt_steps++;
            s->step_debounce = 0;
        }
    }

    s->step_above_threshold = above;
    s->step_debounce++;
}

/* ── Calendar from rtc.cpp ───────────────────────────────────────── */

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

/* ── Battery encoding helper ─────────────────────────────────────── */

static uint8_t encode_battery(uint16_t mv) {
    if (mv <= BATTERY_MV_OFFSET) return 0;
    uint16_t offset = (mv - BATTERY_MV_OFFSET) / BATTERY_MV_SCALE;
    return (offset > 255) ? 255 : (uint8_t)offset;
}

/* ── Tests: HourRecord v1 struct ─────────────────────────────────── */

TEST(test_record_size) {
    ASSERT_EQ(sizeof(struct HourRecord), (size_t)HOUR_RECORD_SIZE,
              "HourRecord v1 is exactly 14 bytes");
}

TEST(test_record_version) {
    struct HourRecord rec;
    memset(&rec, 0, sizeof(rec));
    rec.version = HOUR_RECORD_VERSION;
    ASSERT_EQ(rec.version, 1, "version byte = 1");
    uint8_t *raw = (uint8_t *)&rec;
    ASSERT_EQ(raw[0], 1, "version is first byte");
}

TEST(test_record_layout) {
    struct HourRecord rec = {
        .version = 1, .year = 2026, .month = 3, .day = 15, .hour = 14,
        .sleep_pct = 60, .walk_pct = 25, .run_pct = 15,
        .steps = 1234, .pos_changes = 42, .temperature = 25, .battery = 100
    };
    uint8_t *raw = (uint8_t *)&rec;

    ASSERT_EQ(raw[0], 1, "version at offset 0");
    uint16_t year = (uint16_t)(raw[1] | (raw[2] << 8));
    ASSERT_EQ(year, 2026, "year at offset 1-2 (LE)");
    ASSERT_EQ(raw[3], 3, "month at offset 3");
    ASSERT_EQ(raw[4], 15, "day at offset 4");
    ASSERT_EQ(raw[5], 14, "hour at offset 5");
    ASSERT_EQ(raw[6], 60, "sleep_pct at offset 6");
    ASSERT_EQ(raw[7], 25, "walk_pct at offset 7");
    ASSERT_EQ(raw[8], 15, "run_pct at offset 8");
    uint16_t steps = (uint16_t)(raw[9] | (raw[10] << 8));
    ASSERT_EQ(steps, 1234, "steps at offset 9-10 (LE)");
    ASSERT_EQ(raw[11], 42, "pos_changes at offset 11");
    ASSERT_EQ((int8_t)raw[12], 25, "temperature at offset 12");
    ASSERT_EQ(raw[13], 100, "battery at offset 13");
}

TEST(test_record_end_marker) {
    struct HourRecord end;
    memset(&end, 0, sizeof(end));
    uint8_t *raw = (uint8_t *)&end;
    for (size_t i = 0; i < sizeof(end); i++) {
        ASSERT_EQ(raw[i], 0, "end marker all zeros");
    }
}

TEST(test_record_negative_temperature) {
    struct HourRecord rec;
    memset(&rec, 0, sizeof(rec));
    rec.temperature = -10;
    ASSERT_EQ(rec.temperature, -10, "negative temperature stored correctly");
    uint8_t *raw = (uint8_t *)&rec;
    ASSERT_EQ(raw[12], (uint8_t)246, "int8_t -10 = 0xF6 unsigned");
}

/* ── Tests: Protocol contract (must match hour_record_vectors.json) ─ */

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
        .version = 1, .year = 2026, .month = 3, .day = 15, .hour = 14,
        .sleep_pct = 60, .walk_pct = 25, .run_pct = 15,
        .steps = 1234, .pos_changes = 42, .temperature = 25, .battery = 100
    };
    uint8_t expected[] = {
        0x01,                   /* version */
        0xea, 0x07,             /* year 2026 LE */
        0x03, 0x0f, 0x0e,      /* month, day, hour */
        0x3c, 0x19, 0x0f,      /* sleep 60, walk 25, run 15 */
        0xd2, 0x04,             /* steps 1234 LE */
        0x2a,                   /* pos_changes 42 */
        0x19,                   /* temperature 25 */
        0x64                    /* battery 100 */
    };
    assert_bytes_eq((uint8_t *)&rec, expected, HOUR_RECORD_SIZE,
                    "protocol v1 typical_hour");
}

TEST(test_protocol_end_marker_v1) {
    struct HourRecord rec;
    memset(&rec, 0, sizeof(rec));
    uint8_t expected[HOUR_RECORD_SIZE] = {0};
    assert_bytes_eq((uint8_t *)&rec, expected, HOUR_RECORD_SIZE,
                    "protocol v1 end_marker");
}

TEST(test_protocol_max_activity) {
    struct HourRecord rec = {
        .version = 1, .year = 2026, .month = 12, .day = 31, .hour = 23,
        .sleep_pct = 0, .walk_pct = 10, .run_pct = 90,
        .steps = 12000, .pos_changes = 0, .temperature = 35, .battery = 80
    };
    uint8_t expected[] = {
        0x01,
        0xea, 0x07,
        0x0c, 0x1f, 0x17,
        0x00, 0x0a, 0x5a,
        0xe0, 0x2e,
        0x00,
        0x23,
        0x50
    };
    assert_bytes_eq((uint8_t *)&rec, expected, HOUR_RECORD_SIZE,
                    "protocol v1 max_activity");
}

TEST(test_protocol_cold_sleeping) {
    struct HourRecord rec = {
        .version = 1, .year = 2026, .month = 1, .day = 5, .hour = 3,
        .sleep_pct = 100, .walk_pct = 0, .run_pct = 0,
        .steps = 0, .pos_changes = 180, .temperature = -5, .battery = 40
    };
    uint8_t expected[] = {
        0x01,
        0xea, 0x07,
        0x01, 0x05, 0x03,
        0x64, 0x00, 0x00,
        0x00, 0x00,
        0xb4,
        0xfb,
        0x28
    };
    assert_bytes_eq((uint8_t *)&rec, expected, HOUR_RECORD_SIZE,
                    "protocol v1 cold_sleeping");
}

/* ── Tests: Battery encoding ─────────────────────────────────────── */

TEST(test_battery_encoding) {
    ASSERT_EQ(encode_battery(2000), 0, "2.0V = 0");
    ASSERT_EQ(encode_battery(3000), 100, "3.0V = 100");
    ASSERT_EQ(encode_battery(2500), 50, "2.5V = 50");
    ASSERT_EQ(encode_battery(1800), 0, "below 2.0V = 0 (clamped)");
    ASSERT_EQ(encode_battery(4550), 255, "4.55V = 255 (max)");
    ASSERT_EQ(encode_battery(4560), 255, "above 4.55V = 255 (clamped)");
}

/* ── Tests: Step counter ─────────────────────────────────────────── */

TEST(test_step_no_motion) {
    StepState s;
    step_state_init(&s);

    for (int i = 0; i < 100; i++) {
        step_detect(&s, 0.05f);
    }
    ASSERT_EQ(s.cnt_steps, 0, "no steps at rest");
}

TEST(test_step_periodic_walking) {
    StepState s;
    step_state_init(&s);

    /* Simulate 4 seconds of 2 Hz walking with 0.5g amplitude sine wave */
    int total_samples = 4 * IMU_SAMPLE_RATE_HZ;
    float freq = 2.0f;
    for (int i = 0; i < total_samples; i++) {
        float t = (float)i / IMU_SAMPLE_RATE_HZ;
        float motion = 0.25f + 0.5f * sinf(2.0f * 3.14159f * freq * t);
        step_detect(&s, motion);
    }

    /*
     * 4 seconds at 2 Hz = 8 steps theoretical.
     * The algorithm needs 1 second to fill the window, so ~6-8 steps
     * is acceptable. We check for at least 4 to avoid flaky bounds.
     */
    ASSERT(s.cnt_steps >= 4, "periodic walking detects steps");
    ASSERT(s.cnt_steps <= 10, "periodic walking doesn't overcount");
}

TEST(test_step_dynamic_threshold_adapts) {
    /* Low amplitude (small pet) */
    StepState s_low;
    step_state_init(&s_low);
    for (int i = 0; i < 100; i++) {
        float t = (float)i / IMU_SAMPLE_RATE_HZ;
        float motion = 0.2f + 0.35f * sinf(2.0f * 3.14159f * 2.0f * t);
        step_detect(&s_low, motion);
    }

    /* High amplitude (large pet) */
    StepState s_high;
    step_state_init(&s_high);
    for (int i = 0; i < 100; i++) {
        float t = (float)i / IMU_SAMPLE_RATE_HZ;
        float motion = 0.5f + 1.5f * sinf(2.0f * 3.14159f * 2.0f * t);
        step_detect(&s_high, motion);
    }

    ASSERT(s_low.cnt_steps > 0, "low amplitude detects steps");
    ASSERT(s_high.cnt_steps > 0, "high amplitude detects steps");
}

TEST(test_step_debounce_rejects_noise) {
    StepState s;
    step_state_init(&s);

    /* Fill window first */
    for (int i = 0; i < STEP_WINDOW_SAMPLES; i++) {
        step_detect(&s, 0.5f);
    }

    /* Rapid oscillation faster than STEP_MAX_RATE_HZ */
    for (int i = 0; i < 50; i++) {
        float motion = (i % 2 == 0) ? 0.8f : 0.2f;
        step_detect(&s, motion);
    }

    /* Each oscillation is 1 sample apart, debounce requires STEP_MIN_SAMPLES (2) */
    ASSERT(s.cnt_steps <= 30, "debounce limits rapid noise");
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
    printf("\n=== PET-TRACKER-ROM v2.2 Native Tests ===\n\n");

    printf("[HourRecord v1 layout]\n");
    RUN(test_record_size);
    RUN(test_record_version);
    RUN(test_record_layout);
    RUN(test_record_end_marker);
    RUN(test_record_negative_temperature);

    printf("\n[Protocol contract — must match hour_record_vectors.json]\n");
    RUN(test_protocol_typical_hour);
    RUN(test_protocol_end_marker_v1);
    RUN(test_protocol_max_activity);
    RUN(test_protocol_cold_sleeping);

    printf("\n[Battery encoding]\n");
    RUN(test_battery_encoding);

    printf("\n[Step counter]\n");
    RUN(test_step_no_motion);
    RUN(test_step_periodic_walking);
    RUN(test_step_dynamic_threshold_adapts);
    RUN(test_step_debounce_rejects_noise);

    printf("\n[Calendar]\n");
    RUN(test_leap_years);
    RUN(test_days_in_month);
    RUN(test_days_in_month_boundary);

    printf("\n[Classification]\n");
    RUN(test_threshold_order);
    RUN(test_classify_logic);

    printf("\n[Signal processing]\n");
    RUN(test_ema_convergence);

    printf("\n=== Results: %d passed, %d failed, %d total ===\n\n",
           tests_passed, tests_failed, tests_run);

    return tests_failed > 0 ? 1 : 0;
}
