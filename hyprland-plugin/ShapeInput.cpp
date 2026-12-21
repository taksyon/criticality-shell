// hyprland-plugin/ShapeInput.cpp
// plugin:crit_shape:input: the pointer goes through a shaped window's empty
// parts to whatever is underneath.
//
// An input region alone isn't enough: Hyprland picks the window under the
// pointer by its box (ViewHitTester.cpp), and where the surface itself
// doesn't take the point it falls back to the window's main surface
// (InputManager.cpp:536-542), so the empty corners still belong to it. This
// hooks the one function every "which window is here" goes through,
// CViewHitTester::windowAtInternal (private, out of line and exported, 2
// direct callers: windowAt and windowAtWorkspace), and when the window it
// found has a shape that doesn't hold the point, asks again with that window
// left out. shape/HitLogic.hpp has the decision itself, tested without
// Hyprland.
//
// The hook is in only while `input` is 1 (the shell sends it; it is 0 after
// every reload), and comes out at 0 and at exit. Any failure leaves the
// pointer as it always was: no symbol, a hook that won't go in, or an
// exception inside it switch pass-through off until a config reload.
#include "Shape.hpp"
#include "globals.hpp"

#include <format>

#include <hyprland/src/debug/log/Logger.hpp>
#include <hyprland/src/desktop/state/ViewHitTester.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/plugins/HookSystem.hpp>

namespace {
    // the private member's mangled name: const, (const Vector2D&, uint16_t,
    // PHLWINDOW, PHLWORKSPACE). Hyprland 0.57.2.
    constexpr const char* SYMBOL = "_ZNK7Desktop14CViewHitTester16windowAtInternalERKN9Hyprutils4Math8Vector2DEtNS1_6Memory14CSharedPointerINS_4View7CWindowEEENS7_IN9Workspace12"
                                   "CHLWorkspaceEEE";

    // A const member function with this ABI is a free function with `this`
    // first: the returned PHLWINDOW goes back through a hidden pointer (rdi),
    // `this` follows (rsi), the two smart pointers by invisible reference.
    using FWindowAt = PHLWINDOW (*)(const Desktop::CViewHitTester*, const Vector2D&, uint16_t, PHLWINDOW, PHLWORKSPACE);

    CFunctionHook*   g_hook   = nullptr;
    FWindowAt        g_orig   = nullptr;
    bool             g_active = false;
    thread_local int g_depth  = 0;

    PHLWINDOW hkWindowAt(const Desktop::CViewHitTester* self, const Vector2D& pos, uint16_t props, PHLWINDOW ignore, PHLWORKSPACE ws) {
        const FWindowAt ORIG = g_orig;
        // nothing shaped, or switched off: the original answer, nothing else
        if (!g_active || g_shape.empty() || g_shape.inputFailed())
            return ORIG(self, pos, props, ignore, ws);
        try {
            return CritShape::passThrough<PHLWINDOW>(
                CritShape::Vec2{pos.x, pos.y}, ignore, [&](const PHLWINDOW& ig) { return ORIG(self, pos, props, ig, ws); },
                [](const PHLWINDOW& w) { return g_shape.hitShape(w); }, [&](const PHLWINDOW& w) { return !w->backend().isX11() && w->hasPopupAt(pos); }, g_depth);
        } catch (const std::exception& e) {
            g_depth = 0;
            g_shape.latchInput(std::string{"exception in the hit test: "} + e.what());
        } catch (...) {
            g_depth = 0;
            g_shape.latchInput("exception in the hit test");
        }
        return ORIG(self, pos, props, ignore, ws);
    }
}

bool ShapeInput::install(std::string& why) {
    if (g_active)
        return true;
    if (!g_hook) {
        const auto MATCHES = HyprlandAPI::findFunctionsByName(PHANDLE, SYMBOL);
        void*      address = nullptr;
        size_t     exact   = 0;
        for (const auto& m : MATCHES) {
            if (m.signature == SYMBOL) {
                address = m.address;
                ++exact;
            }
        }
        if (exact != 1 || !address) {
            why = std::format("Hyprland's windowAtInternal not found ({} matches): built for another Hyprland?", exact);
            return false;
        }
        g_hook = HyprlandAPI::createFunctionHook(PHANDLE, address, reinterpret_cast<const void*>(&hkWindowAt));
        if (!g_hook) {
            why = "the hook could not be created";
            return false;
        }
    }
    if (!g_hook->hook()) {
        why = "the hook would not go in (Hyprland's log says why)";
        return false;
    }
    g_orig   = reinterpret_cast<FWindowAt>(g_hook->m_original);
    g_active = g_orig != nullptr;
    if (!g_active) {
        g_hook->unhook();
        why = "the hook gave no way back to the original";
        return false;
    }
    return true;
}

void ShapeInput::uninstall() {
    if (!g_hook)
        return;
    // off first: a call already past the check above finishes through the
    // land trampoline, which Hyprland never frees
    g_active = false;
    g_hook->unhook();
}

void ShapeInput::remove() {
    uninstall();
    if (g_hook)
        HyprlandAPI::removeFunctionHook(PHANDLE, g_hook);
    g_hook = nullptr;
    g_orig = nullptr;
}

bool ShapeInput::active() {
    return g_active;
}
