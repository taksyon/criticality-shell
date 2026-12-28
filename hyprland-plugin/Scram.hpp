// hyprland-plugin/Scram.hpp
#pragma once

#include <chrono>
#include <optional>
#include <regex>
#include <string>
#include <unordered_map>
#include <vector>

#include <GLES3/gl32.h>

#include <hyprland/src/desktop/DesktopTypes.hpp>
#include <hyprland/src/helpers/memory/Memory.hpp>
#include <hyprland/src/helpers/signal/Signal.hpp>
#include <hyprland/src/SharedDefs.hpp>
#include <hyprutils/math/Box.hpp>

class CShader;
class CEventLoopTimer;
class CScramFadeout; // Scram.cpp: the effect's place among the windows

namespace Render {
    class CRenderContext;
    class ITexture;
    class IFramebuffer;
}

namespace Event {
    struct SRenderStageEvent;
}

// The SCRAM close: a window that closes loses its picture like a control-room
// monitor whose feed is cut. Its last frame is captured, torn up and folded
// down to a dot by one fragment shader (shader.hpp), with an annunciator
// plate over it, and only then does the window really go.
//
// Seamless: the moment the frame is captured the real window is made
// invisible (its fade alpha to 0: surface, popups, border, shadow and blur
// all stop drawing), so what folds away is only its copy, over whatever is
// behind; nothing is drawn round it. No capture, no effect: the window
// closes as Hyprland closes it.
//
// Per frame, per effect, the shader draws into the effect's own framebuffer
// with a plain full-viewport quad as the frame begins; that framebuffer is
// then drawn as one of Hyprland's own fadeouts (Desktop::IFadeout), in the
// window's plane and workspace: a tiled window's copy under the floating
// windows over it, a regular workspace's under a special one open over it,
// with the window's blur under it and its dim_around round it. Hyprland
// still does the placing, clipping, damage and colour management. Only the
// caption plate is drawn over all the windows (RENDER_POST_WINDOWS).
//
// Two ways in:
//   close(window)   the effect plays where the window is (its tile kept,
//                   the window itself hidden, out of fullscreen if it was),
//                   and the real close follows
//   an unmap        any other close (an app quitting, the plain dispatcher):
//                   played after the fact over where the window was, the
//                   neighbours moving in under it
//
// A close is seen on the window's own unmap signal, not the event bus's
// window.close: that comes after it, and a listener there runs after every
// one added before it. Hyprland's decoration positioner forgets the window's
// decorations on window.close, so a plugin loaded again (its listener now
// after the positioner's) would capture the window without its shadow and
// be left with a box too small to hold or damage it.
class CScram {
  public:
    // the focused window when `w` is null
    void close(PHLWINDOW w);
    // every window's unmap, from the moment it maps (watch()) or the plugin
    // loads (watchAll()); unwatch() forgets the windows that are gone
    void watch(const PHLWINDOW& w);
    void watchAll();
    void unwatch();
    void onWindowClose(const PHLWINDOW& w);
    void onRenderStage(const Event::SRenderStageEvent& ev);
    void onConfigReloaded();
    void reset();

  private:
    using Clock     = std::chrono::steady_clock;
    using TimePoint = Clock::time_point;

    struct SEffect {
        PHLWINDOWREF             window;
        PHLMONITORREF            monitor;
        PHLWORKSPACEREF          workspace;
        // the drawing box: the window as it was drawn (surface, border,
        // shadow, group bar), which the capture holds and hiding takes away
        CBox                     global; // layout coordinates, for damage
        CBox                     local;  // monitor-local, logical px
        // the window itself (surface and border), monitor-local: what the
        // fold, the glow and the plate centre on
        CBox                     win;
        TimePoint                start;
        float                    seed = 0.F;

        SP<Render::IFramebuffer> snapshot; // the window's last frame
        SP<Render::IFramebuffer> target;   // what the shader draws into
        SP<CScramFadeout>        fadeout;  // how Hyprland draws the target
        // drawn as the window was: its blur under the picture (the surface
        // box, rounded, in device px), its dim_around over the monitor
        bool                     blur     = false;
        bool                     blurXray = false;
        CBox                     surface; // monitor-local, logical px
        double                   rounding = 0.0;
        float                    roundingPower = 2.F;
        float                    dimAround     = 0.F;

        // box uv -> snapshot uv (a column-major mat2 and an offset),
        // worked out once, again only if the monitor or snapshot changes
        bool                     mapped = false;
        double                   mapScale = 0.0;
        Vector2D                 mapSnapSize;
        Vector2D                 uvOff;
        float                    uvMat[4] = {1.F, 0.F, 0.F, 1.F};

        // set when the window has gone (or the hold ran out): the fade
        std::optional<TimePoint> fading;
        // the window's own close animation is off while this plays
        bool                     animOff = false;
        // the real window is invisible (its fade alpha at 0) while this
        // plays; prevFade is the fade goal it had, given back if it outlives
        // the effect (an app that wouldn't close, an unload)
        bool                     hidden   = false;
        float                    prevFade = 1.F;
        // fullscreen modes it had, left on close() so the fold plays over
        // the windows behind it (as Hyprland's own unmap does); given back
        // with the window. -1: it was not fullscreen
        int                      fsInternal = -1, fsClient = -1;
    };

    // a close the plugin sent itself: the effect is already playing, so the
    // unmap it brings must not start a second one
    struct SPending {
        PHLWINDOWREF        window;
        SP<CEventLoopTimer> timer;
        SP<bool>            sent; // the timer has sent the close
    };

    struct STiming {
        double duration, fade, hold, closeAt;
    };
    static STiming timing();

    // ours: close() is starting it (the window then leaves fullscreen)
    bool        begin(const PHLWINDOW& w, bool ours);
    static void animations(const PHLWINDOWREF& w, bool off);
    // a window with a shape fades out with no blur under it, and has its
    // blur back once that copy is made
    void        unblur(const PHLWINDOW& w);
    void        reblur();
    static void hide(SEffect& e, const PHLWINDOW& w);
    void        show(SEffect& e);
    void        end(SEffect& e); // the effect over: the window back if it lives, its fadeout gone
    void        frame(Render::CRenderContext& ctx, const PHLMONITOR& mon);
    void        captions(Render::CRenderContext& ctx, const PHLMONITOR& mon);
    static void update(SEffect& e, const PHLMONITOR& mon, double t, float env);
    void        feedback();
    void        later();      // afterFrame() once this frame is done
    void        afterFrame();
    bool        ensureProgram();
    bool        ensureTarget(SEffect& e, const PHLMONITOR& mon);
    static void mapSnapshot(SEffect& e, const PHLMONITOR& mon, const SP<Render::ITexture>& snap);
    void        shade(Render::CRenderContext& ctx, SEffect& e, const PHLMONITOR& mon, double elapsed, double duration, float env);
    void        caption(Render::CRenderContext& ctx, const SEffect& e, const PHLMONITOR& mon, double elapsed, double duration, float env);
    SP<Render::ITexture> captionTexture();
    static bool matches(std::optional<std::regex>& re, std::string& source, const std::string& pattern, const std::string& s);
    static void announce(const PHLWINDOW& w);

    SP<CShader> m_program;
    bool        m_programFailed = false;
    GLuint      m_vao = 0, m_vbo = 0;

    struct {
        GLint tex, uvOff, uvMat, win, res, t, env, seed;
        GLint intensity, staticAmt, split, shear, collapse, collapseAt, backAlpha;
        GLint colGlow, colSplitA, colSplitB, colBack;
    } m_loc = {};

    SP<Render::ITexture>      m_caption;

    std::vector<SEffect>      m_effects;
    std::vector<SPending>     m_pending;
    std::vector<PHLWINDOWREF> m_unblurred;
    // what is done once a frame is over, outside it (or a window's unmap):
    // the hidden windows' frame callbacks and FIFO, the fullscreen and the
    // blur given back to a window
    SP<CEventLoopTimer>       m_later;
    struct SRefullscreen {
        PHLWINDOWREF window;
        int          internal = 0, client = 0;
    };
    std::vector<SRefullscreen> m_refullscreen;

    struct SWatched {
        PHLWINDOWREF        window;
        CHyprSignalListener unmap;
    };
    std::unordered_map<const void*, SWatched> m_watched;

    std::optional<std::regex> m_classRe, m_titleRe;
    std::string               m_classSource, m_titleSource;
};

inline CScram g_scram;
