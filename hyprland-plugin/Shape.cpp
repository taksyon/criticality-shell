// hyprland-plugin/Shape.cpp
// plugin:crit_shape: which windows have a shape, and what it is right now.
//
// A shape arrives as a string in the shape language (shape/ShapeSpec.hpp):
// from hl.plugin.shape.set (it wins) or from the crit_shape rule effect,
// which this registers. Windows are looked at when they open, whenever
// their rules are applied again, and all at once at load and after every
// config reload (the plugin can load after the windows opened, and the
// reload it brings re-reads every rule). The spec is resolved lazily, at
// draw and hit-test time, against the window's size and input region as
// they are then, and kept until either changes.
//
// The shape's frame is the window's box: Hyprland 0.57.2 draws a window's
// main surface from the box's top left (Renderer.cpp renderWindow, the
// xdg geometry crop is commented out in ElementRenderer.cpp) and finds the
// surface under the pointer from there too (ViewHitTester.cpp
// windowSurfaceAt), so the input region is taken as it is, surface-local.
// An app with an xdg geometry offset (a client-side shadow) is logged.
//
// Everything here runs on Hyprland's main thread. Nothing is written into
// Hyprland's windows: the plugin's own decorations are added and removed,
// and that is all.
#include "Shape.hpp"
#include "ShapeDecoration.hpp"
#include "globals.hpp"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <format>

#include <hyprland/src/config/ConfigValue.hpp>
#include <hyprland/src/config/shared/animation/AnimationTree.hpp>
#include <hyprland/src/debug/log/Logger.hpp>
#include <hyprland/src/desktop/rule/windowRule/WindowRuleApplicator.hpp>
#include <hyprland/src/desktop/rule/windowRule/WindowRuleEffectContainer.hpp>
#include <hyprland/src/desktop/state/FocusState.hpp>
#include <hyprland/src/desktop/state/ViewQuery.hpp>
#include <hyprland/src/desktop/state/ViewState.hpp>
#include <hyprland/src/desktop/state/WindowState.hpp>
#include <hyprland/src/desktop/view/WLSurface.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/desktop/view/window/WindowBackend.hpp>
#include <hyprland/src/desktop/view/window/WindowGroupMembership.hpp>
#include <hyprland/src/desktop/view/window/WindowMetadata.hpp>
#include <hyprland/src/desktop/view/window/WindowPresentation.hpp>
#include <hyprland/src/event/EventBus.hpp>
#include <hyprland/src/managers/eventLoop/EventLoopManager.hpp>
#include <hyprland/src/managers/eventLoop/EventLoopTimer.hpp>
#include <hyprland/src/managers/fullscreen/FullscreenController.hpp>
#include <hyprland/src/managers/input/InputManager.hpp>
#include <hyprland/src/output/Monitor.hpp>
#include <hyprland/src/protocols/core/Compositor.hpp>

// Lua's C API, declared by hand as main.cpp does (resolved from the Lua
// Hyprland loaded). None of these raises except on running out of memory.
extern "C" {
int         lua_type(lua_State* L, int idx);
const char* lua_tolstring(lua_State* L, int idx, size_t* len);
int         lua_checkstack(lua_State* L, int n);
void        lua_pushnil(lua_State* L);
void        lua_pushboolean(lua_State* L, int b);
void        lua_pushnumber(lua_State* L, double n);
void        lua_pushinteger(lua_State* L, long long n);
const char* lua_pushlstring(lua_State* L, const char* s, size_t len);
void        lua_createtable(lua_State* L, int narr, int nrec);
void        lua_rawseti(lua_State* L, int idx, long long n);
void*       luaL_testudata(lua_State* L, int ud, const char* tname);
}

namespace {
    constexpr int     LUA_TNONE = -1, LUA_TNIL = 0, LUA_TNUMBER = 3, LUA_TSTRING = 4, LUA_TUSERDATA = 7;
    constexpr int64_t API_VERSION = 1;
    const CHyprColor  WARNING{1.F, 0.3F, 0.3F, 1.F};

    int64_t           nowMs() {
        return std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now().time_since_epoch()).count();
    }

    std::string address(const PHLWINDOW& w) {
        return std::format("0x{:x}", reinterpret_cast<uintptr_t>(w.get()));
    }

    // the input region, surface-local: the shape's frame (above)
    CritShape::SInputRegion inputRegionOf(const PHLWINDOW& w) {
        CritShape::SInputRegion r;
        const auto              SURF = w->wlSurface() ? w->wlSurface()->resource() : nullptr;
        if (!SURF)
            return r; // infinite: no shape
        r.infinite = SURF->m_current.inputIsInfinite;
        if (r.infinite)
            return r;
        for (const auto& b : SURF->m_current.input.getRects())
            r.rects.push_back({static_cast<int>(b.x1), static_cast<int>(b.y1), b.x2 - b.x1, b.y2 - b.y1});
        return r;
    }

    PHLWINDOW windowArg(lua_State* L, int idx) {
        const int TYPE = lua_type(L, idx);
        if (TYPE == LUA_TNONE || TYPE == LUA_TNIL)
            return Desktop::focusState()->window();
        if (TYPE == LUA_TUSERDATA) {
            auto* ref = static_cast<PHLWINDOWREF*>(luaL_testudata(L, idx, "HL.Window"));
            return ref ? ref->lock() : nullptr;
        }
        if (TYPE == LUA_TSTRING || TYPE == LUA_TNUMBER) {
            size_t      len = 0;
            const char* s   = lua_tolstring(L, idx, &len);
            if (!s || len == 0)
                return Desktop::focusState()->window();
            return Desktop::viewState()->query().selector(std::string{s, len}).runWindow();
        }
        return nullptr;
    }

    std::string stringArg(lua_State* L, int idx) {
        if (lua_type(L, idx) != LUA_TSTRING)
            return {};
        size_t      len = 0;
        const char* s   = lua_tolstring(L, idx, &len);
        return s ? std::string{s, len} : std::string{};
    }

    void pushString(lua_State* L, const std::string& s) {
        lua_pushlstring(L, s.data(), s.size());
    }

    // Hyprland's own grab allowance round a window (ViewHitTester.cpp:42-48):
    // these three are integers there, so the typed reads are safe
    double borderGrabArea() {
        static auto PRESIZEONBORDER   = CConfigValue<Config::INTEGER>("general:resize_on_border");
        static auto PBORDERSIZE       = CConfigValue<Config::INTEGER>("general:border_size");
        static auto PBORDERGRABEXTEND = CConfigValue<Config::INTEGER>("general:extend_border_grab_area");
        return *PRESIZEONBORDER ? static_cast<double>(*PBORDERSIZE + *PBORDERGRABEXTEND) : 0.0;
    }

    // why a window with a shape is drawn and hit-tested as a rectangle
    // anyway; null when it isn't
    const char* ineligible(const PHLWINDOW& w) {
        if (!Desktop::View::validMapped(w) || w->isHidden())
            return "not mapped";
        if (w->backend().isX11())
            return "X11";
        if (w->grouping().group())
            return "grouped";
        const auto& FS = Fullscreen::controller();
        if (FS && FS->isFullscreen(w, Fullscreen::FSMODE_FULLSCREEN))
            return "fullscreen";
        const bool MAXIMISED = FS && FS->isFullscreen(w, Fullscreen::FSMODE_MAXIMIZED);
        if (MAXIMISED && g_shapeOnMaximized->value() != 1)
            return "maximised";
        if (!MAXIMISED && !w->isFloating() && g_shapeOnTiled->value() != 1)
            return "tiled";
        return nullptr;
    }
}

bool CShape::enabled() const {
    return m_live && g_shapeEnabled && g_shapeEnabled->value() == 1;
}

bool CShape::eligible(const PHLWINDOW& w) const {
    return w && enabled() && !ineligible(w);
}

CShape::SShaped* CShape::find(const PHLWINDOW& w) {
    if (!w)
        return nullptr;
    const auto IT = m_windows.find(w.get());
    return IT != m_windows.end() && IT->second.window.lock() == w ? &IT->second : nullptr;
}

const CShape::SShaped* CShape::find(const PHLWINDOW& w) const {
    if (!w)
        return nullptr;
    const auto IT = m_windows.find(w.get());
    return IT != m_windows.end() && IT->second.window.lock() == w ? &IT->second : nullptr;
}

// The rule effect's value for the window, as Hyprland's rule applicator
// left it: a later rule overwrites an earlier one, and entries can be erased
// or null between passes (WindowRuleApplicator.cpp:97, :119-142).
std::string CShape::ruleSpecOf(const PHLWINDOW& w) const {
    if (!m_effectRegistered || !w || !w->m_ruleApplicator)
        return {};
    const auto& PROPS = w->m_ruleApplicator->m_otherProps.props;
    const auto  IT    = PROPS.find(m_effect);
    return IT != PROPS.end() && IT->second ? IT->second->effect : std::string{};
}

void CShape::init() {
    m_live             = true;
    m_effect           = Desktop::Rule::windowEffects()->registerEffect("crit_shape");
    m_effectRegistered = true;

    HyprlandAPI::addLuaFunction(PHANDLE, "shape", "version", &CShape::luaVersion);
    HyprlandAPI::addLuaFunction(PHANDLE, "shape", "set", &CShape::luaSet);
    HyprlandAPI::addLuaFunction(PHANDLE, "shape", "clear", &CShape::luaClear);
    HyprlandAPI::addLuaFunction(PHANDLE, "shape", "get", &CShape::luaGet);
    HyprlandAPI::addLuaFunction(PHANDLE, "shape", "status", &CShape::luaStatus);

    auto& E     = Event::bus()->m_events;
    m_onOpen    = E.window.open.listen([this](const PHLWINDOW& w) { refresh(w); });
    m_onRules   = E.window.updateRules.listen([this](const PHLWINDOW& w) { refresh(w); });
    m_onClose   = E.window.close.listen([this](const PHLWINDOW& w) {
        if (auto* s = find(w))
            s->onCommit.reset(); // the surface goes with the unmap
    });
    m_onDestroy = E.window.destroy.listen([this](const PHLWINDOWREF&) {
        // the window is dying: its decorations go with it, and so does our
        // entry (its weak reference has already expired)
        std::erase_if(m_windows, [](const auto& e) { return e.second.window.expired(); });
    });
    // the outline's colour follows focus: both windows redraw
    m_onActive = E.window.active.listen([this](const PHLWINDOW&, Desktop::eFocusReason) { damageAll(); });
    // after a reload the options are back at their defaults (input 0) and
    // every rule has been read again; after a runtime hl.config, an option
    // may have changed. Either way: look again, latches cleared on reload.
    m_onReload  = E.config.reloaded.listen([this] {
        m_drawFailed  = false;
        m_inputFailed = false;
        scan();
        syncHook();
        damageAll();
    });
    m_onRefresh = E.config.props_refreshed.listen([this](bool) {
        scan();
        syncHook();
        damageAll();
    });

    // the pointer looked at again when a shape changes under it; one timer,
    // armed for 50 ms at most, so a sliding tray is one check, not one a frame
    m_nudge = makeShared<CEventLoopTimer>(
        std::nullopt,
        [](const SP<CEventLoopTimer>&, void*) {
            if (g_pInputManager && ShapeInput::active())
                g_pInputManager->simulateMouseMovement();
        },
        nullptr);
    g_pEventLoopManager->addTimer(m_nudge);
    m_later = makeShared<CEventLoopTimer>(std::nullopt, [this](const SP<CEventLoopTimer>&, void*) { runLater(); }, nullptr);
    g_pEventLoopManager->addTimer(m_later);

    scan();
    syncHook();
}

// The plugin goes: everything undone in the order nothing can reach what
// has already gone. Deferred work first (it would run in unloaded code),
// then the hook (it reads our windows), then the decorations and their GL,
// the program, the effect, the Lua functions, the listeners.
void CShape::shutdown() {
    for (auto* t : {&m_nudge, &m_later}) {
        if (!*t)
            continue;
        (*t)->cancel();
        g_pEventLoopManager->removeTimer(*t);
        t->reset();
    }
    m_notes.clear();

    ShapeInput::remove();

    for (auto& [_, s] : m_windows)
        detach(s);
    m_windows.clear();

    ShapeGL::release();

    if (m_effectRegistered) {
        Desktop::Rule::windowEffects()->unregisterEffect(m_effect);
        m_effectRegistered = false;
    }

    for (const char* fn : {"version", "set", "clear", "get", "status"})
        HyprlandAPI::removeLuaFunction(PHANDLE, "shape", fn);

    m_onOpen.reset();
    m_onClose.reset();
    m_onDestroy.reset();
    m_onRules.reset();
    m_onActive.reset();
    m_onReload.reset();
    m_onRefresh.reset();
    m_live = false;
}

void CShape::refresh(const PHLWINDOW& w) {
    if (!m_live || !w)
        return;
    const auto RULE = ruleSpecOf(w);
    auto*      s    = find(w);
    if (!s) {
        if (RULE.empty())
            return;
        m_windows.erase(w.get()); // a stale entry at a reused address
        s         = &m_windows[w.get()];
        s->window = w;
    }
    s->ruleSpec      = RULE;
    const auto& TEXT = !s->luaSpec.empty() ? s->luaSpec : s->ruleSpec;
    if (TEXT.empty()) {
        detach(*s);
        m_windows.erase(w.get());
        return;
    }

    const bool CHANGED = TEXT != s->text;
    if (CHANGED) {
        s->text          = TEXT;
        s->resolvedValid = false;
        auto parsed      = CritShape::parseSpec(TEXT);
        s->spec          = std::move(parsed.spec);
        s->parseError    = std::move(parsed.error);
        if (!s->parseError.empty())
            Log::logger->log(Log::ERR, std::format("[criticality-scram] shape: {} \"{}\": {}", address(w), TEXT, s->parseError));
    }

    // Hyprland neither damages a decoration it is given nor redraws one
    // whose picture changed by itself: a new shape is damaged here, where
    // the old outline was and where the new one goes
    if (s->parseError.empty() && !s->spec.off && enabled()) {
        if (attach(*s, w) || CHANGED)
            redraw(*s);
    } else
        detach(*s);
}

// true when a decoration was added
bool CShape::attach(SShaped& s, const PHLWINDOW& w) {
    if (!Desktop::View::validMapped(w))
        return false; // addWindowDecoration refuses; window.open comes back here
    bool       added = false;
    const auto add   = [&](WP<IHyprWindowDecoration>& weak, IHyprWindowDecoration*& raw, CShapeDecoration::eKind kind) {
        if (!weak.expired())
            return;
        SP<IHyprWindowDecoration> deco = makeShared<CShapeDecoration>(w, kind);
        IHyprWindowDecoration*    ptr  = deco.get();
        weak                           = deco;
        if (HyprlandAPI::addWindowDecoration(PHANDLE, w, std::move(deco))) {
            raw   = ptr;
            added = true;
        } else {
            weak.reset();
            raw = nullptr;
        }
    };
    add(s.border, s.borderRaw, CShapeDecoration::BORDER);
    add(s.shadow, s.shadowRaw, CShapeDecoration::SHADOW);
    watchCommits(s, w);
    return added;
}

void CShape::detach(SShaped& s) {
    s.onCommit.reset();
    const auto drop = [](WP<IHyprWindowDecoration>& weak, IHyprWindowDecoration*& raw) {
        if (const auto D = weak.lock()) {
            D->damageEntire(); // removing it doesn't: what it drew would stay
            static_cast<CShapeDecoration*>(D.get())->release();
            HyprlandAPI::removeWindowDecoration(PHANDLE, raw);
        }
        weak.reset();
        raw = nullptr;
    };
    drop(s.border, s.borderRaw);
    drop(s.shadow, s.shadowRaw);
}

void CShape::redraw(SShaped& s) {
    for (const auto& weak : {s.border, s.shadow})
        if (const auto D = weak.lock())
            static_cast<CShapeDecoration*>(D.get())->redraw();
}

void CShape::watchCommits(SShaped& s, const PHLWINDOW& w) {
    if (s.onCommit || !s.spec.usesInput())
        return;
    const auto SURF = w->wlSurface() ? w->wlSurface()->resource() : nullptr;
    if (!SURF)
        return;
    s.onCommit = SURF->m_events.commit.listen([this, ref = PHLWINDOWREF{w}] { onCommit(ref); });
}

// a commit of an `input` window: when its region moved, so did the outline
// (the client's own damage needn't reach the border round it), and when
// the pointer is over the window, the window under the pointer may have
// changed without the pointer moving. Only damage and a timer here, inside
// the commit.
void CShape::onCommit(const PHLWINDOWREF& ref) {
    const auto W = ref.lock();
    auto*      s = find(W);
    if (!s || !eligible(W))
        return;
    const auto HASH = CritShape::regionHash(inputRegionOf(W));
    if (HASH == s->lastRegion)
        return;
    s->lastRegion = HASH;
    redraw(*s);
    if (!ShapeInput::active() || !m_nudge || !g_pInputManager)
        return;
    const auto BOX = W->geometricBox(Desktop::View::IGeometric::GEOMETRIC_CURRENT).expand(borderGrabArea() + 1);
    if (BOX.containsPoint(g_pInputManager->getMouseCoordsInternal()) && !m_nudge->armed())
        m_nudge->updateTimeout(std::chrono::milliseconds(50));
}

void CShape::scan() {
    if (!m_live)
        return;
    std::erase_if(m_windows, [](const auto& e) { return e.second.window.expired(); });
    for (const auto& w : Desktop::windowState()->windows())
        if (w && Desktop::View::validMapped(w))
            refresh(w);
}

// an option the outlines are drawn with, or focus, changed
void CShape::damageAll() {
    for (auto& [_, s] : m_windows)
        redraw(s);
}

void CShape::syncHook() {
    const bool WANT = enabled() && g_shapeInput && g_shapeInput->value() == 1 && !m_inputFailed;
    if (WANT && !ShapeInput::active()) {
        std::string why;
        if (ShapeInput::install(why))
            Log::logger->log(Log::INFO, "[criticality-scram] shape: pointer pass-through on");
        else
            latchInput(why);
    } else if (!WANT && ShapeInput::active()) {
        ShapeInput::uninstall();
        Log::logger->log(Log::INFO, "[criticality-scram] shape: pointer pass-through off");
    }
}

// Failures switch the part off until a config reload, logged every time
// and shown once a session for each reason (a missing symbol would come
// back after every reload otherwise). Both can be reached from inside a
// frame or the hook, so the notification, and taking the hook out, wait for
// the event loop.
void CShape::latchInput(const std::string& why) {
    if (m_inputFailed)
        return;
    m_inputFailed = true;
    Log::logger->log(Log::ERR, std::format("[criticality-scram] shape: pointer pass-through off: {}", why));
    later("[criticality-scram] window shapes: pointer pass-through is off (" + why + ")", true);
}

void CShape::latchDraw(const std::string& why) {
    if (m_drawFailed)
        return;
    m_drawFailed = true;
    Log::logger->log(Log::ERR, std::format("[criticality-scram] shape: outlines off: {}", why));
    later("[criticality-scram] window shapes: outlines are off (" + why + ")", false);
}

void CShape::later(const std::string& note, bool unhook) {
    if (m_noted.insert(note).second)
        m_notes.push_back(note);
    m_unhookLater = m_unhookLater || unhook;
    if (m_later && !m_later->armed())
        m_later->updateTimeout(std::chrono::milliseconds(0));
}

void CShape::runLater() {
    auto notes  = std::move(m_notes);
    bool unhook = m_unhookLater;
    m_notes.clear();
    m_unhookLater = false;
    // a reload in between clears the latch and may have put it back in
    if (unhook && m_inputFailed && ShapeInput::active())
        ShapeInput::uninstall();
    for (const auto& n : notes)
        HyprlandAPI::addNotification(PHANDLE, n, WARNING, 8000);
}

bool CShape::isShaped(const PHLWINDOW& w) {
    return shapeFor(w) != nullptr;
}

bool CShape::passesThrough(const PHLWINDOW& w, const Vector2D& pos) {
    if (!w || !ShapeInput::active() || m_inputFailed)
        return false;
    const auto H = hitShape(w);
    if (!H.shape || H.shape->empty())
        return false;
    const auto BOX = w->geometricBox(Desktop::View::IGeometric::GEOMETRIC_CURRENT);
    return BOX.containsPoint(pos) && !CritShape::keepsPoint(H, {pos.x, pos.y});
}

const CritShape::SResolved* CShape::shapeFor(const PHLWINDOW& w, Vector2D* stretch) {
    if (stretch)
        *stretch = {1, 1};
    auto* s = find(w);
    if (!s || !s->parseError.empty() || s->spec.off || !eligible(w))
        return nullptr;

    // the size to resolve at: the box's, except while Hyprland animates the
    // box to another size, when it stretches the client's last committed
    // picture over it; the shape is kept at that size and stretched the
    // same way, instead of resolved, uploaded and drawn again every frame
    const auto BOXSIZE   = w->size(Desktop::View::IGeometric::GEOMETRIC_CURRENT);
    const auto COMMITTED = w->backend().geometry().box.size();
    const bool ANIMATING = w->sizeAnimation() && w->sizeAnimation()->isBeingAnimated() && COMMITTED.x >= 1 && COMMITTED.y >= 1;
    const auto SIZE      = ANIMATING ? COMMITTED : BOXSIZE;
    const bool INPUT     = s->spec.usesInput();
    const auto REGION    = INPUT ? inputRegionOf(w) : CritShape::SInputRegion{};
    const auto HASH      = INPUT ? CritShape::regionHash(REGION) : 0;

    if (!s->loggedOffset) {
        s->loggedOffset   = true;
        const auto OFFSET = w->backend().geometry().box.pos();
        Log::logger->log(OFFSET == Vector2D{} ? Log::INFO : Log::WARN,
                         std::format("[criticality-scram] shape: {} \"{}\" xdg geometry offset {},{}{}", address(w), s->text, OFFSET.x, OFFSET.y,
                                     OFFSET == Vector2D{} ? "" : " (its shape is measured from the surface's top left, where Hyprland draws it)"));
    }

    // curves within a quarter of a device px of the true ones, on the
    // window's own monitor
    const auto   MON   = w->m_monitor.lock();
    const double SCALE = MON && MON->m_scale > 0 ? MON->m_scale : 1.0;
    const double FLAT  = CritShape::FLATNESS / std::clamp(SCALE, 0.25, 8.0);

    if (!s->resolvedValid || s->w != SIZE.x || s->h != SIZE.y || s->region != HASH || s->flatness != FLAT) {
        s->resolved      = CritShape::resolve(s->spec, SIZE.x, SIZE.y, REGION, FLAT);
        s->resolvedValid = true;
        s->w             = SIZE.x;
        s->h             = SIZE.y;
        s->region        = HASH;
        s->flatness      = FLAT;
        // an `input` window before its first commit with a region is every
        // such window's first state, not a fault: said quietly
        if (!s->resolved.error.empty() && s->resolved.error != s->loggedError)
            Log::logger->log(s->resolved.pending ? Log::DEBUG : Log::ERR,
                             s->resolved.pending ?
                                 std::format("[criticality-scram] shape: {} \"{}\": no input region yet, a rectangle until the window sets one", address(w), s->text) :
                                 std::format("[criticality-scram] shape: {} \"{}\" at {}x{}: {}", address(w), s->text, SIZE.x, SIZE.y, s->resolved.error));
        s->loggedError = s->resolved.error;
    }
    if (s->resolved.none)
        return nullptr;
    if (stretch && SIZE.x > 0 && SIZE.y > 0)
        *stretch = {BOXSIZE.x / SIZE.x, BOXSIZE.y / SIZE.y};
    return &s->resolved;
}

CritShape::SHitShape CShape::hitShape(const PHLWINDOW& w) {
    CritShape::SHitShape h;
    if (m_inputFailed || !g_shapeInput || g_shapeInput->value() != 1)
        return h;
    Vector2D    k;
    const auto* R = shapeFor(w, &k);
    if (!R || k.x <= 0 || k.y <= 0)
        return h;
    const auto BOX  = w->geometricBox(Desktop::View::IGeometric::GEOMETRIC_CURRENT);
    h.shape         = &R->geom;
    h.boxPos        = {BOX.x, BOX.y};
    h.surfaceOffset = {}; // the shape's frame is the box's
    h.scale         = {1.0 / k.x, 1.0 / k.y};
    h.grab          = w->backend().traits().overrideRedirect ? 0.0 : borderGrabArea();
    return h;
}

// The decorations skip an outline whose picture would be larger than their
// framebuffer may be (8192 device px a side, or what GL allows). With
// shaped_rule Hyprland's own border is hidden, so such a window has none:
// said once for a window (by whichever of the two comes first), not every
// frame.
void CShape::warnTooLarge(const PHLWINDOW& w, const char* what, double fw, double fh, double max) {
    auto* s = find(w);
    if (!s || s->loggedTooLarge)
        return;
    s->loggedTooLarge = true;
    Log::logger->log(Log::WARN,
                     std::format("[criticality-scram] shape: {} \"{}\": its {} would take a picture of {}x{} device px, more than {} a side: the border and the shadow are each left out while "
                                 "theirs is that large (said once for this window)",
                                 address(w), s->text, what, fw, fh, max));
}

// Linear over the border animation's duration (Hyprland eases its own with
// the animation's curve; the difference is a few frames of tint).
float CShape::focusFade(const PHLWINDOW& w) {
    auto* s = find(w);
    if (!s)
        return 0.F;
    const float TARGET = w == Desktop::focusState()->window() ? 1.F : 0.F;
    const auto  NOW    = nowMs();
    if (s->fadeTo < 0.F) {
        s->fadeFrom = s->fadeTo = TARGET;
        s->fadeStart            = NOW;
    }

    double duration = 0.0;
    if (const auto CFG = Config::animationTree()->getAnimationPropertyConfig("border"); CFG) {
        const auto VALUES = CFG->pValues.lock();
        if (VALUES && VALUES->internalEnabled)
            duration = std::max(0.0, static_cast<double>(VALUES->internalSpeed) * 100.0);
    }
    const auto at = [&] {
        if (duration <= 0.0)
            return s->fadeTo;
        const double T = std::clamp(static_cast<double>(NOW - s->fadeStart) / duration, 0.0, 1.0);
        return static_cast<float>(s->fadeFrom + (s->fadeTo - s->fadeFrom) * T);
    };

    if (TARGET != s->fadeTo) {
        s->fadeFrom  = at();
        s->fadeTo    = TARGET;
        s->fadeStart = NOW;
    }
    return at();
}

std::string CShape::status() {
    const auto  opt = [](const SP<Config::Values::CIntValue>& v) { return v ? std::to_string(v->value()) : std::string{"?"}; };
    std::string out = std::format("crit_shape {}: enabled={} draw={} input={} shadow={} on_tiled={} on_maximized={} debug={}\n", API_VERSION, opt(g_shapeEnabled), opt(g_shapeDraw),
                                  opt(g_shapeInput), opt(g_shapeShadow), opt(g_shapeOnTiled), opt(g_shapeOnMaximized), opt(g_shapeDebug));
    out += std::format("pass-through: {}{}, outlines: {}\n", ShapeInput::active() ? "hook in" : "hook out", m_inputFailed ? " (failed; a config reload retries)" : "",
                       m_drawFailed ? "failed (a config reload retries)" : "ok");
    if (m_windows.empty())
        out += "no window has a shape\n";
    for (auto& [_, s] : m_windows) {
        const auto W = s.window.lock();
        if (!W)
            continue;
        out += std::format("{} {} \"{}\": \"{}\" from {}", address(W), W->metadata().appID(), W->metadata().title(), s.text, s.luaSpec.empty() ? "rule" : "set()");
        if (!s.parseError.empty())
            out += " error: " + s.parseError;
        else if (s.spec.off)
            out += " (off)";
        else if (const char* WHY = enabled() ? ineligible(W) : "disabled"; WHY)
            out += std::format(" not shaped: {}", WHY);
        else if (const auto* R = shapeFor(W); R)
            out += std::format(" shaped, {} contours, {} segments{}{}", R->geom.contours.size(), R->geom.segments(), R->nodraw ? ", nodraw" : "", R->debug ? ", debug" : "");
        else
            out += std::format(" no shape{}", s.resolved.error.empty() ? std::string{" (empty or infinite region)"} : ": " + s.resolved.error);

        // the helper hides Hyprland's own border; a bare rule doesn't
        bool hidden = false;
        if (W->m_ruleApplicator && W->m_ruleApplicator->activeBorderColor().hasValue()) {
            const auto C = W->m_ruleApplicator->activeBorderColor().value().m_colors;
            hidden       = std::ranges::all_of(C, [](const CHyprColor& c) { return c.a < 0.001; });
        }
        const auto OFFSET = W->backend().geometry().box.pos();
        out += std::format(", builtin_border={}, offset={},{}\n", hidden ? "hidden" : "visible", OFFSET.x, OFFSET.y);
    }
    return out;
}

// hl.plugin.shape.version() -> integer
int CShape::luaVersion(lua_State* L) {
    if (!lua_checkstack(L, 1))
        return 0;
    lua_pushinteger(L, API_VERSION);
    return 1;
}

// hl.plugin.shape.set(window, spec) -> ok, error. `window` an HL.Window, a
// selector ("address:0x...", "class:foot") or nil for the focused one.
// Wins over the rule until clear().
int CShape::luaSet(lua_State* L) {
    bool        ok = false;
    std::string err;
    try {
        const auto W    = windowArg(L, 1);
        const auto SPEC = stringArg(L, 2);
        if (!W)
            err = "no such window";
        else if (SPEC.empty())
            err = "no spec (clear() takes a shape away)";
        else if (auto parsed = CritShape::parseSpec(SPEC); !parsed.error.empty())
            err = parsed.error;
        else {
            if (!g_shape.find(W)) {
                g_shape.m_windows.erase(W.get());
                g_shape.m_windows[W.get()].window = W;
            }
            g_shape.find(W)->luaSpec = SPEC;
            g_shape.refresh(W);
            ok = true;
        }
    } catch (const std::exception& e) { err = e.what(); } catch (...) {
        err = "internal error";
    }
    if (!lua_checkstack(L, 2))
        return 0;
    lua_pushboolean(L, ok);
    if (ok)
        return 1;
    pushString(L, err);
    return 2;
}

// hl.plugin.shape.clear(window) -> ok: back to the rule's shape, if any
int CShape::luaClear(lua_State* L) {
    bool ok = false;
    try {
        const auto W = windowArg(L, 1);
        if (auto* s = g_shape.find(W)) {
            s->luaSpec.clear();
            g_shape.refresh(W);
            ok = true;
        }
    } catch (...) { ok = false; }
    if (!lua_checkstack(L, 1))
        return 0;
    lua_pushboolean(L, ok);
    return 1;
}

// hl.plugin.shape.get(window) -> spec, outline, why. The outline is the
// resolved shape in global logical px (as hyprctl -j clients' `at`): a list
// of contours, each a flat list x1, y1, x2, y2, ... Nil when the window is
// drawn as a rectangle, and `why` says why.
int CShape::luaGet(lua_State* L) {
    std::string                      spec, why;
    bool                             has = false;
    std::vector<std::vector<double>> outline;
    try {
        const auto W = windowArg(L, 1);
        auto*      s = g_shape.find(W);
        if (!W)
            why = "no such window";
        else if (!s)
            why = "no shape";
        else {
            has  = true;
            spec = s->text;
            if (!s->parseError.empty())
                why = s->parseError;
            else if (const char* NOT = g_shape.enabled() ? ineligible(W) : "disabled"; NOT)
                why = NOT;
            else if (Vector2D k; const auto* R = g_shape.shapeFor(W, &k)) {
                const auto BOX = W->geometricBox(Desktop::View::IGeometric::GEOMETRIC_CURRENT);
                for (const auto& c : R->geom.contours) {
                    auto& flat = outline.emplace_back();
                    for (const auto& v : c.v) {
                        flat.push_back(BOX.x + v.x * k.x);
                        flat.push_back(BOX.y + v.y * k.y);
                    }
                }
            } else
                why = s->resolved.error.empty() ? "empty or infinite region" : s->resolved.error;
        }
    } catch (const std::exception& e) {
        has = false;
        why = e.what();
    } catch (...) {
        has = false;
        why = "internal error";
    }

    if (!lua_checkstack(L, 6))
        return 0;
    if (has)
        pushString(L, spec);
    else
        lua_pushnil(L);
    if (outline.empty())
        lua_pushnil(L);
    else {
        lua_createtable(L, static_cast<int>(outline.size()), 0);
        for (size_t i = 0; i < outline.size(); ++i) {
            lua_createtable(L, static_cast<int>(outline[i].size()), 0);
            for (size_t j = 0; j < outline[i].size(); ++j) {
                lua_pushnumber(L, outline[i][j]);
                lua_rawseti(L, -2, static_cast<long long>(j) + 1);
            }
            lua_rawseti(L, -2, static_cast<long long>(i) + 1);
        }
    }
    if (why.empty())
        lua_pushnil(L);
    else
        pushString(L, why);
    return 3;
}

// hl.plugin.shape.status() -> text: the options, the hook, every window
// with a shape. `hyprctl eval` prints only ok or an error, so from a shell:
//   hyprctl eval 'error(hl.plugin.shape.status())'
int CShape::luaStatus(lua_State* L) {
    std::string text;
    try {
        text = g_shape.status();
    } catch (const std::exception& e) { text = std::string{"status failed: "} + e.what(); } catch (...) {
        text = "status failed";
    }
    Log::logger->log(Log::INFO, "[criticality-scram] shape status:\n" + text);
    if (!lua_checkstack(L, 1))
        return 0;
    pushString(L, text);
    return 1;
}
