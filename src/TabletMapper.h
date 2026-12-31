#ifndef TABLET_MAPPER_H
#define TABLET_MAPPER_H

#include "TabletModels.h"
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
    MAP_MODE_FULL = 0,         /* Stretch full tablet area to full target display */
    MAP_MODE_FORCE_PROPORTIONS /* Keep tablet aspect ratio, centered on target display */
} TabletMapMode;

typedef struct {
    double x;
    double y;
    double width;
    double height;
} TabletRect;

typedef struct {
    double x;
    double y;
} TabletPoint;

typedef enum {
    ACTION_NONE = 0,
    ACTION_PROXIMITY_ENTER,
    ACTION_PROXIMITY_LEAVE,
    ACTION_MOUSE_MOVE,
    ACTION_LEFT_DOWN,
    ACTION_LEFT_DRAG,
    ACTION_LEFT_UP,
    ACTION_RIGHT_DOWN,
    ACTION_RIGHT_DRAG,
    ACTION_RIGHT_UP,
    ACTION_MIDDLE_DOWN,
    ACTION_MIDDLE_DRAG,
    ACTION_MIDDLE_UP
} TabletActionType;

typedef struct {
    TabletActionType type;
    double x;
    double y;
    double dx;
    double dy;
    double pressure;           /* Normalized 0.0 .. 1.0 */
    int32_t raw_x;
    int32_t raw_y;
    int32_t raw_pressure;
    int32_t tilt_x;
    int32_t tilt_y;
    uint32_t click_state;      /* 1, 2, 3, ... */
    int32_t event_number;
    uint32_t buttons_mask;     /* bit0=tip, bit1=lower, bit2=upper */
    bool is_eraser;
    uint8_t pointer_type;      /* 1=pen, 3=eraser */
    bool has_tablet_point;     /* True when tablet point fields should attach */
    bool enter_proximity;      /* Used by ACTION_PROXIMITY_ENTER/LEAVE */
} TabletAction;

#define TABLET_MAX_ACTIONS 12
#define TABLET_DBLCLICK_TOLERANCE_PX 15.0  /* Matches IOManager 0x402e000000000000 */

typedef struct {
    bool in_proximity;
    bool left_down;
    bool right_down;
    bool middle_down;
    bool is_eraser;
    bool has_last_pos;
    double last_x;
    double last_y;
    double first_down_x;
    double first_down_y;
    double first_down_time_sec;
    uint32_t click_state;
    int32_t event_number;
    int32_t left_number, right_number, middle_number;
    int32_t last_raw_x, last_raw_y;
    double double_click_interval_sec;
} TabletStateMachine;

void TabletStateInit(TabletStateMachine *sm, double double_click_interval_sec);

/* Map raw tablet coordinates (0..max_x, 0..max_y) onto display_rect.
 * Always clamps output strictly inside [origin, origin + size - 1.0].
 */
TabletPoint TabletMapToScreen(const TabletSpec *spec,
                              uint32_t raw_x,
                              uint32_t raw_y,
                              TabletRect display_rect,
                              TabletMapMode mode);

/* Feed one decoded packet + timestamp (monotonic seconds) into the state machine.
 * Returns number of actions written to out_actions (0..max_actions).
 */
size_t TabletStateProcess(TabletStateMachine *sm,
                          const TabletSpec *spec,
                          const TabletPacket *pkt,
                          TabletRect display_rect,
                          TabletMapMode mode,
                          double now_sec,
                          TabletAction *out_actions,
                          size_t max_actions);

/* Force release of any held mouse buttons and leave proximity (on unplug/sleep/exit). */
size_t TabletStateReset(TabletStateMachine *sm,
                        TabletAction *out_actions,
                        size_t max_actions);

#ifdef __cplusplus
}
#endif

#endif /* TABLET_MAPPER_H */
