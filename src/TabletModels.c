#include "TabletModels.h"
#include <string.h>

/* Built-in table extracted from hardware descriptor records for VID 0x056A.
 * Model labels contain only neutral model codes (no vendor branding).
 */
static const TabletSpec kTabletSpecs[] = {
    /* CTL-472 / CTL-672 (PROTO_CCT) */
    { 0x037A, "CTL-472",    PROTO_CCT,   15200,  9500, 2047, 2540, false, false },
    { 0x037B, "CTL-672",    PROTO_CCT,   21600, 13500, 2047, 2540, false, false },

    /* Classic consumer pen tablets (PROTO_CCT) */
    { 0x0300, "CTL-471",    PROTO_CCT,   15200,  9500, 1023, 2540, false, false },
    { 0x0301, "CTL-671",    PROTO_CCT,   21600, 13500, 1023, 2540, false, false },
    { 0x0302, "CTH-480",    PROTO_CCT,   15200,  9500, 1023, 2540, false, false },
    { 0x0303, "CTH-680",    PROTO_CCT,   21600, 13500, 1023, 2540, false, false },
    { 0x030E, "CTL-480",    PROTO_CCT,   15200,  9500, 1023, 2540, false, false },
    { 0x033B, "CTL-490",    PROTO_CCT,   15200,  9500, 2047, 2540, false, false },
    { 0x033C, "CTH-490",    PROTO_CCT,   15200,  9500, 2047, 2540, false, false },
    { 0x033D, "CTL-690",    PROTO_CCT,   21600, 13500, 2047, 2540, false, false },
    { 0x033E, "CTH-690",    PROTO_CCT,   21600, 13500, 2047, 2540, false, false },
    { 0x00D1, "CTL-460",    PROTO_CCT,   14720,  9200, 1023, 2540, false, false },
    { 0x00D2, "CTH-461",    PROTO_CCT,   14720,  9200, 1023, 2540, false, false },
    { 0x00D3, "CTH-661",    PROTO_CCT,   21648, 13530, 1023, 2540, false, false },
    { 0x00D4, "CTH-460",    PROTO_CCT,   14720,  9200, 1023, 2540, false, false },
    { 0x00DD, "CTL-470",    PROTO_CCT,   14720,  9200, 1023, 2540, false, false },
    { 0x00DE, "CTH-470",    PROTO_CCT,   14720,  9200, 1023, 2540, false, false },
    { 0x00DF, "CTH-670",    PROTO_CCT,   21648, 13530, 1023, 2540, false, false },

    /* GD16 generation pen tablets & displays (report 0x10) */
    { 0x0374, "CTL-4100",   PROTO_GD16,  15200,  9500, 4095, 2540, false, false },
    { 0x0375, "CTL-6100",   PROTO_GD16,  21600, 13500, 4095, 2540, false, false },
    { 0x0376, "CTL-4100WL", PROTO_GD16,  15200,  9500, 4095, 2540, false, false },
    { 0x0377, "CTL-4100WL", PROTO_GD16,  15200,  9500, 4095, 2540, false, false },
    { 0x03C5, "CTL-4100WL", PROTO_GD16,  15200,  9500, 4095, 2540, false, false },
    { 0x03C6, "CTL-4100WL", PROTO_GD16,  15200,  9500, 4095, 2540, false, false },
    { 0x0378, "CTL-6100WL", PROTO_GD16,  21600, 13500, 4095, 2540, false, false },
    { 0x0379, "CTL-6100WL", PROTO_GD16,  21600, 13500, 4095, 2540, false, false },
    { 0x03C7, "CTL-6100WL", PROTO_GD16,  21600, 13500, 4095, 2540, false, false },
    { 0x03C8, "CTL-6100WL", PROTO_GD16,  21600, 13500, 4095, 2540, false, false },

    { 0x0392, "PTH-460",    PROTO_GD16,  31920, 19950, 8191, 5080, true,  false },
    { 0x0393, "PTH-460",    PROTO_GD16,  31920, 19950, 8191, 5080, true,  false },
    { 0x03DC, "PTH-460",    PROTO_GD16,  31920, 19950, 8191, 5080, true,  false },
    { 0x03DD, "PTH-460",    PROTO_GD16,  31920, 19950, 8191, 5080, true,  false },
    { 0x0357, "PTH-660",    PROTO_GD16,  44800, 29600, 8191, 5080, true,  false },
    { 0x0360, "PTH-660",    PROTO_GD16,  44800, 29600, 8191, 5080, true,  false },
    { 0x0358, "PTH-860",    PROTO_GD16,  62200, 43200, 8191, 5080, true,  false },
    { 0x0361, "PTH-860",    PROTO_GD16,  62200, 43200, 8191, 5080, true,  false },

    { 0x0390, "DTK-1660",   PROTO_GD16,  69632, 39518, 8191, 5080, true,  false },
    { 0x03AE, "DTK-1660",   PROTO_GD16,  69632, 39518, 8191, 5080, true,  false },
    { 0x0396, "DTK-1660E",  PROTO_GD16,  69632, 39518, 8191, 5080, true,  false },
    { 0x03B0, "DTK-1660E",  PROTO_GD16,  69632, 39518, 8191, 5080, true,  false },
    { 0x0391, "DTK-2260",   PROTO_GD16,  96012, 54358, 8191, 5080, true,  false },
    { 0x037C, "DTK-2420",   PROTO_GD16, 105286, 59574, 8191, 5080, true,  false },
    { 0x03B2, "DTH-167",    PROTO_GD16,  69644, 39524, 8191, 5080, true,  false },
    { 0x0351, "DTH-2420",   PROTO_GD16, 105286, 59574, 8191, 5080, true,  false },
    { 0x0352, "DTH-3220",   PROTO_GD16, 140384, 79316, 8191, 5080, true,  false },
    { 0x0398, "DTH-W1321",  PROTO_GD16,  59552, 33848, 8191, 5080, true,  false },

    /* GD20 generation pen tablets & displays */
    { 0x03F5, "PTK-470",    PROTO_GD20,  37400, 21000, 8191, 5080, true,  false },
    { 0x03F6, "PTK-470",    PROTO_GD20,  37400, 21000, 8191, 5080, true,  false },
    { 0x042D, "PTK-471",    PROTO_GD20,  37400, 21000, 8191, 5080, true,  false },
    { 0x03F7, "PTK-670",    PROTO_GD20,  52600, 29600, 8191, 5080, true,  false },
    { 0x03F8, "PTK-670",    PROTO_GD20,  52600, 29600, 8191, 5080, true,  false },
    { 0x042E, "PTK-671",    PROTO_GD20,  52600, 29600, 8191, 5080, true,  false },
    { 0x03F9, "PTK-870",    PROTO_GD20,  69800, 39000, 8191, 5080, true,  false },
    { 0x03FA, "PTK-870",    PROTO_GD20,  69800, 39000, 8191, 5080, true,  false },
    { 0x042F, "PTK-871",    PROTO_GD20,  69800, 39000, 8191, 5080, true,  false },
    { 0x0401, "PTK-870K",   PROTO_GD20,  69800, 39000, 8191, 5080, true,  false },
    { 0x03C0, "DTH-271",    PROTO_GD20, 120032, 67868, 8191, 5080, true,  false },
    { 0x03D0, "DTH-227",    PROTO_GD20,  96013, 54357, 8191, 5080, true,  false },
    { 0x03C4, "DTH-172",    PROTO_GD20,  77178, 43762, 8191, 5080, true,  false },
    { 0x03F0, "DTH-135",    PROTO_GD20,  59552, 33848, 8191, 5080, true,  false },
    { 0x03E6, "DTK-168",    PROTO_GD20,  69736, 43884, 8191, 5080, true,  false },
    { 0x03EE, "DTK-168E",   PROTO_GD20,  69736, 43884, 8191, 5080, true,  false },
    { 0x03E7, "DTK-246",    PROTO_GD20, 106170, 60070, 8191, 5080, true,  false },
    { 0x03EF, "DTK-246E",   PROTO_GD20, 106170, 60070, 8191, 5080, true,  false },
    { 0x03FD, "DTH-246",    PROTO_GD20, 106170, 60070, 8191, 5080, true,  false },
    { 0x03FF, "DTH-246E",   PROTO_GD20, 106170, 60070, 8191, 5080, true,  false },

    /* UD pen displays (standard BE format) */
    { 0x03A6, "DTC-133",    PROTO_UD,    29434, 16556, 4095, 2540, true,  false },
    { 0x03BD, "DTC-133",    PROTO_UD,    29376, 16524, 4095, 2540, true,  false },
    { 0x03CB, "DTH-134",    PROTO_UD,    29376, 16524, 4095, 2540, true,  false },
    { 0x03EC, "DTH-134",    PROTO_UD,    29376, 16524, 4095, 2540, true,  false },
    { 0x03CE, "DTC-121",    PROTO_UD,    25632, 14418, 4095, 2540, true,  false },
    { 0x03ED, "DTC-121",    PROTO_UD,    25632, 14418, 4095, 2540, true,  false },
    { 0x040F, "DTC-141",    PROTO_UD,    30931, 17399, 4095, 2540, true,  false },
    { 0x0423, "DTH-142",    PROTO_UD,    30931, 17399, 4095, 2540, true,  false },
    { 0x0428, "DTH-142E",   PROTO_UD,    30931, 17399, 4095, 2540, true,  false },

    /* UD pen displays (LE coordinate variant) */
    { 0x0359, "DTU-1141B",  PROTO_UD_LE, 22320, 12555, 1023, 2540, false, false },
    { 0x0382, "DTK-2451",   PROTO_UD_LE, 53104, 30046, 2047, 2540, false, false },
    { 0x037D, "DTH-2452",   PROTO_UD_LE, 53104, 30046, 2047, 2540, false, false },
    { 0x035A, "DTH-1152",   PROTO_UD_LE, 22320, 12555, 1023, 2540, false, false },
    { 0x039F, "DTU-1031AX", PROTO_UD_LE, 22672, 12928,  511, 2540, false, false },

    /* Touch-only sub-PIDs explicitly skipped so pen interface is never confused */
    { 0x037E, "DTH-2452-T", PROTO_UNKNOWN, 0, 0, 0, 0, false, true },
    { 0x0368, "DTH-1152-T", PROTO_UNKNOWN, 0, 0, 0, 0, false, true },
    { 0x03B3, "DTH-167-T",  PROTO_UNKNOWN, 0, 0, 0, 0, false, true },
    { 0x0355, "DTH-2420-T", PROTO_UNKNOWN, 0, 0, 0, 0, false, true },
    { 0x0356, "DTH-3220-T", PROTO_UNKNOWN, 0, 0, 0, 0, false, true },
    { 0x039A, "DTH-W1321-T",PROTO_UNKNOWN, 0, 0, 0, 0, false, true },
};

static const size_t kTabletSpecCount = sizeof(kTabletSpecs) / sizeof(kTabletSpecs[0]);

const TabletSpec *TabletFindSpec(uint16_t product_id) {
    for (size_t i = 0; i < kTabletSpecCount; i++) {
        if (kTabletSpecs[i].product_id == product_id) {
            return &kTabletSpecs[i];
        }
    }
    return NULL;
}

size_t TabletSpecCount(void) {
    return kTabletSpecCount;
}

const TabletSpec *TabletSpecAt(size_t index) {
    if (index >= kTabletSpecCount) return NULL;
    return &kTabletSpecs[index];
}

TabletSpec TabletMakeFallbackSpec(uint16_t product_id,
                                  const char *product_name,
                                  uint32_t max_input_report_size,
                                  uint32_t desc_max_x,
                                  uint32_t desc_max_y,
                                  uint32_t desc_max_pressure) {
    TabletSpec spec;
    memset(&spec, 0, sizeof(spec));
    spec.product_id = product_id;
    spec.model_name = (product_name && product_name[0] != '\0') ? product_name : "通用数位板";
    /* Report size alone cannot reliably separate GD16 (17-byte reports) from
     * GD20 (15-16 byte reports), so let TabletDecodePacket auto-detect the
     * layout from the report ID and length instead of guessing here. */
    spec.protocol = PROTO_UNKNOWN;
    spec.has_tilt = (max_input_report_size > 12);
    spec.max_x = (desc_max_x > 100) ? desc_max_x : 15200;
    spec.max_y = (desc_max_y > 100) ? desc_max_y : 9500;
    spec.max_pressure = (desc_max_pressure > 63) ? desc_max_pressure : 2047;
    spec.lpi = 2540;
    spec.is_touch_only = false;
    return spec;
}

static bool decode_cct(const TabletSpec *spec, const uint8_t *r, size_t len, TabletPacket *out) {
    if (r[0] != 0x02) return false;
    if (len < 8) return false;

    uint8_t status = r[1];
    bool in_range = (status & 0x80) != 0;
    bool prox_bit = (status & 0x40) != 0;
    bool in_bounds = (status & 0x20) != 0;

    out->valid = true;
    out->in_proximity = (in_range && prox_bit);
    out->out_of_bounds = (in_range && prox_bit && !in_bounds);

    if (!out->in_proximity) {
        /* Leaving proximity: clear buttons/pressure cleanly. */
        out->tip_down = false;
        out->button_lower = false;
        out->button_upper = false;
        out->is_eraser = false;
        out->raw_pressure = 0;
        return true;
    }

    uint32_t x = (uint32_t)r[2] | ((uint32_t)r[3] << 8);
    uint32_t y = (uint32_t)r[4] | ((uint32_t)r[5] << 8);
    uint32_t p = (uint32_t)r[6] | ((uint32_t)r[7] << 8);

    /* A single over-range sample must not change the pressure scale. */
    if (spec && spec->max_pressure > 0 && p > spec->max_pressure) {
        p = spec->max_pressure;
    }

    out->raw_x = x;
    out->raw_y = y;
    out->raw_pressure = p;
    /* Tip contact is determined by pressure on CTL-472/672 (CPressureButton)
     * or status bit 0 on older consumer tablets. */
    out->tip_down = (p > 0) || ((status & 0x01) != 0);
    out->button_lower = (status & 0x02) != 0;
    out->button_upper = (status & 0x04) != 0;
    out->is_eraser = (status & 0x08) != 0;
    out->tilt_x = 0;
    out->tilt_y = 0;
    out->height = (len >= 9) ? r[8] : 0;
    return true;
}

static bool decode_gd16(const TabletSpec *spec, const uint8_t *r, size_t len, TabletPacket *out) {
    if (r[0] != 0x10) return false;
    if (len < 10) return false;

    uint8_t status = r[1];
    out->valid = true;
    /* Verified in CGD16GraphicsTablet::ProcessCurrentTagList:
     * (status & 0x60) == 0x60 means active proximity. */
    out->in_proximity = ((status & 0x60) == 0x60);
    out->out_of_bounds = false;

    if (!out->in_proximity) {
        out->tip_down = false;
        out->button_lower = false;
        out->button_upper = false;
        out->is_eraser = false;
        out->raw_pressure = 0;
        return true;
    }

    uint32_t x = (uint32_t)r[2] | ((uint32_t)r[3] << 8) | ((uint32_t)r[4] << 16);
    uint32_t y = (uint32_t)r[5] | ((uint32_t)r[6] << 8) | ((uint32_t)r[7] << 16);
    uint32_t p = (uint32_t)r[8] | ((uint32_t)r[9] << 8);

    if (spec && spec->max_pressure > 0 && p > spec->max_pressure) {
        p = spec->max_pressure;
    }

    out->raw_x = x;
    out->raw_y = y;
    out->raw_pressure = p;
    out->tip_down = ((status & 0x01) != 0) || (p > 0);
    out->button_lower = (status & 0x02) != 0;
    out->button_upper = (status & 0x04) != 0;
    out->is_eraser = (status & 0x10) != 0;
    if (len >= 12 && (!spec || spec->has_tilt)) {
        out->tilt_x = (int8_t)r[10];
        out->tilt_y = (int8_t)r[11];
    } else {
        out->tilt_x = 0;
        out->tilt_y = 0;
    }
    out->height = (len >= 17) ? r[16] : 0;
    return true;
}

static bool decode_gd20(const TabletSpec *spec, const uint8_t *r, size_t len, TabletPacket *out) {
    /* Movink 13 uses a separate pen status byte and has both compact
     * and extended coordinate layouts. Other GD20 reports keep byte 1. */
    bool movink = spec && spec->product_id == 0x03F0 && (r[0] == 0x1e || r[0] == 0x1f);
    bool compact = movink && r[0] == 0x1f;
    if (movink) {
        if (compact ? (len < 14 || r[1] != 1) : len < 20) return false;
    } else if ((r[0] != 0x10 && r[0] != 0x02) || len < 15) {
        return false;
    }

    uint8_t status = r[movink ? 2 : 1];
    out->valid = true;
    out->in_proximity = movink ? (status & 0x40) != 0 : (status & 0x60) == 0x60;
    if (!out->in_proximity) return true;

    unsigned width = compact ? 2 : 3;
    const uint8_t *xy = r + 3;
    uint32_t x = xy[0] | ((uint32_t)xy[1] << 8);
    uint32_t y = xy[width] | ((uint32_t)xy[width + 1] << 8);
    if (!compact) {
        x |= (uint32_t)xy[2] << 16;
        y |= (uint32_t)xy[5] << 16;
    }
    const uint8_t *pen = xy + 2 * width;
    uint32_t p = pen[0] | ((uint32_t)pen[1] << 8);
    if (spec && spec->max_pressure && p > spec->max_pressure) p = spec->max_pressure;

    int16_t raw_tx = compact ? (int8_t)pen[2] : (int16_t)(pen[2] | (pen[3] << 8));
    int16_t raw_ty = compact ? (int8_t)pen[4] : (int16_t)(pen[4] | (pen[5] << 8));
    /* Normalize high-resolution tilt into standard -64..64 range when needed. */
    if (raw_tx > 64 || raw_tx < -64) raw_tx = (int16_t)(raw_tx / 100);
    if (raw_ty > 64 || raw_ty < -64) raw_ty = (int16_t)(raw_ty / 100);
    if (raw_tx > 64) raw_tx = 64;
    if (raw_tx < -64) raw_tx = -64;
    if (raw_ty > 64) raw_ty = 64;
    if (raw_ty < -64) raw_ty = -64;

    out->raw_x = x;
    out->raw_y = y;
    out->raw_pressure = p;
    out->tip_down = ((status & 0x01) != 0) || (p > 0);
    out->button_lower = (status & 0x02) != 0;
    out->button_upper = (status & 0x04) != 0;
    out->is_eraser = (status & (movink ? 0x20 : 0x08)) != 0;
    out->tilt_x = raw_tx;
    out->tilt_y = raw_ty;
    out->height = movink ? r[compact ? 13 : 19] : (len >= 16 ? r[15] : 0);
    return true;
}

static bool decode_ud(const TabletSpec *spec, const uint8_t *r, size_t len, TabletPacket *out, bool le_coords) {
    if (r[0] != 0x02) return false;
    if (len < 10) return false;

    /* Strip report ID 0x02 to match CUDGraphicsTablet::GetDecodedData indexing. */
    const uint8_t *p = r + 1;
    size_t plen = len - 1;

    out->valid = true;
    uint32_t x, y, press;
    uint8_t flags;

    if (le_coords) {
        if (plen < 9) return false;
        flags = p[2];
        out->in_proximity = ((flags & 0x20) != 0) || ((flags & 0x40) != 0);
        if (!out->in_proximity) {
            out->tip_down = false;
            out->button_lower = false;
            out->button_upper = false;
            out->is_eraser = false;
            out->raw_pressure = 0;
            return true;
        }
        x = (uint32_t)p[3] | ((uint32_t)p[4] << 8);
        y = (uint32_t)p[5] | ((uint32_t)p[6] << 8);
        uint8_t pressure_mask = (spec && spec->max_pressure > 1023) ? 0x07 : 0x03;
        uint32_t hi = flags & pressure_mask;
        flags &= ~pressure_mask;
        press = (hi << 8) | (uint32_t)p[1];
        out->button_lower = (flags & 0x02) != 0;
        out->button_upper = (flags & 0x04) != 0;
        out->is_eraser = (flags & 0x08) != 0;
    } else {
        if (plen < 10) return false;
        flags = p[0];
        out->in_proximity = ((flags & 0x20) != 0);
        if (!out->in_proximity) {
            out->tip_down = false;
            out->button_lower = false;
            out->button_upper = false;
            out->is_eraser = false;
            out->raw_pressure = 0;
            return true;
        }
        x = ((uint32_t)p[2] << 8) | (uint32_t)p[3];
        y = ((uint32_t)p[4] << 8) | (uint32_t)p[5];
        press = (((uint32_t)(flags & 0x0F)) << 8) | (uint32_t)p[1];
        /* All four low bits belong to pressure. No independent tool or
         * button bits are known for this packed format. */
    }

    if (spec && spec->max_pressure > 0 && press > spec->max_pressure) {
        press = spec->max_pressure;
    }

    out->raw_x = x;
    out->raw_y = y;
    out->raw_pressure = press;
    out->tip_down = (press > 0);
    out->tilt_x = 0;
    out->tilt_y = 0;
    out->height = 0;
    return true;
}

bool TabletDecodePacket(const TabletSpec *spec,
                        const uint8_t *report,
                        size_t len,
                        TabletPacket *out) {
    if (!report || !out || len < 2) return false;
    memset(out, 0, sizeof(*out));

    /* Explicitly ignore non-pen status/heartbeat/ID reports across protocols. */
    uint8_t rid = report[0];
    if (rid == 0xC0 || rid == 0x14 || rid == 0x03 || rid == 0x63 ||
        rid == 0x13 || rid == 0x07 || rid == 0x0C || rid == 0x00) {
        return false;
    }

    TabletProtocol proto = spec ? spec->protocol : PROTO_UNKNOWN;
    switch (proto) {
        case PROTO_CCT:
            return decode_cct(spec, report, len, out);
        case PROTO_GD16:
            return decode_gd16(spec, report, len, out);
        case PROTO_GD20:
            return decode_gd20(spec, report, len, out);
        case PROTO_UD:
            /* DTC-133 also emits the 24-bit 0x10 pen layout. */
            if (spec->product_id == 0x03A6 && rid == 0x10)
                return decode_gd16(spec, report, len, out);
            return decode_ud(spec, report, len, out, false);
        case PROTO_UD_LE:
            return decode_ud(spec, report, len, out, true);
        case PROTO_UNKNOWN:
        default:
            /* Heuristic auto-detect based on report ID & size. GD16 reports
             * (report 0x10) are 17 bytes with tilt/height, while GD20 pen
             * reports (0x10 or 0x02) are 15-16 bytes. */
            if (rid == 0x10) {
                if (len >= 17) return decode_gd16(spec, report, len, out);
                if (len >= 15) return decode_gd20(spec, report, len, out);
                if (len >= 10) return decode_gd16(spec, report, len, out);
            }
            if (rid == 0x02) {
                if (len >= 15) return decode_gd20(spec, report, len, out);
                if (len >= 8) return decode_cct(spec, report, len, out);
            }
            return false;
    }
}

const char *TabletProtocolName(TabletProtocol proto) {
    switch (proto) {
        case PROTO_CCT:   return "CCT";
        case PROTO_GD16:  return "GD16";
        case PROTO_GD20:  return "GD20";
        case PROTO_UD:    return "UD";
        case PROTO_UD_LE: return "UD-LE";
        default:          return "Auto";
    }
}
