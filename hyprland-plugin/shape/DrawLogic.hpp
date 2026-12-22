// hyprland-plugin/shape/DrawLogic.hpp
// What the outline's decorations decide that needs no Hyprland: which of
// the two draws what, how much room its picture takes and when that is too
// much, how the focus fade runs, how a window's alpha reaches a shadow, and
// how a shadow's colour is premultiplied. Header only; ShapeDecoration.cpp
// and Shape.cpp act on it, tests/draw_logic_test.cpp runs it on its own.
#pragma once

#include <algorithm>
#include <cmath>
#include <cstdint>

namespace CritShape {
    // what a decoration draws, as the program's `mode` (shaders.hpp)
    enum eDrawMode : int8_t {
        DRAW_NONE   = -1,
        DRAW_BORDER = 0,
        DRAW_SHADOW = 1,
        DRAW_DEBUG  = 2,
    };

    struct SDrawOptions {
        bool debug      = false; // the `debug` mod, or plugin:crit_shape:debug
        bool draw       = true;  // plugin:crit_shape:draw, and no `nodraw` mod
        bool shadow     = true;  // plugin:crit_shape:shadow and decoration:shadow:enabled
        int  borderSize = 0;     // the window's border, logical px
        int  range      = 0;     // decoration:shadow:range
    };

    // The border decoration draws the border, or the debug line in its
    // place; no border at border_size 0, as Hyprland (renderBorder returns
    // at borderSize < 1). The shadow decoration draws the shadow whatever
    // the border's width, and nothing while the debug line is shown.
    inline eDrawMode drawMode(bool isBorder, const SDrawOptions& o) {
        if (isBorder)
            return o.debug ? DRAW_DEBUG : o.draw && o.borderSize >= 1 ? DRAW_BORDER : DRAW_NONE;
        return o.draw && !o.debug && o.shadow && o.range > 0 ? DRAW_SHADOW : DRAW_NONE;
    }

    // logical px drawn round the shape's bounds, the same on every side
    inline double drawMargin(eDrawMode mode, int borderSize, int range, double offX, double offY) {
        const double BS = std::max(0, borderSize);
        switch (mode) {
            case DRAW_SHADOW: return BS + std::max(0, range) + std::max(std::abs(offX), std::abs(offY)) + 2.0;
            case DRAW_BORDER: return BS + 2.0;
            default: return 2.0;
        }
    }

    // A shadow offset to draw with: numbers. Hyprland's config takes a NaN
    // for decoration:shadow:offset; no shadow is drawn with one (the
    // margin above loses a NaN in y and keeps one in x, so it can't be
    // told there).
    inline bool offsetOk(double offX, double offY) {
        return std::isfinite(offX) && std::isfinite(offY);
    }

    // The picture of a part of the window's frame (logical px, x y w h):
    // where it starts, in device px from the window's origin, and its size.
    // Whole px, from the logical numbers alone, so it is not allocated
    // again as the window moves between device px.
    struct SPicture {
        double x0 = 0, y0 = 0, w = 0, h = 0;
    };
    inline SPicture pictureOf(double x, double y, double w, double h, double scale) {
        const double X0 = std::floor(x * scale) - 2, Y0 = std::floor(y * scale) - 2;
        const double X1 = std::ceil((x + w) * scale) + 2, Y1 = std::ceil((y + h) * scale) + 2;
        return {X0, Y0, X1 - X0, Y1 - Y0};
    }

    // a picture is a framebuffer: at most this many device px a side (and
    // never more than GL's textures allow)
    constexpr double MAX_PICTURE = 8192;
    inline bool      tooLarge(const SPicture& p, double max) {
        return p.w > max || p.h > max;
    }
    // A picture with a size to allocate: a whole px a side at least, and a
    // number (a NaN in a config value, decoration:shadow:offset takes one,
    // makes the size NaN, which is neither too large nor under 1 by a
    // plain comparison, and a framebuffer of that size aborts Hyprland).
    inline bool sized(const SPicture& p) {
        return p.w >= 1 && p.h >= 1;
    }

    // The focus fade of one decoration: 0 inactive .. 1 active, linear from
    // where it stood to the new target over an animation's time. The value
    // comes in steps of 1/FADE_STEPS: a picture is drawn for the step, so
    // two frames in the same step are the same picture, and the last frame
    // of a fade is the one for exactly its target (a picture kept from a
    // hair before it would stay: next to 0 a 2000th of the other colour
    // is several levels of it on screen).
    constexpr float FADE_STEPS = 1024.F;
    struct SFade {
        float   from = 0.F, to = -1.F; // to < 0: not asked yet
        int64_t start = 0;

        struct SAt {
            float value   = 0.F;
            bool  running = false; // not at its target yet: the next frame differs
        };

        // `target` 0 or 1; `now` and `duration` in ms. No duration (the
        // animation is off): the colour jumps.
        SAt at(float target, int64_t now, double duration) {
            if (to < 0.F) {
                from = to = target;
                start     = now;
            }
            const auto value = [&]() -> SAt {
                if (!(duration > 0.0) || from == to || static_cast<double>(now - start) >= duration)
                    return {to, false};
                const double T = std::max(0.0, static_cast<double>(now - start) / duration);
                return {std::round(static_cast<float>(from + (to - from) * T) * FADE_STEPS) / FADE_STEPS, true};
            };
            if (target != to) {
                from  = value().value;
                to    = target;
                start = now;
            }
            const SAt AT = value();
            // over is over: a fade that has ended, or jumped for want of an
            // animation, does not start again when the animation's time
            // changes later
            if (!AT.running)
                from = to;
            return AT;
        }
    };

    // How a decoration's alpha (the window's, 0..1: its opacity, a fade in
    // or out) reaches a shadow. Where the colour is premultiplied in linear
    // light (below), Hyprland multiplies the colour's alpha by the
    // window's first, so the alpha belongs in the picture; put on the
    // finished picture it gives a fainter shadow. But a picture drawn again
    // in every frame of a fade costs far more than the difference is worth
    // for those few frames: while the alpha moves, the picture is the one
    // for 1 with the alpha put on it, and once it has stood for a frame it
    // is drawn for that alpha.
    //   last: the alpha of the frame before, in 255ths (kept by the caller)
    struct SAlpha {
        float inPicture = 1.F, onPicture = 1.F;
        bool  moving    = false; // another frame is wanted: it may have settled then
    };
    inline SAlpha splitAlpha(bool linearLight, float a, int& last) {
        a = a >= 0.F ? std::min(a, 1.F) : 0.F; // NaN: 0
        if (!linearLight)
            return {1.F, a, false}; // the same picture either way
        const int  Q       = static_cast<int>(std::lround(a * 255.F));
        const bool SETTLED = Q == last;
        last               = Q;
        if (SETTLED)
            return {static_cast<float>(Q) / 255.F, 1.F, false};
        return {1.F, a, true};
    }

    // Hyprland's shadow shader premultiplies its colour in linear light when
    // its shaders have colour management (shadow.glsl with USE_CM: rgb to
    // linear by the transfer function of the framebuffer drawn into, times
    // alpha, back), so a translucent coloured shadow is much brighter than
    // rgb * alpha. The transfer functions that are a linear toe and a power
    // (cm_helpers.glsl tfLinPow / tfInvLinPow), as their four numbers;
    // gamma 0: plain rgb * alpha.
    struct STransfer {
        float gamma = 0.F, cut = 0.F, scale = 1.F, alpha = 1.F;
        bool  on() const {
            return gamma > 0.F;
        }
    };

    // NColorManagement::eTransferFunction (ShapeDecoration.cpp asserts they agree)
    enum eTransfer : int {
        TF_LINEAR     = 0,
        TF_BT1886     = 1,
        TF_GAMMA22    = 2,
        TF_GAMMA28    = 3,
        TF_ST240      = 4,
        TF_EXT_LINEAR = 5,
        TF_XVYCC      = 8,
        TF_SRGB       = 9,
        TF_EXT_SRGB   = 10,
    };

    // cm: render:cm_enabled; tf: the transfer function of the framebuffer
    // the shadow is composited into. The HDR curves (PQ, HLG, the log ones)
    // are not followed: plain there, as on a linear target.
    inline STransfer transferOf(bool cm, int tf) {
        if (!cm)
            return {};
        switch (tf) {
            case TF_SRGB:
            case TF_EXT_SRGB: return {2.4F, 0.0031308F, 12.92F, 1.055F};
            case TF_GAMMA22: return {2.2F, 0.F, 1.F, 1.F};
            case TF_GAMMA28: return {2.8F, 0.F, 1.F, 1.F};
            case TF_BT1886:
            case TF_XVYCC: return {1.F / 0.45F, 0.018053968510807F, 4.5F, 1.F + 5.5F * 0.018053968510807F};
            case TF_ST240: return {1.F / 0.45F, 0.0228F, 4.F, 1.1115F};
            default: return {};
        }
    }

    // One channel of a colour (0..1, in the target's encoding) premultiplied
    // by `a`: the program's premultiplied() on the CPU, for the tests.
    inline double tfToLinear(const STransfer& t, double c) {
        c = std::max(c, 0.0);
        return c <= t.cut * t.scale ? c / t.scale : std::pow((c + t.alpha - 1.0) / t.alpha, t.gamma);
    }
    inline double tfFromLinear(const STransfer& t, double c) {
        c = std::max(c, 0.0);
        return c <= t.cut ? c * t.scale : std::pow(c, 1.0 / t.gamma) * t.alpha - (t.alpha - 1.0);
    }
    inline double premultiplied(const STransfer& t, double c, double a) {
        return t.on() ? tfFromLinear(t, tfToLinear(t, c) * a) : c * a;
    }
}
