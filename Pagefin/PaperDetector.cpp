// Two-pass paper outline estimator for live scanning and offline replay.
#include "PaperDetector.h"
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <memory>
#include <vector>
namespace {
using namespace std;
constexpr int W = PF_WIDTH / 2, H = PF_HEIGHT / 2;
struct Point {
    double x, y;
};
struct Line {
    double m, c, weight;
    double at(double t) const { return m * t + c; }
};
using Quad = array<Point, 4>;
struct Vote {
    float t, r, w;
};
// First pass at half resolution. Keep the sign of each transition so we can
// distinguish light paper from, for instance, a dark display on a bright desk.
// Horizontal scans vote for left/right, vertical scans for top/bottom.
struct Image {
    unsigned char rgb[W * H * 3];
    int gray[W * H], tone[W * H];
    vector<Vote> edges[4];
    void scan(int side) {
        int width = side == 0 ? W : H, height = side == 0 ? H : W;
        int step = side == 0 ? 1 : W;
        for (int y = 3; y < height - 3; ++y) {
            float prev = 0, before = 0;
            for (int x = 3; x < width - 2; ++x) {
                int i = (side == 0 ? y * W + x : x * W + y);
                float diff =
                    (tone[i + step] + tone[i + 2 * step] - tone[i - step] - tone[i - 2 * step]) * .5;
                if (abs(prev) >= 11 && abs(prev) > abs(before) && abs(prev) >= abs(diff)) {
                    int sign = prev > 0 ? 1 : -1;
                    int inner = gray[i - step + sign * 2 * step],
                        outer = gray[i - step - sign * 2 * step];
                    if (inner > 90 && inner >= outer - 36) {
                        float weight = min(1.f, abs(prev) / 24.f);
                        if (outer < 80)
                            weight *= .22;
                        edges[side + (sign < 0 ? 2 : 0)].push_back(
                            {y + .5f, x - .5f + .5f * (before - diff) / (before - 2 * prev + diff),
                             weight});
                    }
                }
                before = prev;
                prev = diff;
            }
        }
    }
    void prepare(int polarity, int cutoff) {
        for (auto &e : edges)
            e.clear();
        for (int i = 0; i < W * H; i++) {
            int r = rgb[3 * i], g = rgb[3 * i + 1], b = rgb[3 * i + 2];
            gray[i] = (r + g * 2 + b) / 4;
            // Paper and a warm tabletop can have the same brightness.
            // A blue-minus-red channel preserves this difference. The gray
            // component also lets achromatic images produce usable edges.
            tone[i] = b - r + gray[i] * 3 / 8;
        }
#ifndef PF_LANDSCAPE_REPLAY
        // Dark print inside the sheet should not win edge votes. But when the
        // outer rim itself is dark, an equally dark desk is valid support.
        int dark = 0;
        for (int y = 0; y < H; ++y)
            dark += (gray[y*W] < 80) + (gray[y*W+W-1] < 80);
        for (int x = 0; x < W; ++x)
            dark += (gray[x] < 80) + (gray[x+(H-1)*W] < 80);
        if (dark > 1.5 * (W + H))
            for (int &luma : gray)
                luma = max(80, luma);
#endif
        // On pale desks and reflective cards, blue minus red can hide
        // a real edge. Re-run the same geometry search on luminance, using
        // opposite polarities for light sheets and dark cards.
        if (cutoff) {
            // Suppress the repeating edges of keys, tiles and desk seams.
            // Only use this mask to propose lines. Verify on raw pixels.
            for (int i = 0; i < W * H; i++) {
                tone[i] = gray[i] >= cutoff ? 255 : 0;
                gray[i] = max(gray[i], 80);
            }
        } else if (polarity != 0) {
            // Very pale borders can be just 12–15 gray levels apart. Increase
            // edge contrast only when the entire viewfinder rim stays light.
            // The shutter still checks print using the original pixels.
            int gain = 1;
#ifndef PF_LANDSCAPE_REPLAY
            if (dark == 0)
                gain = abs(polarity) == 2 ? 4 : 2;
            polarity = polarity > 0 ? 1 : -1;
#endif
            for (int i = 0; i < W * H; ++i) {
                int y = (rgb[3 * i] + rgb[3 * i + 1] * 2 + rgb[3 * i + 2]) / 4;
                tone[i] = polarity * gain * y;
                gray[i] = 100 + (polarity > 0 ? y : 255 - y) / 2;
            }
        }
        scan(0);
        scan(1);
    }
};
// Hough accumulator over slope and intercept at the center of the image.
// Suppress near duplicates and refit each peak against the original votes.
vector<Line> peaks(const vector<Vote> &edges, int side) {
    constexpr int S = 34, B = 640;
    int dim = side % 2 ? H : W, center = (side % 2 ? W : H) / 2;
    vector<Line> found;
    float votes[B];
    for (int s = -S; s <= S; ++s) {
        float m = s * .022f;
        fill(votes, votes + B, 0);
        for (auto &e : edges) {
            int index = int(e.r - (e.t - center) * m + 120);
            if (index >= 0 && index < B)
                votes[index] += e.w;
        }
        for (int j = 75; j <= dim + 165; j++) {
            float w = votes[j - 1] + votes[j] + votes[j + 1];
            if (w >= 12 && votes[j + 1] >= votes[j - 2] && votes[j - 1] > votes[j + 2])
                found.push_back({m, j + .5 - 120 - m * center, w});
        }
    }
    sort(found.begin(), found.end(), [](const Line &a, const Line &b) {
        return a.weight != b.weight ? a.weight > b.weight : (a.m != b.m ? a.m < b.m : a.c < b.c);
    });
    vector<Line> best;
    for (auto l : found) {
        auto duplicate = [&]() {
            for (auto &v : best)
                if (abs(v.at(center) - l.at(center)) < 5.5 && abs(v.m - l.m) < .125)
                    return true;
            return false;
        };
        if (duplicate())
            continue;
        for (double tolerance : {3., 1.9}) {
            double n = 0, t = 0, r = 0, tt = 0, tr = 0;
            for (auto &e : edges) {
                if (abs(e.r - l.at(e.t)) > tolerance)
                    continue;
                double w = e.w;
                n += w;
                t += w * e.t;
                r += w * e.r;
                tt += w * e.t * e.t;
                tr += w * e.t * e.r;
            }
            if (n * tt - t * t < 1)
                break;
            l.m = (n * tr - t * r) / (n * tt - t * t);
            l.c = (r - l.m * t) / n;
        }
        if (!duplicate())
            best.push_back(l);
        if (best.size() == 10)
            break;
    }
    return best;
}
Point hit(Line x, Line y) {
    double u = (x.c + x.m * y.c) / (1 - x.m * y.m);
    return {u, y.at(u)};
}
struct Fit {
    Quad p;
    double score = -1;
};
double support(const Image &im, Point a, Point b) {
    double dx = b.x - a.x, dy = b.y - a.y, d = hypot(dx, dy);
    double mx = -dy * 2.6 / d, my = dx * 2.6 / d;
    double total = 0;
    for (int i = 0; i < 25; ++i) {
        double t = (i + .5) / 25;
        double x = a.x + dx * t, y = a.y + dy * t;
        int u = int(x + mx) + W * int(y + my), v = int(x - mx) + W * int(y - my);
        int diff = im.tone[u] - im.tone[v];
        if (diff >= 6 && im.gray[u] > 90 && im.gray[u] > im.gray[v] - 45)
            total += min(1., diff / 20.) * (im.gray[v] < 80 ? .25 : 1.);
    }
    return total / 25;
}

double dist(Point p, Point q) { return hypot(p.x - q.x, p.y - q.y); }
// A margin should terminate near each proposed corner. Sample both arms
// in a small neighborhood to allow for blur and quantization.
double corner(const Image &im, Point p, Point a, Point b) {
    double da = dist(p, a), db = dist(p, b);
    double x = (a.x - p.x) / da, y = (a.y - p.y) / da, u = (b.x - p.x) / db, v = (b.y - p.y) / db;
    double best = 0;
    for (int ix = -2; ix <= 2; ix += 2)
        for (int iy = -2; iy <= 2; iy += 2) {
            double votes = 0;
            for (int t : {3, 6, 10, 15}) {
                auto pixel = [&](int i, int j) {
                    int X = int(p.x + (i + ix) * x + (j + iy) * u),
                        Y = int(p.y + (i + ix) * y + (j + iy) * v);
                    return clamp(X, 0, W - 1) + W * clamp(Y, 0, H - 1);
                };
                auto contrast = [&](int i, int j, bool first) {
                    int u = pixel(i, j), v = pixel(first ? -3 : i, first ? j : -3);
                    if (im.gray[u] < 100 || im.gray[u] < im.gray[v] - 32)
                        return .0;
                    return clamp((im.tone[u] - im.tone[v] - 4.) / 16., 0., 1.) *
                           (im.gray[v] < 80 ? .35 : 1.);
                };
                votes += contrast(3, t, true) + contrast(t, 3, false);
            }
            best = max(best, votes / 8. - .03 * (abs(ix) + abs(iy)));
        }
    return best;
}
Fit detect(Image &im, int polarity = 0, int cutoff = 0) {
    im.prepare(polarity, cutoff);
    vector<Line> L[4];
    for (int i = 0; i < 4; ++i)
        L[i] = peaks(im.edges[i], i);
    Fit best{};
    for (auto l : L[0])
        for (auto r : L[2]) {
            if (abs(l.m - r.m) > .49 || r.at(H / 2) - l.at(H / 2) < 40)
                continue;
            for (auto t : L[1])
                for (auto b : L[3]) {
                    if (abs(t.m - b.m) > .49 || b.at(W / 2) - t.at(W / 2) < 35)
                        continue;
                    double skew = abs(l.m + r.m + t.m + b.m) / 2;
                    if (skew > .49)
                        continue;
                    Quad p = {hit(l, t), hit(r, t), hit(r, b), hit(l, b)};
                    bool valid = true;
                    for (auto &a : p)
                        if (!(a.x >= 3 && a.x < W - 3 && a.y >= 3 && a.y < H - 3))
                            valid = false;
                    if (!valid)
                        continue;
                    double w = (p[1].x + p[2].x - p[0].x - p[3].x) / 2;
                    double h = (p[3].y + p[2].y - p[0].y - p[1].y) / 2;
                    const double minimumAspect = cutoff && w < h ? .24 : .35;
                    if (w * h < .057 * W * H || min(w, h) < minimumAspect * max(w, h))
                        continue;
                    if (min(p[1].x - p[0].x, p[2].x - p[3].x) < w * .62 ||
                        min(p[3].y - p[0].y, p[2].y - p[1].y) < h * .62)
                        continue;
                    double s = 0, weak = 1;
                    Fit result;
                    result.p = p;
                    for (int i = 0; i < 4; i++) {
                        double q = support(im, p[i], p[(i + 1) % 4]);

                        weak = min(weak, q);
                        s += q;
                        if (weak < .07)
                            break;
                    }
                    if (weak < .07 || s < 1.14)
                        continue;

                    double aspect = min(w, h) / max(w, h);
                    double base = s + .25 * weak - 1.2 * skew - .3 * (abs(l.m - r.m) + abs(t.m - b.m)) -
                                  .85 * abs(aspect - .73) + .5 * log(w * h / (W * H));
                    if (base + 3.6 < best.score)
                        continue;
                    double corners = 0;
                    for (int i = 0; i < 4; ++i)
                        corners += corner(im, p[i], p[(i + 3) % 4], p[(i + 1) % 4]);
                    result.score = base + .9 * corners;
                    if (result.score > best.score)
                        best = result;
                }
        }
    return best;
}

// Use the full input for small print and for hairline shadows between pages.
struct Camera {
    static constexpr int X = 2 * W, Y = 2 * H;
    const uint8_t *rgb;
    void downsample(Image &im) const {
        for (int y = 0; y < H; ++y)
            for (int x = 0; x < W; ++x) {
                const unsigned char *a = rgb + 3 * (2 * x + 2 * y * X);
                for (int j = 0; j < 3; ++j)
                    im.rgb[3 * (x + y * W) + j] =
                        (a[j] + a[3 + j] + a[3 * X + j] + a[3 * X + 3 + j] + 2) / 4;
            }
    }
};
// Homography mapping a 200 by 280 working rectangle back onto the scene.
// This normalization makes the rotation search independent of sheet size.
struct Plane {
    double a, b, c, d, e, f, g, h;
    explicit Plane(Quad p) {
        double u = p[1].x - p[2].x, v = p[3].x - p[2].x;
        double r = p[1].y - p[2].y, s = p[3].y - p[2].y;
        double dx = p[0].x - p[1].x + p[2].x - p[3].x;
        double dy = p[0].y - p[1].y + p[2].y - p[3].y;
        double det = u * s - v * r;
        g = (dx * s - v * dy) / det;
        h = (u * dy - r * dx) / det;
        c = p[0].x;
        f = p[0].y;
        a = p[1].x * (1 + g) - c;
        b = p[3].x * (1 + h) - c;
        d = p[1].y * (1 + g) - f;
        e = p[3].y * (1 + h) - f;
    }
    Point map(double x, double y) const {
        x = x / 200 + .5;
        y = y / 280 + .5;
        double t = 1 / (1 + g * x + h * y);
        return {(a * x + b * y + c) * t, (d * x + e * y + f) * t};
    }
};
struct Tone {
    float y, c;
};
Tone sample(const Camera &im, Point p) {
    double u = p.x * 2 - .5, v = p.y * 2 - .5;
    if (!(u >= 0 && v >= 0 && u < Camera::X - 1 && v < Camera::Y - 1))
        return {0, 0};
    int i = int(u) + int(v) * Camera::X;
    float a = u - int(u), b = v - int(v);
    auto channel = [&](int j) {
        auto q = im.rgb + 3 * i + j;
        float top = q[0] + a * (q[3] - q[0]);
        q += Camera::X * 3;
        return top + b * (q[0] + a * (q[3] - q[0]) - top);
    };
    float r = channel(0), g = channel(1), blue = channel(2);
    return {.3f * r + .6f * g + .1f * blue, blue - r};
}
// Parallel type generates strong peaks when the high-frequency detail
// is projected onto the normal to its baselines. Reduce contributions
// from solid objects by checking the wider local brightness first.
struct Align {
    double degrees, quality;
};
Align angle(const Camera &cam, const Plane &plane) {
    constexpr int X = 186, Y = 254;
    vector<float> gray(X * Y);
    for (int y = 0; y < Y; y++)
        for (int x = 0; x < X; x++)
            gray[x + y * X] = sample(cam, plane.map(x - X / 2, y - Y / 2)).y;
    vector<Vote> strokes;
    for (int y = 5; y < Y - 5; y++)
        for (int x = 5; x < X - 5; x++) {
            int i = y * X + x;
            float small = 0, broad = 0;
            for (int j : {-1, 0, 1}) {
                small += gray[i + j * X - 1] + gray[i + j * X] + gray[i + j * X + 1];
                broad += gray[i + 4 * j * X - 4] + gray[i + 4 * j * X] + gray[i + 4 * j * X + 4];
            }
            float v = clamp(small / 9 - gray[i], -12.f, 12.f) * clamp((broad / 9 - 112) / 34, 0.f, 1.f);
            if (abs(v) > 1.8)
                strokes.push_back({float(x - X / 2), float(y - Y / 2), v});
        }
    if (strokes.size() < 90)
        return {0, 0};
    array<double, 53> energy = {};
    for (int step = -26; step <= 26; ++step) {
        float slope = tan(step * .01745329252);
        float hist[400] = {};
        for (auto stroke : strokes) {
            float t = 200.f + stroke.r - slope * stroke.t;
            int i = int(t);
            float f = (t - i) * stroke.w;
            hist[i] += stroke.w - f;
            hist[i + 1] += f;
        }
        double sum = 0;
        for (int j = 1; j < 400; ++j) {
            float v = hist[j] + hist[j - 1];
            sum += v * v;
        }
        energy[step + 26] = sum;
    }
    int j = static_cast<int>(max_element(energy.begin(), energy.end()) - energy.begin());
    double a = j - 26;
    if (j > 0 && j < 52) {
        double q = energy[j - 1] - 2 * energy[j] + energy[j + 1];
        if (q < 0)
            a += .5 * (energy[j - 1] - energy[j + 1]) / q;
    }
    double peak = energy[j];
    nth_element(energy.begin(), energy.begin() + 26, energy.end());
    return {a, sqrt(peak / max(energy[26], 1.0))};
}
struct Side {
    double radius, tilt, quality;
};
struct Unrotate {
    const Plane &plane;
    double c, s;
    Point at(double x, double y) const { return plane.map(c * x - s * y, s * x + c * y); }
};
vector<Side> refineSide(const Camera &cam, const Unrotate &m, int side) {
    int w = side % 2 ? 140 : 100, h = side % 2 ? 100 : 140;
    double sign = side < 2 ? -1. : 1.;
    constexpr int K = 44, Count = 81;
    // Search for the edge along the outward normal. A thin shadow on
    // otherwise similar paper is often the only trace of an overlap.
    double energy[Count][2 * K + 1] = {};
    for (int j = 0; j < Count; ++j) {
        double t = (j - 40) * (.92 * h / 40.);
        Tone strip[2 * K + 1];
        for (int i = 0; i <= 2 * K; ++i) {
            double x = sign * (w + i - K);
            strip[i] = sample(cam, side % 2 ? m.at(t, x) : m.at(x, t));
        }
        for (int i = 4; i <= 2 * K - 4; ++i) {
            auto a = strip[i - 3], b = strip[i + 3];
            if (a.y < 100 || b.y < 60 || a.y < b.y - 32)
                continue;
            double chroma = (a.c - b.c);
            double brightness = a.y - b.y;
            double seam = std::min(a.y, b.y) - min(strip[i].y, min(strip[i - 1].y, strip[i + 1].y));
            double score = clamp((chroma + .35 * brightness - 3.) / 17., 0., 1.);
            if (a.y > 132 && b.y > 132 && abs(a.c - b.c) < 16 && abs(brightness) < 26 && i >= 7 &&
                i <= 2 * K - 7 && abs(a.y - strip[i - 6].y) < 8 && abs(b.y - strip[i + 6].y) < 12 &&
                abs(a.c - strip[i - 6].c) < 12 && abs(b.c - strip[i + 6].c) < 14)
                score += 1.65 * clamp((seam - 3.) / 9., 0., 1.);
            if (abs(chroma) > 13 && a.y > 135 && b.y > 135 && abs(brightness) < 75)
                score *= 1.25;
            if (a.y < 126 || b.y < 100 || brightness > 75)
                score *= .1;
            if (score > 0)
                energy[j][i] = score;
        }
    }
    vector<Side> candidates;
    for (int q = -8; q <= 8; ++q) {
        double slope = q * .016;
        for (int shift = -23; shift <= 20; ++shift) {
            double sum = 0;
            for (int j = 0; j < Count; ++j) {
                double t = (j - 40) * (.92 * h / 40.);
                double y = shift + K + slope * t;
                int u = int(y);
                sum += energy[j][u] + (energy[j][u + 1] - energy[j][u]) * (y - u);
            }
            double score = sum / Count - .039 * abs(q) - .00029 * (shift + 4) * (shift + 4);
            candidates.push_back({double(w + shift), slope * sign, score});
        }
    }
    vector<Side> best;
    sort(candidates.begin(), candidates.end(), [](auto a, auto b) {
        return a.quality != b.quality ? a.quality > b.quality
                                      : (a.tilt != b.tilt ? a.tilt < b.tilt : a.radius < b.radius);
    });
    for (auto &c : candidates) {
        bool similar = false;
        for (auto &b : best)
            if (abs(c.radius - b.radius) < 4 && abs(c.tilt - b.tilt) < .04)
                similar = true;
        if (similar)
            continue;
        if (best.size() >= 10)
            break;
        best.push_back(c);
    }
    return best;
}
struct Refined {
    Quad p;
    Align angle;
    Side sides[4];
};
// Soft priors for documents on a plane. Penalize nonorthogonal axes in
// camera space and departures from A-series proportions. The assumed
// focal length is an approximation, not iPhone camera calibration.
struct Geometry {
    double skew, ratio;
    double penalty() const { return 2.4 * (abs(skew) + abs(ratio - .7071)); }
    bool plausible() const {
        // A sheet seen through a calibrated lens should have perpendicular
        // axes. Allow about five degrees of error in the estimated plane.
        return abs(skew) <= .0872 && penalty() < .48;
    }
};
Geometry geometry(const Quad &p) {
    Plane m(p);
    constexpr double f = max(W, H) * .86;
    double ax = m.a - W * .5 * m.g, ay = m.d - H * .5 * m.g, az = f * m.g;
    double bx = m.b - W * .5 * m.h, by = m.e - H * .5 * m.h, bz = f * m.h;
    double x = sqrt(ax * ax + ay * ay + az * az), y = sqrt(bx * bx + by * by + bz * bz);
    double skew = (ax * bx + ay * by + az * bz) / (x * y);
    double ratio = x / y;
    return {skew, ratio};
}
Refined alignPaper(const Camera &cam, Fit fit) {
    Plane plane(fit.p);
    Align rot = angle(cam, plane);
    double a = rot.degrees * .01745329252;
    Unrotate m{plane, cos(a), sin(a)};
    Refined result{};
    result.angle = rot;
    if (rot.quality < 1.25)
        return result;
    vector<Side> all[4];
    for (int i = 0; i < 4; i++)
        all[i] = refineSide(cam, m, i);
    // Rank joint fits. Opposing edges should agree with printed lines in
    // the rectified view, allowing some convergence under perspective.
    double best = -1e9;
    for (auto l : all[0])
        for (auto t : all[1])
            for (auto r : all[2])
                for (auto b : all[3]) {
                    double raw = l.quality + t.quality + r.quality + b.quality;
                    if (raw < best)
                        continue;
                    Line lines[4] = {{l.tilt, -l.radius, 0},
                                     {t.tilt, -t.radius, 0},
                                     {r.tilt, r.radius, 0},
                                     {b.tilt, b.radius, 0}};
                    Quad rect;
                    for (int i = 0; i < 4; i++) {
                        auto q = hit(lines[i == 0 || i == 3 ? 0 : 2], lines[i < 2 ? 1 : 3]);
                        rect[i] = m.at(q.x, q.y);
                    }
                    double score = raw - geometry(rect).penalty() - 4 * abs(t.tilt + b.tilt) -
                                   1.4 * abs(l.tilt + r.tilt);
                    if (score > best) {
                        best = score;
                        result.p = rect;
                        result.sides[0] = l;
                        result.sides[1] = t;
                        result.sides[2] = r;
                        result.sides[3] = b;
                    }
                }
    return result;
}

#ifndef PF_LANDSCAPE_REPLAY
// A pale rectangle can be a printed panel on a larger page. On bright
// backgrounds, look for ink beyond the proposed card before trusting it.
// Use unamplified, downsampled pixels, with a 3-pixel allowance for the rim.
bool exteriorInk(const Image &image, const Quad &p) {
    double slack[4];
    for (int i = 0; i < 4; ++i)
        slack[i] = -3 * dist(p[i], p[(i + 1) % 4]);
    int dark = 0;
    for (int y = 0; y < H; ++y) {
        for (int x = 0; x < W; ++x) {
            const auto pixel = image.rgb + 3 * (y * W + x);
            if (pixel[0] + 2 * pixel[1] + pixel[2] >= 4 * 140)
                continue;
            for (int i = 0; i < 4; ++i) {
                Point a = p[i], b = p[(i + 1) % 4];
                if ((b.x - a.x) * (y + .5 - a.y) - (b.y - a.y) * (x + .5 - a.x) < slack[i]) {
                    if (++dark >= 12)
                        return true;
                    break;
                }
            }
        }
    }
    return false;
}

// A weak Hough score alone is insufficient. In the original camera buffer,
// check for a sustained step of the same sign at two distances across each
// edge. A printed rule that returns to the desk tone should fail the far test.
bool faintCardEdges(const Camera &camera, const Quad &p, int sign) {
    for (int i = 0; i < 4; ++i) {
        Point a = p[i], b = p[(i + 1) % 4];
        double length = dist(a, b);
        double dx = (b.x - a.x) / length, dy = (b.y - a.y) / length;
        int supported = 0;
        for (int j = 0; j < 32; ++j) {
            double t = (j + .5) * length / 32;
            auto band = [&](double offset) {
                double sum = 0;
                for (int k = -1; k <= 1; ++k) {
                    Point q{a.x + (t + k) * dx - offset * dy, a.y + (t + k) * dy + offset * dx};
                    sum += sample(camera, q).y;
                }
                return sum / 3;
            };
            auto step = [&](double offset) {
                double inner = band(offset), outer = band(-offset);
                double gap = sign * (inner - outer);
                return min(inner, outer) > 145 && gap >= 3 && gap <= 18;
            };
            if (step(1.5) && step(3))
                ++supported;
        }
        if (supported < 24)
            return false;
    }
    return true;
}
#endif

bool valid(const Quad &p) {
    for (int i = 0; i < 4; ++i) {
        Point a = p[i], b = p[(i + 1) % 4], c = p[(i + 2) % 4];
        if (!(a.x >= 1 && a.x < W - 1 && a.y >= 1 && a.y < H - 1))
            return false;
        if ((b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x) < W * H * .015)
            return false;
    }
    return true;
}

#ifndef PF_LANDSCAPE_REPLAY
// A dark printed frame can look like the card boundary, particularly on
// a pale surface. Check for a second, parallel edge on the other side of
// the light border. Never grow a crop by an unconditional fixed padding.
bool checkCardRim(const Camera &camera, Quad &p) {
    const double width = (dist(p[0], p[1]) + dist(p[2], p[3])) / 2;
    const double height = (dist(p[1], p[2]) + dist(p[3], p[0])) / 2;
    if (width < W * .55 || width < height * 1.22 || width > height * 1.85)
        return true;
    Point normals[4];
    double shift[4] = {};
    int bright = 0, sides = 0;
    for (int i = 0; i < 4; ++i) {
        Point a = p[i], b = p[(i + 1) % 4];
        const double length = dist(a, b);
        const Point n{(b.y - a.y) / length, (a.x - b.x) / length};
        normals[i] = n;
        auto at = [&](int k, double d) {
            const double t = .07 + .86 * (k + .5) / 32;
            return sample(camera, {a.x + t * (b.x - a.x) + n.x * d,
                                   a.y + t * (b.y - a.y) + n.y * d});
        };
        int light = 0;
        for (int j = 0; j < 32; ++j)
            light += at(j, 1.5).y - at(j, -1.5).y >= 10;
        if (light < 16)
            return true;
        bright += light;
        int strongest = 0;
        for (double d = 3; d <= min(8., width * .05); d += .5) {
            Point c{a.x + n.x * (d + 1.5), a.y + n.y * (d + 1.5)};
            Point e{b.x + n.x * (d + 1.5), b.y + n.y * (d + 1.5)};
            if (min(c.x, e.x) < 1 || max(c.x, e.x) >= W - 1 ||
                min(c.y, e.y) < 1 || max(c.y, e.y) >= H - 1)
                break;
            int votes[4] = {}, weight[4] = {};
            for (int j = 0; j < 32; ++j) {
                Tone inner = at(j, d - 1), outer = at(j, d + 1);
                Tone near = at(j, d - 1.5), far = at(j, d + 1.5);
                auto vote = [&](double step, double wide, int channel) {
                    if (abs(step) < 8 || abs(wide) < 12 || step * wide <= 0)
                        return;
                    channel += step < 0;
                    ++votes[channel];
                    weight[channel] += min(32, int(abs(step)));
                };
                vote(inner.y - outer.y, near.y - far.y, 0);
                vote(inner.c - outer.c, near.c - far.c, 2);
            }
            // One sharp object next to a corner is insufficient. The
            // same contrast direction must continue across most of a side.
            for (int k = 0; k < 4; ++k)
                if (votes[k] >= 18 && weight[k] > strongest) {
                    strongest = weight[k];
                    shift[i] = d;
                }
        }
        if (strongest >= 320)
            ++sides;
    }
    if (bright < 100 || sides < 2)
        return true;
    // A possible outer edge on only part of the card is a reason to
    // wait for a clearer view, never to infer the missing sides.
    if (sides < 4)
        return false;
    // Intersect the four shifted lines in the original perspective.
    Quad outer = p;
    for (int i = 0; i < 4; ++i) {
        int j = (i + 3) % 4;
        const auto a = normals[j], b = normals[i];
        const double dot = a.x * b.x + a.y * b.y;
        if (abs(dot) > .40)
            return false;
        const double u = (shift[j] - dot * shift[i]) / (1 - dot * dot);
        const double v = shift[i] - dot * u;
        outer[i].x += a.x * u + b.x * v;
        outer[i].y += a.y * u + b.y * v;
    }
    if (!valid(outer))
        return false;
    p = outer;
    return true;
}

// A hand can obscure one corner of a card. A portrait or printed column
// then wins the short-side vote. Check both long edges past both ends.
// One corner may be under a thumb. Reject a continuation that persists
// at both depths, or a single-depth step with a weak short edge. A
// high-contrast printed panel can itself pass the four-side border test.
bool continuesPastCorner(const Camera &camera, const Quad &p) {
    const auto width = dist(p[0], p[1]) + dist(p[2], p[3]);
    const auto height = dist(p[0], p[3]) + dist(p[1], p[2]);
    if (width < 1.2 * height || width > 1.85 * height)
        return false;
    auto step = [&](Point q, double nx, double ny) {
        auto inside = sample(camera, {q.x + nx, q.y + ny});
        auto outside = sample(camera, {q.x - nx, q.y - ny});
        return Tone{inside.y - outside.y, inside.c - outside.c};
    };
    for (int i = 0; i < 4; ++i) {
        const auto a = p[i], b = p[i ^ 1], side = p[3 - i];
        const double dx = a.x - b.x, dy = a.y - b.y;
        const double scale = 3.0 / dist(a, side);
        const double nx = (side.x - a.x) * scale, ny = (side.y - a.y) * scale;
        int continued = 0, aligned = 0, surface = 0;
        for (int k = 0; k < 9; ++k) {
            double t = .025 + k * .008;
            Point q{a.x + dx * t, a.y + dy * t};
            if (q.x < 4 || q.x >= W - 4 || q.y < 4 || q.y >= H - 4)
                break;
            const auto v = step(q, nx, ny);
            if (v.y > 42 || v.c > 42) {
                ++continued;
                // A keyboard row or the edge of a neighboring object can
                // line up with a real card. Look for a strip of the same
                // light surface, not just a high-contrast background line.
                const auto light = [&](double depth) {
                    return sample(camera, {q.x + nx * depth, q.y + ny * depth}).y;
                };
                const float near = light(.5), middle = light(1), deep = light(5.0 / 3);
                const float low = min({near, middle, deep});
                if (low > 120 && max({near, middle, deep}) - low <= 24)
                    ++surface;
                const auto close = step(q, nx * .5, ny * .5);
                if ((v.y > 42 && close.y > 36) || (v.c > 42 && close.c > 36))
                    ++aligned;
            }
        }
        if (continued < 8 || surface < 7)
            continue;
        if (aligned >= 8)
            return true;
        const double across = 2.5 / dist(a, b);
        // A portrait has strong but alternating gradients. A true border
        // should maintain its polarity along most of this side.
        int votes[4] = {};
        for (int j = 0; j < 24; ++j) {
            const double t = (j + .5) / 24;
            Point q{a.x + t * (side.x - a.x), a.y + t * (side.y - a.y)};
            auto v = step(q, -dx * across, -dy * across);
            votes[0] += v.y > 24;
            votes[1] += v.y < -24;
            votes[2] += v.c > 24;
            votes[3] += v.c < -24;
        }
        if (*max_element(votes, votes + 4) < 16)
            return true;
    }
    return false;
}

// A printed picture can have a stronger contrast step than the paper
// surrounding it. Preserve an already credible sheet when the alternate
// boundary lies completely inside and covers less than half of that sheet.
bool nestedPicture(const Fit &sheet, const Quad &candidate) {
    if (sheet.score < 6 || !valid(sheet.p) || !geometry(sheet.p).plausible())
        return false;
    double outer = 0, inner = 0;
    for (int i = 0; i < 4; ++i) {
        const auto a = sheet.p[i], b = sheet.p[(i + 1) % 4];
        for (auto point : candidate)
            if ((b.x - a.x) * (point.y - a.y) <= (b.y - a.y) * (point.x - a.x))
                return false;
        const auto c = candidate[i], d = candidate[(i + 1) % 4];
        outer += a.x * b.y - a.y * b.x;
        inner += c.x * d.y - c.y * d.x;
    }
    return inner * 2 < outer;
}

// Printed artwork can also have straight baselines. A sheet recovered from
// type must have a continuous light, quiet margin on every side. Compare the
// near and far bands inside the crop so a sharp line through text fails.
bool quietMargin(const Camera &camera, const Quad &p, int *support = nullptr) {
    int total = 0, weakest = 32;
    for (int i = 0; i < 4; ++i) {
        Point a = p[i], b = p[(i + 1) % 4];
        double length = dist(a, b);
        double dx = (b.x - a.x) / length, dy = (b.y - a.y) / length;
        int clear = 0;
        for (int j = 0; j < 32; ++j) {
            double t = (.06 + .88 * (j + .5) / 32) * length;
            auto band = [&](double depth) {
                return sample(camera, {a.x + t * dx - depth * dy, a.y + t * dy + depth * dx});
            };
            auto near = band(2), far = band(4);
            if (min(near.y, far.y) >= 125 && abs(near.y - far.y) <= 18 &&
                abs(near.c - far.c) <= 16)
                ++clear;
        }
        if (!support && clear < 22)
            return false;
        weakest = min(weakest, clear);
        total += clear;
    }
    if (support)
        *support = weakest;
    return weakest >= 22 && total >= 108;
}

// Ink, cables or objects may cross a weak, print-aligned edge. A clean
// patch inside the crop is not sufficient when the paper itself continues.
// Check two depths on each side, including a narrow overlap shadow.
void checkPrintBoundary(const Camera &camera, const Quad &p, PFObservation &out) {
    out.seamSupport = 32;
    for (int i = 0; i < 4; ++i) {
        const auto a = p[i], b = p[(i + 1) % 4];
        const double length = dist(a, b);
        const double nx = (a.y - b.y) / length, ny = (b.x - a.x) / length;
        int votes = 0, crossings = 0;
        for (int j = 0; j < 32; ++j) {
            const double t = .04 + .92 * (j + .5) / 32;
            auto at = [&](double d) {
                return sample(camera, {a.x + t * (b.x - a.x) + d * nx,
                                       a.y + t * (b.y - a.y) + d * ny});
            };
            auto band = [&](double d) {
                auto u = at(d - .5), v = at(d), w = at(d + .5);
                return Tone{(u.y + v.y + w.y) / 3, (u.c + v.c + w.c) / 3};
            };
            auto inside = band(1.5), deep = band(3);
            auto outside = band(-1.5), surround = band(-3);
            if (deep.y + at(4.5).y + at(6).y < 330 &&
                surround.y + at(-4.5).y + at(-6).y < 330)
                ++crossings;
            if (min(inside.y, deep.y) < 105 || abs(inside.y - deep.y) >= 26 || abs(inside.c - deep.c) >= 20)
                continue;
            bool boundary = (inside.y - outside.y >= 5 && deep.y - surround.y >= 5) ||
                            (inside.c - outside.c >= 5 && deep.c - surround.c >= 5);
            if (!boundary && outside.y > 105) {
                float low = min({at(-1).y, at(-.5).y, at(0).y, at(.5).y, at(1).y});
                boundary = min(inside.y, outside.y) - low >= 6;
            }
            votes += boundary;
        }
        out.seamSupport = min(out.seamSupport, votes);
        if (crossings >= 2 && votes * 3 < 32)
            out.interruptedMargin = true;
    }
}

// A white sheet on a patterned dark surface can lose a line vote to
// several aligned rows of keys. Require a large, isolated portrait sheet
// with continuous inside and outside support, including on the short ends
// of a receipt. A bright strip alone isn't enough to trigger the shutter.
bool isolatedSheet(const Camera &camera, Image &image, Fit &fit) {
    // A normal, well supported sheet needs no second search. Even a
    // strong narrow outline still needs the raw-pixel receipt check.
    if (fit.score >= 6.4) {
        const auto &p = fit.p;
        const auto width = dist(p[0], p[1]) + dist(p[2], p[3]);
        const auto height = dist(p[0], p[3]) + dist(p[1], p[2]);
        if (width >= .55 * height && quietMargin(camera, p))
            return false;
    }
    int bright = 0, rim = 0, dark = 0, sum = 0, squares = 0;
    for (int y = 0; y < H; y += 4)
        for (int x = 0; x < W; x += 4) {
            int luma = image.gray[y * W + x];
            bright += luma >= 175;
            if (x < 6 || x > W - 7 || y < 6 || y > H - 7) {
                ++rim;
                dark += luma < 150;
                sum += luma;
                squares += luma * luma;
            }
        }
    const bool receiptOnly = dark * 10 < rim * 9 || bright * 16 < .16 * W * H;
    const double desk = double(sum) / rim;
    int cutoff = 175;
    if (receiptOnly) {
        // On a uniform surface the apparent white of a receipt depends on
        // exposure. Estimate both levels before proposing a narrow strip.
        // A dark rim may have been floored at 80 in the voting image.
        if (double(squares) / rim - desk * desk > 100 || desk > 232)
            return false;
        int light = 0;
        bright = 0;
        for (int y = 0; y < H; y += 4)
            for (int x = 0; x < W; x += 4) {
                int luma = image.gray[y * W + x];
                if (luma >= max(110., desk + 20)) {
                    light += luma;
                    ++bright;
                }
            }
        if (bright * 16 < .16 * W * H || bright * 16 > .55 * W * H)
            return false;
        cutoff = int((desk + double(light) / bright) / 2);
    }
    auto candidate = detect(image, 0, cutoff);
    const auto &p = candidate.p;
    if (candidate.score < 6.2 || !valid(p))
        return false;
    const auto shape = geometry(p);
    if (abs(shape.skew) > .06 || shape.ratio < .24 || shape.ratio > .84 ||
        min(dist(p[0], p[3]), dist(p[1], p[2])) < .47 * H)
        return false;
    if (receiptOnly && (shape.ratio >= .55 || (desk >= 145 && exteriorInk(image, p))))
        return false;
    double twiceArea = 0;
    for (int i = 0; i < 4; ++i) {
        Point a = p[i], b = p[(i + 1) % 4];
        if (a.x < 6 || a.y < 6 || a.x >= W - 6 || a.y >= H - 6)
            return false;
        twiceArea += a.x * b.y - a.y * b.x;
        const auto length = dist(a, b);
        const auto nx = (a.y - b.y) / length, ny = (b.x - a.x) / length;
        int votes = 0;
        for (int j = 0; j < 32; ++j) {
            const auto t = .04 + .92 * (j + .5) / 32;
            auto band = [&](double d) {
                return sample(camera, {a.x + t * (b.x - a.x) + nx * d,
                                       a.y + t * (b.y - a.y) + ny * d}).y;
            };
            const auto inside = min(band(2), band(4));
            const auto outside = max(band(-2), band(-4));
            if (receiptOnly)
                votes += inside >= cutoff + 6 && outside <= cutoff - 6 && inside - outside >= 20;
            else
                votes += inside >= 175 && outside <= 155 && inside - outside >= 50;
        }
        if (votes < 28)
            return false;
    }
    // A small inset surrounded by other bright shapes is ambiguous.
    if (bright * 16 > 1.06 * (twiceArea / 2))
        return false;
    fit = candidate;
    return true;
}

// Independently verify a weak rectangular proposal against the full input.
// A colored card on a patterned desk may have no single polarity across all
// sides. Require a consistent step along each side in luma or chroma, close
// to the edge and further away. A printed rule usually fails the latter.
bool distinctBorder(const Camera &camera, const Quad &p) {
    if (!valid(p))
        return false;
    const auto shape = geometry(p);
    double aspect = min(shape.ratio, 1 / shape.ratio);
    if (!(aspect >= .56 && aspect <= .79 && abs(shape.skew) <= .065))
        return false;
    double area = 0, cx = 0, cy = 0;
    for (int i = 0; i < 4; i++) {
        const auto a = p[i], b = p[(i + 1) % 4];
        if (a.x < 5 || a.y < 5 || a.x > W - 5 || a.y > H - 5)
            return false;
        cx += a.x / (4 * W);
        cy += a.y / (4 * H);
        area += a.x * b.y - a.y * b.x;
    }
    if (area < .24 * W * H || abs(cx - .5) > .20 || abs(cy - .5) > .30)
        return false;
    int total = 0;
    for (int i = 0; i < 4; i++) {
        auto a = p[i], b = p[(i + 1) % 4];
        const double length = dist(a, b);
        const double dx = (b.x - a.x) / length, dy = (b.y - a.y) / length;
        int votes[4] = {};
        for (int j = 0; j < 32; j++) {
            double t = (.05 + .90 * (j + .5) / 32) * length;
            auto band = [&](double offset) {
                return sample(camera, {a.x + t * dx - offset * dy, a.y + t * dy + offset * dx});
            };
            Tone inside = band(1.5), outside = band(-1.5);
            Tone deep = band(4), surround = band(-4);
            auto count = [&](float nearStep, float farStep, int channel) {
                if (nearStep >= 12 && farStep >= 15)
                    ++votes[channel];
                if (nearStep <= -12 && farStep <= -15)
                    ++votes[channel + 1];
            };
            count(inside.y - outside.y, deep.y - surround.y, 0);
            count(inside.c - outside.c, deep.c - surround.c, 2);
        }
        int best = *max_element(votes, votes + 4);
        if (best < 20)
            return false;
        total += best;
    }
    return total >= 100;
}
#endif
} // namespace

static int detectRGB(const uint8_t *rgb, size_t size, double corners[8], int &score,
                     bool *confirmedCard = nullptr, bool *verifiedBorder = nullptr,
                     bool *isolated = nullptr) {
    if (isolated)
        *isolated = false;
    if (verifiedBorder)
        *verifiedBorder = false;
    if (confirmedCard)
        *confirmedCard = false;
    if (!rgb || !corners || size != PF_BYTES)
        return 0;
    const Camera camera{rgb};
    auto image = std::make_unique<Image>();
    camera.downsample(*image);
    auto coarse = detect(*image);
#ifndef PF_LANDSCAPE_REPLAY
    if (isolated && isolatedSheet(camera, *image, coarse)) {
        *isolated = true;
    } else if (coarse.score < 6.4) {
        // Extremely faint boundaries need more gain. Require an even,
        // bright desk and an unsuccessful ordinary fit before trying this.
        int desk = 0, total = 0;
        for (int y = 0; y < H; y += 4)
            for (int x = 0; x < W; x += 4)
                if (x < 6 || x > W - 7 || y < 6 || y > H - 7) {
                    int val = image->gray[y * W + x];
                    if (val > 160 && val < 250)
                        ++desk;
                    ++total;
                }
        // Print along the edge of a bright sheet can cover some of the
        // sampled rim. Don't let those dark letters switch off the check
        // for ink outside an interior panel. Extra gain still requires
        // the entire rim to be clear.
        const bool brightRim = desk * 100 >= total * 95;
        int cardPolarity = 0;
        Fit alternative{};
        auto consider = [&](const Fit &proposal) {
            if (verifiedBorder && proposal.score >= 4.6 && proposal.score > alternative.score &&
                distinctBorder(camera, proposal.p))
                alternative = proposal;
        };
        consider(coarse);
        for (int polarity : {1, -1, 2, -2}) {
            if (abs(polarity) == 2 && (coarse.score >= 5.4 || desk != total))
                break;
            Fit other = detect(*image, polarity);
            consider(other);
            if (other.score < 6.05 || !valid(other.p))
                continue;
            auto shape = geometry(other.p);
            double aspect = min(shape.ratio, 1 / shape.ratio);
            if (abs(shape.skew) > .075 || aspect < .54 || aspect > .84)
                continue;
            // A landscape card generally spans the middle of the portrait
            // preview. Loosen edge constraints only for that geometry.
            double cx = 0, cy = 0;
            for (auto p : other.p) {
                cx += p.x / (4.0 * W);
                cy += p.y / (4.0 * H);
            }
            const bool card = dist(other.p[0], other.p[1]) > dist(other.p[0], other.p[3]) &&
                aspect >= .57 && aspect <= .71 && abs(cx - .5) <= .12 && abs(cy - .5) <= .12;
            if (!card && other.score < 6.4)
                continue;
            const double rim = card ? .015 : .025;
            // Internal boxes and partial documents often touch the viewfinder
            // or sit entirely to one side. Require a centered, fully visible
            // target before accepting a luminance-only proposal.
            bool centered = true;
            for (int i = 0; i < 4; ++i) {
                Point a = other.p[i], b = other.p[(i + 1) % 4];
                if (a.x < W * rim || a.x > W * (1 - rim) || a.y < H * rim || a.y > H * (1 - rim) ||
                    (b.x - a.x) * (H * .5 - a.y) - (b.y - a.y) * (W * .5 - a.x) < .012 * W * H)
                    centered = false;
            }
            if (centered && other.score > coarse.score) {
                coarse = other;
                cardPolarity = card ? polarity : 0;
            }
        }
        if (verifiedBorder && coarse.score < 6.4 && alternative.score >= coarse.score && alternative.score >= 4.6 &&
            !nestedPicture(coarse, alternative.p) && (!brightRim || !exteriorInk(*image, alternative.p))) {
            coarse = alternative;
            *verifiedBorder = true;
        }
        if (cardPolarity && brightRim) {
            if (exteriorInk(*image, coarse.p))
                return 0;
            if (confirmedCard && abs(cardPolarity) == 2 && coarse.score < 6.4)
                *confirmedCard = faintCardEdges(camera, coarse.p, cardPolarity > 0 ? 1 : -1);
        }
    }
#endif
    score = int(clamp(coarse.score * 10., 0., 100.));
    if (coarse.score < 3.4 || !valid(coarse.p))
        return 0;
    int mode = 1;
    auto outline = coarse.p;
    // Scores are heuristic votes, not calibrated probabilities. Do not
    // compensate a weak fit when the print has no clear orientation.
    if (coarse.score < 6.0 && !(verifiedBorder && *verifiedBorder)) {
        // A sideways sheet needs a tall working plane for print alignment.
        bool sideways = false;
#ifndef PF_LANDSCAPE_REPLAY
        sideways = dist(outline[0], outline[1]) > dist(outline[0], outline[3]);
        if (sideways)
            rotate(coarse.p.begin(), coarse.p.begin() + 1, coarse.p.end());
#endif
        auto refined = alignPaper(camera, coarse);
        double evidence = 0;
        for (const auto &edge : refined.sides)
            evidence += edge.quality;
        if (refined.angle.quality > 1.25 && evidence > 1.75 && valid(refined.p) &&
            geometry(refined.p).plausible()) {
            outline = refined.p;
            if (sideways)
                rotate(outline.begin(), outline.begin() + 3, outline.end());
            mode = 2;
        } else if (coarse.score < 5.4 || std::abs(refined.angle.degrees) >= 4) {
            return 0;
        }
    }
#ifndef PF_LANDSCAPE_REPLAY
    if (verifiedBorder && mode == 1 && score >= 46) {
        if (!checkCardRim(camera, outline))
            return 0;
        // On a weak, squat landscape proposal, a second rectangle on
        // the desk may be straighter than the sheet. Strong baselines
        // that disagree with the proposed page plane veto the crop.
        const double w = dist(outline[0], outline[1]) + dist(outline[2], outline[3]);
        const double h = dist(outline[0], outline[3]) + dist(outline[1], outline[2]);
        if (score < 64 && w > h && h > .72 * w) {
            Quad upright = outline;
            rotate(upright.begin(), upright.begin() + 1, upright.end());
            const auto lines = angle(camera, Plane(upright));
            if (lines.quality >= 2 && abs(lines.degrees) >= 4)
                return 0;
        }
    }
#endif
    for (int i = 0; i < 4; i++) {
        corners[2 * i] = outline[i].x / W;
        corners[2 * i + 1] = outline[i].y / H;
    }
    return mode;
}

int pf_detect(const uint8_t *rgb, size_t size, double corners[8]) {
    int score = 0;
    return detectRGB(rgb, size, corners, score);
}

namespace {
Quad fromNormalized(const double values[8]) {
    Quad q;
    for (int i = 0; i < 4; i++)
        q[i] = {values[2 * i] * W, values[2 * i + 1] * H};
    return q;
}

// Three corners moving together are a short-lived estimate of camera motion.
// Repair a single outlier only when it improves the projected paper geometry.
bool repairCorner(Quad &q, const Quad &previous) {
    std::array<double, 4> dx, dy;
    for (int i = 0; i < 4; i++) {
        dx[i] = q[i].x - previous[i].x;
        dy[i] = q[i].y - previous[i].y;
    }
    std::sort(dx.begin(), dx.end());
    std::sort(dy.begin(), dy.end());
    Point delta{(dx[1] + dx[2]) * .5, (dy[1] + dy[2]) * .5};
    if (std::hypot(delta.x, delta.y) >= 10)
        return false;
    int suspect = -1;
    Quad projected = previous;
    for (int i = 0; i < 4; i++) {
        projected[i].x += delta.x;
        projected[i].y += delta.y;
        double residual = dist(q[i], projected[i]);
        if (residual <= 3)
            continue;
        if (residual <= 9 || suspect >= 0)
            return false;
        suspect = i;
    }
    if (suspect < 0)
        return false;
    Quad candidate = q;
    candidate[suspect] = projected[suspect];
    if (!valid(candidate) || geometry(candidate).penalty() + .06 >= geometry(q).penalty())
        return false;
    q = candidate;
    return true;
}
} // namespace

int pf_track(PFTracker *state, int mode, double corners[8]) {
    if (!state)
        return 0;
    if (!corners || (mode != 1 && mode != 2) || !valid(fromNormalized(corners))) {
        *state = {};
        return 0;
    }
    if (mode == 2) {
        Quad current = fromNormalized(corners);
        if (state->active && state->repairs < 3 &&
            repairCorner(current, fromNormalized(state->previous))) {
            mode = 3;
            for (int i = 0; i < 4; i++) {
                corners[2 * i] = current[i].x / W;
                corners[2 * i + 1] = current[i].y / H;
            }
        }
        // Tighten the uncertainty allowance for print-guided video frames
        // to roughly four degrees. Never propagate an implausible outline.
        if (std::abs(geometry(current).skew) > .07) {
            *state = {};
            return 0;
        }
    }
    state->active = 1;
    state->repairs = mode == 3 ? state->repairs + 1 : 0;
    std::copy_n(corners, 8, state->previous);
    return mode;
}

#ifndef PF_LANDSCAPE_REPLAY
// Interior samples stay separate from the outline votes. A clipped light patch on
// otherwise darker paper suggests glare. A uniformly white page alone does not.
static void measure(const uint8_t *rgb, Quad q, PFObservation &out) {
    constexpr int N = 12;
    int tiles[N][N] = {}, clips[N][N] = {}, strokes[N][N] = {};
    int histogram[256] = {};
    int samples = 0, sum = 0, saturated = 0, detail = 0, sharpness = 0;
    const auto gray = [&](int x, int y) {
        const auto p = rgb + 3 * (y * PF_WIDTH + x);
        return (p[0] * 3 + p[1] * 6 + p[2]) / 10;
    };
    for (int j = 0; j < N * 8; ++j) {
        const double v = .05 + .90 * (j + .5) / (N * 8);
        for (int i = 0; i < N * 8; ++i) {
            const double u = .05 + .90 * (i + .5) / (N * 8);
            const auto pos = [&](double a, double b, double c, double d, int limit) {
                return std::clamp(int(2 * ((1-v) * ((1-u)*a + u*b) + v * ((1-u)*d + u*c))), 2, limit - 3);
            };
            int x = pos(q[0].x, q[1].x, q[2].x, q[3].x, PF_WIDTH);
            int y = pos(q[0].y, q[1].y, q[2].y, q[3].y, PF_HEIGHT);
            int l = gray(x, y);
            ++histogram[l];
            tiles[j/8][i/8] += l;
            clips[j/8][i/8] += l >= 251;
            saturated += l >= 251;
            sum += l;
            int d = std::abs(4*l - gray(x-1,y) - gray(x+1,y) - gray(x,y-1) - gray(x,y+1));
            sharpness += std::min(d, 55);
            detail += d > 24;
            // Thin strokes have darker pixels on opposite sides. A large
            // light rectangle, reflection or key cap rarely does.
            if (d > 24 && l >= 165 && x >= 4 && x + 4 < PF_WIDTH && y >= 4 && y + 4 < PF_HEIGHT) {
                const bool vertical = max(gray(x - 4, y), gray(x + 4, y)) + 40 <= l;
                const bool horizontal = max(gray(x, y - 4), gray(x, y + 4)) + 40 <= l;
                strokes[j/8][i/8] += vertical || horizontal;
            }
            ++samples;
        }
    }
    out.light = sum / samples;
    // Sensor noise looks sharp in a flat patch. Require some pixels
    // substantially darker than the page mean before auto capture.
    int ink = 0;
    for (int i = 0; i < out.light - 40; ++i)
        ink += histogram[i];
    out.ink = ink * 1000 / samples;
    out.highlights = 1000 * saturated / samples;
    out.sharpness = 100 * sharpness / samples;
    out.detail = 1000 * detail / samples;
    int hot = 0;
    for (int y = 0; y < N; ++y)
        for (int x = 0; x < N; ++x)
            hot += clips[y][x] >= 36 && tiles[y][x] / 64 > out.light + 27;
    out.glare = hot >= 2 && hot <= 48;
    // Light type on a dark ticket can have no pixels below the normal
    // ink threshold. Look for sharp light strokes spread through the
    // interior. A white rim, a bright spot or a blank card is insufficient.
    if (out.mode == 1 && out.edgeScore >= 64 && out.ink < 3 && out.detail >= 35 &&
        out.light >= 70 && out.light <= 145 && !out.glare && out.highlights <= 10) {
        const double w = dist(q[0], q[1]) + dist(q[2], q[3]);
        const double h = dist(q[0], q[3]) + dist(q[1], q[2]);
        if (w >= 1.25 * h && w <= 1.85 * h && w >= W * 1.2) {
            int occupied = 0, rows = 0, columns = 0, bright = 0, middle = 0;
            for (int j = 1; j < N - 1; ++j) {
                int across = 0, down = 0;
                for (int i = 1; i < N - 1; ++i) {
                    across += strokes[j][i] >= 3;
                    down += strokes[i][j] >= 3;
                    bright += strokes[j][i];
                    if (i >= 4 && i < 8 && j >= 4 && j < 8)
                        middle += strokes[j][i] >= 3;
                }
                occupied += across;
                rows += across >= 2;
                columns += down >= 2;
            }
            if (occupied >= 12 && rows >= 3 && columns >= 4 && middle >= 3)
                out.ink = bright * 1000 / samples;
        }
    }
}

PFObservation pf_observe(PFTracker *tracker, const uint8_t *pixels, size_t length,
                         int width, int height, int stride, double corners[8]) {
    PFObservation out{};
    if (!tracker || !pixels || !corners || width < PF_WIDTH || height < PF_HEIGHT ||
        width > 8192 || height > 8192 || stride < width * 4 || size_t(stride) * height > length)
        return out;

    // Respect Core Video row padding. Average neighboring pixels when reducing
    // HD/4K input to suppress sensor noise without a full-resolution allocation.
    std::vector<uint8_t> rgb(PF_BYTES);
    const int dx = width >= 2*PF_WIDTH ? 4 : 0;
    const int dy = height >= 2*PF_HEIGHT ? stride : 0;
    for (int y = 0; y < PF_HEIGHT; ++y) {
        int sy = ((2*y+1)*height - PF_HEIGHT)/(2*PF_HEIGHT);
        auto row = pixels + size_t(sy) * stride;
        for (int x = 0; x < PF_WIDTH; ++x) {
            int sx = ((2*x+1)*width - PF_WIDTH)/(2*PF_WIDTH);
            const auto p = row + sx * 4;
            for (int c = 0; c < 3; ++c)
                rgb[(y*PF_WIDTH+x)*3+2-c] = (p[c] + p[c+dx] + p[c+dy] + p[c+dx+dy] + 2)/4;
        }
    }
    int score = 0;
    bool confirmedCard = false;
    bool verifiedBorder = false;
    bool isolated = false;
    int mode = detectRGB(rgb.data(), rgb.size(), corners, score, &confirmedCard, &verifiedBorder, &isolated);
    out.mode = pf_track(tracker, mode, corners);
    out.edgeScore = out.mode ? score : 0;
    out.confirmedCard = out.mode == 1 && confirmedCard;
    out.isolatedSheet = out.mode == 1 && isolated;
    out.verifiedBorder = out.mode == 1 &&
        (verifiedBorder || (score >= 64 && distinctBorder(Camera{rgb.data()}, fromNormalized(corners))));
    out.quietMargin = out.mode == 2 && quietMargin(Camera{rgb.data()}, fromNormalized(corners), &out.marginSupport);
    if (out.mode) {
        auto q = fromNormalized(corners);
        out.extendedEdge = out.mode == 1 && continuesPastCorner(Camera{rgb.data()}, q);
        if (out.mode == 2)
            checkPrintBoundary(Camera{rgb.data()}, q, out);
        out.skew = int(std::abs(geometry(q).skew) * 1000);
        measure(rgb.data(), q, out);
    } else {
        measure(rgb.data(), {{{0,0}, {W,0}, {W,H}, {0,H}}}, out);
    }
    return out;
}
#endif
