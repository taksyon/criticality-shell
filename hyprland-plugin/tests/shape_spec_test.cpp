// hyprland-plugin/tests/shape_spec_test.cpp
// Not part of the plugin build. Run from hyprland-plugin/ with
//   g++ -std=c++26 -fsanitize=address,undefined tests/shape_spec_test.cpp shape/ShapeSpec.cpp shape/ShapeGeom.cpp tests/check_main.cpp -o /tmp/crit-shape-tests && /tmp/crit-shape-tests
#include "check.hpp"

#include "../shape/ShapeSpec.hpp"

#include <string>
#include <vector>

using namespace CritShape;

namespace {
    const SInputRegion NO_REGION{};

    SResolved          run(const std::string& s, double w, double h, const SInputRegion& region = NO_REGION) {
        const auto P = parseSpec(s);
        if (!P.error.empty()) {
            SResolved r;
            r.error = P.error;
            return r;
        }
        return resolve(P.spec, w, h, region);
    }

    bool parses(const std::string& s) {
        return parseSpec(s).error.empty();
    }

    size_t verts(const SResolved& r) {
        return r.geom.segments();
    }
}

TEST(darkroom_spec) {
    const auto P = parseSpec("input nodraw");
    EXPECT(P.error.empty());
    EXPECT(P.spec.parts.size() == 1 && P.spec.parts[0].type == SPart::INPUT);
    EXPECT(P.spec.nodraw);
    EXPECT(!P.spec.debug);
    EXPECT(!P.spec.hasMods);
    EXPECT(P.spec.usesInput());
}

TEST(rect_cut) {
    const auto P = parseSpec("rect cut:14");
    EXPECT(P.error.empty());
    EXPECT(P.spec.hasMods && P.spec.mods.kind == CornerMods::CUT);
    EXPECT_NEAR(P.spec.mods.convex, 14, 0);
    EXPECT_NEAR(P.spec.mods.concave, 0, 0);
    const auto R = resolve(P.spec, 300, 200, NO_REGION);
    EXPECT(!R.none && R.error.empty());
    EXPECT(verts(R) == 8);
    EXPECT(!contains(R.geom, {3, 3}));
    EXPECT(contains(R.geom, {150, 100}));
    EXPECT(!R.nodraw);
}

TEST(round_with_concave) {
    const auto P = parseSpec("cross:60%,40% round:10/4 debug");
    EXPECT(P.error.empty());
    EXPECT(P.spec.mods.kind == CornerMods::ROUND);
    EXPECT_NEAR(P.spec.mods.convex, 10, 0);
    EXPECT_NEAR(P.spec.mods.concave, 4, 0);
    EXPECT(P.spec.debug);
}

TEST(cross) {
    const auto R = run("cross:60%,40%", 200, 100);
    EXPECT(!R.none);
    EXPECT(verts(R) == 12);
    // vertical bar 120 wide at x 40..160, horizontal bar 40 high at y 30..70
    EXPECT(contains(R.geom, {100, 5}));
    EXPECT(!contains(R.geom, {20, 5}));
    EXPECT(contains(R.geom, {5, 50}));
    EXPECT(!contains(R.geom, {5, 80}));
    const auto C = run("cross:60%,40% cut:12", 200, 100);
    EXPECT(verts(C) == 8 * 2 + 4);
    const auto PX = run("cross:20,10", 200, 100);
    EXPECT(contains(PX.geom, {100, 2}) && !contains(PX.geom, {85, 2}));
}

TEST(rects_from_the_far_edge) {
    const auto R = run("rects:0,0,100%,48;0,48,240,-0 round:10", 400, 300);
    EXPECT(!R.none && R.error.empty());
    EXPECT(contains(R.geom, {100, 200}));
    EXPECT(!contains(R.geom, {300, 200}));
    EXPECT(contains(R.geom, {300, 20}));
    EXPECT(contains(R.geom, {100, 298})); // the second rect reaches the bottom
    EXPECT_NEAR(R.geom.bounds.h, 300, 1e-9);
    // negative positions: from the right and bottom
    const auto N = run("rects:-50,-50,40,40", 400, 300);
    EXPECT_NEAR(N.geom.bounds.x, 350, 1e-9);
    EXPECT_NEAR(N.geom.bounds.y, 250, 1e-9);
    // a "-10%" width ends 10 % short of the right edge
    const auto W = run("rects:10,0,-10%,10", 400, 300);
    EXPECT_NEAR(W.geom.bounds.x + W.geom.bounds.w, 360, 1e-9);
}

TEST(ellipse_and_poly) {
    const auto E = run("ellipse", 200, 100);
    EXPECT(verts(E) == static_cast<size_t>(ellipseSegments(100, 50)));
    EXPECT(contains(E.geom, {100, 50}) && !contains(E.geom, {2, 2}));
    const auto EB = run("ellipse:10,10,50,50", 200, 100);
    EXPECT(contains(EB.geom, {35, 35}) && !contains(EB.geom, {100, 50}));
    const auto P = run("poly:0 0,100% 0,50% 100%", 200, 100);
    EXPECT(verts(P) == 3);
    EXPECT(contains(P.geom, {100, 50}) && !contains(P.geom, {10, 90}));
    // poly beside a rect is fine, overlapping it is refused
    EXPECT(!run("rects:0,0,50,50 | poly:60 0,100 0,80 40", 200, 100).none);
    const auto O = run("rect | poly:0 0,10 0,5 5", 200, 100);
    EXPECT(O.none && !O.error.empty());
    EXPECT(run("ellipse | ellipse:0,0,10,10", 200, 100).none);
}

TEST(holes) {
    const auto R = run("rect | hole:40%,40%,20%,20%", 100, 100);
    EXPECT(R.geom.contours.size() == 2);
    EXPECT(!contains(R.geom, {50, 50}));
    EXPECT(contains(R.geom, {10, 10}));
    const auto E = run("ellipse | hole:45,45,10,10", 100, 100);
    EXPECT(!E.none && E.geom.contours.size() == 2);
    EXPECT(!contains(E.geom, {50, 50}));
    EXPECT(contains(E.geom, {30, 50}));
    EXPECT(run("ellipse:0,0,20,20 | hole:50,50,10,10", 100, 100).none); // outside every part
    EXPECT(run("rect | hole:-0,-0,0,0", 100, 100).geom.contours.size() == 1);
    // a hole covering everything: empty, so no shape rather than invisible
    const auto ALL = run("rect | hole:0,0,100%,100%", 100, 100);
    EXPECT(ALL.none && !ALL.error.empty());
}

TEST(input_region) {
    SInputRegion region{.infinite = false, .rects = {{0, 0, 100, 20}, {0, 20, 30, 80}}};
    const auto   R = run("input nodraw", 100, 100, region);
    EXPECT(!R.none && R.nodraw);
    EXPECT(verts(R) == 6);
    EXPECT(contains(R.geom, {10, 90}) && !contains(R.geom, {90, 90}));

    // infinite (the protocol's default): no shape
    const auto INF = run("input", 100, 100, SInputRegion{});
    EXPECT(INF.none && !INF.error.empty());
    // ... and no fault: every `input` window's state before its first
    // commit with a region (the plugin logs it quietly, not as an error)
    EXPECT(INF.pending);
    EXPECT(run("input nodraw", 400, 300, SInputRegion{}).pending);
    EXPECT(run("rect | input", 400, 300, SInputRegion{}).pending);
    // set but empty: no shape, never an invisible window; that is an error
    const auto EMPTY = run("input", 100, 100, SInputRegion{.infinite = false, .rects = {}});
    EXPECT(EMPTY.none && !EMPTY.error.empty() && !EMPTY.pending);
    // so is everything else that leaves a window a rectangle
    EXPECT(!R.pending);
    EXPECT(!run("rect", 0, 100, SInputRegion{}).pending && !run("input", 0, 100, SInputRegion{}).pending);
    EXPECT(!run("poly:5000 5000,5100 5000,5100 5100", 100, 100).pending);
    EXPECT(!run("rect | hole:0,0,100%,100%", 100, 100).pending && !run("blob", 100, 100).pending);
    // clipped to the surface
    const auto CLIP = run("input", 100, 100, SInputRegion{.infinite = false, .rects = {{-50, -50, 400, 400}}});
    EXPECT_NEAR(CLIP.geom.bounds.w, 100, 0);
    EXPECT_NEAR(CLIP.geom.bounds.x, 0, 0);
    // a busy region becomes its bounding box
    SInputRegion busy{.infinite = false, .rects = {}};
    for (int i = 0; i < 40; ++i)
        busy.rects.push_back({i * 2, i % 2 * 10, 1, 1});
    EXPECT(verts(run("input", 100, 100, busy)) == 4);
}

TEST(off) {
    const auto P = parseSpec("off");
    EXPECT(P.error.empty() && P.spec.off);
    const auto R = resolve(P.spec, 100, 100, NO_REGION);
    EXPECT(R.none && R.error.empty());
    EXPECT(!parses("off | rect"));
    EXPECT(!parses("off nodraw"));
}

TEST(parse_errors) {
    EXPECT(!parses(""));
    EXPECT(!parses("   "));
    EXPECT(!parses("blob"));
    EXPECT(!parses("rect | "));
    EXPECT(!parses("| rect"));
    EXPECT(!parses("rect cut:5 | ellipse:0,0,1,1"));
    EXPECT(!parses("rect cut:"));
    EXPECT(!parses("rect cut:/3"));
    EXPECT(!parses("rect cut:-3"));
    EXPECT(!parses("rect cut:3/x"));
    EXPECT(!parses("rect cut:5 round:3"));
    EXPECT(!parses("rect cut:5 cut:3"));
    EXPECT(!parses("rect cut:5%"));
    EXPECT(!parses("hole:0,0,1,1"));
    EXPECT(!parses("rects:0,0,1"));
    EXPECT(!parses("rects:0,0,1,1,1"));
    EXPECT(!parses("rects:0,0,a,1"));
    EXPECT(!parses("rects:0,0,1e999,1"));
    EXPECT(!parses("rects:0,0,nan,1"));
    EXPECT(!parses("rects:0,0,+1,1"));
    EXPECT(!parses("rects:0,0,--1,1"));
    EXPECT(!parses("poly:0 0,1 1"));
    EXPECT(!parses("poly:0 0,1,1 1"));
    EXPECT(!parses("cross:10"));
    EXPECT(!parses("cross:-10,10"));
    EXPECT(!parses("rect:0,0,1,1"));
    EXPECT(!parses("nodraw"));
    std::string longSpec = "rect";
    while (longSpec.size() <= MAX_SPEC_LENGTH)
        longSpec += " nodraw";
    EXPECT(!parses(longSpec));
    std::string rects = "rects:";
    for (size_t i = 0; i <= MAX_RECTS; ++i)
        rects += (i ? ";" : "") + std::to_string(i * 10) + ",0,5,5";
    EXPECT(!parses(rects));
    std::string poly = "poly:";
    for (size_t i = 0; i <= MAX_POINTS; ++i)
        poly += (i ? "," : "") + std::to_string(i) + " " + std::to_string(i * i % 7);
    EXPECT(!parses(poly));
    std::string parts = "rect";
    for (size_t i = 0; i < MAX_PARTS; ++i)
        parts += " | rect";
    EXPECT(!parses(parts));
    // errors are values: every one above came back with a message
    EXPECT(!parseSpec("blob").error.empty());
}

TEST(lenient_spacing) {
    EXPECT(parses("rect|hole:1,1,2,2"));
    EXPECT(parses("  rect  |  hole:1, 1, 2, 2   cut:3  "));
    EXPECT(parses("poly:0 0, 10 0, 5  10"));
}

TEST(resolve_limits) {
    // nine separate pieces: more outlines than allowed, so no shape
    std::string s = "rects:";
    for (int i = 0; i < 9; ++i)
        s += (i ? ";" : "") + std::to_string(i * 20) + ",0,10,10";
    const auto R = run(s, 400, 100);
    EXPECT(R.none && !R.error.empty());
    // a 20-step staircase is one outline of 42 corners; rounded, every
    // one of them an arc, it still fits
    std::string stairs = "rects:";
    for (int i = 0; i < 20; ++i)
        stairs += (i ? ";" : "") + std::to_string(i * 10) + ",0,10," + std::to_string((i + 1) * 10);
    const auto S = run(stairs, 400, 400);
    EXPECT(!S.none && verts(S) == 42);
    EXPECT(!run(stairs + " round:3", 400, 400).none);
    const auto RS = run(stairs + " round:3/3", 400, 400);
    EXPECT(!RS.none && verts(RS) > 42 * 2 && verts(RS) <= MAX_SEGMENTS);
}

// Curves take their segment count from the flatness asked for; a shape
// that would pass the segment limit that way is made coarser, not refused.
TEST(curves_follow_the_flatness_and_fit_the_limit) {
    const auto P = parseSpec("ellipse");
    EXPECT(P.error.empty());
    // the plugin at scale 1.6: a quarter of a device px
    const auto A = resolve(P.spec, 400, 300, NO_REGION, 0.25 / 1.6);
    const auto B = resolve(P.spec, 1800, 1125, NO_REGION, 0.25 / 1.6);
    EXPECT(!A.none && !B.none);
    EXPECT(verts(A) == static_cast<size_t>(ellipseSegments(200, 150, 0.25 / 1.6)) && verts(A) > 32);
    EXPECT(verts(B) > verts(A) && verts(B) <= static_cast<size_t>(ELLIPSE_MAX_SEGS));
    // nonsense flatness: the default
    EXPECT(verts(resolve(P.spec, 400, 300, NO_REGION, 0)) == verts(resolve(P.spec, 400, 300, NO_REGION)));
    EXPECT(verts(resolve(P.spec, 400, 300, NO_REGION, NAN)) == verts(resolve(P.spec, 400, 300, NO_REGION)));

    // four big ellipses side by side at a very fine tolerance: 4 x 256
    // segments asked for, more than the limit; still a shape, coarser
    const auto Q = parseSpec("ellipse:0,0,2000,2000 | ellipse:2000,0,2000,2000 | ellipse:4000,0,2000,2000 | ellipse:6000,0,2000,2000");
    EXPECT(Q.error.empty());
    const auto F = resolve(Q.spec, 8000, 2000, NO_REGION, 0.001);
    EXPECT(!F.none && F.error.empty());
    EXPECT(F.geom.contours.size() == 4 && verts(F) <= MAX_SEGMENTS && verts(F) >= 4 * 64);
    EXPECT(contains(F.geom, {1000, 1000}) && contains(F.geom, {7000, 1000}) && !contains(F.geom, {2000, 5}));

    // round: corners too
    const auto RC = parseSpec("rect round:120");
    EXPECT(verts(resolve(RC.spec, 800, 600, NO_REGION, 0.25 / 2)) > verts(resolve(RC.spec, 800, 600, NO_REGION, 0.25)));

    // the cache keeps them apart
    CShapeCache  c;
    const size_t N1 = verts(c.get("ellipse", 400, 300, NO_REGION, 0.25));
    const size_t N2 = verts(c.get("ellipse", 400, 300, NO_REGION, 0.25 / 1.6));
    EXPECT(N2 > N1 && c.size() == 2);
    EXPECT(verts(c.get("ellipse", 400, 300, NO_REGION, 0.25)) == N1 && c.size() == 2);
}

TEST(window_without_size) {
    EXPECT(run("rect", 0, 100).none);
    EXPECT(run("rect", 100, -1).none);
    EXPECT(run("rect", NAN, 100).none);
    // a box off the window is clipped away: no shape, rather than a window
    // that lets every click through
    EXPECT(run("rects:500,500,10,10", 100, 100).none);
    EXPECT(run("poly:500 500,600 500,550 600", 100, 100).none);
    EXPECT_NEAR(run("rects:50,50,500,500", 100, 100).geom.bounds.w, 50, 0);
    EXPECT(run("rects:10,10,-95,10", 100, 100).none); // negative width
}

TEST(cache) {
    CShapeCache      c;
    SInputRegion     reg{.infinite = false, .rects = {{0, 0, 10, 10}}};
    const SResolved* a = &c.get("rect cut:4", 100, 100, reg);
    const SResolved* b = &c.get("rect cut:4", 100, 100, reg);
    EXPECT(a == b);
    EXPECT(c.size() == 1);
    const auto& d = c.get("rect cut:4", 101, 100, reg);
    EXPECT(c.size() == 2);
    EXPECT_NEAR(d.geom.bounds.w, 101, 0);
    // the region counts only through `input`, but it is part of the key
    reg.rects[0].w = 11;
    (void)c.get("rect cut:4", 100, 100, reg);
    EXPECT(c.size() == 3);
    const auto& bad = c.get("blob", 100, 100, reg);
    EXPECT(bad.none && !bad.error.empty());
    for (int i = 0; i < 200; ++i)
        (void)c.get("rect", 100 + i, 100, reg);
    EXPECT(c.size() <= 64);
    c.clear();
    EXPECT(c.size() == 0);
}

// The outline's cached picture is keyed by geom.hash (ShapeDecoration.cpp):
// every change of shape at one size must change it, or set() would keep
// showing the old outline, and the same shape again must not, or every
// frame would draw it anew. The specs are the VM suite's shape matrix.
TEST(shape_change_changes_hash) {
    const char* SPECS[] = {"rect cut:14", "cross:60%,40% cut:12", "ellipse", "poly:50% 0,100% 100%,0 100%", "rect | hole:30%,30%,40%,40%", "rect round:30",
                           "rects:0,0,100%,48;0,48,240,-0 round:10", "rect"};
    std::vector<uint64_t> seen;
    for (const char* s : SPECS) {
        const auto A = run(s, 400, 300);
        EXPECT(!A.none);
        EXPECT(A.geom.hash == run(s, 400, 300).geom.hash);
        for (const auto h : seen)
            EXPECT(h != A.geom.hash);
        seen.push_back(A.geom.hash);
    }
    // an `input` shape follows the region: another region, another outline
    const SInputRegion R1{.infinite = false, .rects = {{0, 0, 200, 300}}};
    const SInputRegion R2{.infinite = false, .rects = {{0, 0, 200, 300}, {200, 100, 200, 100}}};
    EXPECT(run("input", 400, 300, R1).geom.hash != run("input", 400, 300, R2).geom.hash);
    EXPECT(regionHash(R1) != regionHash(R2));
}
