// hyprland-plugin/Shaped.hpp
// What this plugin needs to know of hyprshapes' windows (window shapes are
// a plugin of their own, github.com/taksyon/hyprshapes): whether one is
// drawn in its shape. Asked of Hyprland, not of the other plugin: nothing
// here needs it loaded, and without it no window is shaped.
#pragma once

#include <hyprland/src/desktop/DesktopTypes.hpp>
#include <hyprland/src/helpers/math/Math.hpp>

namespace Shaped {
    // whether a window is drawn with its shape right now (the SCRAM leaves
    // these be; a shaped window that is a rectangle for now isn't one)
    bool isDrawn(const PHLWINDOW& w);

    // whether `pos` is in the box of a window drawn with its shape. Where
    // Hyprland's hit test finds no window there, the pointer is in an
    // empty part of the shape, which hyprshapes lets it through
    // (FocusLeave: that isn't leaving the window)
    bool inBox(const PHLWINDOW& w, const Vector2D& pos);
}
