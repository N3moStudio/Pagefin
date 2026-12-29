// Functional check for equal pixel data with camera row padding and 2x input.
#include "PaperDetector.h"
#include <algorithm>
#include <array>
#include <cstdio>
#include <cstdlib>
#include <vector>

struct Observation {
    PFObservation metrics{};
    std::array<double, 8> outline{};
};

Observation inspect(const std::vector<uint8_t> &bgra, int width, int height, int stride) {
    PFTracker tracker{};
    Observation result;
    result.metrics = pf_observe(&tracker, bgra.data(), bgra.size(), width, height, stride,
                                result.outline.data());
    return result;
}

bool same(const Observation &lhs, const Observation &rhs) {
    if (lhs.outline != rhs.outline) return false;
    const auto &a = lhs.metrics, &b = rhs.metrics;
    return a.mode == b.mode && a.edgeScore == b.edgeScore && a.light == b.light &&
           a.sharpness == b.sharpness && a.highlights == b.highlights && a.glare == b.glare &&
           a.detail == b.detail && a.skew == b.skew && a.ink == b.ink &&
           a.confirmedCard == b.confirmedCard && a.verifiedBorder == b.verifiedBorder &&
           a.quietMargin == b.quietMargin && a.extendedEdge == b.extendedEdge &&
           a.isolatedSheet == b.isolatedSheet && a.marginSupport == b.marginSupport &&
           a.seamSupport == b.seamSupport && a.interruptedMargin == b.interruptedMargin;
}

int main() {
    constexpr int width = PF_WIDTH, height = PF_HEIGHT;
    std::vector<uint8_t> input(width * height * 4);
    int count = 0;
    while (true) {
        auto got = std::fread(input.data(), 1, input.size(), stdin);
        if (got == 0 && std::feof(stdin)) break;
        if (got != input.size()) return 1;
        const auto original = inspect(input, width, height, width * 4);
        for (int scale : {1, 2}) {
            int w = width * scale, h = height * scale;
            int stride = 4 * w + 52;
            std::vector<uint8_t> camera(h * stride, 147);
            for (int y = 0; y < h; ++y)
                for (int x = 0; x < w; ++x)
                    std::copy_n(input.data() + 4*((y / scale)*width + x / scale), 4,
                                camera.data() + y * stride + x * 4);
            if (!same(original, inspect(camera, w, h, stride))) {
                std::fprintf(stderr, "Different observation at %d (scale %d)\n", count, scale);
                return 2;
            }
        }
        ++count;
    }
    std::printf("%d source frames matched %d padded observations, including 2x input.\n",
                count, 2 * count);
    return count ? 0 : 1;
}
