#include "TabletMapper.h"
#include <math.h>
#include <string.h>

static double clamp_double(double v, double lo, double hi) {
    if (hi < lo) return lo;
    if (v < lo) return lo;
    if (v > hi) return hi;
    return v;
}

void TabletStateInit(TabletStateMachine *sm, double double_click_interval_sec) {
    if (!sm) return;
    memset(sm, 0, sizeof(*sm));
    sm->double_click_interval_sec = (double_click_interval_sec > 0.05) ? double_click_interval_sec : 0.5;
    sm->click_state = 1;
}

TabletPoint TabletMapToScreen(const TabletSpec *spec,
                              uint32_t raw_x,
                              uint32_t raw_y,
                              TabletRect display_rect,
                              TabletMapMode mode) {
    TabletPoint pt = { display_rect.x, display_rect.y };
    if (display_rect.width <= 0.0 || display_rect.height <= 0.0) {
        return pt;
    }

    double max_x = (spec && spec->max_x > 0) ? (double)spec->max_x : 15200.0;
    double max_y = (spec && spec->max_y > 0) ? (double)spec->max_y : 9500.0;

    double eff_max_x = max_x;
    double eff_max_y = max_y;
    double off_x = 0.0;
    double off_y = 0.0;

    if (mode == MAP_MODE_FORCE_PROPORTIONS) {
        double tab_aspect = max_x / max_y;
        double disp_aspect = display_rect.width / display_rect.height;
        if (tab_aspect > disp_aspect) {
            /* Tablet is wider than display: crop left/right symmetrically. */
            eff_max_x = max_y * disp_aspect;
            off_x = (max_x - eff_max_x) * 0.5;
        } else if (tab_aspect < disp_aspect) {
            /* Tablet is taller than display: crop top/bottom symmetrically. */
            eff_max_y = max_x / disp_aspect;
            off_y = (max_y - eff_max_y) * 0.5;
        }
    }

    double nx = ((double)raw_x - off_x) / eff_max_x;
    double ny = ((double)raw_y - off_y) / eff_max_y;
    nx = clamp_double(nx, 0.0, 1.0);
    ny = clamp_double(ny, 0.0, 1.0);

    double max_sx = display_rect.x + fmax(0.0, display_rect.width - 1.0);
    double max_sy = display_rect.y + fmax(0.0, display_rect.height - 1.0);

    pt.x = clamp_double(display_rect.x + nx * fmax(0.0, display_rect.width - 1.0),
                        display_rect.x, max_sx);
    pt.y = clamp_double(display_rect.y + ny * fmax(0.0, display_rect.height - 1.0),
                        display_rect.y, max_sy);
    return pt;
}

static void push_action(TabletAction *out, size_t *count, size_t max_actions, const TabletAction *a) {
    if (*count < max_actions) {
        out[*count] = *a;
        (*count)++;
    }
}

static void init_action(TabletStateMachine *sm, TabletAction *a, TabletActionType type, double x, double y) {
    memset(a, 0, sizeof(*a));
    a->type = type;
    a->x = x;
    a->y = y;
    if (sm->has_last_pos) {
        a->dx = x - sm->last_x;
        a->dy = y - sm->last_y;
    }
    a->raw_x = sm->last_raw_x;
    a->raw_y = sm->last_raw_y;
    /* Quartz pairs each mouse-up with its own mouse-down, even when
     * multiple pen buttons are held and released in a different order. */
    int32_t *number = NULL;
    switch (type) {
        case ACTION_LEFT_DOWN: case ACTION_LEFT_DRAG: case ACTION_LEFT_UP:
            number = &sm->left_number;
            break;
        case ACTION_RIGHT_DOWN: case ACTION_RIGHT_DRAG: case ACTION_RIGHT_UP:
            number = &sm->right_number;
            break;
        case ACTION_MIDDLE_DOWN: case ACTION_MIDDLE_DRAG: case ACTION_MIDDLE_UP:
            number = &sm->middle_number;
            break;
        default: break;
    }
    if (number) {
        if (type == ACTION_LEFT_DOWN || type == ACTION_RIGHT_DOWN || type == ACTION_MIDDLE_DOWN) {
            sm->event_number = sm->event_number == INT32_MAX ? 1 : sm->event_number + 1;
            *number = sm->event_number;
        }
        a->event_number = *number;
    }
    a->click_state = 1;
    a->pointer_type = sm->is_eraser ? 3 : 1;
}

static double calc_dist(double x1, double y1, double x2, double y2) {
    double dx = x1 - x2;
    double dy = y1 - y2;
    return sqrt(dx * dx + dy * dy);
}

size_t TabletStateReset(TabletStateMachine *sm,
                        TabletAction *out_actions,
                        size_t max_actions) {
    if (!sm || !out_actions || max_actions == 0) return 0;
    size_t count = 0;
    double x = sm->last_x;
    double y = sm->last_y;
    /* Preserve the pointer kind on release/leave events so proximity and
     * tablet-point fields stay consistent when the eraser leaves range. */
    bool was_eraser = sm->is_eraser;

    if (sm->middle_down) {
        TabletAction a;
        init_action(sm, &a, ACTION_MIDDLE_UP, x, y);
        a.click_state = 1;
        a.has_tablet_point = true;
        a.is_eraser = was_eraser;
        push_action(out_actions, &count, max_actions, &a);
        sm->middle_down = false;
    }
    if (sm->right_down) {
        TabletAction a;
        init_action(sm, &a, ACTION_RIGHT_UP, x, y);
        a.click_state = 1;
        a.has_tablet_point = true;
        a.is_eraser = was_eraser;
        push_action(out_actions, &count, max_actions, &a);
        sm->right_down = false;
    }
    if (sm->left_down) {
        TabletAction a;
        init_action(sm, &a, ACTION_LEFT_UP, x, y);
        a.click_state = sm->click_state;
        a.has_tablet_point = true;
        a.is_eraser = was_eraser;
        push_action(out_actions, &count, max_actions, &a);
        sm->left_down = false;
    }
    if (sm->in_proximity) {
        TabletAction a;
        init_action(sm, &a, ACTION_PROXIMITY_LEAVE, x, y);
        a.enter_proximity = false;
        a.is_eraser = was_eraser;
        push_action(out_actions, &count, max_actions, &a);
        sm->in_proximity = false;
    }
    sm->has_last_pos = false;
    sm->is_eraser = false;
    sm->click_state = 1;
    /* A reset ends the click sequence; otherwise the next tap after unplug,
     * sleep or pen-flip could be misclassified as a double click. */
    sm->first_down_time_sec = 0.0;
    sm->first_down_x = 0.0;
    sm->first_down_y = 0.0;
    return count;
}

size_t TabletStateProcess(TabletStateMachine *sm,
                          const TabletSpec *spec,
                          const TabletPacket *pkt,
                          TabletRect display_rect,
                          TabletMapMode mode,
                          double now_sec,
                          TabletAction *out_actions,
                          size_t max_actions) {
    if (!sm || !pkt || !pkt->valid || !out_actions || max_actions == 0) return 0;

    if (!pkt->in_proximity) {
        if (sm->in_proximity || sm->left_down || sm->right_down || sm->middle_down) {
            return TabletStateReset(sm, out_actions, max_actions);
        }
        return 0;
    }

    size_t count = 0;
    TabletPoint pt = TabletMapToScreen(spec, pkt->raw_x, pkt->raw_y, display_rect, mode);
    double max_p = (spec && spec->max_pressure > 0) ? (double)spec->max_pressure : 2047.0;
    double norm_p = clamp_double((double)pkt->raw_pressure / max_p, 0.0, 1.0);
    uint32_t btn_mask = (pkt->tip_down ? 1u : 0u) |
                        (pkt->button_lower ? 2u : 0u) |
                        (pkt->button_upper ? 4u : 0u);

    /* Proximity enter transition (or eraser/tip flip) */
    if (!sm->in_proximity || sm->is_eraser != pkt->is_eraser) {
        if (sm->in_proximity && sm->is_eraser != pkt->is_eraser) {
            /* Release any buttons before switching pointer type. */
            count += TabletStateReset(sm, out_actions + count, max_actions - count);
        }
        sm->in_proximity = true;
        sm->is_eraser = pkt->is_eraser;
        sm->last_x = pt.x;
        sm->last_y = pt.y;
        sm->has_last_pos = true;

        TabletAction enter;
        init_action(sm, &enter, ACTION_PROXIMITY_ENTER, pt.x, pt.y);
        enter.enter_proximity = true;
        enter.is_eraser = pkt->is_eraser;
        enter.pointer_type = pkt->is_eraser ? 3 : 1;
        enter.raw_x = (int32_t)pkt->raw_x;
        enter.raw_y = (int32_t)pkt->raw_y;
        push_action(out_actions, &count, max_actions, &enter);
    }

    bool want_left = pkt->tip_down;
    bool want_right = pkt->button_lower;
    bool want_middle = pkt->button_upper;

    /* Helper macro to fill common tablet fields onto emitted mouse actions. */
#define FILL_TABLET_FIELDS(act, pval) do { \
    (act).pressure = (pval); \
    (act).raw_x = (int32_t)pkt->raw_x; \
    (act).raw_y = (int32_t)pkt->raw_y; \
    (act).raw_pressure = (int32_t)pkt->raw_pressure; \
    (act).tilt_x = pkt->tilt_x; \
    (act).tilt_y = pkt->tilt_y; \
    (act).buttons_mask = btn_mask; \
    (act).is_eraser = pkt->is_eraser; \
    (act).pointer_type = pkt->is_eraser ? 3 : 1; \
    (act).has_tablet_point = true; \
} while (0)

    /* A stroke that returns to its origin is still a drag, not a tap. */
    if (sm->left_down && sm->first_down_time_sec > 0 &&
        calc_dist(pt.x, pt.y, sm->first_down_x, sm->first_down_y) > TABLET_DBLCLICK_TOLERANCE_PX) {
        sm->first_down_time_sec = 0;
    }

    /* Handle button releases first so transitions never overlap awkwardly. */
    bool state_changed = false;

    if (sm->middle_down && !want_middle) {
        TabletAction a;
        init_action(sm, &a, ACTION_MIDDLE_UP, pt.x, pt.y);
        FILL_TABLET_FIELDS(a, 0.0);
        push_action(out_actions, &count, max_actions, &a);
        sm->middle_down = false;
        state_changed = true;
    }
    if (sm->right_down && !want_right) {
        TabletAction a;
        init_action(sm, &a, ACTION_RIGHT_UP, pt.x, pt.y);
        FILL_TABLET_FIELDS(a, 0.0);
        push_action(out_actions, &count, max_actions, &a);
        sm->right_down = false;
        state_changed = true;
    }
    if (sm->left_down && !want_left) {
        TabletAction a;
        init_action(sm, &a, ACTION_LEFT_UP, pt.x, pt.y);
        a.click_state = sm->click_state;
        FILL_TABLET_FIELDS(a, 0.0);
        push_action(out_actions, &count, max_actions, &a);
        sm->left_down = false;
        state_changed = true;
    }

    /* Handle button presses. */
    if (!sm->left_down && want_left) {
        double dt = now_sec - sm->first_down_time_sec;
        double dist = calc_dist(pt.x, pt.y, sm->first_down_x, sm->first_down_y);
        if (sm->first_down_time_sec > 0.0 &&
            dt >= 0.0 &&
            dt <= sm->double_click_interval_sec &&
            dist <= TABLET_DBLCLICK_TOLERANCE_PX) {
            sm->click_state++;
        } else {
            sm->click_state = 1;
            sm->first_down_x = pt.x;
            sm->first_down_y = pt.y;
            sm->first_down_time_sec = now_sec;
        }
        TabletAction a;
        init_action(sm, &a, ACTION_LEFT_DOWN, pt.x, pt.y);
        a.click_state = sm->click_state;
        FILL_TABLET_FIELDS(a, norm_p);
        push_action(out_actions, &count, max_actions, &a);
        sm->left_down = true;
        state_changed = true;
    }
    if (!sm->right_down && want_right) {
        TabletAction a;
        init_action(sm, &a, ACTION_RIGHT_DOWN, pt.x, pt.y);
        a.click_state = 1;
        FILL_TABLET_FIELDS(a, norm_p);
        push_action(out_actions, &count, max_actions, &a);
        sm->right_down = true;
        state_changed = true;
    }
    if (!sm->middle_down && want_middle) {
        TabletAction a;
        init_action(sm, &a, ACTION_MIDDLE_DOWN, pt.x, pt.y);
        a.click_state = 1;
        FILL_TABLET_FIELDS(a, norm_p);
        push_action(out_actions, &count, max_actions, &a);
        sm->middle_down = true;
        state_changed = true;
    }

    /* Emit continuous move or drag events (always emit drag while tip is down so pressure updates flow). */
    if (!state_changed) {
        TabletActionType move_type = ACTION_MOUSE_MOVE;
        double emit_p = 0.0;
        if (sm->left_down) {
            move_type = ACTION_LEFT_DRAG;
            emit_p = norm_p;
        } else if (sm->right_down) {
            move_type = ACTION_RIGHT_DRAG;
            emit_p = norm_p;
        } else if (sm->middle_down) {
            move_type = ACTION_MIDDLE_DRAG;
            emit_p = norm_p;
        }
        TabletAction a;
        init_action(sm, &a, move_type, pt.x, pt.y);
        a.click_state = sm->left_down ? sm->click_state : 1;
        FILL_TABLET_FIELDS(a, emit_p);
        push_action(out_actions, &count, max_actions, &a);
    }

#undef FILL_TABLET_FIELDS

    sm->last_raw_x = (int32_t)pkt->raw_x;
    sm->last_raw_y = (int32_t)pkt->raw_y;
    sm->last_x = pt.x;
    sm->last_y = pt.y;
    sm->has_last_pos = true;
    return count;
}
