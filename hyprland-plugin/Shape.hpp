// hyprland-plugin/Shape.hpp
// plugin:crit_shape: windows of other shapes than a rectangle. A window is
// given a shape by the crit_shape rule effect or hl.plugin.shape.set; the
// plugin then draws a border (and shadow) along the outline from its own
// window decorations (ShapeDecoration.cpp), and with `input` on lets the
// pointer through the empty parts to whatever is underneath, by one hook on
// Hyprland's window hit test (ShapeInput.cpp). The shape language and the
// geometry are Hyprland-free, in shape/. README.md has the rules.
#pragma once

#include "shape/DrawLogic.hpp"
#include "shape/HitLogic.hpp"
#include "shape/ShapeSpec.hpp"

#include <cstdint>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

#include <hyprland/src/desktop/DesktopTypes.hpp>
#include <hyprland/src/helpers/math/Math.hpp>
#include <hyprland/src/helpers/memory/Memory.hpp>
#include <hyprland/src/helpers/signal/Signal.hpp>
#include <hyprland/src/managers/eventLoop/EventLoopManager.hpp>

class CEventLoopTimer;
class IHyprWindowDecoration;
struct lua_State;

class CShape {
  public:
    void init();
    void shutdown();

    // The shape a window has right now, resolved against its size and
    // input region, window-local logical px with 0,0 at the top left of the
    // box Hyprland draws and hit-tests (its main surface's top left). Null
    // when it has none or isn't eligible (fullscreen, tiled, grouped, X11,
    // the feature off). While the box is animated to another size the shape
    // stays at the size the client last committed, and `stretch` (box px
    // per shape px, else 1,1) says how far the box stretches it, as it
    // stretches the client's picture. The pointer is good until the next
    // call for the same window.
    const CritShape::SResolved* shapeFor(const PHLWINDOW& w, Vector2D* stretch = nullptr);

    // whether a window is drawn with its shape right now (SCRAM leaves
    // these be; a shaped window that is a rectangle for now isn't one)
    bool isShaped(const PHLWINDOW& w);

    // whether the pointer at `pos`, inside the window's box, goes through
    // it to what is underneath (FocusLeave: that isn't leaving the window)
    bool passesThrough(const PHLWINDOW& w, const Vector2D& pos);

    // what the hit-test hook needs to know about a window
    CritShape::SHitShape hitShape(const PHLWINDOW& w);
    bool                 empty() const {
        return m_windows.empty();
    }

    // the decorations' failures: a shader that won't compile, a GL error
    void latchDraw(const std::string& why);
    bool drawFailed() const {
        return m_drawFailed;
    }
    // the hook's: no symbol, a hook that won't go in, an exception inside it
    void latchInput(const std::string& why);
    bool inputFailed() const {
        return m_inputFailed;
    }

    // an outline too large to draw (ShapeDecoration.cpp): a warning in the
    // log, once for a window
    void warnTooLarge(const PHLWINDOW& w, const char* what, double fw, double fh, double max);

    // the focus fade of a window's border or of its shadow, 0 inactive ..
    // 1 active, over the time Hyprland's own takes (the `border` and the
    // `fadeShadow` animation); `running`: the next frame differs
    CritShape::SFade::SAt focusFade(const PHLWINDOW& w, bool shadow);

    // hl.plugin.shape.*
    static int luaVersion(lua_State* L);
    static int luaSet(lua_State* L);
    static int luaClear(lua_State* L);
    static int luaGet(lua_State* L);
    static int luaStatus(lua_State* L);

  private:
    struct SShaped {
        PHLWINDOWREF window;
        std::string  luaSpec;  // set(): wins over the rule
        std::string  ruleSpec; // the crit_shape rule effect

        // the spec in force and what parsing it gave
        std::string      text;
        CritShape::SSpec spec;
        std::string      parseError;

        // the last resolve, kept until the size or the region changes
        bool                 resolvedValid = false;
        double               w = 0, h = 0;
        double               flatness = 0; // of the curves, logical px
        uint64_t             region = 0;
        CritShape::SResolved resolved;
        std::string          loggedError;

        // the decorations (owned by the window; the raw pointers for
        // removeWindowDecoration, the weak ones to know they still live)
        WP<IHyprWindowDecoration> border, shadow;
        IHyprWindowDecoration*    borderRaw = nullptr;
        IHyprWindowDecoration*    shadowRaw = nullptr;

        // `input` shapes: the surface's commits, to re-check the pointer
        // when the region moves under it
        CHyprSignalListener onCommit;
        uint64_t            lastRegion = 0;

        bool                loggedOffset = false, loggedTooLarge = false;

        // focus fade
        CritShape::SFade fadeBorder, fadeShadow;
    };

    bool                                     enabled() const;
    bool                                     eligible(const PHLWINDOW& w) const;
    std::string                              ruleSpecOf(const PHLWINDOW& w) const;
    void                                     refresh(const PHLWINDOW& w);
    bool                                     attach(SShaped& s, const PHLWINDOW& w);
    void                                     detach(SShaped& s);
    void                                     redraw(SShaped& s);
    void                                     watchCommits(SShaped& s, const PHLWINDOW& w);
    void                                     onCommit(const PHLWINDOWREF& ref);
    void                                     scan();
    void                                     damageAll();
    void                                     syncHook();
    void                                     later(const std::string& note, bool unhook);
    void                                     runLater();
    SShaped*                                 find(const PHLWINDOW& w);
    const SShaped*                           find(const PHLWINDOW& w) const;
    std::string                              status();

    std::unordered_map<const void*, SShaped> m_windows;
    uint16_t                                 m_effect           = 0;
    bool                                     m_effectRegistered = false;
    bool                                     m_drawFailed = false, m_inputFailed = false;
    bool                                     m_live = false;

    CHyprSignalListener                      m_onOpen, m_onClose, m_onDestroy, m_onRules, m_onActive, m_onReload, m_onRefresh;
    SP<CEventLoopTimer>                      m_nudge;
    // the deferred notifications and unhook: a timer, not a doLater. An
    // idle batch already taken off the queue still runs a removed doLater
    // (EventLoopManager.cpp:226-233), after a reload in the same batch may
    // have unloaded the plugin; a removed timer is never called (:145)
    SP<CEventLoopTimer>             m_later;
    std::vector<std::string>        m_notes;
    std::unordered_set<std::string> m_noted; // said once a session
    bool                            m_unhookLater = false;
};

inline CShape g_shape;

// ShapeInput.cpp: the windowAtInternal hook
namespace ShapeInput {
    // puts the hook in (found and created on the first call); false and
    // `why` when it can't
    bool install(std::string& why);
    // takes it out again, keeping the hook object for the next install
    void uninstall();
    // takes it out and gives the hook object back to Hyprland (exit)
    void remove();
    bool active();
}
