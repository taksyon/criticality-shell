// hyprland-plugin/FocusLeave.hpp
// plugin:crit_focus:float_leave: a focused floating window loses keyboard
// focus (and reads inactive) when the pointer leaves it for the bare desktop.
// Hyprland's follow_mouse = 1 leaves it focused, because the desktop there is
// a background layer (the shell's wallpaper) or nothing at all. README.md has
// the rules; FocusLeave.cpp the reasons.
#pragma once

#include <cstdint>

#include <hyprland/src/config/ConfigValue.hpp>
#include <hyprland/src/desktop/DesktopTypes.hpp>
#include <hyprland/src/helpers/math/Math.hpp>
#include <hyprland/src/helpers/memory/Memory.hpp>
#include <hyprland/src/helpers/signal/Signal.hpp>

class CWLSurfaceResource;
struct wl_event_source;

class CFocusLeave {
  public:
    void init();
    void reset();

  private:
    // what the pointer is over, in the order Hyprland itself looks
    enum class eUnder : uint8_t {
        FOCUSED, // the focused window: its surface, border grab area, popups
        OTHER,   // another window: Hyprland's own follow_mouse handles it
        NEUTRAL, // a top or overlay layer, any popup: neither in nor out
        DESKTOP, // background or bottom layer, or nothing
    };

    bool                               wanted() const;
    bool                               mayLeave(const PHLWINDOW& w) const;
    eUnder                             under(const Vector2D& pos, const PHLWINDOW& focused) const;
    void                               schedule();
    void                               check();
    static void                        onIdle(void* data);

    CHyprSignalListener                m_onMove, m_onActive, m_onTip;
    wl_event_source*                   m_idle = nullptr;
    // the focused window, once the pointer has been over it since it got focus
    PHLWINDOWREF                       m_armed;
    // where the pointer last was over it: a leave only counts while the
    // window is still there, so a window moved or shrunk off a pointer that
    // stood still (no motion, so no check) can't be "left" by the next nudge
    Vector2D                           m_armPos  = {-1e9, -1e9};
    Vector2D                           m_lastPos = {-1e9, -1e9};
    UP<CConfigValue<Config::INTEGER>> m_followMouse;
};

inline CFocusLeave g_focusLeave;
