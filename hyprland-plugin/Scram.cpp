// hyprland-plugin/Scram.cpp
#include "Scram.hpp"
#include "Shaped.hpp"
#include "globals.hpp"
#include "shader.hpp"

#include <algorithm>
#include <cmath>
#include <cstddef>
#include <format>
#include <utility>

#include <hyprland/src/config/ConfigValue.hpp>
#include <hyprland/src/debug/log/Logger.hpp>
#include <hyprland/src/desktop/rule/windowRule/WindowRuleApplicator.hpp>
#include <hyprland/src/desktop/state/Fadeout.hpp>
#include <hyprland/src/desktop/state/FadingOutState.hpp>
#include <hyprland/src/desktop/state/FocusState.hpp>
#include <hyprland/src/desktop/state/WindowState.hpp>
#include <hyprland/src/desktop/view/WLSurface.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/desktop/view/window/WindowBackend.hpp>
#include <hyprland/src/desktop/view/window/WindowMetadata.hpp>
#include <hyprland/src/desktop/view/window/WindowPresentation.hpp>
#include <hyprland/src/event/EventBus.hpp>
#include <hyprland/src/ipc/s2/S2.hpp>
#include <hyprland/src/managers/eventLoop/EventLoopManager.hpp>
#include <hyprland/src/managers/eventLoop/EventLoopTimer.hpp>
#include <hyprland/src/managers/fullscreen/FullscreenController.hpp>
#include <hyprland/src/output/Monitor.hpp>
#include <hyprland/src/protocols/core/Compositor.hpp>
#include <hyprland/src/protocols/types/SurfaceState.hpp>
#include <hyprland/src/state/MonitorState.hpp>
#include <hyprland/src/render/Context.hpp>
#include <hyprland/src/render/OpenGL.hpp>
#include <hyprland/src/render/Renderer.hpp>
#include <hyprland/src/render/Shader.hpp>
#include <hyprland/src/render/Texture.hpp>
#include <hyprland/src/render/WindowRenderPresentation.hpp>
#include <hyprland/src/render/decorations/DecorationPositioner.hpp>
#include <hyprland/src/render/pass/RectPassElement.hpp>
#include <hyprland/src/render/pass/TexPassElement.hpp>

namespace {
    double msSince(const std::chrono::steady_clock::time_point& from, const std::chrono::steady_clock::time_point& to) {
        return std::chrono::duration<double, std::milli>(to - from).count();
    }

    // a colour option: 0 is "the built-in one"
    CHyprColor colour(const SP<Config::Values::CColorValue>& v, const CHyprColor& fallback) {
        const auto C = v->value();
        return C ? CHyprColor{static_cast<uint64_t>(C)} : fallback;
    }

    float unitf(const SP<Config::Values::CFloatValue>& v) {
        return std::clamp(static_cast<float>(v->value()), 0.F, 1.F);
    }

    // the device px a monitor-local box covers: the target's size, where it
    // is composited and what of the snapshot it samples, all one box
    CBox devicePx(const CBox& local, double scale) {
        return CBox{local}.scale(scale).round();
    }

    // the built-in colours: the shell's dark scheme, amber phosphor
    const CHyprColor GLOW{1.F, 0.71F, 0.28F, 1.F};
    const CHyprColor SPLIT_A{1.F, 0.28F, 0.30F, 1.F};
    const CHyprColor SPLIT_B{0.31F, 0.85F, 0.77F, 1.F};
    const CHyprColor BACK{0.01F, 0.01F, 0.01F, 1.F};
    const CHyprColor PLATE{0.80F, 0.23F, 0.24F, 1.F};
    const CHyprColor CAPTION{0.98F, 0.98F, 0.97F, 1.F};

    double smooth(double e0, double e1, double x) {
        const double K = std::clamp((x - e0) / (e1 - e0), 0.0, 1.0);
        return K * K * (3.0 - 2.0 * K);
    }

    // the fold as the shader has it (shader.hpp): c the shutdown's progress,
    // sx and sy what is left of the window's width and height
    struct SFold {
        double c = 0.0, sx = 1.0, sy = 1.0;
    };
    SFold fold(double t) {
        const double COLLAPSE = std::clamp(static_cast<double>(g_collapse->value()), 0.0, 1.0);
        const double CA       = std::clamp(static_cast<double>(g_collapseAt->value()), 0.05, 1.0);
        SFold        f;
        f.c = COLLAPSE > 0.0 ? smooth(CA, 1.0, std::clamp(t, 0.0, 1.0)) : 0.0;
        f.sy = 1.0 + (0.004 - 1.0) * smooth(0.0, 0.55, f.c) * COLLAPSE;
        f.sx = 1.0 + (0.002 - 1.0) * smooth(0.45, 1.0, f.c) * COLLAPSE;
        return f;
    }
}

// The effect as one of Hyprland's own fadeouts: drawn in the window's plane
// (tiled, floating, over a fullscreen window) and only with its workspace,
// so what was over the window stays over its copy. Held by its effect; in
// Hyprland's list only while the effect plays (end() and reset() take it out
// again, so no fadeout of ours outlives the plugin).
class CScramFadeout final : public Desktop::IFadeout {
  public:
    CScramFadeout(const PHLWINDOW& w, const PHLMONITOR& mon) : m_monitor(mon) {
        const auto& WINDOWS = Desktop::windowState()->windows();
        const auto  IT      = std::ranges::find(WINDOWS, w);
        m_zIndex            = IT == WINDOWS.end() ? 0 : static_cast<int>(std::distance(WINDOWS.begin(), IT));
        const bool OVERFS = w->isFloating() && w->shouldRenderOverFullscreen() && w->m_workspace && Fullscreen::controller()->hasFullscreen(w->m_workspace, true);
        m_plane           = !w->isFloating() ? Desktop::FADEOUT_PLANE_WINDOW_TILED : OVERFS ? Desktop::FADEOUT_PLANE_WINDOW_OVER_FULLSCREEN : Desktop::FADEOUT_PLANE_WINDOW_FLOATING;
        m_workspace       = w->m_workspace;
        m_source          = {
                     .type          = Desktop::eFadeoutSource::WINDOW,
                     .workspace     = w->m_workspace,
                     .pinned        = w->isFloating() && (w->m_state & Desktop::View::WINDOW_STATE_PINNED),
                     .noScreenShare = w->m_ruleApplicator->noScreenShare().valueOrDefault(),
        };
    }

    PHLMONITORREF monitor() const override {
        return m_monitor;
    }
    Desktop::eFadeoutPlane plane() const override {
        return m_plane;
    }
    int zIndex() const override {
        return m_zIndex;
    }
    CBox renderBox() const override {
        return m_box;
    }
    float alpha() const override {
        return 1.F; // the fade is in the shader's (premultiplied) output
    }
    bool done() const override {
        return m_done;
    }
    // nothing asks a fadeout where it is; answered from its box all the same
    // (the animated vars these read in CGeometricAnimated are not made)
    Vector2D position(eGeometricValueType) const override {
        return m_box.pos();
    }
    Vector2D size(eGeometricValueType) const override {
        return m_box.size();
    }
    CBox geometricBox(eGeometricValueType) const override {
        return m_box;
    }
    void finishAnimation() override {}

    void set(const SP<Render::IFramebuffer>& fb, const CBox& box, const Desktop::SFadeoutRenderEffects& fx) {
        m_framebuffer = fb;
        m_box         = box;
        m_effects     = fx;
    }

    // into Hyprland's list, and out of it
    static void add(const SP<CScramFadeout>& f) {
        if (!f || f->m_listed || f->m_done || !Desktop::fadingOutState())
            return;
        f->m_listed = true;
        Desktop::fadingOutState()->add(f);
    }
    static void drop(const SP<CScramFadeout>& f) {
        if (!f)
            return;
        f->m_done = true;
        if (!Desktop::fadingOutState())
            return;
        // the list is Hyprland's; it only offers a const view of it, and
        // would otherwise drop a done one at its next tick, by then perhaps
        // after the plugin (this class's code) has gone
        auto& list = const_cast<std::vector<SP<Desktop::IFadeout>>&>(Desktop::fadingOutState()->fadeouts());
        std::erase_if(list, [&](const SP<Desktop::IFadeout>& x) { return x.get() == static_cast<Desktop::IFadeout*>(f.get()); });
    }

  private:
    PHLMONITORREF          m_monitor;
    Desktop::eFadeoutPlane m_plane  = Desktop::FADEOUT_PLANE_WINDOW_TILED;
    int                    m_zIndex = 0;
    CBox                   m_box;
    bool                   m_done   = false;
    bool                   m_listed = false;
};

CScram::STiming CScram::timing() {
    return {
        .duration = static_cast<double>(std::max<int64_t>(g_duration->value(), 100)),
        .fade     = static_cast<double>(std::max<int64_t>(g_fade->value(), 0)),
        .hold     = static_cast<double>(std::max<int64_t>(g_hold->value(), 0)),
        .closeAt  = std::clamp(static_cast<double>(g_closeAt->value()), 0.0, 1.0),
    };
}

bool CScram::matches(std::optional<std::regex>& re, std::string& source, const std::string& pattern, const std::string& s) {
    if (pattern.empty() || s.empty())
        return false;
    if (pattern != source) {
        source = pattern;
        try {
            re = std::regex{pattern};
        } catch (const std::regex_error&) {
            re.reset(); // a bad pattern filters nothing
        }
    }
    return re && std::regex_search(s, *re);
}

// The window's own close animation would play its fading copy out from under
// the effect at the end; it is off (at the slot `hyprctl setprop` uses, which
// outranks window rules) for as long as the effect covers the window.
void CScram::animations(const PHLWINDOWREF& w, bool off) {
    const auto W = w.lock();
    if (!W || !W->m_ruleApplicator)
        return;
    if (off)
        W->m_ruleApplicator->noAnim().set(true, Desktop::Types::PRIORITY_SET_PROP);
    else
        W->m_ruleApplicator->noAnim().unset(Desktop::Types::PRIORITY_SET_PROP);
}

// The real window goes invisible at once: its fade alpha to 0 with no
// animation, which has renderWindow skip it whole (surface, popups, border,
// shadow, blur, any plugin's decorations) while it keeps its tile, focus and
// input. Hyprland writes that alpha only as a window maps, as it animates
// out and in its trackpad close gesture. A warp damages nothing by itself,
// hence the damage either side; forced, as a window behind a fullscreen one
// is otherwise skipped.
void CScram::hide(SEffect& e, const PHLWINDOW& w) {
    auto& fade = w->presentation().alpha(Desktop::View::WINDOW_ALPHA_FADE);
    e.prevFade = fade->goal();
    g_pHyprRenderer->damageWindow(w, true);
    fade->setValueAndWarp(0.F);
    g_pHyprRenderer->damageWindow(w, true);
    e.hidden = true;
}

// And back, for a window that outlives its effect (one that held out past
// the hold has faded in over the effect's fade already, frame()), and
// fullscreen again if close() took it out of it. One that has closed is
// left alone: a window that maps again fades in from 0 anyway.
void CScram::show(SEffect& e) {
    if (!e.hidden)
        return;
    e.hidden     = false;
    const auto W = e.window.lock();
    if (!W || !Desktop::View::validMapped(W))
        return;
    W->presentation().alpha(Desktop::View::WINDOW_ALPHA_FADE)->setValueAndWarp(e.prevFade);
    // not inside a frame (a layout change mid-render): after it
    if (e.fsInternal >= 0) {
        m_refullscreen.push_back({.window = W, .internal = e.fsInternal, .client = e.fsClient});
        later();
    }
    e.fsInternal = e.fsClient = -1;
    g_pHyprRenderer->damageWindow(W, true);
}

// The effect over, however it ends: the window back if it lives, its own
// animations back, the close it was promised sent (a timer that has not
// fired yet is taken away, so none outlives its effect), the fadeout out of
// Hyprland's list and its box drawn again.
void CScram::end(SEffect& e) {
    show(e);
    if (e.animOff)
        animations(e.window, false);
    const auto W = e.window.lock();
    std::erase_if(m_pending, [&](const SPending& p) {
        if (p.window.lock() != W)
            return false;
        g_pEventLoopManager->removeTimer(p.timer);
        if (W && !*p.sent)
            W->sendClose();
        return true;
    });
    CScramFadeout::drop(e.fadeout);
    e.fadeout.reset();
    g_pHyprRenderer->damageBox(e.global);
}

// A hidden window is not drawn, so Hyprland sends it no frame callbacks and
// never presents it: a client that waits for either (a game in
// eglSwapBuffers, a FIFO Vulkan client) would not read the close it is sent.
// As Hyprland's render_unfocused does for windows it does not draw: once
// the frame is done (outside it), each surface's frame callbacks and its
// FIFO and timer locks released.
void CScram::later() {
    if (!m_later) {
        m_later = makeShared<CEventLoopTimer>(std::nullopt, [this](SP<CEventLoopTimer>, void*) { afterFrame(); }, nullptr);
        g_pEventLoopManager->addTimer(m_later);
    }
    m_later->updateTimeout(std::chrono::milliseconds(0));
}

void CScram::afterFrame() {
    m_later->updateTimeout(std::nullopt);
    reblur();
    feedback();
    for (const auto& R : std::exchange(m_refullscreen, {})) {
        if (const auto W = R.window.lock(); W && Desktop::View::validMapped(W))
            Fullscreen::controller()->setFullscreenMode(W, static_cast<Fullscreen::eFullscreenMode>(R.internal), static_cast<Fullscreen::eFullscreenMode>(R.client));
    }
}

void CScram::feedback() {
    for (const auto& e : m_effects) {
        const auto W   = e.window.lock();
        const auto MON = e.monitor.lock();
        if (!e.hidden || !W || !MON || !Desktop::View::validMapped(W) || !W->wlSurface() || !W->wlSurface()->resource())
            continue;
        W->wlSurface()->resource()->breadthfirst(
            [MON](SP<CWLSurfaceResource> surf, const Vector2D&, void*) {
                surf->m_stateQueue.unlockFirst(LOCK_REASON_FIFO | LOCK_REASON_TIMER);
                surf->presentFeedback(Time::steadyNow(), MON, true);
            },
            nullptr);
    }
}

// socket2 `scram>>0x<address>,<class>`: criticality-shell sounds it
void CScram::announce(const PHLWINDOW& w) {
    if (!g_announce->value() || !IPC::Socket2::sock())
        return;
    IPC::Socket2::sock()->postEvent({.event = "scram", .data = std::format("{:x},{}", reinterpret_cast<uintptr_t>(w.get()), w->metadata().appID())});
}

// Compiled on the first frame that needs it (the GL context is current there);
// a failure is final for the session rather than retried every frame.
bool CScram::ensureProgram() {
    if (m_program)
        return true;
    if (m_programFailed)
        return false;
    m_programFailed = true;

    if (g_pHyprRenderer->type() != Render::IHyprRenderer::RT_GL) {
        Log::logger->log(Log::ERR, "[criticality-scram] needs Hyprland's GL renderer; effect off");
        HyprlandAPI::addNotification(PHANDLE, "[criticality-scram] needs the GL renderer: windows close without the effect", CHyprColor{1.F, 0.3F, 0.3F, 1.F}, 6000);
        return false;
    }

    // dynamic and silent: with the defaults a failed compile or link is a
    // RASSERT in Hyprland (Shader.cpp), which takes the whole session down
    // before the fallback below could run. Hyprland still logs the GL error.
    auto program = makeShared<CShader>();
    if (!program->createProgram(SCRAM_VERT, SCRAM_FRAG, true, true)) {
        Log::logger->log(Log::ERR, "[criticality-scram] shader failed to compile; effect off");
        HyprlandAPI::addNotification(PHANDLE, "[criticality-scram] shader failed to compile: windows close without the effect", CHyprColor{1.F, 0.3F, 0.3F, 1.F}, 6000);
        return false;
    }

    const GLuint P   = program->program();
    const auto   loc = [P](const char* name) { return glGetUniformLocation(P, name); };
    m_loc.tex        = loc("tex");
    m_loc.uvOff      = loc("uvOff");
    m_loc.uvMat      = loc("uvMat");
    m_loc.win        = loc("win");
    m_loc.res        = loc("res");
    m_loc.t          = loc("t");
    m_loc.env        = loc("env");
    m_loc.seed       = loc("seed");
    m_loc.intensity  = loc("intensity");
    m_loc.staticAmt  = loc("staticAmt");
    m_loc.split      = loc("split");
    m_loc.shear      = loc("shear");
    m_loc.collapse   = loc("collapse");
    m_loc.collapseAt = loc("collapseAt");
    m_loc.backAlpha  = loc("backAlpha");
    m_loc.colGlow    = loc("colGlow");
    m_loc.colSplitA  = loc("colSplitA");
    m_loc.colSplitB  = loc("colSplitB");
    m_loc.colBack    = loc("colBack");

    // a quad of our own, so nothing depends on CShader's private buffers
    const GLint POS = glGetAttribLocation(P, "pos");
    const GLint UV  = glGetAttribLocation(P, "texcoord");
    glGenVertexArrays(1, &m_vao);
    glGenBuffers(1, &m_vbo);
    glBindVertexArray(m_vao);
    glBindBuffer(GL_ARRAY_BUFFER, m_vbo);
    glBufferData(GL_ARRAY_BUFFER, sizeof(Render::GL::fullVerts), Render::GL::fullVerts.data(), GL_STATIC_DRAW);
    if (POS >= 0) {
        glEnableVertexAttribArray(POS);
        glVertexAttribPointer(POS, 2, GL_FLOAT, GL_FALSE, sizeof(Render::GL::SVertex), reinterpret_cast<void*>(offsetof(Render::GL::SVertex, x)));
    }
    if (UV >= 0) {
        glEnableVertexAttribArray(UV);
        glVertexAttribPointer(UV, 2, GL_FLOAT, GL_FALSE, sizeof(Render::GL::SVertex), reinterpret_cast<void*>(offsetof(Render::GL::SVertex, u)));
    }
    glBindVertexArray(0);
    glBindBuffer(GL_ARRAY_BUFFER, 0);

    // through Hyprland's own bind, which caches the bound program: a raw
    // glUseProgram would leave that cache wrong for its next draw
    Render::GL::g_pHyprOpenGL->useShader(program);
    glUniform1i(m_loc.tex, 0);

    m_program       = program;
    m_programFailed = false;
    return true;
}

// In the snapshot's own format and colour description (FP16 and the work
// buffer's description on an HDR or 10-bit monitor), so the picture comes
// back as it was captured rather than being taken for 8-bit sRGB.
bool CScram::ensureTarget(SEffect& e, const PHLMONITOR& mon) {
    const CBox     PX = devicePx(e.local, mon->m_scale);
    const Vector2D SIZE{std::max(1.0, PX.w), std::max(1.0, PX.h)};
    if (e.target && e.target->isAllocated() && e.target->m_size == SIZE)
        return true;

    const bool      SNAP   = e.snapshot && e.snapshot->m_drmFormat != DRM_FORMAT_INVALID;
    const DRMFormat FORMAT = SNAP ? e.snapshot->m_drmFormat : DRM_FORMAT_ARGB8888;

    e.mapped = false;
    e.target = g_pHyprRenderer->createFB("criticality-scram");
    if (!e.target || !e.target->alloc(static_cast<int>(SIZE.x), static_cast<int>(SIZE.y), FORMAT)) {
        e.target.reset();
        return false;
    }
    if (SNAP)
        e.target->setImageDescription(e.snapshot->imageDescription());
    return true;
}

bool CScram::begin(const PHLWINDOW& w, bool ours) {
    if (!g_enabled->value() || !w || !Desktop::View::validMapped(w))
        return false;
    if (w->backend().traits().overrideRedirect)
        return false;
    // a window with a shape (hyprshapes) closes plainly: the effect folds a
    // box, and would run over the empty parts
    if (Shaped::isDrawn(w))
        return false;
    if (std::ranges::any_of(m_effects, [&](const SEffect& e) { return e.window.lock() == w; }))
        return false;
    // a window that is not to be animated (the no_anim rule) is not animated
    // here either, as Hyprland's own close has it. The shell's windows have
    // that rule over its restart (hypr/standins/standins.lua): a stand-in has
    // each one's place as it goes. (The plugin's own no_anim, animations(),
    // is only on a window whose effect is playing: that is out just above.)
    if (w->m_ruleApplicator && w->m_ruleApplicator->noAnim().valueOrDefault())
        return false;
    // dialogs and other windows with a parent close as they always have
    if (g_ignoreChildren->value() && (w->backend().parent() || w->backend().traits().modal))
        return false;

    // the cached metadata first: at the unmap the backend's may be gone
    const auto CLASS = w->metadata().appID().empty() ? w->backend().metadata().appID : w->metadata().appID();
    const auto TITLE = w->metadata().title().empty() ? w->backend().metadata().title : w->metadata().title();
    if (matches(m_classRe, m_classSource, g_ignoreClass->value(), CLASS) || matches(m_titleRe, m_titleSource, g_ignoreTitle->value(), TITLE))
        return false;

    const auto MON = w->m_monitor.lock();
    if (!MON)
        return false;

    const auto SIZE = w->size(Desktop::View::IGeometric::GEOMETRIC_CURRENT);
    if (SIZE.x < g_minSize->value() || SIZE.y < g_minSize->value() || SIZE.x < 1.0 || SIZE.y < 1.0)
        return false;

    // Only a window that is being drawn, on its monitor, as renderWindow
    // decides it: not one already faded out, an inactive group tab or a
    // monocle window behind (WINDOW_ALPHA_LAYOUT 0), one behind a fullscreen
    // window (WINDOW_ALPHA_FULLSCREEN 0), a hidden one. Their capture would
    // be empty, and the effect's glow and plate would light up over what is
    // in front of them.
    const auto P = w->presentation().renderPresentation();
    if (w->isHidden() || !P.alphaVisible || w->presentation().alphaValue(Desktop::View::WINDOW_ALPHA_FADE) <= 0.F || !g_pHyprRenderer->shouldRenderWindow(w, MON))
        return false;

    // The window is its surface with the border round it (outside
    // position()/size()); the box drawn is that and every decoration's
    // extents (the shadow, a group bar), all of which the capture holds and
    // hiding takes away. Not getFullWindowBoundingBox: under dim_around that
    // is the whole monitor.
    const auto  POS     = w->position(Desktop::View::IGeometric::GEOMETRIC_CURRENT) + P.floatingOffset + P.workspaceOffset;
    const auto  BORDER  = static_cast<double>(std::max(w->presentation().borderSize(), 0));
    const CBox  SURFACE{POS, SIZE};
    const CBox  WINDOW = CBox{SURFACE}.expand(BORDER);
    SBoxExtents ext    = g_pDecorationPositioner->getWindowDecorationExtents(w);
    ext.topLeft        = {std::max(ext.topLeft.x, BORDER), std::max(ext.topLeft.y, BORDER)};
    ext.bottomRight    = {std::max(ext.bottomRight.x, BORDER), std::max(ext.bottomRight.y, BORDER)};
    const CBox GLOBAL  = CBox{SURFACE}.addExtents(ext);

    // a window over two monitors closes plainly: hidden, it would go from
    // the other one at once, and the capture and the effect are of its own
    // monitor only
    const CBox MONBOX{MON->m_position, MON->m_size};
    if (CBox{WINDOW}.intersection(MONBOX) != WINDOW) {
        for (const auto& M : State::monitorState()->monitors()) {
            if (M && M != MON && !CBox{WINDOW}.intersection(CBox{M->m_position, M->m_size}).empty())
                return false;
        }
    }

    SEffect    e;
    e.window    = w;
    e.monitor   = MON;
    e.workspace = w->m_workspace;
    e.global    = GLOBAL;
    e.local     = CBox{GLOBAL.pos() - MON->m_position, GLOBAL.size()};
    e.win       = CBox{WINDOW.pos() - MON->m_position, WINDOW.size()};
    e.surface   = CBox{SURFACE.pos() - MON->m_position, SURFACE.size()};
    e.start     = Clock::now();
    // small: it lands inside sin() in the shader, where big numbers lose bits
    e.seed = static_cast<float>(static_cast<uint32_t>(e.start.time_since_epoch().count() * 2654435761ULL) % 7919U) / 997.F;

    // What renderWindow draws for it that the capture leaves out, put back
    // by the fadeout while the picture lasts: the blur behind it (as
    // Hyprland's own fadeout does, the surface's rounded box) and the dim
    // round it (dim_around)
    static auto PXRAY      = CConfigValue<Config::INTEGER>("decoration:blur:xray");
    static auto PNEWOPT    = CConfigValue<Config::INTEGER>("decoration:blur:new_optimizations");
    static auto PDIMAROUND = CConfigValue<Config::FLOAT>("decoration:dim_around");
    e.blur                 = w->shouldBlur(P);
    const auto& XRAY       = w->m_ruleApplicator->xray();
    e.blurXray             = XRAY.hasValue() ? XRAY.valueOrDefault() : (*PXRAY != 0 || (*PNEWOPT != 0 && !w->isFloating() && !w->onSpecialWorkspace()));
    e.rounding             = Fullscreen::controller()->getFullscreenModes(w).internal == Fullscreen::FSMODE_FULLSCREEN ? 0.0 : w->presentation().rounding();
    e.roundingPower        = w->presentation().roundingPower();
    e.dimAround            = *PDIMAROUND != 0.F && w->m_ruleApplicator->dimAround().valueOrDefault() ? *PDIMAROUND * P.alpha * P.fadeAlpha : 0.F;

    // its last frame, before anything else: hidden, it would capture as
    // nothing. None (inside a frame, a window not being drawn) means no
    // effect: the window closes as Hyprland closes it, never a blank box.
    e.snapshot = g_pHyprRenderer->makeSnapshotFB(w);
    if (!e.snapshot || !e.snapshot->isAllocated())
        return false;

    if (!ensureTarget(e, MON))
        return false;

    animations(e.window, true);
    e.animOff = true;
    hide(e, w);

    // close(): a fullscreen window leaves fullscreen first, as Hyprland's
    // own unmap has it do, so the windows it covered come back in under
    // the fold rather than after it (an app that holds out gets it back)
    if (ours && Fullscreen::controller()->isFullscreen(w)) {
        const auto MODES = Fullscreen::controller()->getFullscreenModes(w);
        e.fsInternal     = MODES.internal;
        e.fsClient       = MODES.client;
        Fullscreen::controller()->setFullscreenMode(w, Fullscreen::FSMODE_NONE, Fullscreen::FSMODE_NONE);
    }

    // its plane as it is now (out of fullscreen, a tiled window is tiled);
    // listed with Hyprland once its target holds a picture (update())
    e.fadeout = makeShared<CScramFadeout>(w, MON);

    Log::logger->log(Log::DEBUG, std::format("[criticality-scram] scram class='{}' title='{}'", CLASS, TITLE));
    announce(w);

    m_effects.emplace_back(std::move(e));
    g_pHyprRenderer->damageBox(GLOBAL);
    return true;
}

// The effect plays where the window is, the window itself hidden but still in
// its tile, and the close request goes out `close_at` into the burst (by
// default as it ends). The dot then holds until the window has really gone,
// and only fades after that: the window is never seen again once it starts,
// unless it refuses to close and outlasts the hold.
void CScram::close(PHLWINDOW w) {
    if (!w)
        w = Desktop::focusState()->window();
    if (!w)
        return;

    // a close already under way: once is enough
    if (std::ranges::any_of(m_pending, [&](const SPending& p) { return p.window.lock() == w; }))
        return;

    if (!begin(w, true)) {
        w->sendClose();
        return;
    }

    const auto T     = timing();
    auto       sent  = makeShared<bool>(false);
    auto       timer = makeShared<CEventLoopTimer>(
        std::chrono::milliseconds(static_cast<int64_t>(T.duration * T.closeAt)),
        [ref = PHLWINDOWREF{w}, sent](SP<CEventLoopTimer> self, void*) {
            *sent = true;
            if (const auto W = ref.lock())
                W->sendClose();
            // the pending entry stays until the unmap it brings, or
            // its effect ends
            g_pEventLoopManager->removeTimer(self);
        },
        nullptr);
    g_pEventLoopManager->addTimer(timer);
    m_pending.emplace_back(SPending{.window = w, .timer = timer, .sent = sent});
}

void CScram::watch(const PHLWINDOW& w) {
    if (!w)
        return;
    auto& entry = m_watched[w.get()];
    if (entry.window.lock() == w && entry.unmap)
        return; // mapped again: watched already
    entry.window = w;
    entry.unmap  = w->m_events.unmap.listen([this, ref = PHLWINDOWREF{w}] {
        if (const auto W = ref.lock())
            onWindowClose(W);
    });
}

void CScram::watchAll() {
    for (const auto& w : Desktop::windowState()->windows()) {
        if (Desktop::View::validMapped(w))
            watch(w);
    }
}

void CScram::unwatch() {
    std::erase_if(m_watched, [](const auto& e) { return e.second.window.expired(); });
}

void CScram::onWindowClose(const PHLWINDOW& w) {
    // ours (its effect is playing): swallow it. Otherwise a fresh effect over
    // where the window was. A pending entry lives no longer than its effect,
    // so an app that held out past the hold (an unsaved-changes prompt) and
    // closes later gets a fresh one.
    bool ours = false;
    std::erase_if(m_pending, [&](const SPending& p) {
        const auto PW = p.window.lock();
        if (PW && PW != w)
            return false;
        g_pEventLoopManager->removeTimer(p.timer);
        ours = ours || PW == w;
        return true;
    });
    if (!ours && !begin(w, false) && Shaped::isDrawn(w))
        unblur(w);
}

// A window with a shape closes with Hyprland's own animation, and that
// draws a blur under the fading copy over the window's whole box
// (WindowFadeout.cpp, preBlur), whatever its visible region says: the clear
// parts round the shape, sharp until then, would go blurred for as long as
// it fades. So that copy has none. The fadeout reads the window's no_blur
// as it is made, later in this same unmap; the rule is given back after it
// (reblur()), for a window that maps again.
void CScram::unblur(const PHLWINDOW& w) {
    if (!w->m_ruleApplicator || w->m_ruleApplicator->noBlur().valueOrDefault())
        return;
    w->m_ruleApplicator->noBlur().set(true, Desktop::Types::PRIORITY_SET_PROP);
    m_unblurred.emplace_back(w);
    later();
}

void CScram::reblur() {
    for (const auto& R : std::exchange(m_unblurred, {})) {
        if (const auto W = R.lock(); W && W->m_ruleApplicator)
            W->m_ruleApplicator->noBlur().unset(Desktop::Types::PRIORITY_SET_PROP);
    }
}

void CScram::onRenderStage(const Event::SRenderStageEvent& ev) {
    if (m_effects.empty() || !ev.monitor)
        return;
    switch (ev.stage) {
        case RENDER_BEGIN:
            if (ev.context)
                frame(ev.context->get(), ev.monitor);
            break;
        case RENDER_POST_WINDOWS:
            if (ev.context)
                captions(ev.context->get(), ev.monitor);
            break;
        case RENDER_POST:
            // a hidden window of this monitor: its frame done, after it
            if (std::ranges::any_of(m_effects, [&](const SEffect& e) { return e.hidden && e.monitor.lock() == ev.monitor; }))
                later();
            break;
        default: break;
    }
}

// As the frame begins, before anything is drawn: each effect moves on (or
// ends), and its picture for this frame is drawn into its target, which its
// fadeout then gives Hyprland's pass where the window's plane is drawn.
void CScram::frame(Render::CRenderContext& ctx, const PHLMONITOR& MON) {
    const auto NOW = Clock::now();
    const auto T   = timing();

    for (auto it = m_effects.begin(); it != m_effects.end();) {
        const auto EMON = it->monitor.lock();
        const auto TIME = msSince(it->start, NOW);

        // the burst, then the hold: the fade starts only once the window is
        // gone, or the hold runs out (an app that wouldn't close)
        if (!it->fading && TIME >= T.duration && (!Desktop::View::validMapped(it->window) || TIME >= T.duration + T.hold))
            it->fading = NOW;
        const double FADED = it->fading ? msSince(*it->fading, NOW) : 0.0;

        // its monitor gone, or its workspace (the fadeout would then be
        // drawn with every workspace): over
        if (!EMON || it->workspace.expired() || (it->fading && FADED >= T.fade)) {
            end(*it);
            it = m_effects.erase(it);
            continue;
        }

        const float ENV = it->fading && T.fade > 0.0 ? std::max(0.F, 1.F - static_cast<float>(FADED / T.fade)) : 1.F;

        // still there as the fade starts (an app that wouldn't close): it
        // fades in again as the effect fades out, where the dot has cooled,
        // rather than standing there whole from one frame to the next
        if (it->fading && it->hidden && EMON == MON) {
            if (const auto W = it->window.lock(); W && Desktop::View::validMapped(W)) {
                W->presentation().alpha(Desktop::View::WINDOW_ALPHA_FADE)->setValueAndWarp(it->prevFade * (1.F - ENV));
                g_pHyprRenderer->damageWindow(W, true);
            }
        }

        // this stage runs once per monitor: draw and damage on the effect's own
        if (EMON == MON) {
            if (ensureProgram() && ensureTarget(*it, MON)) {
                shade(ctx, *it, MON, TIME, T.duration, ENV);
                update(*it, MON, TIME / T.duration, ENV);
            }
            g_pHyprRenderer->damageBox(it->global);
        }
        ++it;
    }
}

// The fadeout's picture, box and what goes round it this frame. The blur is
// the surface's box folded as the shader folds the window (about its
// centre, to sx by sy), until it is a dot; the dim lifts as the tube
// powers off; both go with the fade.
void CScram::update(SEffect& e, const PHLMONITOR& mon, double t, float env) {
    if (!e.fadeout)
        return;
    const auto                     F = fold(t);
    Desktop::SFadeoutRenderEffects fx;
    fx.dimAroundAlpha = e.dimAround * env * static_cast<float>(1.0 - F.c);
    if (e.blur && F.c < 0.97) {
        const double W = e.surface.w * F.sx, H = e.surface.h * F.sy;
        const CBox   B{e.surface.x + (e.surface.w - W) / 2.0, e.surface.y + (e.surface.h - H) / 2.0, W, H};
        const double R = std::min(e.rounding * mon->m_scale, std::min(W, H) * mon->m_scale / 2.0);
        fx.preBlur     = Desktop::SFadeoutPreBlur{
                .box           = devicePx(B, mon->m_scale),
                .round         = static_cast<int>(std::max(R, 0.0)),
                .roundingPower = e.roundingPower,
                .xray          = e.blurXray,
                .alpha         = env,
        };
    }
    e.fadeout->set(e.target, devicePx(e.local, mon->m_scale), fx);
    CScramFadeout::add(e.fadeout);
}

// The plates, over every window: the annunciator is not part of the picture.
// Only where the effect's workspace is what is seen there: not under a
// special workspace open over it.
void CScram::captions(Render::CRenderContext& ctx, const PHLMONITOR& MON) {
    const auto NOW = Clock::now();
    const auto T   = timing();
    for (const auto& e : m_effects) {
        if (e.monitor.lock() != MON)
            continue;
        const auto WS    = e.workspace.lock();
        const bool SHOWN = WS && (MON->m_activeSpecialWorkspace ? MON->m_activeSpecialWorkspace == WS : MON->m_activeWorkspace == WS);
        if (!SHOWN)
            continue;
        const double FADED = e.fading ? msSince(*e.fading, NOW) : 0.0;
        const float  ENV   = e.fading && T.fade > 0.0 ? std::max(0.F, 1.F - static_cast<float>(FADED / T.fade)) : 1.F;
        caption(ctx, e, MON, msSince(e.start, NOW), T.duration, ENV);
    }
}

void CScram::onConfigReloaded() {
    m_caption.reset(); // the caption's text, font, size or colour may differ
}

void CScram::reset() {
    m_watched.clear();

    // an unload sends the closes it still owes
    for (const auto& P : m_pending) {
        g_pEventLoopManager->removeTimer(P.timer);
        if (const auto W = P.window.lock(); W && !*P.sent)
            W->sendClose();
    }
    m_pending.clear();

    for (auto& e : m_effects)
        end(e);
    m_effects.clear();
    m_caption.reset();

    // outside a frame: what was left for after one, now
    if (m_later) {
        g_pEventLoopManager->removeTimer(m_later);
        m_later.reset();
    }
    reblur();
    for (const auto& R : std::exchange(m_refullscreen, {})) {
        if (const auto W = R.window.lock(); W && Desktop::View::validMapped(W))
            Fullscreen::controller()->setFullscreenMode(W, static_cast<Fullscreen::eFullscreenMode>(R.internal), static_cast<Fullscreen::eFullscreenMode>(R.client));
    }

    // outside a frame: make the context current for the GL frees
    if (m_program || m_vao || m_vbo) {
        Render::GL::g_pHyprOpenGL->makeEGLCurrent();
        if (m_vao)
            glDeleteVertexArrays(1, &m_vao);
        if (m_vbo)
            glDeleteBuffers(1, &m_vbo);
        m_vao = m_vbo = 0;
        if (m_program) {
            m_program->destroy();
            m_program.reset();
        }
    }
    m_programFailed = false;
}

// Where the drawing box sits in the snapshot. makeSnapshotFB gives a
// monitor-sized buffer (0.57: always; a box-sized one would map as is), in
// the monitor's logical orientation (rotation comes later, when the frame
// goes out) and stored top row first: the box's device px over the buffer's
// size, the same rounded px the target has and is composited at, so a
// target px samples exactly the snapshot px it covers.
void CScram::mapSnapshot(SEffect& e, const PHLMONITOR& mon, const SP<Render::ITexture>& snap) {
    const Vector2D SNAP = snap ? snap->m_size : Vector2D{};
    if (e.mapped && e.mapScale == mon->m_scale && e.mapSnapSize == SNAP)
        return;
    e.mapped      = true;
    e.mapScale    = mon->m_scale;
    e.mapSnapSize = SNAP;
    e.uvOff       = {};
    e.uvMat[0] = 1.F, e.uvMat[1] = 0.F, e.uvMat[2] = 0.F, e.uvMat[3] = 1.F;

    if (!snap || SNAP.x < 1.0 || SNAP.y < 1.0 || (SNAP - mon->m_transformedSize).size() >= 2.0)
        return;

    const CBox PX = devicePx(e.local, mon->m_scale);
    e.uvOff       = {PX.x / SNAP.x, PX.y / SNAP.y};
    e.uvMat[0]    = static_cast<float>(PX.w / SNAP.x);
    e.uvMat[3]    = static_cast<float>(PX.h / SNAP.y);
}

// The shader into the effect's framebuffer. Hyprland's render pass draws
// after this in the same frame and expects the GL state it left: the
// framebuffer and viewport come back with `scope`, blending is put back, and
// the program goes through useShader.
void CScram::shade(Render::CRenderContext& ctx, SEffect& e, const PHLMONITOR& mon, double elapsed, double duration, float env) {
    if (!e.target || !m_program)
        return;

    const auto SNAP = e.snapshot ? e.snapshot->getTexture() : nullptr;
    mapSnapshot(e, mon, SNAP);

    const auto GLOW   = colour(g_colGlow, ::GLOW);
    const auto SA     = colour(g_colSplitA, SPLIT_A);
    const auto SB     = colour(g_colSplitB, SPLIT_B);
    const auto BACK   = colour(g_colBack, ::BACK);
    const auto SIZE   = e.target->m_size;
    Vector2D   before = ctx.m_data.fbSize;
    if (before.x < 1.0 || before.y < 1.0)
        before = mon->m_transformedSize;

    auto scope = g_pHyprRenderer->bindTempFB(ctx, e.target);
    g_pHyprRenderer->setViewport(0, 0, SIZE.x, SIZE.y);
    g_pHyprRenderer->disableScissor();
    g_pHyprRenderer->blend(false);
    Render::GL::g_pHyprOpenGL->useShader(m_program);

    glActiveTexture(GL_TEXTURE0);
    glBindTexture(GL_TEXTURE_2D, SNAP ? SNAP->m_texID : 0);

    glUniform2f(m_loc.uvOff, e.uvOff.x, e.uvOff.y);
    glUniformMatrix2fv(m_loc.uvMat, 1, GL_FALSE, e.uvMat);
    // the window in the box, in box uv
    const double BW = std::max(e.local.w, 1.0), BH = std::max(e.local.h, 1.0);
    glUniform4f(m_loc.win, static_cast<float>((e.win.x - e.local.x) / BW), static_cast<float>((e.win.y - e.local.y) / BH), static_cast<float>(e.win.w / BW),
                static_cast<float>(e.win.h / BH));
    glUniform2f(m_loc.res, SIZE.x, SIZE.y);
    glUniform1f(m_loc.t, static_cast<float>(elapsed / duration));
    glUniform1f(m_loc.env, env);
    glUniform1f(m_loc.seed, e.seed);
    glUniform1f(m_loc.intensity, std::clamp(static_cast<float>(g_intensity->value()), 0.F, 3.F));
    glUniform1f(m_loc.staticAmt, unitf(g_static));
    glUniform1f(m_loc.split, unitf(g_split));
    glUniform1f(m_loc.shear, unitf(g_shear));
    glUniform1f(m_loc.collapse, unitf(g_collapse));
    glUniform1f(m_loc.collapseAt, unitf(g_collapseAt));
    glUniform1f(m_loc.backAlpha, unitf(g_backAlpha));
    glUniform3f(m_loc.colGlow, GLOW.r, GLOW.g, GLOW.b);
    glUniform3f(m_loc.colSplitA, SA.r, SA.g, SA.b);
    glUniform3f(m_loc.colSplitB, SB.r, SB.g, SB.b);
    glUniform3f(m_loc.colBack, BACK.r, BACK.g, BACK.b);

    glBindVertexArray(m_vao);
    glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
    glBindVertexArray(0);
    glBindTexture(GL_TEXTURE_2D, 0);

    g_pHyprRenderer->setViewport(0, 0, before.x, before.y);
    g_pHyprRenderer->blend(true);
}

// Rendered at twice the size asked for and drawn at half, so it stays sharp
// on a scaled monitor. Needs the GL context: only reached inside a frame.
SP<Render::ITexture> CScram::captionTexture() {
    if (!m_caption && !g_caption->value().empty())
        m_caption = g_pHyprRenderer->renderText(g_caption->value(), colour(g_colCaption, CAPTION), static_cast<int>(std::max<int64_t>(g_captionSize->value(), 6)) * 2, false,
                                                g_font->value(), 0, 700);
    return m_caption;
}

// An annunciator window over the picture, centred on the window (not on its
// shadow), lit from `caption_at` until the tube folds up (`collapse_at`): not
// through the shader, so it stays legible while everything behind it breaks
// up.
void CScram::caption(Render::CRenderContext& ctx, const SEffect& e, const PHLMONITOR& mon, double elapsed, double duration, float env) {
    if (g_caption->value().empty() || env < 1.F)
        return;
    const double P    = elapsed / duration;
    const double FROM = std::clamp(static_cast<double>(g_captionAt->value()), 0.0, 1.0);
    const double TO   = g_collapse->value() > 0.F ? std::max(FROM, static_cast<double>(unitf(g_collapseAt))) : 1.0;
    if (P < FROM || P >= TO)
        return;
    const auto BLINK = std::max<int64_t>(g_captionBlink->value(), 0);
    if (BLINK > 0 && static_cast<int64_t>(elapsed) / BLINK % 2)
        return;

    const auto TEX = captionTexture();
    if (!TEX)
        return;

    // scaled down to fit: the word to 0.7 of the window's width and 0.3 of
    // its height, and the whole plate (padding and rim, which scale with it;
    // the rim is at least 1 px) inside 0.9 of the window, so it never
    // reaches past the box that is damaged each frame
    Vector2D     size = TEX->m_size / 2.0;
    const double PAD0 = static_cast<double>(std::max<int64_t>(g_captionPadding->value(), 0));
    const double FIT  = std::max(0.0,
                                 std::min({1.0, e.win.w * 0.7 / std::max(size.x, 1.0), e.win.h * 0.3 / std::max(size.y, 1.0),
                                           (e.win.w * 0.9 - 2.0) / (size.x + PAD0 * 3.2 + 4.0), (e.win.h * 0.9 - 2.0) / (size.y + PAD0 * 2.0 + 4.0)}));
    size              = size * FIT;

    const CBox   TEXT{e.win.x + (e.win.w - size.x) / 2.0, e.win.y + (e.win.h - size.y) / 2.0, size.x, size.y};
    const double PAD  = PAD0 * FIT;
    const CBox   PLATE{TEXT.x - PAD * 1.6, TEXT.y - PAD, TEXT.w + PAD * 3.2, TEXT.h + PAD * 2};
    const double RIM  = std::max(1.0, 2.0 * FIT);
    const auto   px   = [&](CBox b) { return b.scale(mon->m_scale).round(); };

    const float  A = unitf(g_plateAlpha);
    if (A > 0.F) {
        // a lit window in a frame: the rim in the caption's colour, the
        // plate inside it
        const auto RIMC = colour(g_colCaption, CAPTION);
        const auto C    = colour(g_colPlate, ::PLATE);

        // the rim as four bars, so a see-through plate doesn't show it twice
        const CBox OUT = CBox{PLATE}.expand(RIM);
        for (const CBox& B : {CBox{OUT.x, OUT.y, OUT.w, RIM}, CBox{OUT.x, PLATE.y + PLATE.h, OUT.w, RIM}, CBox{OUT.x, PLATE.y, RIM, PLATE.h},
                              CBox{PLATE.x + PLATE.w, PLATE.y, RIM, PLATE.h}}) {
            CRectPassElement::SRectData rim;
            rim.box   = px(B);
            rim.color = CHyprColor{static_cast<float>(RIMC.r), static_cast<float>(RIMC.g), static_cast<float>(RIMC.b), A};
            g_pHyprRenderer->addPassElement(ctx, makeUnique<CRectPassElement>(rim));
        }

        CRectPassElement::SRectData plate;
        plate.box   = px(PLATE);
        plate.color = CHyprColor{static_cast<float>(C.r), static_cast<float>(C.g), static_cast<float>(C.b), A};
        g_pHyprRenderer->addPassElement(ctx, makeUnique<CRectPassElement>(plate));
    }

    CTexPassElement::SRenderData t;
    t.tex    = TEX;
    t.box    = px(TEXT);
    t.a      = 1.F;
    t.damage = CRegion{t.box};
    g_pHyprRenderer->addPassElement(ctx, makeUnique<CTexPassElement>(t));
}
