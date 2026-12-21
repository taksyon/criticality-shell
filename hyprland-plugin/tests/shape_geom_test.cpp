// hyprland-plugin/tests/shape_geom_test.cpp
// Not part of the plugin build. Run from hyprland-plugin/ with
//   g++ -std=c++26 -fsanitize=address,undefined tests/shape_geom_test.cpp shape/ShapeGeom.cpp tests/check_main.cpp && ./a.out
#include "check.hpp"

#include "../shape/ShapeGeom.hpp"

#include <cmath>
#include <numbers>

using namespace CritShape;

namespace {
    ShapeGeom geom(std::vector<Contour> c) {
        ShapeGeom g;
        g.contours = std::move(c);
        finish(g);
        return g;
    }
    double totalArea(const std::vector<Contour>& cs) {
        double a = 0;
        for (const auto& c : cs)
            a += area(c);
        return a;
    }
    // every vertex lies on the grid and consecutive ones differ in exactly
    // one coordinate (axis-aligned outline, no zero-length segments)
    bool axisAligned(const Contour& c) {
        for (size_t i = 0; i < c.v.size(); ++i) {
            const auto& A = c.v[i];
            const auto& B = c.v[(i + 1) % c.v.size()];
            if ((A.x == B.x) == (A.y == B.y))
                return false;
        }
        return true;
    }
}

TEST(single_rect) {
    const auto C = rectsToContours({{10, 20, 100, 50}});
    EXPECT(C.size() == 1);
    EXPECT(C.size() == 1 && C[0].v.size() == 4);
    EXPECT_NEAR(totalArea(C), 5000, 1e-9);
    EXPECT(C.size() == 1 && axisAligned(C[0]));
}

TEST(cross_has_12_vertices) {
    // a vertical bar and a horizontal bar through each other
    const auto C = rectsToContours({{40, 0, 20, 100}, {0, 40, 100, 20}});
    EXPECT(C.size() == 1);
    EXPECT(C.size() == 1 && C[0].v.size() == 12);
    EXPECT_NEAR(totalArea(C), 20 * 100 + 100 * 20 - 20 * 20, 1e-9);
    EXPECT(C.size() == 1 && axisAligned(C[0]));
}

TEST(rects_sharing_an_edge_merge) {
    const auto C = rectsToContours({{0, 0, 50, 30}, {50, 0, 50, 30}});
    EXPECT(C.size() == 1 && C[0].v.size() == 4);
    EXPECT_NEAR(totalArea(C), 3000, 1e-9);
}

TEST(overlapping_and_duplicate_rects) {
    const auto C = rectsToContours({{0, 0, 50, 50}, {0, 0, 50, 50}, {25, 25, 50, 50}});
    EXPECT(C.size() == 1 && C[0].v.size() == 8);
    EXPECT_NEAR(totalArea(C), 2500 + 2500 - 625, 1e-9);
}

TEST(rects_touching_at_a_corner_stay_apart) {
    const auto C = rectsToContours({{0, 0, 10, 10}, {10, 10, 10, 10}});
    EXPECT(C.size() == 2);
    for (const auto& c : C) {
        EXPECT(c.v.size() == 4);
        EXPECT_NEAR(area(c), 100, 1e-9);
    }
    const auto G = geom(C);
    EXPECT(contains(G, {5, 5}));
    EXPECT(contains(G, {15, 15}));
    EXPECT(!contains(G, {15, 5}));
    EXPECT(!contains(G, {5, 15}));
}

TEST(checkerboard_hole_corners) {
    // a frame whose hole touches a filled cell only at corners
    const auto C = rectsToContours({{0, 0, 30, 30}}, {{10, 10, 10, 10}, {20, 20, 10, 10}});
    const auto G = geom(C);
    EXPECT_NEAR(totalArea(C), 900 - 200, 1e-9);
    EXPECT(!contains(G, {15, 15}));
    EXPECT(!contains(G, {25, 25}));
    EXPECT(contains(G, {25, 15}));
    EXPECT(contains(G, {5, 5}));
}

TEST(hole_inside) {
    const auto C = rectsToContours({{0, 0, 100, 100}}, {{40, 40, 20, 20}});
    EXPECT(C.size() == 2);
    int neg = 0;
    for (const auto& c : C)
        neg += area(c) < 0;
    EXPECT(neg == 1);
    EXPECT_NEAR(totalArea(C), 10000 - 400, 1e-9);
    const auto G = geom(C);
    EXPECT(!contains(G, {50, 50}));
    EXPECT(contains(G, {20, 50}));
    EXPECT_NEAR(signedDistance(G, {50, 50}), 10, 1e-9);
    EXPECT_NEAR(signedDistance(G, {30, 50}), -10, 1e-9);
}

TEST(hole_on_the_edge_is_a_notch) {
    const auto C = rectsToContours({{0, 0, 100, 100}}, {{40, 0, 20, 20}});
    EXPECT(C.size() == 1 && C[0].v.size() == 8);
    EXPECT_NEAR(totalArea(C), 10000 - 400, 1e-9);
}

TEST(degenerate_rects_are_skipped) {
    EXPECT(rectsToContours({{0, 0, 0, 10}, {0, 0, 10, -1}}).empty());
    EXPECT(rectsToContours({}).empty());
    const auto C = rectsToContours({{0, 0, 0, 10}, {5, 5, 10, 10}});
    EXPECT(C.size() == 1 && C[0].v.size() == 4);
    // a hole covering everything leaves nothing
    EXPECT(rectsToContours({{0, 0, 10, 10}}, {{-5, -5, 30, 30}}).empty());
}

TEST(too_many_rects_become_the_bounding_box) {
    std::vector<RectI> r;
    for (int i = 0; i < 40; ++i)
        r.push_back({i * 20, (i % 2) * 20, 10, 10});
    const auto C = rectsToContours(r);
    EXPECT(C.size() == 1 && C[0].v.size() == 4);
    EXPECT_NEAR(totalArea(C), (39 * 20 + 10) * 30.0, 1e-9);
    // exactly the limit is still exact
    r.resize(MAX_RECTS);
    EXPECT(rectsToContours(r).size() == MAX_RECTS);
}

TEST(cut_corners) {
    auto C = rectsToContours({{0, 0, 100, 100}});
    applyCorners(C, {.convex = 10, .concave = 0, .kind = CornerMods::CUT});
    EXPECT(C.size() == 1 && C[0].v.size() == 8);
    EXPECT_NEAR(totalArea(C), 10000 - 4 * 50, 1e-9);
    const auto G = geom(C);
    EXPECT(!contains(G, {2, 2}));
    EXPECT(contains(G, {6, 6}));
    EXPECT(contains(G, {50, 1}));
}

TEST(round_corners) {
    auto C = rectsToContours({{0, 0, 100, 100}});
    applyCorners(C, {.convex = 10, .concave = 0, .kind = CornerMods::ROUND});
    // each quarter arc: 6 segments, 7 points
    EXPECT(C.size() == 1 && C[0].v.size() == 4 * 7);
    const double EXACT = 10000 - 4 * (100 - std::numbers::pi * 100 / 4);
    // chords cut inside the arc: 24 circular segments of pi/12 each
    const double TH = std::numbers::pi / 12;
    EXPECT_NEAR(totalArea(C), EXACT - 24 * 50 * (TH - std::sin(TH)), 1e-6);
    // the arc's middle is at radius 10 from (10,10)
    const auto   G = geom(C);
    const double M = 10 - 10 / std::numbers::sqrt2;
    EXPECT_NEAR(signedDistance(G, {M, M}), 0, 0.2);
}

TEST(concave_corners_only_when_asked) {
    auto C = rectsToContours({{40, 0, 20, 100}, {0, 40, 100, 20}});
    applyCorners(C, {.convex = 5, .concave = 0, .kind = CornerMods::CUT});
    EXPECT(C.size() == 1 && C[0].v.size() == 8 * 2 + 4);
    auto D = rectsToContours({{40, 0, 20, 100}, {0, 40, 100, 20}});
    applyCorners(D, {.convex = 5, .concave = 3, .kind = CornerMods::CUT});
    EXPECT(D.size() == 1 && D[0].v.size() == 12 * 2);
    // a concave cut adds material: area goes up by 4 small triangles
    EXPECT_NEAR(totalArea(D) - totalArea(C), 4 * 4.5, 1e-9);
    auto R = rectsToContours({{40, 0, 20, 100}, {0, 40, 100, 20}});
    applyCorners(R, {.convex = 0, .concave = 6, .kind = CornerMods::ROUND});
    EXPECT(totalArea(R) > 20 * 100 + 100 * 20 - 400);
}

TEST(corner_amount_is_clamped) {
    auto C = rectsToContours({{0, 0, 10, 10}});
    applyCorners(C, {.convex = 100, .concave = 0, .kind = CornerMods::CUT});
    // half of every edge: a diamond, duplicates merged
    EXPECT(C.size() == 1 && C[0].v.size() == 4);
    EXPECT_NEAR(totalArea(C), 50, 1e-9);
    auto R = rectsToContours({{0, 0, 10, 10}});
    applyCorners(R, {.convex = 100, .concave = 0, .kind = CornerMods::ROUND});
    EXPECT_NEAR(totalArea(R), std::numbers::pi * 25, 1.0); // a circle
    EXPECT(validate(geom(R)).empty());
}

TEST(polygon) {
    Contour c;
    // counter-clockwise on screen: turned round
    EXPECT(polygonContour({{0, 0}, {0, 10}, {10, 10}, {10, 0}}, c));
    EXPECT_NEAR(area(c), 100, 1e-9);
    EXPECT(polygonContour({{0, 0}, {10, 0}, {5, 10}, {0, 0}}, c)); // repeated first point
    EXPECT(c.v.size() == 3);
    EXPECT(!polygonContour({{0, 0}, {5, 5}, {10, 10}}, c)); // collinear
    EXPECT(!polygonContour({{0, 0}, {0, 0}, {1, 1}}, c));
    EXPECT(!polygonContour({{0, 0}, {NAN, 1}, {1, 1}}, c));
    EXPECT(!polygonContour({{0, 0}, {INFINITY, 1}, {1, 1}}, c));
}

TEST(ellipse) {
    Contour c;
    EXPECT(ellipseContour({0, 0, 200, 100}, c));
    EXPECT(c.v.size() == ELLIPSE_SEGS);
    EXPECT(area(c) > 0);
    // inscribed 32-gon of an ellipse: pi a b * sin(2pi/32)/(2pi/32)
    const double K = std::sin(2 * std::numbers::pi / 32) / (2 * std::numbers::pi / 32);
    EXPECT_NEAR(area(c), std::numbers::pi * 100 * 50 * K, 1e-6);
    EXPECT(!ellipseContour({0, 0, 0, 10}, c));
    EXPECT(!ellipseContour({0, 0, NAN, 10}, c));
    const auto G = geom({c});
    EXPECT(contains(G, {100, 50}));
    EXPECT(!contains(G, {3, 3}));
}

TEST(distance_and_contains) {
    const auto G = geom(rectsToContours({{0, 0, 100, 100}}));
    EXPECT(contains(G, {50, 50}));
    EXPECT(!contains(G, {150, 50}));
    EXPECT_NEAR(signedDistance(G, {50, 50}), -50, 1e-9);
    EXPECT_NEAR(signedDistance(G, {110, 50}), 10, 1e-9);
    EXPECT_NEAR(signedDistance(G, {110, 110}), std::sqrt(200.0), 1e-9);
    EXPECT_NEAR(distanceOutside(G, {50, 50}), 0, 1e-12);
    EXPECT_NEAR(distanceOutside(G, {-3, 50}), 3, 1e-9);
    ShapeGeom none;
    finish(none);
    EXPECT(none.empty());
    EXPECT(!contains(none, {0, 0}));
}

TEST(pack_segments) {
    const auto G = geom(rectsToContours({{40, 0, 20, 100}, {0, 40, 100, 20}}));
    const auto P = packSegments(G);
    EXPECT(G.segments() == 12);
    EXPECT(P.size() == 12 * 4);
    // segments chain: each ends where the next begins, the last at the first
    bool chained = P.size() == 48;
    for (size_t i = 0; chained && i < 12; ++i) {
        const size_t N = (i + 1) % 12;
        chained        = P[i * 4 + 2] == P[N * 4] && P[i * 4 + 3] == P[N * 4 + 1];
    }
    EXPECT(chained);
}

TEST(bounds_hash_translate) {
    const auto A = geom(rectsToContours({{10, 20, 30, 40}}));
    EXPECT_NEAR(A.bounds.x, 10, 0);
    EXPECT_NEAR(A.bounds.y, 20, 0);
    EXPECT_NEAR(A.bounds.w, 30, 0);
    EXPECT_NEAR(A.bounds.h, 40, 0);
    const auto B = geom(rectsToContours({{10, 20, 30, 40}}));
    const auto C = geom(rectsToContours({{10, 20, 30, 41}}));
    EXPECT(A.hash == B.hash);
    EXPECT(A.hash != C.hash);
    const auto T = translated(A, {100, 200});
    EXPECT_NEAR(T.bounds.x, 110, 0);
    EXPECT_NEAR(T.bounds.y, 220, 0);
    EXPECT(T.hash != A.hash);
    EXPECT(contains(T, {125, 240}));
}

TEST(validate_limits) {
    std::vector<Contour> many;
    for (int i = 0; i < 9; ++i)
        many.push_back(rectsToContours({{i * 20, 0, 10, 10}})[0]);
    EXPECT(!validate(geom(many)).empty());
    many.pop_back();
    EXPECT(validate(geom(many)).empty());

    Contour big;
    for (int i = 0; i < 257; ++i) {
        const double T = 2 * std::numbers::pi * i / 257;
        big.v.push_back({100 + 50 * std::cos(T), 100 + 50 * std::sin(T)});
    }
    EXPECT(!validate(geom({big})).empty());

    Contour bad{{{0, 0}, {NAN, 0}, {0, 1}}};
    EXPECT(!validate(geom({bad})).empty());
    Contour flat{{{0, 0}, {1, 1}, {2, 2}}};
    EXPECT(!validate(geom({flat})).empty());
    Contour two{{{0, 0}, {1, 1}}};
    EXPECT(!validate(geom({two})).empty());
}
