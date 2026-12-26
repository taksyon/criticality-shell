// hyprland-plugin/Shaped.cpp
// See Shaped.hpp. The other plugin's options are looked up by name each
// time: a CConfigValue kept here would point into it after it is unloaded.
#include "Shaped.hpp"
#include "ShapedLogic.hpp"

#include <algorithm>
#include <typeinfo>

#include <hyprland/src/config/ConfigManager.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/desktop/view/window/WindowBackend.hpp>
#include <hyprland/src/desktop/view/window/WindowGroupMembership.hpp>
#include <hyprland/src/desktop/view/window/WindowPresentation.hpp>
#include <hyprland/src/managers/fullscreen/FullscreenController.hpp>
#include <hyprland/src/render/decorations/IHyprWindowDecoration.hpp>

namespace {
    // an option of hyprshapes', false while it isn't there
    bool isOn(const char* name) {
        if (!Config::mgr())
            return false;
        const auto R = Config::mgr()->getConfigValue(name);
        if (!R.dataptr || !*R.dataptr || !R.type || *R.type != typeid(Config::INTEGER))
            return false;
        return *static_cast<const Config::INTEGER*>(*R.dataptr) == 1;
    }
}

bool Shaped::isDrawn(const PHLWINDOW& w) {
    if (!Desktop::View::validMapped(w) || w->isHidden())
        return false;
    SWindow s;
    s.decorated = std::ranges::any_of(w->presentation().decorations(), [](const auto& d) { return d && isShapeDecoration(d->getDisplayName()); });
    if (!s.decorated)
        return false; // nearly every window
    const auto& FS = Fullscreen::controller();
    s.x11          = w->backend().isX11();
    s.grouped      = static_cast<bool>(w->grouping().group());
    s.fullscreen   = FS && FS->isFullscreen(w, Fullscreen::FSMODE_FULLSCREEN);
    s.maximised    = FS && FS->isFullscreen(w, Fullscreen::FSMODE_MAXIMIZED);
    s.floating     = w->isFloating();
    return drawn(s, {.onTiled = isOn("plugin:hyprshapes:on_tiled"), .onMaximised = isOn("plugin:hyprshapes:on_maximized")});
}

bool Shaped::inBox(const PHLWINDOW& w, const Vector2D& pos) {
    return isDrawn(w) && w->geometricBox(Desktop::View::IGeometric::GEOMETRIC_CURRENT).containsPoint(pos);
}
