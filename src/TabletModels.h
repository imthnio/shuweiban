#ifndef TABLET_MODELS_H
#define TABLET_MODELS_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define TABLET_VENDOR_ID 0x056A

typedef enum {
    PROTO_UNKNOWN = 0,
    PROTO_CCT,   /* Classic 10-byte pen report (e.g. CTL-472/672, Bamboo/Intuos) */
    PROTO_GD16,  /* 24-bit X/Y, 16-bit pressure, 8-bit tilt (report 0x10) */
    PROTO_GD20,  /* 24-bit X/Y at +3/+6, 16-bit pressure at +9, 16-bit tilt at +11 */
    PROTO_UD,    /* Pen display UD format (LE or BE 16-bit X/Y) */
    PROTO_UD_LE  /* Pen display UD variant with LE coords (DTU/DTH1152/DTK2451) */
} TabletProtocol;

typedef struct {
    uint16_t product_id;
    const char *model_name;   /* Generic model code only, no vendor name */
    TabletProtocol protocol;
    uint32_t max_x;
    uint32_t max_y;
    uint32_t max_pressure;
    uint16_t lpi;
    bool has_tilt;
    bool is_touch_only;
} TabletSpec;

typedef struct {
    bool valid;               /* True if this report is a pen state packet */
    bool in_proximity;        /* True when stylus is in active sensing range */
    bool out_of_bounds;       /* True if hardware signals out-of-bounds */
    bool tip_down;            /* Tip contact */
    bool button_lower;        /* Lower barrel button (right-click) */
    bool button_upper;        /* Upper barrel button (middle-click) */
    bool is_eraser;           /* Eraser end active */
    uint32_t raw_x;
    uint32_t raw_y;
    uint32_t raw_pressure;
    int32_t tilt_x;           /* Range approximately -64..64 */
    int32_t tilt_y;
    uint8_t height;           /* Hover distance (0..255) */
} TabletPacket;

/* Look up a known tablet spec by USB Product ID. Returns NULL if unknown. */
const TabletSpec *TabletFindSpec(uint16_t product_id);

/* Return total number of entries in the built-in hardware table. */
size_t TabletSpecCount(void);

/* Access entry by index (for tests/diagnostics). */
const TabletSpec *TabletSpecAt(size_t index);

/* Construct a fallback TabletSpec for an unrecognized 0x056A PID. */
TabletSpec TabletMakeFallbackSpec(uint16_t product_id,
                                  const char *product_name,
                                  uint32_t max_input_report_size,
                                  uint32_t desc_max_x,
                                  uint32_t desc_max_y,
                                  uint32_t desc_max_pressure);

/* Decode a raw HID input report into a normalized TabletPacket.
 * Returns true if the report was a recognized pen packet and populated *out.
 * Returns false if the report should be ignored (status/heartbeat/serial/etc.).
 */
bool TabletDecodePacket(const TabletSpec *spec,
                        const uint8_t *report,
                        size_t len,
                        TabletPacket *out);

/* Return a human-readable protocol name (no vendor branding). */
const char *TabletProtocolName(TabletProtocol proto);

#ifdef __cplusplus
}
#endif

#endif /* TABLET_MODELS_H */
