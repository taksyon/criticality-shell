// hyprland-plugin/tests/shaped_logic_test.cpp
// Not part of the plugin build. Run from hyprland-plugin/ with
// g++ -std=c++26 -fsanitize=address,undefined tests/shaped_logic_test.cpp tests/check_main.cpp -o /tmp/crit-plugin-tests && /tmp/crit-plugin-tests
// When a window of hyprshapes' counts as shaped here (ShapedLogic.hpp).
#include "check.hpp"

#include "../ShapedLogic.hpp"

using namespace Shaped;

namespace {
    // floating with a shape: the plain case, drawn in it
    SWindow floating() {
        return {.decorated = true, .floating = true};
    }
}

TEST(names_of_the_decorations) {
    EXPECT(isShapeDecoration("hyprshapes border"));
    EXPECT(isShapeDecoration("hyprshapes shadow"));
    EXPECT(!isShapeDecoration("hyprshapes")); // not one of its two
    EXPECT(!isShapeDecoration("Border"));
    EXPECT(!isShapeDecoration("my hyprshapes border"));
    EXPECT(!isShapeDecoration(""));
}

TEST(no_shape_no_matter_what) {
    EXPECT(!drawn({}, {}));
    EXPECT(!drawn({.floating = true}, {.onTiled = true, .onMaximised = true}));
}

TEST(floating_is_shaped) {
    EXPECT(drawn(floating(), {}));
    EXPECT(drawn(floating(), {.onTiled = true}));
}

TEST(tiled_only_when_asked) {
    const SWindow TILED{.decorated = true};
    EXPECT(!drawn(TILED, {}));
    EXPECT(!drawn(TILED, {.onMaximised = true}));
    EXPECT(drawn(TILED, {.onTiled = true}));
}

TEST(maximised_only_when_asked) {
    // whether it floats or is tiled under it says nothing
    for (const bool FLOATS : {false, true}) {
        const SWindow MAX{.decorated = true, .maximised = true, .floating = FLOATS};
        EXPECT(!drawn(MAX, {}));
        EXPECT(!drawn(MAX, {.onTiled = true}));
        EXPECT(drawn(MAX, {.onMaximised = true}));
    }
}

TEST(never_x11_grouped_or_fullscreen) {
    const SOptions ALL{.onTiled = true, .onMaximised = true};
    auto           w = floating();
    w.x11            = true;
    EXPECT(!drawn(w, ALL));
    w         = floating();
    w.grouped = true;
    EXPECT(!drawn(w, ALL));
    w            = floating();
    w.fullscreen = true;
    EXPECT(!drawn(w, ALL));
}
