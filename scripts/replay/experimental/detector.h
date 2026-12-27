#pragma once
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// Experimental, independent of the app's camera. RGB8 in row order, no padding.
// The caller owns input and an eight-double output. Values are normalized x,y
// pairs clockwise from the upper left. Returns 0 if no safe outline was found,
// 1 for a clean edge fit or 2 for a fit refined using printed line directions.
enum { PF_WIDTH = 768, PF_HEIGHT = 432, PF_BYTES = PF_WIDTH * PF_HEIGHT * 3 };
int pf_detect(const uint8_t *rgb, size_t size, double corners[8]);

// Zero-initialize once per capture session and reset on camera or page change.
// Pass each result from pf_detect, including misses, in chronological order.
// Returns the accepted mode, 3 for a repaired corner, or 0 for a rejected fit.
typedef struct {
    double previous[8];
    unsigned repairs;
    int active;
} PFTracker;
int pf_track(PFTracker *state, int mode, double corners[8]);

#ifdef __cplusplus
}
#endif
