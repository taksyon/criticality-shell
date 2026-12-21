// hyprland-plugin/PalmGuard.hpp
// plugin:crit_palm: touches that are a hand resting on the screen, not a
// finger meaning it, are held back from Hyprland and every app: those that
// land while the screen's own pen is near (and a moment after it goes),
// those landing beside one already held back, and, if asked, the second of
// two landing close together at once. README.md has the rules; PalmGuard.cpp
// the reasons.
#pragma once

#include <chrono>
#include <cstdint>
#include <vector>

#include <hyprland/src/devices/ITouch.hpp>
#include <hyprland/src/devices/Tablet.hpp>
#include <hyprland/src/helpers/math/Math.hpp>
#include <hyprland/src/helpers/memory/Memory.hpp>
#include <hyprland/src/helpers/signal/Signal.hpp>

class CPalmGuard {
  public:
    void init();
    void reset();

  private:
    using Clock = std::chrono::steady_clock;

    // a pen (or eraser, brush...) Hyprland has seen near a tablet
    struct SPen {
        WP<Aquamarine::ITabletTool> tool;
        WP<CTablet>                 tablet;
        bool                        in = false; // in range now
        Clock::time_point           at;         // its last event (for `in`), or when it left
    };
    // a touch whose down was held back: its motion and up are too, until
    // it lifts or the hardware cancels it
    struct SHeld {
        int32_t     id = 0;
        WP<ITouch>  device;
        Vector2D    pos; // where it is now, 0..1 of the device
    };
    // a touch let through, while it is recent enough for the cluster rule
    struct SLanding {
        WP<ITouch>        device;
        Vector2D          pos;
        Clock::time_point at;
    };
    struct SDevice {
        WP<ITouch>          device;
        CHyprSignalListener onCancel;
    };

    bool                enabled() const;
    void                onPen(const SP<Aquamarine::ITabletTool>& tool, const SP<CTablet>& tablet, bool in);
    bool                penNear(const SP<ITouch>& touch, Clock::time_point now) const;
    bool                holdBack(const ITouch::SDownEvent& e, Clock::time_point now) const;
    static double       mm(const SP<ITouch>& device, const Vector2D& a, const Vector2D& b);
    void                watch(const SP<ITouch>& device);
    void                prune(Clock::time_point now);

    CHyprSignalListener m_onDown, m_onMotion, m_onUp, m_onCancel;
    CHyprSignalListener m_onProximity, m_onAxis, m_onTip, m_onButton;
    std::vector<SPen>     m_pens;
    std::vector<SHeld>    m_held;
    std::vector<SLanding> m_landings;
    std::vector<SDevice>  m_devices;
};

inline CPalmGuard g_palmGuard;
