// hyprland-plugin/tests/draw_logic_test.cpp
// Not part of the plugin build. Run from hyprland-plugin/ with
//   g++ -std=c++26 -fsanitize=address,undefined tests/draw_logic_test.cpp tests/check_main.cpp -o /tmp/crit-shape-tests && /tmp/crit-shape-tests
// What the decorations decide without Hyprland: what is drawn, the size of
// its picture, the focus fade, a window's alpha on a shadow, and how a
// shadow's colour is premultiplied.
#include "check.hpp"

#include "../shape/DrawLogic.hpp"

#include <cmath>
#include <limits>

using namespace CritShape;

TEST(border_size_0_draws_no_border_but_the_shadow) {
    SDrawOptions o{.borderSize = 0, .range = 20};
    EXPECT(drawMode(true, o) == DRAW_NONE);
    EXPECT(drawMode(false, o) == DRAW_SHADOW);
    o.borderSize = -3; // a rule may say anything
    EXPECT(drawMode(true, o) == DRAW_NONE);
    o.borderSize = 1;
    EXPECT(drawMode(true, o) == DRAW_BORDER);
    EXPECT(drawMode(false, o) == DRAW_SHADOW);
}

TEST(what_each_decoration_draws) {
    SDrawOptions o{.borderSize = 3, .range = 20};
    EXPECT(drawMode(true, o) == DRAW_BORDER);
    EXPECT(drawMode(false, o) == DRAW_SHADOW);
    // the switches
    o.shadow = false;
    EXPECT(drawMode(true, o) == DRAW_BORDER);
    EXPECT(drawMode(false, o) == DRAW_NONE);
    o.shadow = true;
    o.range  = 0;
    EXPECT(drawMode(false, o) == DRAW_NONE);
    o.range = 20;
    o.draw  = false;
    EXPECT(drawMode(true, o) == DRAW_NONE);
    EXPECT(drawMode(false, o) == DRAW_NONE);
    // the debug line stands in for the border, also where there is none,
    // and takes the shadow away
    o.debug = true;
    EXPECT(drawMode(true, o) == DRAW_DEBUG);
    EXPECT(drawMode(false, o) == DRAW_NONE);
    o.draw       = true;
    o.borderSize = 0;
    EXPECT(drawMode(true, o) == DRAW_DEBUG);
    EXPECT(drawMode(false, o) == DRAW_NONE);
}

TEST(margin_holds_what_is_drawn) {
    EXPECT_NEAR(drawMargin(DRAW_BORDER, 3, 20, 30, -40), 5.0, 1e-12);
    EXPECT_NEAR(drawMargin(DRAW_DEBUG, 3, 20, 30, -40), 2.0, 1e-12);
    // the shadow: the border, its range, and the offset whichever way it points
    EXPECT_NEAR(drawMargin(DRAW_SHADOW, 3, 20, 30, -40), 3 + 20 + 40 + 2.0, 1e-12);
    EXPECT_NEAR(drawMargin(DRAW_SHADOW, 0, 20, 0, 0), 22.0, 1e-12);
    EXPECT_NEAR(drawMargin(DRAW_SHADOW, -5, -1, 0, 0), 2.0, 1e-12);
}

TEST(picture_is_whole_px_and_too_large_past_the_limit) {
    // a 300x200 shape with a 3 px border: its bounds grown by 5, and 2
    // device px more on every side
    const auto P = pictureOf(-5, -5, 310, 210, 2.0);
    EXPECT(P.x0 == -12.0 && P.y0 == -12.0 && P.w == 624.0 && P.h == 424.0);
    EXPECT(!tooLarge(P, MAX_PICTURE));
    // at a fractional scale still whole px, and holding the scaled box
    const auto Q = pictureOf(-5.3, -5.3, 310.6, 210.6, 1.6);
    EXPECT(Q.x0 == std::floor(Q.x0) && Q.w == std::floor(Q.w) && Q.h == std::floor(Q.h));
    EXPECT(Q.x0 <= -5.3 * 1.6 - 2 && Q.x0 + Q.w >= (310.6 - 5.3) * 1.6 + 2);

    // the README's figures: about 5100 logical px wide at scale 1.6 is the
    // last a border fits, and its shadow (range 20) no longer does
    const auto fits = [](double w, eDrawMode mode) {
        const double M = drawMargin(mode, 3, 20, 0, 0);
        return !tooLarge(pictureOf(-M, -M, w + 2 * M, 300 + 2 * M, 1.6), MAX_PICTURE);
    };
    EXPECT(fits(5100, DRAW_BORDER));
    EXPECT(!fits(5100, DRAW_SHADOW));
    EXPECT(!fits(5300, DRAW_BORDER));
    EXPECT(fits(5000, DRAW_SHADOW));
    // exactly the limit fits, one px more doesn't; either side counts
    EXPECT(!tooLarge(SPicture{0, 0, 8192, 100}, MAX_PICTURE));
    EXPECT(tooLarge(SPicture{0, 0, 8193, 100}, MAX_PICTURE));
    EXPECT(tooLarge(SPicture{0, 0, 100, 8193}, MAX_PICTURE));
    EXPECT(tooLarge(SPicture{0, 0, 5000, 100}, 4096)); // a GPU with smaller textures
    // a size to allocate: a px a side at least, and a number
    EXPECT(sized(SPicture{0, 0, 1, 1}));
    EXPECT(!sized(SPicture{0, 0, 0.5, 100}));
    EXPECT(!sized(SPicture{0, 0, 100, 0}));
    EXPECT(!sized(SPicture{0, 0, -4, 100}));
    {
        // a NaN shadow offset (Hyprland's config takes one) reaches the
        // picture's size: not sized, so no framebuffer is asked for
        const double NaN = std::numeric_limits<double>::quiet_NaN();
        const double M   = drawMargin(DRAW_SHADOW, 3, 20, NaN, 0);
        const auto   P   = pictureOf(-M, -M, 300 + 2 * M, 200 + 2 * M, 1.6);
        EXPECT(!sized(P));
        EXPECT(!sized(SPicture{0, 0, NaN, 100}));
        EXPECT(!sized(SPicture{0, 0, 100, NaN}));
        // which is why the offset is asked first: a NaN in y alone is lost
        // in the margin's max()
        EXPECT(std::isfinite(drawMargin(DRAW_SHADOW, 3, 20, 0, NaN)));
        EXPECT(!offsetOk(NaN, 0));
        EXPECT(!offsetOk(0, NaN));
        EXPECT(!offsetOk(std::numeric_limits<double>::infinity(), 0));
        EXPECT(!offsetOk(0, -std::numeric_limits<double>::infinity()));
        EXPECT(offsetOk(0, 0));
        EXPECT(offsetOk(-30, 40.5));
        // an endless one is too large, as any other
        const double INF = std::numeric_limits<double>::infinity();
        EXPECT(tooLarge(SPicture{0, 0, INF, 100}, MAX_PICTURE));
    }
}

TEST(fade_runs_from_the_first_frame_to_its_target) {
    SFade f;
    // the first question settles it where the window stands
    auto a = f.at(0.F, 1000, 500);
    EXPECT(a.value == 0.F && !a.running);
    a = f.at(0.F, 5000, 500);
    EXPECT(a.value == 0.F && !a.running);

    // focus: the very first frame is still the old colour and must ask for
    // another (a fade that is not "running" at its start is never drawn)
    a = f.at(1.F, 6000, 500);
    EXPECT(a.value == 0.F);
    EXPECT(a.running);
    a = f.at(1.F, 6250, 500);
    EXPECT_NEAR(a.value, 0.5, 1e-3);
    EXPECT(a.running);
    a = f.at(1.F, 6499, 500);
    EXPECT(a.value < 1.F && a.running);
    // at its end exactly the target, and no frame after it
    a = f.at(1.F, 6500, 500);
    EXPECT(a.value == 1.F && !a.running);
    a = f.at(1.F, 99999, 500);
    EXPECT(a.value == 1.F && !a.running);
}

TEST(fade_comes_in_steps_and_ends_on_the_target) {
    // every value is a whole step, so the picture drawn for a value is the
    // picture of its step; the frames just before the end are either a
    // step away from the target or still running towards it, never a
    // fraction of a step from it and done
    for (const float TARGET : {0.F, 1.F}) {
        SFade f;
        f.at(1.F - TARGET, 0, 3000);
        f.at(TARGET, 0, 3000);
        for (int64_t t = 0; t <= 3100; ++t) {
            const auto A = f.at(TARGET, t, 3000);
            EXPECT(A.value * FADE_STEPS == std::round(A.value * FADE_STEPS));
            EXPECT(A.running == (t < 3000));
            if (!A.running)
                EXPECT(A.value == TARGET);
        }
    }
}

TEST(fade_that_is_over_does_not_start_again) {
    // a jump while animations are off, then the animation switched on: the
    // colour stays where it is (it used to run the fade it had skipped)
    SFade f;
    f.at(0.F, 0, 0);
    auto a = f.at(1.F, 1000, 0);
    EXPECT(a.value == 1.F && !a.running);
    a = f.at(1.F, 1300, 1000);
    EXPECT(a.value == 1.F && !a.running);
    a = f.at(1.F, 1400, 3000);
    EXPECT(a.value == 1.F && !a.running);
    // a fade that ran to its end, then a longer animation
    f.at(0.F, 2000, 500);
    a = f.at(0.F, 2600, 500);
    EXPECT(a.value == 0.F && !a.running);
    a = f.at(0.F, 2700, 5000);
    EXPECT(a.value == 0.F && !a.running);
}

TEST(fade_turns_round_from_where_it_stands) {
    SFade f;
    f.at(0.F, 0, 1000);
    f.at(1.F, 100, 1000);
    auto a = f.at(1.F, 400, 1000);
    EXPECT_NEAR(a.value, 0.3, 1e-3);
    // focus lost again 300 ms in: back from 0.3, not from 1
    a = f.at(0.F, 400, 1000);
    EXPECT_NEAR(a.value, 0.3, 1e-3);
    EXPECT(a.running);
    a = f.at(0.F, 900, 1000);
    EXPECT_NEAR(a.value, 0.15, 1e-3);
    a = f.at(0.F, 1400, 1000);
    EXPECT(a.value == 0.F && !a.running);
}

TEST(fade_without_an_animation_jumps) {
    for (const double D : {0.0, -5.0, std::numeric_limits<double>::quiet_NaN()}) {
        SFade f;
        f.at(0.F, 0, D);
        auto a = f.at(1.F, 10, D);
        EXPECT(a.value == 1.F && !a.running);
        a = f.at(0.F, 10, D);
        EXPECT(a.value == 0.F && !a.running);
    }
    // the animation switched off in the middle of a fade: at the target at once
    SFade f;
    f.at(0.F, 0, 1000);
    f.at(1.F, 0, 1000);
    EXPECT(f.at(1.F, 500, 1000).running);
    const auto A = f.at(1.F, 501, 0);
    EXPECT(A.value == 1.F && !A.running);
}

TEST(fade_always_ends) {
    // whatever the start and the frame times, a fade reaches its target
    // exactly and stops asking for frames (it would redraw for ever)
    for (int from = 0; from < 50; ++from) {
        SFade f;
        f.at(0.F, 0, 700);
        f.at(1.F, 0, 700);
        f.at(0.F, from * 13, 700); // turned round somewhere
        int64_t t      = from * 13;
        int     frames = 0;
        for (;; ++frames) {
            const auto A = f.at(0.F, t, 700);
            EXPECT(A.value >= 0.F && A.value <= 1.F);
            if (!A.running) {
                EXPECT(A.value == 0.F);
                break;
            }
            if (frames > 200)
                break;
            t += 7;
        }
        EXPECT(frames <= 101);
    }
}

TEST(alpha_goes_into_the_picture_once_it_stands) {
    // plain premultiplication: the same picture either way, never drawn again for it
    int  last = 255;
    auto a    = splitAlpha(false, 0.6F, last);
    EXPECT(a.inPicture == 1.F && a.onPicture == 0.6F && !a.moving);

    // linear light, an opaque window: nothing to wait for
    last = 255;
    a    = splitAlpha(true, 1.F, last);
    EXPECT(a.inPicture == 1.F && a.onPicture == 1.F && !a.moving);

    // a window fading to 0.6: while it moves, the picture for 1 with the
    // alpha on it, and a frame is asked for; once it has stood for a frame
    // the picture is drawn for 0.6
    a = splitAlpha(true, 0.9F, last);
    EXPECT(a.inPicture == 1.F && a.onPicture == 0.9F && a.moving);
    a = splitAlpha(true, 0.7F, last);
    EXPECT(a.inPicture == 1.F && a.onPicture == 0.7F && a.moving);
    a = splitAlpha(true, 0.6F, last);
    EXPECT(a.inPicture == 1.F && a.onPicture == 0.6F && a.moving);
    a = splitAlpha(true, 0.6F, last);
    EXPECT_NEAR(a.inPicture, 0.6, 1e-6);
    EXPECT(a.onPicture == 1.F && !a.moving);
    a = splitAlpha(true, 0.6F, last);
    EXPECT_NEAR(a.inPicture, 0.6, 1e-6);
    EXPECT(!a.moving);

    // out of range or not a number: clamped, never past 1
    last = 255;
    a    = splitAlpha(true, 7.F, last);
    EXPECT(a.inPicture == 1.F && a.onPicture == 1.F && !a.moving);
    a = splitAlpha(true, std::numeric_limits<float>::quiet_NaN(), last);
    EXPECT(a.onPicture == 0.F && a.inPicture == 1.F);
    a = splitAlpha(false, -1.F, last);
    EXPECT(a.onPicture == 0.F);
}

TEST(transfer_follows_hyprlands_shadow_shader) {
    // colour management off, or a linear target: plain rgb * a
    EXPECT(!transferOf(false, TF_SRGB).on());
    EXPECT(!transferOf(true, TF_EXT_LINEAR).on());
    EXPECT(!transferOf(true, TF_LINEAR).on());
    EXPECT(!transferOf(true, 11).on()); // PQ: not followed
    EXPECT(!transferOf(true, 13).on()); // HLG
    EXPECT(transferOf(true, TF_SRGB).on());
    EXPECT(transferOf(true, TF_EXT_SRGB).on());
    EXPECT_NEAR(transferOf(true, TF_GAMMA22).gamma, 2.2, 1e-6);
    EXPECT_NEAR(transferOf(true, TF_GAMMA28).gamma, 2.8, 1e-6);
    EXPECT(transferOf(true, TF_BT1886).on() && transferOf(true, TF_ST240).on());

    // each curve and its inverse undo each other, and meet at the toe's end
    for (const int TF : {TF_SRGB, TF_GAMMA22, TF_GAMMA28, TF_BT1886, TF_ST240}) {
        const auto T = transferOf(true, TF);
        for (double c = 0; c <= 1.0; c += 1.0 / 64)
            EXPECT_NEAR(tfFromLinear(T, tfToLinear(T, c)), c, 1e-6);
        EXPECT_NEAR(tfFromLinear(T, T.cut * 0.999999), tfFromLinear(T, T.cut * 1.000001 + 1e-12), 2e-3);
        // an opaque colour is itself, no alpha is nothing
        EXPECT_NEAR(premultiplied(T, 0.25, 1.0), 0.25, 1e-6);
        EXPECT_NEAR(premultiplied(T, 0.25, 0.0), 0.0, 1e-9);
        EXPECT_NEAR(premultiplied(T, 0.0, 0.5), 0.0, 1e-9);
    }
    const STransfer PLAIN;
    EXPECT_NEAR(premultiplied(PLAIN, 0.5, 0.25), 0.125, 1e-12);
}

TEST(premultiplied_gives_what_hyprland_put_on_screen) {
    // Hyprland's own shadow on a 128 grey background (sRGB target, colour
    // management on), read off screenshots of the test VM: the solid part
    // of the shadow, by exact RGB. Channels that are 0 or 1 pass Hyprland's
    // OkLab round trip unchanged, so these need nothing else.
    const auto T      = transferOf(true, TF_SRGB);
    const auto screen = [&](double c, int alpha255) {
        const double A = alpha255 / 255.0;
        return 255.0 * premultiplied(T, c, A) + 128.0 * (1.0 - A);
    };
    // rgba(ff000080): (252, 64, 64); plain rgb * a would give (192, 64, 64)
    EXPECT_NEAR(screen(1.0, 0x80), 252.0, 1.0);
    EXPECT_NEAR(screen(0.0, 0x80), 64.0, 1.0);
    // rgba(ffffff60): 245; plain: 176
    EXPECT_NEAR(screen(1.0, 0x60), 245.0, 1.0);
    // rgba(4080ff10), blue: 191; plain: 136
    EXPECT_NEAR(screen(1.0, 0x10), 191.0, 1.0);
    // rgba(4080ff40), blue: 233; plain: 160
    EXPECT_NEAR(screen(1.0, 0x40), 233.0, 1.0);
    // black is the same either way
    EXPECT_NEAR(screen(0.0, 0x10), 128.0 * (1.0 - 16 / 255.0), 1e-9);

    const STransfer PLAIN;
    EXPECT_NEAR(255.0 * premultiplied(PLAIN, 1.0, 0x80 / 255.0) + 128.0 * (1.0 - 0x80 / 255.0), 192.0, 1.0);
}
