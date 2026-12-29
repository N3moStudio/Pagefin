#ifndef PAGEFIN_PAPER_DETECTOR_H
#define PAGEFIN_PAPER_DETECTOR_H
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// RGB8 in row order, no padding.
// The caller owns input and an eight-double output. Values are normalized x,y
// pairs clockwise from the upper left. Returns 0 if no safe outline was found,
// 1 for a clean edge fit or 2 for a fit refined using printed line directions.
#ifndef PF_LANDSCAPE_REPLAY
enum { PF_WIDTH = 432, PF_HEIGHT = 768, PF_BYTES = PF_WIDTH * PF_HEIGHT * 3 };
#else
enum { PF_WIDTH = 768, PF_HEIGHT = 432, PF_BYTES = PF_WIDTH * PF_HEIGHT * 3 };
#endif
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

#ifndef PF_LANDSCAPE_REPLAY
typedef struct {
    int mode, edgeScore, light, sharpness, highlights, glare, detail, skew, ink;
    int confirmedCard; // Faint card with four independently verified luminance steps.
    int verifiedBorder; // Signed chroma or brightness steps at two depths on all four sides.
    int quietMargin; // Continuous inner margin around a print-aligned sheet.
    int extendedEdge; // A strong border continues outside a weak card end.
    int isolatedSheet; // Light upright page independently separated from its surroundings.
    int marginSupport; // Quiet samples (0 to 32) on the least supported print-aligned side.
    int seamSupport; // Supported boundary samples on the least visible print-aligned side.
    int interruptedMargin; // A dark object crosses a side with little boundary evidence.
} PFObservation;

// Portrait BGRA camera buffer. Corners are in preview order (TL TR BR BL).
PFObservation pf_observe(PFTracker *tracker, const uint8_t *pixels, size_t length,
                         int width, int height, int stride, double corners[8]);
#endif

#ifdef __cplusplus
}
#endif

#endif // PAGEFIN_PAPER_DETECTOR_H
