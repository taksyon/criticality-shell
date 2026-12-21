// hyprland-plugin/shape/ShapeGeom.cpp
#include "ShapeGeom.hpp"

#include <algorithm>
#include <cmath>
#include <numbers>

namespace CritShape {
    namespace {
        Vec2 operator+(const Vec2& a, const Vec2& b) {
            return {a.x + b.x, a.y + b.y};
        }
        Vec2 operator-(const Vec2& a, const Vec2& b) {
            return {a.x - b.x, a.y - b.y};
        }
        Vec2 operator*(const Vec2& a, double s) {
            return {a.x * s, a.y * s};
        }
        double dot(const Vec2& a, const Vec2& b) {
            return a.x * b.x + a.y * b.y;
        }
        // y down: positive when b turns right (clockwise on screen) from a
        double cross(const Vec2& a, const Vec2& b) {
            return a.x * b.y - a.y * b.x;
        }
        double length(const Vec2& a) {
            return std::hypot(a.x, a.y);
        }
        bool near(const Vec2& a, const Vec2& b) {
            return std::fabs(a.x - b.x) < 1e-9 && std::fabs(a.y - b.y) < 1e-9;
        }
        bool finite(const Vec2& a) {
            return std::isfinite(a.x) && std::isfinite(a.y);
        }

        double segmentDistance(const Vec2& p, const Vec2& a, const Vec2& b) {
            const Vec2   AB = b - a;
            const double L2 = dot(AB, AB);
            const double T  = L2 > 0 ? std::clamp(dot(p - a, AB) / L2, 0.0, 1.0) : 0.0;
            return length(p - (a + AB * T));
        }

        // consecutive duplicates (and a last point equal to the first) out
        void dropDuplicates(std::vector<Vec2>& v) {
            std::vector<Vec2> out;
            out.reserve(v.size());
            for (const auto& p : v)
                if (out.empty() || !near(out.back(), p))
                    out.push_back(p);
            while (out.size() > 1 && near(out.front(), out.back()))
                out.pop_back();
            v = std::move(out);
        }

        // straight-through vertices out
        void dropCollinear(std::vector<Vec2>& v) {
            bool changed = true;
            while (changed && v.size() >= 3) {
                changed = false;
                for (size_t i = 0; i < v.size() && v.size() >= 3; ++i) {
                    const Vec2& A  = v[(i + v.size() - 1) % v.size()];
                    const Vec2& B  = v[i];
                    const Vec2& C  = v[(i + 1) % v.size()];
                    const Vec2  IN = B - A, OUT = C - B;
                    if (std::fabs(cross(IN, OUT)) < 1e-9 && dot(IN, OUT) > 0) {
                        v.erase(v.begin() + static_cast<std::ptrdiff_t>(i));
                        changed = true;
                        --i;
                    }
                }
            }
        }

        void mix(uint64_t& h, uint64_t x) {
            // FNV-1a over the 8 bytes
            for (unsigned i = 0; i < 8; ++i) {
                h ^= (x >> (i * 8U)) & 0xFFU;
                h *= 1099511628211ULL;
            }
        }
    }

    size_t ShapeGeom::segments() const {
        size_t n = 0;
        for (const auto& c : contours)
            n += c.v.size();
        return n;
    }

    std::vector<Contour> rectsToContours(const std::vector<RectI>& rectsIn, const std::vector<RectI>& holesIn) {
        std::vector<RectI> rects, holes;
        for (const auto& r : rectsIn)
            if (r.w > 0 && r.h > 0)
                rects.push_back(r);
        for (const auto& r : holesIn)
            if (r.w > 0 && r.h > 0)
                holes.push_back(r);
        if (rects.empty())
            return {};

        if (rects.size() > MAX_RECTS) {
            // a region this busy is not worth an exact outline
            int x0 = rects[0].x, y0 = rects[0].y, x1 = rects[0].x + rects[0].w, y1 = rects[0].y + rects[0].h;
            for (const auto& r : rects) {
                x0 = std::min(x0, r.x);
                y0 = std::min(y0, r.y);
                x1 = std::max(x1, r.x + r.w);
                y1 = std::max(y1, r.y + r.h);
            }
            rects = {RectI{x0, y0, x1 - x0, y1 - y0}};
            holes.clear();
        }
        if (holes.size() > MAX_RECTS)
            holes.resize(MAX_RECTS);

        // the grid of every edge; a cell is filled when a rect covers it and
        // no hole does
        std::vector<int> xs, ys;
        for (const auto* list : {&rects, &holes})
            for (const auto& r : *list) {
                xs.push_back(r.x);
                xs.push_back(r.x + r.w);
                ys.push_back(r.y);
                ys.push_back(r.y + r.h);
            }
        std::ranges::sort(xs);
        std::ranges::sort(ys);
        xs.erase(std::unique(xs.begin(), xs.end()), xs.end());
        ys.erase(std::unique(ys.begin(), ys.end()), ys.end());
        const int NX = static_cast<int>(xs.size()) - 1, NY = static_cast<int>(ys.size()) - 1;
        if (NX < 1 || NY < 1)
            return {};

        const auto        covers = [](const RectI& r, int x0, int x1, int y0, int y1) { return r.x <= x0 && x1 <= r.x + r.w && r.y <= y0 && y1 <= r.y + r.h; };
        std::vector<char> fill(static_cast<size_t>(NX) * NY, 0);
        for (int j = 0; j < NY; ++j)
            for (int i = 0; i < NX; ++i) {
                bool in = false;
                for (const auto& r : rects)
                    if (covers(r, xs[i], xs[i + 1], ys[j], ys[j + 1])) {
                        in = true;
                        break;
                    }
                if (in)
                    for (const auto& r : holes)
                        if (covers(r, xs[i], xs[i + 1], ys[j], ys[j + 1])) {
                            in = false;
                            break;
                        }
                fill[static_cast<size_t>(j) * NX + i] = in;
            }
        const auto filled = [&](int i, int j) { return i >= 0 && j >= 0 && i < NX && j < NY && fill[static_cast<size_t>(j) * NX + i]; };

        // boundary edges between grid points, filled side on the right
        struct SEdge {
            int  from = 0, to = 0;
            int  dx = 0, dy = 0;
            bool used = false;
        };
        const int          STRIDE = NX + 1;
        const auto         vid    = [&](int i, int j) { return j * STRIDE + i; };
        std::vector<SEdge> edges;
        for (int j = 0; j < NY; ++j)
            for (int i = 0; i < NX; ++i) {
                if (!filled(i, j))
                    continue;
                if (!filled(i, j - 1))
                    edges.push_back({vid(i, j), vid(i + 1, j), 1, 0});
                if (!filled(i + 1, j))
                    edges.push_back({vid(i + 1, j), vid(i + 1, j + 1), 0, 1});
                if (!filled(i, j + 1))
                    edges.push_back({vid(i + 1, j + 1), vid(i, j + 1), -1, 0});
                if (!filled(i - 1, j))
                    edges.push_back({vid(i, j + 1), vid(i, j), 0, -1});
            }

        std::vector<std::vector<int>> out(static_cast<size_t>(STRIDE) * (NY + 1));
        for (int e = 0; e < static_cast<int>(edges.size()); ++e)
            out[static_cast<size_t>(edges[e].from)].push_back(e);

        std::vector<Contour> result;
        for (auto& first : edges) {
            if (first.used)
                continue;
            Contour c;
            SEdge*  e = &first;
            while (e && !e->used) {
                e->used = true;
                c.v.push_back({static_cast<double>(xs[e->from % STRIDE]), static_cast<double>(ys[e->from / STRIDE])});
                // where two ways go on (rects touching at a corner), turn
                // right: that keeps each filled piece its own contour
                SEdge* next  = nullptr;
                int    score = -1;
                for (int k : out[static_cast<size_t>(e->to)]) {
                    auto& n = edges[k];
                    if (n.used)
                        continue;
                    const int CR = e->dx * n.dy - e->dy * n.dx;
                    const int S  = CR > 0 ? 2 : (e->dx * n.dx + e->dy * n.dy > 0 ? 1 : 0);
                    if (S > score) {
                        score = S;
                        next  = &n;
                    }
                }
                e = next;
            }
            dropDuplicates(c.v);
            dropCollinear(c.v);
            if (c.v.size() >= 3)
                result.push_back(std::move(c));
        }
        return result;
    }

    bool polygonContour(const std::vector<Vec2>& pts, Contour& out) {
        out.v = pts;
        for (const auto& p : out.v)
            if (!finite(p))
                return false;
        dropDuplicates(out.v);
        if (out.v.size() < 3)
            return false;
        const double A = area(out);
        if (std::fabs(A) < 1e-6)
            return false;
        if (A < 0)
            std::ranges::reverse(out.v);
        return true;
    }

    // A chord over the angle T of a circle of radius R leaves the arc by
    // R (1 - cos(T / 2)); for an ellipse walked in even steps of its
    // parameter the larger radius bounds it.
    static double flatStep(double r, double flatness) {
        if (!(flatness > 0) || !std::isfinite(flatness))
            flatness = FLATNESS;
        if (!(r > flatness))
            return std::numbers::pi;
        return 2 * std::acos(1 - flatness / r);
    }

    int ellipseSegments(double rx, double ry, double flatness) {
        const double R = std::max(rx, ry);
        if (!(R > 0) || !std::isfinite(R))
            return ELLIPSE_MIN_SEGS;
        const double N = std::ceil(2 * std::numbers::pi / flatStep(R, flatness));
        const int    Q = static_cast<int>(std::clamp(std::ceil(N / 4), ELLIPSE_MIN_SEGS / 4.0, ELLIPSE_MAX_SEGS / 4.0));
        return Q * 4;
    }

    int arcSteps(double r, double angle, double flatness) {
        if (!(r > 0) || !std::isfinite(r) || !std::isfinite(angle))
            return 2;
        return static_cast<int>(std::clamp(std::ceil(std::fabs(angle) / flatStep(r, flatness)), 2.0, static_cast<double>(CORNER_MAX_STEPS)));
    }

    bool ellipseContour(const BoxD& box, Contour& out, double flatness) {
        if (!(box.w > 0 && box.h > 0) || !std::isfinite(box.x + box.y + box.w + box.h))
            return false;
        out.v.clear();
        const double CX = box.x + box.w / 2, CY = box.y + box.h / 2;
        const int    N  = ellipseSegments(box.w / 2, box.h / 2, flatness);
        // y down: increasing angle runs clockwise on screen, filled side right
        for (int k = 0; k < N; ++k) {
            // the four extremes exactly on the box, not a rounding error off
            if (k % (N / 4) == 0) {
                const int Q = k / (N / 4);
                out.v.push_back({CX + (Q == 0 ? box.w / 2 : Q == 2 ? -box.w / 2 : 0), CY + (Q == 1 ? box.h / 2 : Q == 3 ? -box.h / 2 : 0)});
                continue;
            }
            const double T = 2 * std::numbers::pi * k / N;
            out.v.push_back({CX + box.w / 2 * std::cos(T), CY + box.h / 2 * std::sin(T)});
        }
        return true;
    }

    Contour reversed(const Contour& c) {
        Contour r = c;
        std::ranges::reverse(r.v);
        return r;
    }

    double area(const Contour& c) {
        double s = 0;
        for (size_t i = 0; i < c.v.size(); ++i) {
            const auto& A = c.v[i];
            const auto& B = c.v[(i + 1) % c.v.size()];
            s += A.x * B.y - B.x * A.y;
        }
        return s / 2;
    }

    void applyCorners(std::vector<Contour>& contours, const CornerMods& mods, double flatness) {
        constexpr double SPIKE = 170.0 * std::numbers::pi / 180.0; // a turn past this is cut, not rounded
        if (!(mods.convex > 0) && !(mods.concave > 0))
            return;
        for (auto& c : contours) {
            const size_t N = c.v.size();
            if (N < 3)
                continue;
            std::vector<Vec2> out;
            for (size_t i = 0; i < N; ++i) {
                const Vec2&  P   = c.v[(i + N - 1) % N];
                const Vec2&  V   = c.v[i];
                const Vec2&  Q   = c.v[(i + 1) % N];
                const double LIN = length(V - P), LOUT = length(Q - V);
                if (LIN < 1e-9 || LOUT < 1e-9) {
                    out.push_back(V);
                    continue;
                }
                const Vec2   DIN = (V - P) * (1 / LIN), DOUT = (Q - V) * (1 / LOUT);
                const double CR = cross(DIN, DOUT), DT = dot(DIN, DOUT);
                if (std::fabs(CR) < 1e-6 && DT > 0) {
                    out.push_back(V);
                    continue;
                }
                // filled side on the right: a right turn is a convex corner
                const double AMOUNT = CR > 0 ? mods.convex : mods.concave;
                const double LIMIT  = std::min(LIN, LOUT) / 2;
                if (!(AMOUNT > 1e-9)) {
                    out.push_back(V);
                    continue;
                }
                if (mods.kind == CornerMods::CUT) {
                    const double T = std::min(AMOUNT, LIMIT);
                    out.push_back(V - DIN * T);
                    out.push_back(V + DOUT * T);
                    continue;
                }
                // A circle of radius RHO in the corner touches both edges
                // at T from the vertex. With ALPHA the turn at the vertex
                // (0 straight on, pi back the way it came; the angle inside
                // the corner is pi - |ALPHA|), the centre is on the corner's
                // bisector and the radius to a touching point, that edge
                // and the bisector make a right triangle with half the
                // inside angle at the vertex:
                //   RHO / T = tan((pi - |ALPHA|) / 2) = 1 / tan(|ALPHA| / 2)
                // so T = RHO tan(|ALPHA| / 2): the radius asked for takes
                // AMOUNT px of each edge at a right angle, less at a
                // blunter corner, more at a sharper one. It is the same
                // for a concave corner, the circle then outside the shape.
                // tan(|ALPHA| / 2) = sin / (1 + cos) = |CR| / (1 + DT),
                // which is exactly 1 at a right angle.
                // A corner that turns nearly all the way back (a spike)
                // has T run off and the arc shrink to a point: past 170
                // degrees it is cut across where the arc would have begun
                // at 170.
                const double ALPHA = std::atan2(CR, DT); // the turn, positive right
                if (std::fabs(ALPHA) > SPIKE) {
                    const double T = std::min(AMOUNT * std::tan(SPIKE / 2), LIMIT);
                    out.push_back(V - DIN * T);
                    out.push_back(V + DOUT * T);
                    continue;
                }
                // T is held to half of both edges, so the arcs of two
                // neighbouring corners end at most at the middle of the
                // edge between them and never cross; the radius is then
                // the largest that fits, RHO = T / tan(|ALPHA| / 2).
                const double TANH = std::fabs(CR) / (1 + DT);
                const double T    = std::min(AMOUNT * TANH, LIMIT);
                const double RHO  = T / TANH;
                if (!(T > 1e-9) || !(RHO > 1e-9)) {
                    out.push_back(V);
                    continue;
                }
                const Vec2 P1 = V - DIN * T;
                const Vec2 P2 = V + DOUT * T;
                // the centre is on the turn side of the incoming edge
                const Vec2   NRM   = CR > 0 ? Vec2{-DIN.y, DIN.x} : Vec2{DIN.y, -DIN.x};
                const Vec2   C     = P1 + NRM * RHO;
                const double A0    = std::atan2(P1.y - C.y, P1.x - C.x);
                const int    STEPS = arcSteps(RHO, ALPHA, flatness);
                for (int k = 0; k <= STEPS; ++k) {
                    const double A = A0 + ALPHA * k / STEPS;
                    out.push_back(k == 0 ? P1 : k == STEPS ? P2 : Vec2{C.x + RHO * std::cos(A), C.y + RHO * std::sin(A)});
                }
            }
            dropDuplicates(out);
            c.v = std::move(out);
        }
    }

    void finish(ShapeGeom& g) {
        g.bounds     = {};
        g.hash       = 1469598103934665603ULL;
        bool   first = true;
        double x0 = 0, y0 = 0, x1 = 0, y1 = 0;
        mix(g.hash, g.contours.size());
        for (const auto& c : g.contours) {
            mix(g.hash, c.v.size());
            for (const auto& p : c.v) {
                if (first) {
                    x0 = x1 = p.x;
                    y0 = y1 = p.y;
                    first   = false;
                }
                x0 = std::min(x0, p.x);
                x1 = std::max(x1, p.x);
                y0 = std::min(y0, p.y);
                y1 = std::max(y1, p.y);
                // 1/1024 px steps: equal shapes hash equal
                mix(g.hash, static_cast<uint64_t>(std::llround(p.x * 1024)));
                mix(g.hash, static_cast<uint64_t>(std::llround(p.y * 1024)));
            }
        }
        if (!first)
            g.bounds = {x0, y0, x1 - x0, y1 - y0};
    }

    std::string validate(const ShapeGeom& g) {
        if (g.contours.size() > MAX_CONTOURS)
            return "too many outlines (" + std::to_string(g.contours.size()) + ", at most " + std::to_string(MAX_CONTOURS) + ")";
        if (g.segments() > MAX_SEGMENTS)
            return "too many segments (" + std::to_string(g.segments()) + ", at most " + std::to_string(MAX_SEGMENTS) + ")";
        for (const auto& c : g.contours) {
            if (c.v.size() < 3)
                return "an outline with fewer than 3 points";
            for (const auto& p : c.v)
                if (!finite(p))
                    return "a coordinate that is not a number";
            if (std::fabs(area(c)) < 1e-6)
                return "an outline with no area";
        }
        return "";
    }

    bool contains(const ShapeGeom& g, const Vec2& p) {
        bool in = false;
        for (const auto& c : g.contours) {
            const size_t N = c.v.size();
            if (N < 3)
                continue;
            for (size_t i = 0, j = N - 1; i < N; j = i++) {
                const Vec2& A = c.v[i];
                const Vec2& B = c.v[j];
                if ((A.y > p.y) != (B.y > p.y) && p.x < A.x + (p.y - A.y) * (B.x - A.x) / (B.y - A.y))
                    in = !in;
            }
        }
        return in;
    }

    double signedDistance(const ShapeGeom& g, const Vec2& p) {
        double d = INFINITY;
        for (const auto& c : g.contours)
            for (size_t i = 0; i < c.v.size(); ++i)
                d = std::min(d, segmentDistance(p, c.v[i], c.v[(i + 1) % c.v.size()]));
        return contains(g, p) ? -d : d;
    }

    double distanceOutside(const ShapeGeom& g, const Vec2& p) {
        return std::max(0.0, signedDistance(g, p));
    }

    std::vector<float> packSegments(const ShapeGeom& g) {
        std::vector<float> out;
        out.reserve(g.segments() * 4);
        for (const auto& c : g.contours)
            for (size_t i = 0; i < c.v.size(); ++i) {
                const auto& A = c.v[i];
                const auto& B = c.v[(i + 1) % c.v.size()];
                out.insert(out.end(), {static_cast<float>(A.x), static_cast<float>(A.y), static_cast<float>(B.x), static_cast<float>(B.y)});
            }
        return out;
    }

    namespace {
        void quad(std::vector<float>& out, const Vec2& a, const Vec2& b, const Vec2& c, const Vec2& d) {
            // a-b-c and c-b-d: the strip a, b, c, d
            for (const Vec2* p : {&a, &b, &c, &c, &b, &d}) {
                out.push_back(static_cast<float>(p->x));
                out.push_back(static_cast<float>(p->y));
            }
        }

        // the quad `reach` px round one segment
        void bandQuad(std::vector<float>& out, const Vec2& p0, const Vec2& p1, double reach) {
            const double LEN = length(p1 - p0);
            const Vec2   T   = LEN > 1e-6 ? (p1 - p0) * (reach / LEN) : Vec2{reach, 0.0};
            const Vec2   N{-T.y, T.x};
            quad(out, p0 - T - N, p0 - T + N, p1 + T - N, p1 + T + N);
        }

        size_t usable(const std::vector<float>& segs, size_t n) {
            return std::min(n, segs.size() / 4);
        }
    }

    std::vector<float> outlineCover(const std::vector<float>& segs, size_t n, const Vec2& origin, double reach) {
        std::vector<float> out;
        n = usable(segs, n);
        if (!(reach > 0) || !std::isfinite(reach) || !finite(origin))
            return out;
        out.reserve(n * 12);
        for (size_t i = 0; i < n; ++i)
            bandQuad(out, Vec2{segs[i * 4], segs[i * 4 + 1]} + origin, Vec2{segs[i * 4 + 2], segs[i * 4 + 3]} + origin, reach);
        return out;
    }

    std::vector<float> shadowCover(const std::vector<float>& segs, size_t n, const Vec2& origin, const Vec2& offset, double reach) {
        if (!finite(offset))
            return {};
        std::vector<float> out = outlineCover(segs, n, origin + offset, reach);
        n                      = usable(segs, n);
        const double OL        = length(offset);
        if (out.empty() || !(OL > 1e-6))
            return out;
        constexpr double PAD = 1.0, EDGE = 2.0;
        out.reserve(n * 36);
        const Vec2 OH = offset * (PAD / OL); // PAD px along the offset
        for (size_t i = 0; i < n; ++i) {
            const Vec2   P0  = Vec2{segs[i * 4], segs[i * 4 + 1]} + origin, P1 = Vec2{segs[i * 4 + 2], segs[i * 4 + 3]} + origin;
            const double LEN = length(P1 - P0);
            const Vec2   U   = LEN > 1e-6 ? (P1 - P0) * (PAD / LEN) : Vec2{};
            // the segment's path to where the offset puts it
            const Vec2 A = P0 - U - OH, B = P1 + U - OH;
            quad(out, A, B, A + offset + OH * 2, B + offset + OH * 2);
            bandQuad(out, P0, P1, EDGE);
        }
        return out;
    }

    ShapeGeom translated(const ShapeGeom& g, const Vec2& d) {
        ShapeGeom t = g;
        for (auto& c : t.contours)
            for (auto& p : c.v)
                p = p + d;
        finish(t);
        return t;
    }

    double snapEdge(double pos, double u, double scale) {
        // the same sums in the same order as CBox::scale and CBox::round, so
        // a tie (x.5 at scale 1.25 or 1.5) falls the way Hyprland's does
        // (the origin itself is the origin: at a tie it is half a px from
        // where it was rounded to, and must not be rounded again)
        if (u == 0)
            return 0;
        const double XS = pos * scale;
        const double A  = std::round(XS);
        return std::round(XS + u * scale - A) + 0.0;
    }

    namespace {
        // one axis of toDevice(): the snapped edges, and straight lines
        // between them
        struct SAxis {
            std::vector<double> u, d; // logical, device; u strictly rising
            double              scale = 1, phase = 0;

            SAxis(std::vector<double> edges, double pos, double scale_) : scale(scale_) {
                phase = pos * scale - std::round(pos * scale);
                std::ranges::sort(edges);
                for (const double E : edges) {
                    if (!u.empty() && E - u.back() < 1e-6)
                        continue;
                    u.push_back(E);
                    // never back past the edge before it
                    const double D = snapEdge(pos, E, scale);
                    d.push_back(d.empty() ? D : std::max(D, d.back()));
                }
            }

            double at(double x) const {
                if (u.empty())
                    return phase + x * scale;
                if (x <= u.front())
                    return d.front() + (x - u.front()) * scale;
                if (x >= u.back())
                    return d.back() + (x - u.back()) * scale;
                const size_t I = static_cast<size_t>(std::ranges::upper_bound(u, x) - u.begin()); // u[I-1] <= x < u[I]
                const double T = (x - u[I - 1]) / (u[I] - u[I - 1]);
                return d[I - 1] + T * (d[I] - d[I - 1]);
            }
        };
    }

    ShapeGeom toDevice(const ShapeGeom& g, const SDeviceFrame& f) {
        ShapeGeom out;
        if (!(f.scale > 0) || !std::isfinite(f.scale) || !finite(f.pos) || !finite(f.size))
            return out;

        std::vector<double> xs, ys;
        if (f.size.x > 0 && f.size.y > 0) {
            xs = {0, f.size.x};
            ys = {0, f.size.y};
        }
        for (const auto& c : g.contours)
            for (size_t i = 0; i < c.v.size(); ++i) {
                const auto& A = c.v[i];
                const auto& B = c.v[(i + 1) % c.v.size()];
                if (near(A, B))
                    continue;
                if (std::fabs(A.x - B.x) < 1e-9)
                    xs.push_back(A.x);
                if (std::fabs(A.y - B.y) < 1e-9)
                    ys.push_back(A.y);
            }
        const SAxis X{std::move(xs), f.pos.x, f.scale}, Y{std::move(ys), f.pos.y, f.scale};

        out.contours = g.contours;
        for (auto& c : out.contours)
            for (auto& p : c.v)
                p = {X.at(p.x), Y.at(p.y)};
        finish(out);
        return out;
    }
}
