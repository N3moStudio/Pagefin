#include "detector.h"
#include <array>
#include <cassert>
#include <cmath>
#include <limits>

namespace {
using Corners = std::array<double, 8>;
constexpr Corners page = {142. / 384, 38. / 216,  242. / 384, 38. / 216,
                          242. / 384, 178. / 216, 142. / 384, 178. / 216};
void move(Corners &p, int index, int dx, int dy) {
    p[index * 2] += dx / 384.;
    p[index * 2 + 1] += dy / 216.;
}
} // namespace

int main() {
    PFTracker state{};
    Corners p = page;
    assert(pf_detect(nullptr, PF_BYTES, p.data()) == 0);
    assert(pf_track(&state, 2, p.data()) == 2);
    // Three corners follow a small pan. The other corner jumps outward.
    for (int frame = 1; frame <= 3; frame++) {
        p = page;
        for (int i = 0; i < 4; i++)
            move(p, i, frame, frame);
        Corners expected = p;
        move(p, 2, 17, 0);
        assert(pf_track(&state, 2, p.data()) == 3);
        for (int i = 0; i < 8; i++)
            assert(std::abs(p[i] - expected[i]) < 1e-9);
    }
    // A fourth estimated corner in a row must not come from tracking.
    p = page;
    move(p, 2, 17, 0);
    assert(pf_track(&state, 2, p.data()) != 3);
    p = page;
    assert(pf_track(&state, 1, p.data()) == 1);
    move(p, 1, 17, 0);
    move(p, 2, 17, 0);
    assert(pf_track(&state, 2, p.data()) != 3);

    // Dropped frames, nonfinite inputs and session boundaries reset history.
    p = page;
    assert(pf_track(&state, 2, p.data()) == 2);
    assert(pf_track(&state, 0, nullptr) == 0 && !state.active);
    move(p, 2, 17, 0);
    assert(pf_track(&state, 2, p.data()) != 3);
    p[0] = std::numeric_limits<double>::quiet_NaN();
    assert(pf_track(&state, 2, p.data()) == 0 && !state.active);
    p = page;
    assert(pf_track(nullptr, 2, p.data()) == 0);
}
