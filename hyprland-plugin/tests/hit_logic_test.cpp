// hyprland-plugin/tests/hit_logic_test.cpp
// Not part of the plugin build. Run from hyprland-plugin/ with
//   g++ -std=c++26 -fsanitize=address,undefined tests/hit_logic_test.cpp shape/ShapeSpec.cpp shape/ShapeGeom.cpp tests/check_main.cpp -o /tmp/crit-shape-tests && /tmp/crit-shape-tests
// The windowAtInternal hook's decision against a fake window stack: fakes
// stand in for CWindow, the original function and the lookups.
#include "check.hpp"

#include "../shape/HitLogic.hpp"
#include "../shape/ShapeSpec.hpp"

#include <string>
#include <vector>

using namespace CritShape;

namespace {
    struct SFake {
        std::string name;
        BoxD        current{}; // geometricBox(GEOMETRIC_CURRENT)
        BoxD        goal{};    // where an animation is heading: never used
        Vec2        surfaceOffset{};
        Vec2        scale{1, 1};
        ShapeGeom   shape{}; // empty: not shaped
        bool        eligible = true;
        double      grab     = 0;
        BoxD        popup{0, 0, 0, 0};
    };
    using W = const SFake*;

    // the original windowAtInternal, reduced: the topmost window whose
    // CURRENT box (grown by its grab area) holds the point, skipping ignore
    struct SWorld {
        std::vector<SFake> stack; // top first
        int                origCalls = 0;
        std::vector<W>     ignoredSeen;

        W                  orig(const Vec2& p, W ignore) {
            ++origCalls;
            ignoredSeen.push_back(ignore);
            for (const auto& w : stack) {
                if (&w == ignore)
                    continue;
                const auto& B = w.current;
                if (p.x >= B.x - w.grab && p.y >= B.y - w.grab && p.x < B.x + B.w + w.grab && p.y < B.y + B.h + w.grab)
                    return &w;
            }
            return nullptr;
        }

        W hit(const Vec2& p, W ignore = nullptr, int* depthIn = nullptr) {
            int  local = 0;
            int& depth = depthIn ? *depthIn : local;
            return passThrough<W>(
                p, ignore, [&](W ign) { return orig(p, ign); },
                [&](W w) {
                    SHitShape s;
                    if (w->eligible && !w->shape.empty())
                        s.shape = &w->shape;
                    s.boxPos        = {w->current.x, w->current.y};
                    s.surfaceOffset = w->surfaceOffset;
                    s.scale         = w->scale;
                    s.grab          = w->grab;
                    return s;
                },
                [&](W w) {
                    const auto& B = w->popup;
                    return B.w > 0 && p.x >= B.x && p.y >= B.y && p.x < B.x + B.w && p.y < B.y + B.h;
                },
                depth);
        }
    };

    ShapeGeom shapeOf(const std::string& spec, double w, double h) {
        const auto P = parseSpec(spec);
        return resolve(P.spec, w, h, {}).geom;
    }

    // a 100x100 cross-shaped window at (100,100) over a plain one below
    SWorld crossOverPlain() {
        SWorld s;
        s.stack.push_back({.name = "cross", .current = {100, 100, 100, 100}, .goal = {500, 500, 100, 100}, .shape = shapeOf("cross:40,40", 100, 100)});
        s.stack.push_back({.name = "below", .current = {0, 0, 400, 400}});
        return s;
    }
}

TEST(empty_corner_passes_to_the_window_below) {
    auto    s = crossOverPlain();
    const W r = s.hit({105, 105});
    EXPECT(r && r->name == "below");
    EXPECT(s.origCalls == 2);
    // the second call ignored the shaped window
    EXPECT(s.ignoredSeen.size() == 2 && s.ignoredSeen[1] == &s.stack[0]);
}

TEST(inside_the_shape_stays) {
    auto    s = crossOverPlain();
    const W r = s.hit({150, 150});
    EXPECT(r && r->name == "cross");
    EXPECT(s.origCalls == 1);
    EXPECT(s.hit({150, 101})->name == "cross"); // the vertical arm's top
    EXPECT(s.hit({101, 150})->name == "cross"); // the horizontal arm's left
}

TEST(a_caller_ignore_window_is_never_overridden) {
    // a drag passes the dragged window as ignoreWindow; the corner of the
    // shaped window under it must come back unchanged, ignore intact
    auto s = crossOverPlain();
    s.stack.push_back({.name = "dragged", .current = {0, 0, 10, 10}});
    const W DRAGGED = &s.stack[2];
    const W r       = s.hit({105, 105}, DRAGGED);
    EXPECT(r && r->name == "cross");
    EXPECT(s.origCalls == 1);
    EXPECT(s.ignoredSeen.size() == 1 && s.ignoredSeen[0] == DRAGGED);
}

TEST(the_current_box_is_the_origin) {
    // the window animates towards `goal`; Hyprland hit-tests CURRENT
    auto s             = crossOverPlain();
    s.stack[0].current = {130, 120, 100, 100};
    EXPECT(s.hit({135, 125})->name == "below"); // local (5,5): empty corner
    EXPECT(s.hit({180, 170})->name == "cross"); // local (50,50)
    // a point that would be inside measured from the goal box, or from the
    // old box, is judged by CURRENT only
    EXPECT(s.hit({131, 121})->name == "below");
}

TEST(surface_offset) {
    // the xdg geometry sits 10,10 inside the surface: the shape is
    // surface-local, the box is the geometry
    SWorld s;
    s.stack.push_back({.name = "w", .current = {100, 100, 100, 100}, .surfaceOffset = {10, 10}, .shape = shapeOf("rects:10,10,50,50", 120, 120)});
    s.stack.push_back({.name = "below", .current = {0, 0, 400, 400}});
    EXPECT(s.hit({105, 105})->name == "w");     // surface (15,15): inside
    EXPECT(s.hit({155, 155})->name == "below"); // surface (65,65): outside
}

TEST(border_grab_area_keeps_the_outline) {
    auto s          = crossOverPlain();
    s.stack[0].grab = 5;
    // 3 px left of the vertical arm (x 30..70 local), in the empty corner
    EXPECT(s.hit({127, 110})->name == "cross");
    // 8 px away: past the grab area
    EXPECT(s.hit({122, 110})->name == "below");
    s.stack[0].grab = 0;
    EXPECT(s.hit({129, 110})->name == "below");
    // a point 3 px from the diagonal of a cut corner, outside it
    SWorld c;
    c.stack.push_back({.name = "cut", .current = {0, 0, 100, 100}, .shape = shapeOf("rect cut:20", 100, 100), .grab = 4});
    c.stack.push_back({.name = "below", .current = {-50, -50, 400, 400}});
    EXPECT(c.hit({8, 8})->name == "cut");   // distance to x+y=20: 4/sqrt2 = 2.8
    EXPECT(c.hit({3, 3})->name == "below"); // 14/sqrt2 = 9.9
}

TEST(a_popup_keeps_the_point) {
    auto s           = crossOverPlain();
    s.stack[0].popup = {100, 100, 20, 20};
    EXPECT(s.hit({105, 105})->name == "cross");
}

TEST(not_eligible_or_no_shape_stays) {
    auto s              = crossOverPlain();
    s.stack[0].eligible = false;
    EXPECT(s.hit({105, 105})->name == "cross");
    EXPECT(s.origCalls == 1);
    s.stack[0].eligible = true;
    s.stack[0].shape    = {};
    EXPECT(s.hit({105, 105})->name == "cross");
}

TEST(nothing_below_gives_null) {
    SWorld s;
    s.stack.push_back({.name = "cross", .current = {100, 100, 100, 100}, .shape = shapeOf("cross:40,40", 100, 100)});
    EXPECT(s.hit({105, 105}) == nullptr);
    EXPECT(s.hit({50, 50}) == nullptr); // not over any window at all
    EXPECT(s.origCalls == 3);
}

TEST(nested_call_is_left_alone_and_depth_restored) {
    auto s     = crossOverPlain();
    int  depth = 1;
    EXPECT(s.hit({105, 105}, nullptr, &depth)->name == "cross");
    EXPECT(depth == 1);
    depth = 0;
    EXPECT(s.hit({105, 105}, nullptr, &depth)->name == "below");
    EXPECT(depth == 0);
}

TEST(one_level_only) {
    // two shaped windows stacked; the point is in both of their empty
    // corners: the second is returned as Hyprland found it
    SWorld s;
    s.stack.push_back({.name = "top", .current = {100, 100, 100, 100}, .shape = shapeOf("cross:40,40", 100, 100)});
    s.stack.push_back({.name = "middle", .current = {100, 100, 100, 100}, .shape = shapeOf("cross:40,40", 100, 100)});
    s.stack.push_back({.name = "bottom", .current = {0, 0, 400, 400}});
    EXPECT(s.hit({105, 105})->name == "middle");
    EXPECT(s.origCalls == 2);
}

TEST(darkroom_input_region) {
    // `input nodraw` over a plate and a tray of the region
    SInputRegion reg{.infinite = false, .rects = {{0, 0, 300, 200}, {300, 50, 60, 100}}};
    const auto   R = resolve(parseSpec("input nodraw").spec, 360, 200, reg);
    EXPECT(!R.none && R.nodraw);
    SWorld s;
    s.stack.push_back({.name = "darkroom", .current = {0, 0, 360, 200}, .shape = R.geom});
    s.stack.push_back({.name = "below", .current = {0, 0, 1000, 1000}});
    EXPECT(s.hit({330, 20})->name == "below");     // above the tray
    EXPECT(s.hit({330, 100})->name == "darkroom"); // on the tray
    EXPECT(s.hit({100, 100})->name == "darkroom"); // on the plate
}

// The pointer follows the outline that is drawn: a large ellipse (as many
// segments as its size takes, at the flatness the plugin asks for at scale
// 1.6) gives up a point one px outside the true curve and keeps one a px
// inside, all the way round. With 32 segments the facets were up to 2 px
// inside the curve here.
TEST(a_large_ellipse_passes_and_keeps_along_the_true_curve) {
    const double W = 1800, H = 1125;
    const auto   P = parseSpec("ellipse");
    SWorld       s;
    s.stack.push_back({.name = "ellipse", .current = {100, 100, W, H}, .shape = resolve(P.spec, W, H, {}, 0.25 / 1.6).geom});
    s.stack.push_back({.name = "below", .current = {0, 0, 2000, 2000}});
    int wrong = 0;
    for (int i = 0; i < 360; ++i) {
        const double T  = 6.283185307179586 * (i + 0.41) / 360;
        const double EX = W / 2 * std::cos(T), EY = H / 2 * std::sin(T);
        double       nx = EX / (W * W / 4), ny = EY / (H * H / 4);
        const double L  = std::hypot(nx, ny);
        nx /= L;
        ny /= L;
        const auto IN  = s.hit({100 + W / 2 + EX - nx, 100 + H / 2 + EY - ny});
        const auto OUT = s.hit({100 + W / 2 + EX + nx, 100 + H / 2 + EY + ny});
        if (!IN || IN->name != std::string{"ellipse"})
            ++wrong;
        if (!OUT || OUT->name != std::string{"below"})
            ++wrong;
    }
    EXPECT(wrong == 0);
}

TEST(a_box_animating_to_another_size_stretches_the_shape) {
    // the shape was resolved at the committed 100x100; the box is halfway
    // through growing to 200x200 from its top left: 0.5 shape px per box px
    SWorld s;
    s.stack.push_back({.name = "cross", .current = {100, 100, 200, 200}, .scale = {0.5, 0.5}, .shape = shapeOf("cross:40,40", 100, 100)});
    s.stack.push_back({.name = "below", .current = {0, 0, 400, 400}});
    EXPECT(s.hit({150, 150})->name == "below"); // shape (25,25): empty corner
    EXPECT(s.hit({200, 200})->name == "cross"); // shape (50,50): the middle
    EXPECT(s.hit({150, 110})->name == "below"); // shape (25,5): left of the arm (30..70)
    EXPECT(s.hit({190, 110})->name == "cross"); // shape (45,5): on the arm
}
