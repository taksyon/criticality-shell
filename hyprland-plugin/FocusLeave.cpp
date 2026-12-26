// hyprland-plugin/FocusLeave.cpp
// plugin:crit_focus:float_leave. With follow_mouse = 1 Hyprland moves focus
// to whatever window the pointer enters, but leaving a floating window for
// empty desktop changes nothing: the pointer lands on a background layer
// (the shell's wallpaper takes pointer input) or on nothing, and focus is
// only cleared there on a forced refocus. This clears it, edge-triggered:
// only when the pointer goes from over the focused floating window to over
// no window at all. Coming back over the window, Hyprland focuses it again
// itself (mouseMoveUnified focuses the window under the pointer whenever the
// keyboard focus is empty).
//
// Each pointer motion only queues an idle callback; the decision is made
// there, after Hyprland has handled the motion (and any focus change it
// made), from the cursor position as it then is.
#include "FocusLeave.hpp"
#include "Shaped.hpp"
#include "globals.hpp"

#include <wayland-server-core.h>

#include <hyprland/src/Compositor.hpp>
#include <hyprland/src/desktop/rule/windowRule/WindowRuleApplicator.hpp>
#include <hyprland/src/desktop/state/FocusState.hpp>
#include <hyprland/src/desktop/state/ViewHitTester.hpp>
#include <hyprland/src/desktop/state/ViewState.hpp>
#include <hyprland/src/desktop/state/WindowState.hpp>
#include <hyprland/src/desktop/view/LayerSurface.hpp>
#include <hyprland/src/desktop/view/Popup.hpp>
#include <hyprland/src/desktop/view/WLSurface.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/event/EventBus.hpp>
#include <hyprland/src/layout/LayoutManager.hpp>
#include <hyprland/src/layout/supplementary/DragController.hpp>
#include <hyprland/src/managers/SeatManager.hpp>
#include <hyprland/src/managers/SessionLockManager.hpp>
#include <hyprland/src/managers/fullscreen/FullscreenController.hpp>
#include <hyprland/src/managers/input/InputManager.hpp>
#include <hyprland/src/output/Monitor.hpp>
#include <hyprland/src/protocols/LayerShell.hpp>
#include <hyprland/src/protocols/core/Compositor.hpp>
#include <hyprland/src/protocols/core/DataDevice.hpp>
#include <hyprland/src/state/MonitorState.hpp>

namespace {
    // whether `s`, Hyprland's keyboard-focus surface, is the window's own:
    // its main surface, one of its popups or a subsurface of it. A layer
    // surface (the launcher, a popout) holding the keys while the window is
    // still the "focused window" is not, and is left alone.
    bool ownsFocus(const PHLWINDOW& w, const SP<CWLSurfaceResource>& s) {
        if (!s || !w->wlSurface())
            return false;
        const auto MAIN = w->wlSurface()->resource();
        if (s == MAIN)
            return true;
        const auto HL   = Desktop::View::CWLSurface::fromResource(s);
        const auto VIEW = HL ? HL->view() : nullptr;
        if (!VIEW)
            return false;
        switch (VIEW->type()) {
            case Desktop::View::VIEW_TYPE_WINDOW: return Desktop::View::CWindow::fromView(VIEW) == w;
            case Desktop::View::VIEW_TYPE_POPUP: {
                const auto POPUP = Desktop::View::CPopup::fromView(VIEW);
                return POPUP && POPUP->windowOwner() == w;
            }
            // a subsurface's owner isn't public: same client as the window
            case Desktop::View::VIEW_TYPE_SUBSURFACE: return MAIN && s->client() == MAIN->client();
            default: return false;
        }
    }

    // the window Hyprland's follow_mouse would pick, same properties
    constexpr uint16_t HIT_FLAGS =
        Desktop::View::RESERVED_EXTENTS | Desktop::View::INPUT_EXTENTS | Desktop::View::ALLOW_FLOATING | Desktop::View::FOLLOW_MOUSE_CHECK;

    // an X11 window's menu, dropdown or tooltip is open: a mapped
    // override-redirect window that doesn't want focus, from the same
    // process. Such menus take no Wayland grab, and Hyprland's windowAt
    // answers "the focused window" over them, so without this an overshoot
    // from the menu onto the desktop would unfocus the app under its menu.
    bool x11MenuOpen(const PHLWINDOW& w) {
        const auto PID = w->backend().pid();
        for (const auto& o : Desktop::windowState()->windows()) {
            if (!o || o == w || !o->mapped() || !o->backend().isX11())
                continue;
            const auto TRAITS = o->backend().traits();
            if (!TRAITS.overrideRedirect || TRAITS.wantsFocus || o->isHidden())
                continue;
            const auto OPID = o->backend().pid();
            if (PID <= 0 || OPID <= 0 || OPID == PID)
                return true;
        }
        return false;
    }
}

void CFocusLeave::init() {
    m_followMouse = makeUnique<CConfigValue<Config::INTEGER>>("input:follow_mouse");

    // queue a look once Hyprland has handled the motion; never cancels it
    m_onMove = Event::bus()->m_events.input.mouse.move.listen([this](Vector2D, Event::SCallbackInfo&) {
        if (wanted())
            schedule();
    });
    // any focus change (a click, a keybind, the shell's switcher, a new
    // window, our own clearing): the new window isn't left until the pointer
    // has been over it. The look queued here can only arm, never clear: it
    // starts disarmed.
    m_onActive = Event::bus()->m_events.window.active.listen([this](PHLWINDOW, Desktop::eFocusReason) {
        m_armed.reset();
        if (wanted())
            schedule();
    });
    // a pen touching down is a held button: what it drags out of the
    // window is not a leave (Hyprland sends no motion while the tip is down)
    m_onTip = Event::bus()->m_events.input.tablet.tip.listen([this](CTablet::STipEvent, Event::SCallbackInfo&) { m_armed.reset(); });
}

void CFocusLeave::reset() {
    m_onMove.reset();
    m_onActive.reset();
    m_onTip.reset();
    if (m_idle) {
        wl_event_source_remove(m_idle);
        m_idle = nullptr;
    }
    m_armed.reset();
    m_followMouse.reset();
}

bool CFocusLeave::wanted() const {
    return g_floatLeave && g_floatLeave->value() == 1 && m_followMouse && m_followMouse->good() && **m_followMouse == 1;
}

// the times leaving never unfocuses (and disarms, so the pointer has to
// enter the window again afterwards)
bool CFocusLeave::mayLeave(const PHLWINDOW& w) const {
    if (!wanted() || !Desktop::View::validMapped(w) || !w->isFloating())
        return false;
    if (Fullscreen::controller() && Fullscreen::controller()->isFullscreen(w))
        return false;
    if (w->m_ruleApplicator && w->m_ruleApplicator->noFollowMouse().valueOrDefault())
        return false; // the window opted out of pointer-driven focus
    if (!g_pInputManager || !g_pSeatManager)
        return false;
    // touch: a tap is a click, and Hyprland's touch-down refocus decides
    if (g_pInputManager->m_lastInputTouch)
        return false;
    // a held button (a drag, a text selection), a confined or locked
    // pointer, a forced focus, a popup menu's grab, drag and drop
    if (g_pInputManager->hasHeldButtons() || g_pInputManager->isConstrained() || !g_pInputManager->m_forcedFocus.expired())
        return false;
    if (g_pSeatManager->m_seatGrab || (PROTO::data && PROTO::data->dndActive()))
        return false;
    if (g_layoutManager && g_layoutManager->dragController() && g_layoutManager->dragController()->target())
        return false; // a window being moved or resized
    if ((g_pSessionLockManager && g_pSessionLockManager->isSessionLocked()) || !g_pInputManager->m_exclusiveKeyboardLSes.empty())
        return false;
    if (w->backend().isX11() && x11MenuOpen(w))
        return false;
    return ownsFocus(w, Desktop::focusState()->surface());
}

CFocusLeave::eUnder CFocusLeave::under(const Vector2D& pos, const PHLWINDOW& focused) const {
    if (g_pInputManager->m_relay.popupFromCoords(pos))
        return eUnder::NEUTRAL; // an input method's popup
    const auto MONITOR = State::monitorState()->query().vec(pos).run();
    if (!MONITOR)
        return eUnder::NEUTRAL;

    const auto HIT    = Desktop::viewState()->hitTest();
    Vector2D   coords = {};
    PHLLS      layer  = nullptr;
    if (HIT.layerPopupSurfaceAt(pos, MONITOR, &coords, &layer))
        return eUnder::NEUTRAL;
    for (const auto L : {ZWLR_LAYER_SHELL_V1_LAYER_OVERLAY, ZWLR_LAYER_SHELL_V1_LAYER_TOP}) {
        if (HIT.layerSurfaceAt(pos, &MONITOR->m_layerSurfaceLayers[L], &coords, &layer))
            return eUnder::NEUTRAL;
    }

    const auto WINDOW = HIT.windowAt(pos, HIT_FLAGS);
    if (WINDOW)
        return WINDOW == focused ? eUnder::FOCUSED : eUnder::OTHER;
    // inside the focused window's box, yet no window there: an empty part
    // of its own shape, which hyprshapes lets the pointer through. Still
    // inside the window, not a leave; leaving its box for the desktop is.
    if (Shaped::inBox(focused, pos))
        return eUnder::NEUTRAL;
    return eUnder::DESKTOP;
}

void CFocusLeave::schedule() {
    if (m_idle || !g_pCompositor || !g_pCompositor->m_wlEventLoop)
        return;
    m_idle = wl_event_loop_add_idle(g_pCompositor->m_wlEventLoop, &CFocusLeave::onIdle, this);
}

void CFocusLeave::onIdle(void* data) {
    auto* self   = static_cast<CFocusLeave*>(data);
    self->m_idle = nullptr; // libwayland removes the source once this returns
    self->check();
}

void CFocusLeave::check() {
    if (!g_pInputManager || !g_pCompositor || g_pCompositor->m_isShuttingDown)
        return;

    const auto POS     = g_pInputManager->getMouseCoordsInternal();
    const auto FLOORED = POS.floor();
    const bool MOVED   = !(FLOORED == m_lastPos);
    m_lastPos          = FLOORED;

    const auto FOCUSED = Desktop::focusState()->window();
    if (!FOCUSED || !mayLeave(FOCUSED)) {
        m_armed.reset();
        return;
    }

    switch (under(POS, FOCUSED)) {
        case eUnder::FOCUSED:
            m_armed  = FOCUSED;
            m_armPos = POS;
            break;
        case eUnder::OTHER: m_armed.reset(); break;
        case eUnder::NEUTRAL: break;
        case eUnder::DESKTOP: {
            const bool ARMED = m_armed.lock() == FOCUSED;
            m_armed.reset();
            // a pointer that didn't move (the window moved or closed off
            // it, a refocus) never unfocuses. Nor does one the window moved
            // or shrank away from while it stood still: moving or resizing
            // a window sends no motion, so no check ran then, and the arm
            // is stale unless the window is still where the pointer last
            // was over it.
            if (ARMED && MOVED && Desktop::viewState()->hitTest().windowAt(m_armPos, HIT_FLAGS) == FOCUSED)
                Desktop::focusState()->rawWindowFocus(nullptr, Desktop::FOCUS_REASON_FFM);
            break;
        }
    }
}
