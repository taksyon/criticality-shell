# hyprland-plugin/tests/tools/mutants/draw_logic.py
# Faults for shape/DrawLogic.hpp, one for each thing its tests are there to
# hold: the focus fade, the transfer functions and the premultiplied
# colour, the alpha split, the picture's size and what each decoration
# draws. mutate.py has the format. When the header changes under one of
# them, the mutant is reported as not applied: bring its text up to date.
TARGET = "shape/DrawLogic.hpp"
BUILD = ["tests/draw_logic_test.cpp"]
MUTANTS = {
    "fade-no-steps": ("return {std::round(static_cast<float>(from + (to - from) * T) * FADE_STEPS) / FADE_STEPS, true};",
        "return {static_cast<float>(from + (to - from) * T), true};"),
    "fade-end-off-by-one": ("static_cast<double>(now - start) >= duration)", "static_cast<double>(now - start) > duration)"),
    "fade-restarts-when-over": ("            if (!AT.running)\n                from = to;\n", ""),
    "fade-turns-from-old-target": ("                from  = value().value;\n", "                from  = to;\n"),
    "fade-nan-duration-runs": ("if (!(duration > 0.0) || from == to", "if (duration == 0.0 || from == to"),
    "fade-first-frame-not-running": ("* FADE_STEPS) / FADE_STEPS, true};", "* FADE_STEPS) / FADE_STEPS, T > 0.0};"),
    "fade-never-ends": ("if (!(duration > 0.0) || from == to || static_cast<double>(now - start) >= duration)", "if (!(duration > 0.0) || from == to)"),
    "tf-srgb-gamma-2.2": ("return {2.4F, 0.0031308F, 12.92F, 1.055F};", "return {2.2F, 0.0031308F, 12.92F, 1.055F};"),
    "tf-ignores-cm-off": ("        if (!cm)\n            return {};\n", ""),
    "tf-from-linear-wrong-toe": ("return c <= t.cut ? c * t.scale", "return c <= t.cut * t.scale ? c * t.scale"),
    "premultiply-plain": ("return t.on() ? tfFromLinear(t, tfToLinear(t, c) * a) : c * a;", "return c * a;"),
    "tf-gamma22-plain": ("            case TF_GAMMA22: return {2.2F, 0.F, 1.F, 1.F};\n", ""),
    "tf-to-linear-no-toe": ("return c <= t.cut * t.scale ? c / t.scale : std::pow((c + t.alpha - 1.0) / t.alpha, t.gamma);", "return std::pow((c + t.alpha - 1.0) / t.alpha, t.gamma);"),
    "alpha-never-settles": ("        last               = Q;\n", ""),
    "alpha-in-picture-while-moving": ("        return {1.F, a, true};", "        return {a, 1.F, true};"),
    "too-large-ge": ("return p.w > max || p.h > max;", "return p.w >= max || p.h >= max;"),
    "border-at-size-0": ("o.borderSize >= 1 ? DRAW_BORDER", "o.borderSize >= 0 ? DRAW_BORDER"),
    "shadow-while-debug": ("return o.draw && !o.debug && o.shadow && o.range > 0", "return o.draw && o.shadow && o.range > 0"),
    "margin-forgets-offset": ("return BS + std::max(0, range) + std::max(std::abs(offX), std::abs(offY)) + 2.0;", "return BS + std::max(0, range) + 2.0;"),
    # the picture's size has to be a number (a NaN is neither too large nor under 1)
    "sized-by-what-it-is-not": ("return p.w >= 1 && p.h >= 1;", "return !(p.w < 1 || p.h < 1);"),
    "offset-ok-forgets-y": ("return std::isfinite(offX) && std::isfinite(offY);", "return std::isfinite(offX);"),
}
