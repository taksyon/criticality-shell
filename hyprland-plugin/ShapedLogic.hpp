// hyprland-plugin/ShapedLogic.hpp
// Whether a window that has a shape (from the hyprshapes plugin) is drawn
// in it right now, or as a rectangle for the time being: hyprshapes' own
// rules, with Hyprland kept out so that the unit tests can hold them
// (tests/shaped_logic_test.cpp). Shaped.cpp fills it in.
#pragma once

#include <string_view>

namespace Shaped {
    // what hyprshapes calls the decorations it puts on a window with a
    // shape ("hyprshapes border", "hyprshapes shadow"); they are there
    // while it has one, a `nodraw` one too, and go with it
    inline bool isShapeDecoration(std::string_view name) {
        return name.starts_with("hyprshapes ");
    }

    struct SWindow {
        bool decorated  = false; // has one of those decorations
        bool x11        = false;
        bool grouped    = false;
        bool fullscreen = false;
        bool maximised  = false;
        bool floating   = false;
    };

    // hyprshapes' options of these names
    struct SOptions {
        bool onTiled     = false;
        bool onMaximised = false;
    };

    inline bool drawn(const SWindow& w, const SOptions& o) {
        if (!w.decorated || w.x11 || w.grouped || w.fullscreen)
            return false;
        if (w.maximised)
            return o.onMaximised;
        return w.floating || o.onTiled;
    }
}
