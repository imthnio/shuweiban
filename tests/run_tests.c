#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>
#include "TabletModels.h"
#include "TabletMapper.h"

static int g_tests_run = 0;

static void check_near(double a, double b, double eps, const char *label) {
    if (fabs(a - b) > eps) {
        fprintf(stderr, "FAIL [%s]: expected %.4f, got %.4f\n", label, b, a);
        assert(0);
    }
}

static void test_ctl472_packets(void) {
    const TabletSpec *spec = TabletFindSpec(0x037A);
    assert(spec != NULL);
    assert(strcmp(spec->model_name, "CTL-472") == 0);
    assert(spec->protocol == PROTO_CCT);
    assert(spec->max_x == 15200 && spec->max_y == 9500 && spec->max_pressure == 2047);

    /* Hover packet: status=0xE0 (inRange|prox|inBounds), x=7600 (0x1DB0), y=4750 (0x128E), p=0 */
    uint8_t hover[10] = { 0x02, 0xE0, 0xB0, 0x1D, 0x8E, 0x12, 0x00, 0x00, 0x0A, 0x00 };
    TabletPacket pkt;
    assert(TabletDecodePacket(spec, hover, sizeof(hover), &pkt));
    assert(pkt.valid && pkt.in_proximity && !pkt.tip_down && !pkt.button_lower && !pkt.button_upper && !pkt.is_eraser);
    assert(pkt.raw_x == 7600 && pkt.raw_y == 4750 && pkt.raw_pressure == 0 && pkt.height == 10);

    /* Pressure packet (CTL-472 uses pressure for tip contact even if bit 0 is 0!) */
    uint8_t draw[10] = { 0x02, 0xC0, 0x00, 0x10, 0x00, 0x08, 0x00, 0x04, 0x00, 0x00 }; /* p=1024 */
    assert(TabletDecodePacket(spec, draw, sizeof(draw), &pkt));
    assert(pkt.in_proximity && pkt.tip_down && pkt.raw_pressure == 1024 && pkt.raw_x == 0x1000 && pkt.raw_y == 0x0800);

    /* Max pressure 2047 + lower barrel button + upper barrel button + eraser */
    uint8_t full[10] = { 0x02, 0xCE, 0x60, 0x3B, 0x1C, 0x25, 0xFF, 0x07, 0x00, 0x00 };
    assert(TabletDecodePacket(spec, full, sizeof(full), &pkt));
    assert(pkt.in_proximity && pkt.tip_down && pkt.button_lower && pkt.button_upper && pkt.is_eraser);
    assert(pkt.raw_x == 15200 && pkt.raw_y == 9500 && pkt.raw_pressure == 2047);

    /* Out of proximity: status=0x80 and status=0x00 */
    uint8_t out1[10] = { 0x02, 0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 };
    assert(TabletDecodePacket(spec, out1, sizeof(out1), &pkt));
    assert(pkt.valid && !pkt.in_proximity && !pkt.tip_down);

    uint8_t out2[10] = { 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 };
    assert(TabletDecodePacket(spec, out2, sizeof(out2), &pkt));
    assert(pkt.valid && !pkt.in_proximity);

    /* Ignored report IDs: 0xC0, 0x14, 0x03, 0x63 */
    uint8_t ignored_ids[] = { 0xC0, 0x14, 0x03, 0x63, 0x00, 0x0C, 0x13 };
    for (size_t i = 0; i < sizeof(ignored_ids); i++) {
        uint8_t buf[10] = { ignored_ids[i], 0xE0, 1, 2, 3, 4, 5, 6, 7, 8 };
        assert(!TabletDecodePacket(spec, buf, sizeof(buf), &pkt));
    }

    /* Truncated packet rejected */
    uint8_t short_pkt[5] = { 0x02, 0xE0, 1, 2, 3 };
    assert(!TabletDecodePacket(spec, short_pkt, sizeof(short_pkt), &pkt));

    g_tests_run++;
}

static void test_gd16_gd20_ud_packets(void) {
    /* GD16 (PTH-660 0x0357) */
    const TabletSpec *gd16 = TabletFindSpec(0x0357);
    assert(gd16 && gd16->protocol == PROTO_GD16);
    uint8_t r16[17] = {
        0x10, 0x63,                   /* inProx (0x60) | tip (0x01) | lower (0x02) */
        0x34, 0x12, 0x00,             /* x = 0x1234 */
        0x78, 0x56, 0x00,             /* y = 0x5678 */
        0x00, 0x10,                   /* p = 4096 */
        (uint8_t)(-20), 35,           /* tiltX = -20, tiltY = 35 */
        0, 0, 0, 0, 5
    };
    TabletPacket pkt;
    assert(TabletDecodePacket(gd16, r16, sizeof(r16), &pkt));
    assert(pkt.in_proximity && pkt.tip_down && pkt.button_lower && !pkt.button_upper);
    assert(pkt.raw_x == 0x1234 && pkt.raw_y == 0x5678 && pkt.raw_pressure == 4096);
    assert(pkt.tilt_x == -20 && pkt.tilt_y == 35 && pkt.height == 5);

    /* GD16 out-of-range (0x40 only, missing 0x20) */
    r16[1] = 0x40;
    assert(TabletDecodePacket(gd16, r16, sizeof(r16), &pkt));
    assert(pkt.valid && !pkt.in_proximity);

    /* GD20 (PTK-670 0x03F7) */
    const TabletSpec *gd20 = TabletFindSpec(0x03F7);
    assert(gd20 && gd20->protocol == PROTO_GD20);
    uint8_t r20[16] = {
        0x10, 0x61, 0x00,
        0x01, 0x02, 0x00,             /* x = 0x0201 */
        0x03, 0x04, 0x00,             /* y = 0x0403 */
        0xFF, 0x1F,                   /* p = 8191 */
        0xE2, 0xFF,                   /* tiltX = -30 */
        0x1E, 0x00,                   /* tiltY = 30 */
        7
    };
    assert(TabletDecodePacket(gd20, r20, sizeof(r20), &pkt));
    assert(pkt.in_proximity && pkt.tip_down && pkt.raw_x == 0x0201 && pkt.raw_y == 0x0403);
    assert(pkt.raw_pressure == 8191 && pkt.tilt_x == -30 && pkt.tilt_y == 30 && pkt.height == 7);

    /* Touch-only sub-PIDs flagged */
    const TabletSpec *touch = TabletFindSpec(0x03B3);
    assert(touch && touch->is_touch_only);

    /* UD-LE (DTU-1141B 0x0359) */
    const TabletSpec *ud_le = TabletFindSpec(0x0359);
    assert(ud_le && ud_le->protocol == PROTO_UD_LE);
    uint8_t rud[12] = { 0x02, 0x00, 0x80, 0x22, 0x10, 0x20, 0x30, 0x10, 0, 0, 0, 0 };
    assert(TabletDecodePacket(ud_le, rud, sizeof(rud), &pkt));
    assert(pkt.in_proximity && pkt.tip_down && pkt.raw_x == 0x2010 && pkt.raw_y == 0x1030 && pkt.raw_pressure == 0x0280);

    g_tests_run++;
}

static void test_coordinate_mapping(void) {
    const TabletSpec *spec = TabletFindSpec(0x037A); /* 15200 x 9500 (16:10) */

    /* 16:10 full screen */
    TabletRect d16_10 = { 0.0, 0.0, 1440.0, 900.0 };
    TabletPoint p0 = TabletMapToScreen(spec, 0, 0, d16_10, MAP_MODE_FULL);
    check_near(p0.x, 0.0, 1e-6, "origin x");
    check_near(p0.y, 0.0, 1e-6, "origin y");

    TabletPoint p1 = TabletMapToScreen(spec, 15200, 9500, d16_10, MAP_MODE_FULL);
    check_near(p1.x, 1439.0, 1e-6, "max clamped x");
    check_near(p1.y, 899.0, 1e-6, "max clamped y");

    /* Out-of-range raw coordinates clamp cleanly */
    TabletPoint pOver = TabletMapToScreen(spec, 20000, 15000, d16_10, MAP_MODE_FULL);
    check_near(pOver.x, 1439.0, 1e-6, "over x");
    check_near(pOver.y, 899.0, 1e-6, "over y");

    /* Multi-monitor negative origin */
    TabletRect neg = { -1920.0, -200.0, 1920.0, 1080.0 };
    TabletPoint pn0 = TabletMapToScreen(spec, 0, 0, neg, MAP_MODE_FULL);
    TabletPoint pn1 = TabletMapToScreen(spec, 15200, 9500, neg, MAP_MODE_FULL);
    check_near(pn0.x, -1920.0, 1e-6, "neg origin x");
    check_near(pn0.y, -200.0, 1e-6, "neg origin y");
    check_near(pn1.x, -1.0, 1e-6, "neg max x");
    check_near(pn1.y, 879.0, 1e-6, "neg max y");

    /* Aspect-ratio preserving on 16:9 display (1920x1080):
     * 16:10 tablet is taller than 16:9, so center Y maps to center, edges crop symmetrically. */
    TabletRect d16_9 = { 0.0, 0.0, 1920.0, 1080.0 };
    TabletPoint pc = TabletMapToScreen(spec, 7600, 4750, d16_9, MAP_MODE_FORCE_PROPORTIONS);
    check_near(pc.x, 959.5, 0.5, "prop center x");
    check_near(pc.y, 539.5, 0.5, "prop center y");

    g_tests_run++;
}

static void test_state_machine(void) {
    const TabletSpec *spec = TabletFindSpec(0x037A);
    TabletRect disp = { 0.0, 0.0, 1000.0, 1000.0 };
    TabletStateMachine sm;
    TabletStateInit(&sm, 0.5);
    TabletAction acts[TABLET_MAX_ACTIONS];

    /* 1. Enter proximity hover */
    TabletPacket p = { .valid = true, .in_proximity = true, .raw_x = 7600, .raw_y = 4750, .raw_pressure = 0 };
    size_t n = TabletStateProcess(&sm, spec, &p, disp, MAP_MODE_FULL, 10.0, acts, TABLET_MAX_ACTIONS);
    assert(n == 2);
    assert(acts[0].type == ACTION_PROXIMITY_ENTER && acts[0].enter_proximity);
    assert(acts[1].type == ACTION_MOUSE_MOVE && acts[1].has_tablet_point);

    /* 2. First click down + up */
    p.tip_down = true; p.raw_pressure = 500;
    n = TabletStateProcess(&sm, spec, &p, disp, MAP_MODE_FULL, 10.05, acts, TABLET_MAX_ACTIONS);
    assert(n == 1 && acts[0].type == ACTION_LEFT_DOWN && acts[0].click_state == 1);
    check_near(acts[0].pressure, 500.0 / 2047.0, 1e-4, "click pressure");

    /* Drag with updated pressure */
    p.raw_x = 7620; p.raw_pressure = 1500;
    n = TabletStateProcess(&sm, spec, &p, disp, MAP_MODE_FULL, 10.06, acts, TABLET_MAX_ACTIONS);
    assert(n == 1 && acts[0].type == ACTION_LEFT_DRAG && acts[0].has_tablet_point);
    check_near(acts[0].pressure, 1500.0 / 2047.0, 1e-4, "drag pressure");

    p.tip_down = false; p.raw_pressure = 0;
    n = TabletStateProcess(&sm, spec, &p, disp, MAP_MODE_FULL, 10.10, acts, TABLET_MAX_ACTIONS);
    assert(n == 1 && acts[0].type == ACTION_LEFT_UP && acts[0].click_state == 1);

    /* 3. Double click within 15 px and 0.5 s */
    p.raw_x = 7600 + 100; /* ~6.5 px on 1000px wide screen */
    p.tip_down = true; p.raw_pressure = 600;
    n = TabletStateProcess(&sm, spec, &p, disp, MAP_MODE_FULL, 10.25, acts, TABLET_MAX_ACTIONS);
    assert(n == 1 && acts[0].type == ACTION_LEFT_DOWN && acts[0].click_state == 2);

    p.tip_down = false; p.raw_pressure = 0;
    n = TabletStateProcess(&sm, spec, &p, disp, MAP_MODE_FULL, 10.30, acts, TABLET_MAX_ACTIONS);
    assert(n == 1 && acts[0].type == ACTION_LEFT_UP && acts[0].click_state == 2);

    /* 4. Triple click within tolerance */
    p.tip_down = true; p.raw_pressure = 600;
    n = TabletStateProcess(&sm, spec, &p, disp, MAP_MODE_FULL, 10.45, acts, TABLET_MAX_ACTIONS);
    assert(n == 1 && acts[0].type == ACTION_LEFT_DOWN && acts[0].click_state == 3);

    p.tip_down = false; p.raw_pressure = 0;
    n = TabletStateProcess(&sm, spec, &p, disp, MAP_MODE_FULL, 10.46, acts, TABLET_MAX_ACTIONS);
    assert(n == 1 && acts[0].type == ACTION_LEFT_UP);

    /* 5. Click far away (> 15 px) resets click_state to 1 */
    p.raw_x = 12000;
    p.tip_down = true; p.raw_pressure = 400;
    n = TabletStateProcess(&sm, spec, &p, disp, MAP_MODE_FULL, 10.50, acts, TABLET_MAX_ACTIONS);
    assert(n == 1 && acts[0].type == ACTION_LEFT_DOWN && acts[0].click_state == 1);

    /* 6. Unplug / proximity exit while left, right, middle held down MUST release all before leave! */
    p.button_lower = true; p.button_upper = true;
    n = TabletStateProcess(&sm, spec, &p, disp, MAP_MODE_FULL, 10.55, acts, TABLET_MAX_ACTIONS);
    assert(n == 2 && acts[0].type == ACTION_RIGHT_DOWN && acts[1].type == ACTION_MIDDLE_DOWN);

    TabletPacket leave = { .valid = true, .in_proximity = false };
    n = TabletStateProcess(&sm, spec, &leave, disp, MAP_MODE_FULL, 10.60, acts, TABLET_MAX_ACTIONS);
    assert(n == 4);
    assert(acts[0].type == ACTION_MIDDLE_UP);
    assert(acts[1].type == ACTION_RIGHT_UP);
    assert(acts[2].type == ACTION_LEFT_UP);
    assert(acts[3].type == ACTION_PROXIMITY_LEAVE && !acts[3].enter_proximity);
    assert(!sm.in_proximity && !sm.left_down && !sm.right_down && !sm.middle_down);

    g_tests_run++;
}

static void test_fallback_specs(void) {
    TabletPacket pkt;

    /* Unknown GD20-style device: 16-byte report 0x10 (was mis-guessed as GD16). */
    TabletSpec fb20 = TabletMakeFallbackSpec(0x9999, "Unknown", 16, 37400, 21000, 8191);
    assert(fb20.protocol == PROTO_UNKNOWN && fb20.has_tilt);
    uint8_t r20[16] = {
        0x10, 0x61, 0x00,
        0x01, 0x02, 0x00,
        0x03, 0x04, 0x00,
        0xFF, 0x1F,
        0xE2, 0xFF,
        0x1E, 0x00,
        7
    };
    assert(TabletDecodePacket(&fb20, r20, sizeof(r20), &pkt));
    assert(pkt.in_proximity && pkt.raw_x == 0x0201 && pkt.raw_y == 0x0403);
    assert(pkt.raw_pressure == 8191 && pkt.tilt_x == -30 && pkt.tilt_y == 30);

    /* Unknown GD16-style device: 17-byte report 0x10. */
    TabletSpec fb16 = TabletMakeFallbackSpec(0x9998, "Unknown", 17, 15200, 9500, 8191);
    uint8_t r16[17] = {
        0x10, 0x63,
        0x34, 0x12, 0x00,
        0x78, 0x56, 0x00,
        0x00, 0x10,
        (uint8_t)(-20), 35,
        0, 0, 0, 0, 5
    };
    assert(TabletDecodePacket(&fb16, r16, sizeof(r16), &pkt));
    assert(pkt.raw_x == 0x1234 && pkt.raw_y == 0x5678 && pkt.raw_pressure == 4096);
    assert(pkt.tilt_x == -20 && pkt.tilt_y == 35);

    /* Unknown CCT-style device: 10-byte report 0x02. */
    TabletSpec fbc = TabletMakeFallbackSpec(0x9997, "Unknown", 10, 15200, 9500, 2047);
    uint8_t rc[10] = { 0x02, 0xE0, 0xB0, 0x1D, 0x8E, 0x12, 0x00, 0x00, 0x0A, 0x00 };
    assert(TabletDecodePacket(&fbc, rc, sizeof(rc), &pkt));
    assert(pkt.in_proximity && pkt.raw_x == 7600 && pkt.raw_y == 4750 && pkt.raw_pressure == 0);

    g_tests_run++;
}

static void test_reset_state(void) {
    const TabletSpec *spec = TabletFindSpec(0x037A);
    TabletRect disp = { 0.0, 0.0, 1000.0, 1000.0 };
    TabletStateMachine sm;
    TabletStateInit(&sm, 0.5);
    TabletAction acts[TABLET_MAX_ACTIONS];

    /* Hover with eraser, then reset: UP/LEAVE must keep eraser pointer type. */
    TabletPacket p = { .valid = true, .in_proximity = true, .raw_x = 7600, .raw_y = 4750,
                       .raw_pressure = 0, .is_eraser = true };
    size_t n = TabletStateProcess(&sm, spec, &p, disp, MAP_MODE_FULL, 10.0, acts, TABLET_MAX_ACTIONS);
    assert(n >= 1 && acts[0].type == ACTION_PROXIMITY_ENTER && acts[0].is_eraser);

    p.tip_down = true; p.raw_pressure = 800;
    n = TabletStateProcess(&sm, spec, &p, disp, MAP_MODE_FULL, 10.05, acts, TABLET_MAX_ACTIONS);
    assert(n == 1 && acts[0].type == ACTION_LEFT_DOWN && acts[0].is_eraser);

    n = TabletStateReset(&sm, acts, TABLET_MAX_ACTIONS);
    assert(n == 2);
    assert(acts[0].type == ACTION_LEFT_UP && acts[0].is_eraser && acts[0].pointer_type == 3);
    assert(acts[1].type == ACTION_PROXIMITY_LEAVE && acts[1].is_eraser && acts[1].pointer_type == 3);
    assert(sm.first_down_time_sec == 0.0 && sm.click_state == 1);

    /* A tap right after reset must be click_state 1, not a double click. */
    TabletPacket tap = { .valid = true, .in_proximity = true, .raw_x = 7600, .raw_y = 4750,
                         .raw_pressure = 500, .tip_down = true };
    n = TabletStateProcess(&sm, spec, &tap, disp, MAP_MODE_FULL, 10.10, acts, TABLET_MAX_ACTIONS);
    assert(n >= 1);
    size_t downIdx = 0;
    while (downIdx < n && acts[downIdx].type != ACTION_LEFT_DOWN) downIdx++;
    assert(downIdx < n && acts[downIdx].click_state == 1);

    g_tests_run++;
}

static void test_pressure_and_tools(void) {
    TabletPacket p;
    for (size_t i = 0; i < TabletSpecCount(); ++i) {
        const TabletSpec *s = TabletSpecAt(i);
        if (s->protocol != PROTO_CCT && s->protocol != PROTO_GD16) continue;
        bool cct = s->protocol == PROTO_CCT;
        uint8_t r[17] = { cct ? 2 : 0x10, 0xe0 };
        size_t offset = cct ? 6 : 8;
        uint32_t prev = 0;
        for (unsigned v = 0; v <= s->max_pressure + 2; ++v) {
            r[offset] = v;
            r[offset + 1] = v >> 8;
            assert(TabletDecodePacket(s, r, sizeof r, &p));
            assert(p.raw_pressure >= prev && p.raw_pressure <= s->max_pressure);
            prev = p.raw_pressure;
        }
    }
    uint8_t pen[17] = { 0x10, 0x70, 0x58, 0x02, 0, 1, 1, 0, 0x80, 1 };
    assert(TabletDecodePacket(TabletFindSpec(0x0357), pen, sizeof pen, &p) && p.is_eraser);
    pen[1] = 0x60;
    assert(TabletDecodePacket(TabletFindSpec(0x03A6), pen, sizeof pen, &p));
    assert(p.raw_x == 600 && p.raw_y == 257 && p.raw_pressure == 384);
    /* Pressure high bits alone must never engage side buttons or flip tools. */
    uint8_t ud[] = { 2, 0x2f, 0xff, 1, 2, 3, 4, 0, 0, 0, 0 };
    assert(TabletDecodePacket(TabletFindSpec(0x03A6), ud, sizeof ud, &p));
    assert(p.raw_pressure == 4095 && !p.button_lower && !p.button_upper && !p.is_eraser);
    uint8_t le[] = { 2, 0, 0xff, 0x27, 1, 2, 3, 4, 0, 0 };
    assert(TabletDecodePacket(TabletFindSpec(0x0382), le, sizeof le, &p));
    assert(p.raw_pressure == 2047 && !p.button_lower && !p.button_upper);
    g_tests_run++;
}

static void test_button_pairing(void) {
    TabletStateMachine sm;
    TabletStateInit(&sm, 0.5);
    const TabletSpec *s = TabletFindSpec(0x037A);
    TabletPacket p = { .valid=true, .in_proximity=true, .tip_down=true,
        .raw_x=7000, .raw_y=3200, .raw_pressure=500 };
    TabletRect d = { 0, 0, 1920, 1080 };
    TabletAction a[TABLET_MAX_ACTIONS];
    assert(TabletStateProcess(&sm, s, &p, d, 0, 1, a, TABLET_MAX_ACTIONS) == 2);
    int left = a[1].event_number;
    p.raw_x += 2000;
    assert(TabletStateProcess(&sm, s, &p, d, 0, 1.01, a, TABLET_MAX_ACTIONS) == 1);
    assert(a[0].type == ACTION_LEFT_DRAG && a[0].event_number == left);
    p.raw_x -= 2000;
    p.tip_down = false;
    TabletStateProcess(&sm, s, &p, d, 0, 1.02, a, TABLET_MAX_ACTIONS);
    assert(a[0].type == ACTION_LEFT_UP && a[0].event_number == left);
    p.tip_down = p.button_lower = p.button_upper = true;
    assert(TabletStateProcess(&sm, s, &p, d, 0, 1.1, a, TABLET_MAX_ACTIONS) == 3);
    assert(a[0].click_state == 1 && a[0].event_number != left);
    int ids[] = {a[0].event_number, a[1].event_number, a[2].event_number};
    assert(ids[0] != ids[1] && ids[1] != ids[2]);
    assert(TabletStateReset(&sm, a, TABLET_MAX_ACTIONS) == 4);
    for (int i = 0; i < 3; ++i) {
        assert(a[i].event_number == ids[2-i]);
        assert(a[i].raw_x == 7000 && a[i].raw_y == 3200 && a[i].pressure == 0);
    }
    g_tests_run++;
}

static void test_movink_reports(void) {
    const TabletSpec *s = TabletFindSpec(0x03F0);
    TabletPacket p;
    uint8_t extended[20] = {0x1e, 1, 0x63, 0x80, 0x12, 0, 0x40, 0x10, 0,
                            0x20, 0x03, 0xe2, 0xff, 30, 0, 0, 0, 0, 0, 7};
    for (size_t i = 0; i < sizeof extended; i++)
        assert(!TabletDecodePacket(s, extended, i, &p));
    assert(TabletDecodePacket(s, extended, sizeof extended, &p));
    assert(p.in_proximity && p.tip_down && p.is_eraser && p.button_lower && !p.button_upper);
    assert(p.raw_x == 0x1280 && p.raw_y == 0x1040 && p.raw_pressure == 800);
    assert(p.tilt_x == -30 && p.tilt_y == 30 && p.height == 7);
    uint8_t compact[14] = {0x1f, 1, 0x44, 1, 2, 3, 4, 0, 0, 10, 0, 20, 0, 4};
    for (size_t i = 0; i < sizeof compact; i++)
        assert(!TabletDecodePacket(s, compact, i, &p));
    assert(TabletDecodePacket(s, compact, sizeof compact, &p));
    assert(p.in_proximity && !p.tip_down && !p.is_eraser && p.button_upper);
    assert(p.raw_x == 513 && p.raw_y == 1027 && p.height == 4);
    compact[2] = 0;
    assert(TabletDecodePacket(s, compact, sizeof compact, &p) && !p.in_proximity);
    compact[1] = 2;
    assert(!TabletDecodePacket(s, compact, sizeof compact, &p));
    g_tests_run++;
}

int main(void) {
    test_movink_reports();
    test_pressure_and_tools();
    test_button_pairing();
    test_ctl472_packets();
    test_gd16_gd20_ud_packets();
    test_coordinate_mapping();
    test_state_machine();
    test_fallback_specs();
    test_reset_state();
    printf("All %d unit test suites passed (%zu hardware models registered).\n",
           g_tests_run, TabletSpecCount());
    return 0;
}
