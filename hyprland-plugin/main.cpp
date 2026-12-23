// hyprland-plugin/main.cpp
// criticality-scram: the SCRAM window close for Hyprland 0.57+ (Lua config).
// See README.md beside this file.
#include "FocusLeave.hpp"
#include "PalmGuard.hpp"
#include "Scram.hpp"
#include "Shape.hpp"
#include "globals.hpp"

#include <stdexcept>
#include <string>

#include <hyprland/src/desktop/state/ViewQuery.hpp>
#include <hyprland/src/desktop/state/ViewState.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/event/EventBus.hpp>
#include <hyprland/src/version.h>

// Two calls of Lua's C API, declared here rather than taken from lua.h: they
// are resolved from the Lua Hyprland itself loaded, whichever its version, and
// building needs no Lua headers. Both are unchanged since Lua 5.1.
extern "C" {
int         lua_type(lua_State* L, int idx);
const char* lua_tolstring(lua_State* L, int idx, size_t* len);
}
static constexpr int LUA_TNUMBER = 3, LUA_TSTRING = 4;

static CHyprSignalListener g_onOpen, g_onDestroy, g_onRender, g_onReload;

static PHLWINDOW windowFor(const std::string& selector) {
    if (selector.empty())
        return nullptr; // the focused one
    return Desktop::viewState()->query().selector(selector).runWindow();
}

// hl.plugin.scram.close([window]): `window` a selector as the dispatchers
// take ("address:0x...", "class:foot", ...); none for the focused window
static int luaClose(lua_State* L) {
    std::string selector;
    const int   TYPE = lua_type(L, 1);
    if (TYPE == LUA_TSTRING || TYPE == LUA_TNUMBER) {
        size_t      len = 0;
        const char* s   = lua_tolstring(L, 1, &len);
        if (s)
            selector.assign(s, len);
    }
    const auto W = windowFor(selector);
    if (!selector.empty() && !W)
        return 0; // no such window: nothing to close
    g_scram.close(W);
    return 0;
}

APICALL EXPORT std::string PLUGIN_API_VERSION() {
    return HYPRLAND_API_VERSION;
}

template <typename T, typename... A>
static SP<T> option(SP<T>& slot, A&&... args) {
    slot = makeShared<T>(std::forward<A>(args)...);
    HyprlandAPI::addConfigValueV2(PHANDLE, slot);
    return slot;
}

APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle) {
    PHANDLE = handle;

    if (std::string{__hyprland_api_get_hash()} != __hyprland_api_get_client_hash()) {
        HyprlandAPI::addNotification(PHANDLE, "[criticality-scram] built for another Hyprland: rebuild it against this one", CHyprColor{1.F, 0.3F, 0.3F, 1.F}, 6000);
        throw std::runtime_error("[criticality-scram] version mismatch");
    }

    using namespace Config::Values;
    const auto unit = [] { return SFloatValueOptions{.min = 0.F, .max = 1.F}; };

    // timing
    option(g_enabled, "plugin:crit_scram:enabled", "1 = windows close with the SCRAM; 0 = as usual (close() still closes)", 1, SIntValueOptions{.min = 0, .max = 1});
    option(g_duration, "plugin:crit_scram:duration", "the burst, ms (interference, then the tube folding up)", 650, SIntValueOptions{.min = 100, .max = 5000});
    option(g_fade, "plugin:crit_scram:fade", "the overlay's fade once the window has gone, ms", 140, SIntValueOptions{.min = 0, .max = 2000});
    option(g_hold, "plugin:crit_scram:hold", "longest wait after the burst for the window to go before fading anyway, ms", 1000, SIntValueOptions{.min = 0, .max = 10000});
    option(g_closeAt, "plugin:crit_scram:close_at", "when close() sends the real close, as a fraction of the burst", 1.F, unit());
    option(g_announce, "plugin:crit_scram:announce", "1 = post scram>>ADDRESS,CLASS on the event socket as an effect starts", 1, SIntValueOptions{.min = 0, .max = 1});

    // the picture
    option(g_intensity, "plugin:crit_scram:intensity", "how hard the picture breaks up, 0 calm to 3 wild", 1.F, SFloatValueOptions{.min = 0.F, .max = 3.F});
    option(g_static, "plugin:crit_scram:static", "snow over the picture", 0.45F, unit());
    option(g_split, "plugin:crit_scram:split", "colour channels parting", 0.5F, unit());
    option(g_shear, "plugin:crit_scram:shear", "bands slipping sideways (horizontal hold)", 0.6F, unit());
    option(g_collapse, "plugin:crit_scram:collapse", "the tube powering off: picture to a line to a dot (0 = none)", 1.F, unit());
    option(g_collapseAt, "plugin:crit_scram:collapse_at", "where in the burst the power-off begins", 0.55F, unit());
    option(g_backAlpha, "plugin:crit_scram:backdrop_alpha", "opt-in dead screen over the window's box, under the shrinking picture (0 = none: only the window is seen)", 0.F, unit());
    option(g_colGlow, "plugin:crit_scram:col.glow", "phosphor colour of the trace and dot (0 = amber)", 0);
    option(g_colSplitA, "plugin:crit_scram:col.split_a", "fringe on one side of the split (0 = red)", 0);
    option(g_colSplitB, "plugin:crit_scram:col.split_b", "fringe on the other side (0 = teal)", 0);
    option(g_colBack, "plugin:crit_scram:col.backdrop", "the dead screen, with backdrop_alpha above 0 (0 = near black)", 0);

    // the annunciator plate
    option(g_caption, "plugin:crit_scram:caption", "the plate's word (empty = no plate)", "SCRAM");
    option(g_font, "plugin:crit_scram:font", "its font family", "monospace");
    option(g_captionSize, "plugin:crit_scram:caption_size", "its size, pt", 18, SIntValueOptions{.min = 6, .max = 200});
    option(g_captionAt, "plugin:crit_scram:caption_at", "when it lights, as a fraction of the burst (it goes out as the tube folds)", 0.12F, unit());
    option(g_captionBlink, "plugin:crit_scram:caption_blink", "flash half-period, ms (0 = steady)", 90, SIntValueOptions{.min = 0, .max = 2000});
    option(g_captionPadding, "plugin:crit_scram:caption_padding", "space round the word, px", 12, SIntValueOptions{.min = 0, .max = 200});
    option(g_plateAlpha, "plugin:crit_scram:plate_alpha", "the plate's opacity (0 = the word alone)", 0.9F, unit());
    option(g_colCaption, "plugin:crit_scram:col.caption", "the word and the plate's rim (0 = white)", 0);
    option(g_colPlate, "plugin:crit_scram:col.plate", "the plate (0 = red)", 0);

    // which windows
    option(g_minSize, "plugin:crit_scram:min_size", "windows narrower or shorter than this close plainly, px", 80, SIntValueOptions{.min = 0});
    option(g_ignoreChildren, "plugin:crit_scram:ignore_children", "1 = dialogs and other parented windows close plainly", 1, SIntValueOptions{.min = 0, .max = 1});
    option(g_ignoreClass, "plugin:crit_scram:ignore_class", "regex (ECMAScript) of classes that close plainly", "^(xdg-desktop-portal.*)$");
    option(g_ignoreTitle, "plugin:crit_scram:ignore_title", "regex (ECMAScript) of titles that close plainly", "");

    // focus (FocusLeave.cpp): 0 here, so loading the plugin changes nothing
    option(g_floatLeave, "plugin:crit_focus:float_leave", "1 = a focused floating window loses focus when the pointer leaves it for the bare desktop (follow_mouse = 1)", 0,
           SIntValueOptions{.min = 0, .max = 1});

    // palm rejection (PalmGuard.cpp): off here too; the shell turns it on
    option(g_palmEnabled, "plugin:crit_palm:enabled", "1 = touches that are a hand resting on the screen are held back from Hyprland and the apps", 0, SIntValueOptions{.min = 0, .max = 1});
    option(g_palmPen, "plugin:crit_palm:pen", "touches while a pen is in range: 0 left to libinput, 1 held back while this screen's own pen is near, 2 while any pen is", 1,
           SIntValueOptions{.min = 0, .max = 2});
    option(g_palmPenGrace, "plugin:crit_palm:pen_grace", "and for this long after the pen goes, ms", 500, SIntValueOptions{.min = 0, .max = 5000});
    option(g_palmReach, "plugin:crit_palm:reach", "a touch landing closer than this to one held back is held back too, mm (0 = no)", 30.F, SFloatValueOptions{.min = 0.F, .max = 200.F});
    option(g_palmCluster, "plugin:crit_palm:cluster", "a touch landing closer than this to one that landed under cluster_ms ago is held back, mm (0 = no)", 0.F,
           SFloatValueOptions{.min = 0.F, .max = 100.F});
    option(g_palmClusterMs, "plugin:crit_palm:cluster_ms", "see cluster, ms", 150, SIntValueOptions{.min = 0, .max = 2000});

    // window shapes (Shape.cpp): inert until a window is given one; the
    // pointer pass-through is 0 here and after every reload, until the shell
    // sends it again
    const auto flag = [] { return SIntValueOptions{.min = 0, .max = 1}; };
    option(g_shapeEnabled, "plugin:crit_shape:enabled", "1 = windows with a crit_shape rule or hl.plugin.shape.set() have that shape; 0 = all rectangles", 1, flag());
    option(g_shapeDraw, "plugin:crit_shape:draw", "1 = a border (and shadow) is drawn along the outline", 1, flag());
    option(g_shapeInput, "plugin:crit_shape:input", "1 = the pointer goes through the empty parts of a shape to what is underneath", 0, flag());
    option(g_shapeShadow, "plugin:crit_shape:shadow", "1 = the outline casts a shadow (while decoration:shadow:enabled is on)", 1, flag());
    option(g_shapeOnTiled, "plugin:crit_shape:on_tiled", "1 = tiled windows keep their shape too", 0, flag());
    option(g_shapeOnMaximized, "plugin:crit_shape:on_maximized", "1 = maximised windows keep their shape too", 0, flag());
    option(g_shapeDebug, "plugin:crit_shape:debug", "1 = every shape is outlined by a thin magenta line instead of its border", 0, flag());

    HyprlandAPI::addDispatcherV2(PHANDLE, "scram:close", [](std::string arg) -> SDispatchResult {
        const auto W = windowFor(arg);
        if (!arg.empty() && !W)
            return {.success = false, .error = "no such window"};
        g_scram.close(W);
        return {};
    });
    HyprlandAPI::addLuaFunction(PHANDLE, "scram", "close", luaClose);

    // a close is seen on each window's own unmap (Scram.hpp: why not
    // window.close): watched from the moment it maps, and those already
    // there now
    g_onOpen    = Event::bus()->m_events.window.open.listen([](const PHLWINDOW& w) { g_scram.watch(w); });
    g_onDestroy = Event::bus()->m_events.window.destroy.listen([](const PHLWINDOWREF&) { g_scram.unwatch(); });
    g_scram.watchAll();
    g_onRender = Event::bus()->m_events.render.stage.listen([](const Event::SRenderStageEvent& ev) { g_scram.onRenderStage(ev); });
    g_onReload = Event::bus()->m_events.config.reloaded.listen([] { g_scram.onConfigReloaded(); });
    g_focusLeave.init();
    g_palmGuard.init();
    g_shape.init();

    return {"criticality-scram", "SCRAM: a closing window loses its picture like a cut monitor feed", "criticality-shell", "1.0"};
}

APICALL EXPORT void PLUGIN_EXIT() {
    // before Scram's teardown: decorations, the hook, its Lua functions
    g_shape.shutdown();
    for (auto* v : {&g_shapeEnabled, &g_shapeDraw, &g_shapeInput, &g_shapeShadow, &g_shapeOnTiled, &g_shapeOnMaximized, &g_shapeDebug})
        v->reset();

    g_onOpen.reset();
    g_onDestroy.reset();
    g_onRender.reset();
    g_onReload.reset();
    g_scram.reset();
    g_focusLeave.reset();
    g_floatLeave.reset();
    g_palmGuard.reset();
    for (auto* v : {&g_palmEnabled, &g_palmPen, &g_palmPenGrace, &g_palmClusterMs})
        v->reset();
    g_palmReach.reset();
    g_palmCluster.reset();

    for (auto* v : {&g_enabled, &g_duration, &g_fade, &g_hold, &g_announce, &g_captionSize, &g_captionBlink, &g_captionPadding, &g_minSize, &g_ignoreChildren})
        v->reset();
    for (auto* v : {&g_closeAt, &g_intensity, &g_static, &g_split, &g_shear, &g_collapse, &g_collapseAt, &g_backAlpha, &g_captionAt, &g_plateAlpha})
        v->reset();
    for (auto* v : {&g_colGlow, &g_colSplitA, &g_colSplitB, &g_colBack, &g_colCaption, &g_colPlate})
        v->reset();
    for (auto* v : {&g_caption, &g_font, &g_ignoreClass, &g_ignoreTitle})
        v->reset();
}
