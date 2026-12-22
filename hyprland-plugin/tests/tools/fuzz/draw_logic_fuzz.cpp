// hyprland-plugin/tests/tools/fuzz/draw_logic_fuzz.cpp
// Hostile inputs to shape/DrawLogic.hpp: what has to hold whatever the
// config, the clock and a window's alpha are. fuzz.hpp has the harness.
#include "shape/DrawLogic.hpp"

#include "fuzz.hpp"

using namespace CritShape;
using fuzz::hostile, fuzz::rng, fuzz::INF, fuzz::NaN;

// SFade as the plugin calls it: a target of 0 or 1, a steady clock that
// only moves forward, a duration that may be anything from one call to the
// next. The value is in 0..1 on a whole step, and once the duration stays
// finite the fade ends within it.
FUZZ(fade_with_a_sane_clock, 30) {
    SFade   f;
    int64_t t      = static_cast<int64_t>(rng() % 1000000);
    float   target = static_cast<float>(rng() & 1);
    for (int i = 0; i < 400; ++i) {
        if (rng() % 7 == 0)
            target = 1.F - target;
        double d;
        switch (rng() % 6) {
            case 0: d = hostile(); break;
            case 1: d = 0.0; break;
            default: d = static_cast<double>(rng() % 10001); break;
        }
        t += static_cast<int64_t>(rng() % 3 == 0 ? 0 : rng() % 40); // time may stand still, never goes back
        const auto A = f.at(target, t, d);
        if (!(A.value >= 0.F && A.value <= 1.F))
            fuzz::bad("fade value outside 0..1", "value %g duration %g", A.value, d);
        if (A.value * FADE_STEPS != std::round(A.value * FADE_STEPS))
            fuzz::bad("fade value not a whole step", "value %.9g", A.value);
        if (!A.running && A.value != target)
            fuzz::bad("fade over but not on its target", "value %g target %g duration %g", A.value, target, d);
    }
    // now the target is held, with a finite duration: over by start + duration
    const double D      = static_cast<double>(1 + rng() % 10000);
    int          frames = 0;
    bool         over   = !f.at(target, t, D).running;
    for (int64_t s = t; !over && frames < 20000; ++frames) {
        s += 1 + static_cast<int64_t>(rng() % 16);
        over = !f.at(target, s, D).running;
        if (!over && static_cast<double>(s - t) > D + 1)
            break;
    }
    if (!over)
        fuzz::bad("fade did not end within its duration", "duration %g frames %d", D, frames);
    // over is over: nothing starts it again but another target
    for (int i = 0; i < 20; ++i)
        if (f.at(target, t + 100000 + i, hostile()).running)
            fuzz::bad("a fade that was over runs again");
}

// SFade with anything: times that jump back or sit at the ends of their
// type, any duration, a target that is not 0 or 1. Nothing is asked of the
// values: this one is for the sanitizers.
FUZZ(fade_with_anything, 18) {
    SFade f;
    for (int i = 0; i < 64; ++i) {
        const float tg = rng() % 5 == 0 ? static_cast<float>(hostile()) : static_cast<float>(rng() & 1);
        (void)f.at(tg, fuzz::hostileTime(), hostile());
    }
}

// What the fade does with inputs the plugin never gives it, written down
// so a change shows: none of these is a fault.
FUZZ(fade_known_limits, 0) {
    SFade g;
    g.at(0.F, 0, INF);
    g.at(1.F, 1, INF);
    if (g.at(1.F, std::numeric_limits<int64_t>::max() / 2, INF).running)
        fuzz::note("a fade with an infinite duration runs for ever");
    SFade h;
    h.at(0.F, 0, 1000);
    if (h.at(static_cast<float>(NaN), 10, 1000).running && h.at(static_cast<float>(NaN), 1000000, 1000).running)
        fuzz::note("a fade to a NaN target runs for ever");
    SFade k;
    k.at(0.F, 1000000, 500);
    k.at(1.F, 1000000, 500);
    if (k.at(1.F, 0, 500).running && k.at(1.F, 999999, 500).running && !k.at(1.F, 1000500, 500).running)
        fuzz::note("a clock that jumps back keeps a fade running until it has caught up");
}

// splitAlpha with any float and any `last`
FUZZ(alpha_split, 10) {
    int         last = rng() % 3 == 0 ? static_cast<int>(rng()) : static_cast<int>(rng() % 256);
    const float a    = static_cast<float>(hostile());
    const bool  lin  = rng() & 1;
    const auto  S    = splitAlpha(lin, a, last);
    if (!(S.inPicture >= 0.F && S.inPicture <= 1.F && S.onPicture >= 0.F && S.onPicture <= 1.F))
        fuzz::bad("alpha outside 0..1", "a %g in %g on %g", a, S.inPicture, S.onPicture);
    if (lin && !(last >= 0 && last <= 255))
        fuzz::bad("last alpha outside 0..255", "a %g last %d", a, last);
    // the same alpha again: settled, and no further frame
    if (splitAlpha(lin, a, last).moving)
        fuzz::bad("alpha standing still keeps asking for frames", "a %g", a);
}

// The picture's size as the decoration decides it, in the order of its
// code (ShapeDecoration.cpp: the offset is checked where the margin is
// made, then draw() asks sized() and tooLarge()): what gets past them goes
// to IFramebuffer::alloc(int, int), which aborts Hyprland on a size that is
// not one. Keep this in step with that code.
static void pictureSize(bool fromConfig) {
    const bool   C  = fromConfig;
    const double bx = C ? static_cast<double>(rng() % 200) / 10.0 : hostile(), by = C ? 0.0 : hostile();
    const double bw = C ? 1.0 + static_cast<double>(rng() % 60000) / 10.0 : hostile(), bh = C ? 1.0 + static_cast<double>(rng() % 30000) / 10.0 : hostile();
    const double sc = C ? 0.25 + static_cast<double>(rng() % 776) / 100.0 : hostile();
    const int    bs = C ? static_cast<int>(rng() % 21) : static_cast<int>(rng()), rg = C ? static_cast<int>(rng() % 101) : static_cast<int>(rng());
    double       ox = C ? (rng() % 50 == 0 ? NaN : static_cast<double>(rng() % 501) - 250.0) : hostile();
    double       oy = C ? (rng() % 50 == 0 ? NaN : static_cast<double>(rng() % 501) - 250.0) : hostile();
    const auto   mode = static_cast<eDrawMode>(static_cast<int>(rng() % 3));
    if (!(sc > 0))
        return; // draw() returns without a scale
    if (!offsetOk(ox, oy)) {
        if (mode == DRAW_SHADOW)
            return; // no shadow with such an offset
        ox = oy = 0;
    }
    const double M = drawMargin(mode, bs, rg, ox, oy);
    const auto   P = pictureOf(bx - M, by - M, bw + 2 * M, bh + 2 * M, sc);
    if (!sized(P) || tooLarge(P, MAX_PICTURE))
        return;
    if (!(std::isfinite(P.w) && std::isfinite(P.h) && P.w >= 1 && P.h >= 1 && P.w <= MAX_PICTURE && P.h <= MAX_PICTURE && P.w == std::floor(P.w) && P.h == std::floor(P.h)))
        fuzz::bad(C ? "a size that is not a size reaches alloc() with values the config accepts" : "a size that is not a size reaches alloc()", "picture %g x %g from margin %g offset %g,%g",
                  P.w, P.h, M, ox, oy);
}
// what Hyprland's config lets through: a finite outline and scale, a
// border of 0..20, a range of 0..100, an offset within 250 either way or a
// NaN (the config's range check passes one)
FUZZ(picture_size_from_config_values, 15) {
    pictureSize(true);
}
FUZZ(picture_size_from_anything, 10) {
    pictureSize(false);
}

// The transfer functions with any number for the function, the colour and
// the alpha: finite and in 0..1 for a colour and alpha in 0..1, never
// brighter than the colour, and to linear and back is the colour again.
FUZZ(transfer, 10) {
    const int    tf = rng() % 4 == 0 ? static_cast<int>(rng()) : static_cast<int>(rng() % 16);
    const auto   T  = transferOf(rng() % 8 != 0, tf);
    const bool   in = rng() % 3 != 0;
    const double c = in ? static_cast<double>(rng() % 100001) / 100000.0 : hostile(), a = in ? static_cast<double>(rng() % 100001) / 100000.0 : hostile();
    const double p = premultiplied(T, c, a);
    if (!in)
        return;
    if (!(std::isfinite(p) && p >= -1e-9 && p <= 1.0 + 1e-9))
        fuzz::bad("premultiplied outside 0..1 for a colour and alpha in 0..1", "tf %d c %g a %g -> %g", tf, c, a, p);
    if (p > c + 1e-9)
        fuzz::bad("premultiplied brighter than the colour", "tf %d c %g a %g -> %g", tf, c, a, p);
    // The toe and the power of a curve need not meet exactly where they
    // join (ST 240's numbers leave 6e-5 between them), so next to the join
    // the way back may land on the other piece: that much is allowed there.
    const double JOIN = T.cut * T.scale;
    if (T.on() && std::abs(tfFromLinear(T, tfToLinear(T, c)) - c) > (std::abs(c - JOIN) < 1e-3 ? 1e-4 : 1e-6))
        fuzz::bad("transfer to linear and back is another colour", "tf %d c %g -> %g", tf, c, tfFromLinear(T, tfToLinear(T, c)));
}

// drawMode with anything
FUZZ(draw_mode, 5) {
    const SDrawOptions o{.debug      = static_cast<bool>(rng() & 1),
                         .draw       = static_cast<bool>(rng() & 1),
                         .shadow     = static_cast<bool>(rng() & 1),
                         .borderSize = static_cast<int>(rng()),
                         .range      = static_cast<int>(rng())};
    const auto         b = drawMode(true, o), s = drawMode(false, o);
    if ((b == DRAW_BORDER && o.borderSize < 1) || (s == DRAW_SHADOW && (o.range <= 0 || o.debug || !o.draw || !o.shadow)) || (o.debug && b != DRAW_DEBUG))
        fuzz::bad("drawMode draws what its options rule out");
}
