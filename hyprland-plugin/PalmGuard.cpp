// hyprland-plugin/PalmGuard.cpp
// plugin:crit_palm. libinput already ignores touches beside a pen while it
// is in range (a patch on the pen hand's side, the whole screen when the pen
// reports no tilt) and 90 ms after it goes. That leaves the heel of the hand
// landing just after the pen lifts out of range, and knuckles or fingers
// off the patch. A plugin sees every touch before Hyprland acts on it, so a
// touch held back here never reaches Hyprland's refocus, its edge swipe, the
// shell or any app. (Other listeners on the same bus events still see it:
// in 0.57.2 a drag and drop in progress ends on any touch up, held or not.)
//
// How a touch is held back without leaving anyone half a touch: its down is
// cancelled before Hyprland looks at it (nothing is focused, nothing is sent
// to a client, nothing is counted), and from then on every motion and the up
// with its id are cancelled too, until it lifts. Hyprland's touch events
// carry the id but only the down carries the device, so the held touches
// are kept by id, and a new down with the same id ends an old entry whose
// up went missing. libinput can also end a touch with a cancel instead of
// an up (when a pen arrives); Hyprland puts that on no bus event, so the
// device's own cancel signal is watched for the touches held here.
//
// What is never done: a touch already let through is never taken back.
// Hyprland 0.57.2 can't tell a client its touch was cancelled part way, so
// the rules only ever decide at the down.
#include "PalmGuard.hpp"
#include "globals.hpp"

#include <algorithm>
#include <cmath>
#include <utility>

#include <aquamarine/input/Input.hpp>
#include <libinput.h>

#include <hyprland/src/event/EventBus.hpp>

namespace {
    // a pen said to be in range that has sent nothing for this long is taken
    // as gone (its tablet disabled mid-hover sends no proximity-out); a still
    // pen in the hand still jitters, so this only catches a stuck one
    constexpr auto PEN_STALE = std::chrono::seconds(10);
    // landings older than the longest cluster_ms are no use
    constexpr auto LANDING_KEEP = std::chrono::milliseconds(2000);

    bool penLike(const SP<Aquamarine::ITabletTool>& tool) {
        switch (tool->type) {
            // a puck or a lens rides a tablet on the desk, a totem sits
            // on the screen as an object: none is a hand writing
            case Aquamarine::ITabletTool::AQ_TABLET_TOOL_TYPE_MOUSE:
            case Aquamarine::ITabletTool::AQ_TABLET_TOOL_TYPE_LENS:
            case Aquamarine::ITabletTool::AQ_TABLET_TOOL_TYPE_TOTEM: return false;
            default: return true;
        }
    }

    libinput_device* handleOf(const SP<ITouch>& touch) {
        const auto AQ = touch ? touch->aq() : nullptr;
        return AQ ? AQ->getLibinputHandle() : nullptr;
    }

    bool same(const WP<ITouch>& a, const SP<ITouch>& b) {
        return a.lock().get() == b.get();
    }
}

void CPalmGuard::init() {
    // never cancels a pen event: only notes which pens are near
    m_onProximity = Event::bus()->m_events.input.tablet.proximity.listen([this](CTablet::SProximityEvent e, Event::SCallbackInfo&) { onPen(e.tool, e.tablet, e.in); });
    // any other event from a pen means it is in range (it also covers a pen
    // already hovering when the plugin loads)
    m_onAxis   = Event::bus()->m_events.input.tablet.axis.listen([this](CTablet::SAxisEvent e, Event::SCallbackInfo&) { onPen(e.tool, e.tablet, true); });
    m_onTip    = Event::bus()->m_events.input.tablet.tip.listen([this](CTablet::STipEvent e, Event::SCallbackInfo&) { onPen(e.tool, e.tablet, true); });
    m_onButton = Event::bus()->m_events.input.tablet.button.listen([this](CTablet::SButtonEvent e, Event::SCallbackInfo&) { onPen(e.tool, e.tablet, true); });

    m_onDown = Event::bus()->m_events.input.touch.down.listen([this](ITouch::SDownEvent e, Event::SCallbackInfo& info) {
        const auto NOW = Clock::now();
        prune(NOW);
        // a new down for an id ends whatever was held for it
        std::erase_if(m_held, [&e](const SHeld& h) { return h.id == e.touchID && (h.device.expired() || same(h.device, e.device)); });

        // a virtual touchscreen (a remote desktop) is someone else's hand
        if (info.cancelled || !enabled() || !e.device || e.device->isVirtual())
            return;
        if (holdBack(e, NOW)) {
            info.cancelled = true;
            m_held.push_back(SHeld{.id = e.touchID, .device = e.device, .pos = e.pos});
            watch(e.device);
            return;
        }
        m_landings.push_back(SLanding{.device = e.device, .pos = e.pos, .at = NOW});
    });
    // a held touch's motion and up go nowhere either; these don't look at
    // `enabled`, so switching it off mid-touch still ends held touches whole
    m_onMotion = Event::bus()->m_events.input.touch.motion.listen([this](ITouch::SMotionEvent e, Event::SCallbackInfo& info) {
        const auto IT = std::ranges::find_if(m_held, [&e](const SHeld& h) { return h.id == e.touchID; });
        if (IT == m_held.end())
            return;
        IT->pos        = e.pos;
        info.cancelled = true;
    });
    m_onUp = Event::bus()->m_events.input.touch.up.listen([this](ITouch::SUpEvent e, Event::SCallbackInfo& info) {
        const auto IT = std::ranges::find_if(m_held, [&e](const SHeld& h) { return h.id == e.touchID; });
        if (IT == m_held.end())
            return;
        m_held.erase(IT);
        info.cancelled = true;
    });
    // not emitted by 0.57.2 (see watch()); harmless if a later one does
    m_onCancel = Event::bus()->m_events.input.touch.cancel.listen([this](ITouch::SCancelEvent e, Event::SCallbackInfo&) {
        std::erase_if(m_held, [&e](const SHeld& h) { return h.id == e.touchID; });
    });
}

void CPalmGuard::reset() {
    // a touch still held as the plugin goes gets its up through to Hyprland,
    // which hands the client an up for an id it never saw. Clients drop
    // those, but Hyprland also counts it off its one touch count
    // (CSeatManager::m_touchLocks, not per id): with a finger that was let
    // through still down, that finger's own up is then swallowed and the app
    // keeps a stuck touch. Nothing here can cancel after unload; unloading
    // mid-touch (a config reload swapping the plugin) is rare enough to leave.
    for (auto* l : {&m_onDown, &m_onMotion, &m_onUp, &m_onCancel, &m_onProximity, &m_onAxis, &m_onTip, &m_onButton})
        l->reset();
    m_devices.clear();
    m_held.clear();
    m_landings.clear();
    m_pens.clear();
}

bool CPalmGuard::enabled() const {
    return g_palmEnabled && g_palmEnabled->value() == 1;
}

void CPalmGuard::onPen(const SP<Aquamarine::ITabletTool>& tool, const SP<CTablet>& tablet, bool in) {
    if (!tool || !tablet || !penLike(tool))
        return;
    const auto NOW = Clock::now();
    auto       IT  = std::ranges::find_if(m_pens, [&tool](const SPen& p) { return p.tool.lock().get() == tool.get(); });
    if (IT == m_pens.end()) {
        if (!in)
            return; // never seen in range: nothing to remember
        m_pens.push_back(SPen{.tool = tool, .tablet = tablet, .in = true, .at = NOW});
        return;
    }
    IT->tablet = tablet;
    IT->in     = in;
    IT->at     = NOW;
}

// a pen in range of this touchscreen, or gone from it under pen_grace ago
bool CPalmGuard::penNear(const SP<ITouch>& touch, Clock::time_point now) const {
    const auto MODE = g_palmPen ? g_palmPen->value() : 0;
    if (MODE <= 0)
        return false;
    const auto GRACE = std::chrono::milliseconds(std::clamp<int64_t>(g_palmPenGrace ? g_palmPenGrace->value() : 0, 0, 5000));

    // pen = 1: only a pen of this screen's own, which libinput puts in the
    // touchscreen's device group (one panel, one group)
    libinput_device_group* group = nullptr;
    if (MODE == 1) {
        const auto DEV = handleOf(touch);
        group          = DEV ? libinput_device_get_device_group(DEV) : nullptr;
        if (!group)
            return false;
    }

    for (const auto& pen : m_pens) {
        const auto TABLET = pen.tablet.lock();
        if (pen.tool.expired() || !TABLET)
            continue;
        if (pen.in ? now - pen.at > PEN_STALE : now - pen.at >= GRACE)
            continue;
        if (MODE == 1) {
            const auto AQ  = TABLET->aq();
            const auto DEV = AQ ? AQ->getLibinputHandle() : nullptr;
            if (!DEV || libinput_device_get_device_group(DEV) != group)
                continue;
        }
        return true;
    }
    return false;
}

// the rules, read at the down only
bool CPalmGuard::holdBack(const ITouch::SDownEvent& e, Clock::time_point now) const {
    if (penNear(e.device, now))
        return true;

    // reach: beside a touch already held back, the same hand
    const double REACH = g_palmReach ? g_palmReach->value() : 0.0;
    if (REACH > 0) {
        for (const auto& h : m_held) {
            if (h.id == e.touchID || !same(h.device, e.device))
                continue;
            const double D = mm(e.device, h.pos, e.pos);
            if (D >= 0 && D < REACH)
                return true;
        }
    }

    // cluster: landing right beside another that landed a moment ago
    const double CLUSTER = g_palmCluster ? g_palmCluster->value() : 0.0;
    if (CLUSTER > 0) {
        const auto WITHIN = std::chrono::milliseconds(std::clamp<int64_t>(g_palmClusterMs ? g_palmClusterMs->value() : 0, 0, 2000));
        for (const auto& l : m_landings) {
            if (now - l.at > WITHIN || !same(l.device, e.device))
                continue;
            const double D = mm(e.device, l.pos, e.pos);
            if (D >= 0 && D < CLUSTER)
                return true;
        }
    }
    return false;
}

// how far apart two points of a touchscreen are, mm; -1 if it can't say
double CPalmGuard::mm(const SP<ITouch>& device, const Vector2D& a, const Vector2D& b) {
    const auto AQ = device ? device->aq() : nullptr;
    if (!AQ)
        return -1;
    Vector2D size = AQ->physicalSize;
    if (size.x <= 0 || size.y <= 0)
        return -1;
    // positions come through the calibration matrix Hyprland sets for
    // input:touchdevice:transform: turned a quarter, x runs along the
    // panel's height
    if (const auto DEV = AQ->getLibinputHandle()) {
        float m[6] = {1, 0, 0, 0, 1, 0};
        libinput_device_config_calibration_get_matrix(DEV, m);
        if (std::abs(m[0]) < std::abs(m[1]))
            std::swap(size.x, size.y);
    }
    return std::hypot((b.x - a.x) * size.x, (b.y - a.y) * size.y);
}

// libinput ends a touch with a cancel when a pen arrives, and 0.57.2 passes
// that on to no listener of the bus: hear it from the device itself
void CPalmGuard::watch(const SP<ITouch>& device) {
    if (std::ranges::any_of(m_devices, [&device](const SDevice& d) { return same(d.device, device); }))
        return;
    m_devices.push_back(SDevice{
        .device   = device,
        .onCancel = device->m_touchEvents.cancel.listen([this, weak = WP<ITouch>(device)](const ITouch::SCancelEvent& e) {
            std::erase_if(m_held, [&](const SHeld& h) { return h.id == e.touchID && (h.device.expired() || h.device.lock().get() == weak.lock().get()); });
        }),
    });
}

void CPalmGuard::prune(Clock::time_point now) {
    std::erase_if(m_pens, [now](const SPen& p) { return p.tool.expired() || p.tablet.expired() || (!p.in && now - p.at > PEN_STALE); });
    // a touchscreen unplugged mid-touch sends no up
    std::erase_if(m_held, [](const SHeld& h) { return h.device.expired(); });
    std::erase_if(m_landings, [now](const SLanding& l) { return l.device.expired() || now - l.at > LANDING_KEEP; });
    std::erase_if(m_devices, [](const SDevice& d) { return d.device.expired(); });
}
