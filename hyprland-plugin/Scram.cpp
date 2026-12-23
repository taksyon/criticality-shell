// hyprland-plugin/Scram.cpp
#include "Scram.hpp"
#include "Shape.hpp"
#include "globals.hpp"
#include "shader.hpp"

#include <algorithm>
#include <cmath>
#include <cstddef>
#include <format>

#include <hyprland/src/debug/log/Logger.hpp>
#include <hyprland/src/desktop/state/FocusState.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/desktop/view/window/WindowBackend.hpp>
#include <hyprland/src/desktop/view/window/WindowMetadata.hpp>
#include <hyprland/src/desktop/view/window/WindowPresentation.hpp>
#include <hyprland/src/event/EventBus.hpp>
#include <hyprland/src/ipc/s2/S2.hpp>
#include <hyprland/src/managers/eventLoop/EventLoopManager.hpp>
#include <hyprland/src/managers/eventLoop/EventLoopTimer.hpp>
#include <hyprland/src/output/Monitor.hpp>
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
}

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

// And back, for a window that outlives its effect. One that has closed is
// left alone: a window that maps again fades in from 0 anyway.
void CScram::show(SEffect& e) {
    if (!e.hidden)
        return;
    e.hidden     = false;
    const auto W = e.window.lock();
    if (!W || !Desktop::View::validMapped(W))
        return;
    W->presentation().alpha(Desktop::View::WINDOW_ALPHA_FADE)->setValueAndWarp(e.prevFade);
    g_pHyprRenderer->damageWindow(W, true);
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

bool CScram::begin(const PHLWINDOW& w) {
    if (!g_enabled->value() || !w || !Desktop::View::validMapped(w))
        return false;
    if (w->backend().traits().overrideRedirect)
        return false;
    // a shaped window closes plainly: the effect would fill its empty parts
    if (g_shape.isShaped(w))
        return false;
    if (std::ranges::any_of(m_effects, [&](const SEffect& e) { return e.window.lock() == w; }))
        return false;
    // dialogs and other windows with a parent close as they always have
    if (g_ignoreChildren->value() && (w->backend().parent() || w->backend().traits().modal))
        return false;

    // the cached metadata first: at window.close the backend's may be gone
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
    // already faded out: its capture would be empty
    if (w->presentation().alphaValue(Desktop::View::WINDOW_ALPHA_FADE) <= 0.F)
        return false;

    // The window is its surface with the border round it (outside
    // position()/size()); the box drawn is that and every decoration's
    // extents (the shadow, a group bar), all of which the capture holds and
    // hiding takes away. Not getFullWindowBoundingBox: under dim_around that
    // is the whole monitor.
    const auto  P       = w->presentation().renderPresentation();
    const auto  POS     = w->position(Desktop::View::IGeometric::GEOMETRIC_CURRENT) + P.floatingOffset + P.workspaceOffset;
    const auto  BORDER  = static_cast<double>(std::max(w->presentation().borderSize(), 0));
    const CBox  SURFACE{POS, SIZE};
    const CBox  WINDOW = CBox{SURFACE}.expand(BORDER);
    SBoxExtents ext    = g_pDecorationPositioner->getWindowDecorationExtents(w);
    ext.topLeft        = {std::max(ext.topLeft.x, BORDER), std::max(ext.topLeft.y, BORDER)};
    ext.bottomRight    = {std::max(ext.bottomRight.x, BORDER), std::max(ext.bottomRight.y, BORDER)};
    const CBox GLOBAL  = CBox{SURFACE}.addExtents(ext);

    SEffect    e;
    e.window    = w;
    e.monitor   = MON;
    e.workspace = w->m_workspace;
    e.global    = GLOBAL;
    e.local     = CBox{GLOBAL.pos() - MON->m_position, GLOBAL.size()};
    e.win       = CBox{WINDOW.pos() - MON->m_position, WINDOW.size()};
    e.start     = Clock::now();
    // small: it lands inside sin() in the shader, where big numbers lose bits
    e.seed = static_cast<float>(static_cast<uint32_t>(e.start.time_since_epoch().count() * 2654435761ULL) % 7919U) / 997.F;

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

    if (!begin(w)) {
        w->sendClose();
        return;
    }

    const auto T     = timing();
    auto       timer = makeShared<CEventLoopTimer>(
        std::chrono::milliseconds(static_cast<int64_t>(T.duration * T.closeAt)),
        [ref = PHLWINDOWREF{w}](SP<CEventLoopTimer> self, void*) {
            if (const auto W = ref.lock())
                W->sendClose();
            // the pending entry stays until the window.close it brings
            g_pEventLoopManager->removeTimer(self);
        },
        nullptr);
    g_pEventLoopManager->addTimer(timer);
    m_pending.emplace_back(SPending{.window = w, .timer = timer});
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
    if (!ours)
        begin(w);
}

void CScram::onRenderStage(const Event::SRenderStageEvent& ev) {
    if (ev.stage != RENDER_POST_WINDOWS || m_effects.empty() || !ev.context || !ev.monitor)
        return;

    const auto MON = ev.monitor;
    auto&      ctx = ev.context->get();
    const auto NOW = Clock::now();
    const auto T   = timing();

    for (auto it = m_effects.begin(); it != m_effects.end();) {
        const auto EMON = it->monitor.lock();
        const auto TIME = msSince(it->start, NOW);

        // the burst, then the hold: the fade starts only once the window is
        // gone, or the hold runs out (an app that wouldn't close)
        if (!it->fading && TIME >= T.duration && (!Desktop::View::validMapped(it->window) || TIME >= T.duration + T.hold)) {
            it->fading = NOW;
            // still there (an app that wouldn't close): it shows again under
            // the fading effect
            show(*it);
        }
        const double FADED = it->fading ? msSince(*it->fading, NOW) : 0.0;

        if (!EMON || (it->fading && FADED >= T.fade)) {
            show(*it);
            if (it->animOff)
                animations(it->window, false);
            // the timer (if it hasn't fired) still sends the close it was asked to
            std::erase_if(m_pending, [&](const SPending& p) { return p.window.lock() == it->window.lock(); });
            g_pHyprRenderer->damageBox(it->global);
            it = m_effects.erase(it);
            continue;
        }

        const float ENV = it->fading && T.fade > 0.0 ? std::max(0.F, 1.F - static_cast<float>(FADED / T.fade)) : 1.F;

        // this stage runs once per monitor: draw and damage on the effect's own
        if (EMON == MON) {
            const auto WS = it->workspace.lock();
            const bool SHOWN = !WS || MON->m_activeWorkspace == WS || MON->m_activeSpecialWorkspace == WS;
            if (SHOWN && ensureProgram() && ensureTarget(*it, MON)) {
                shade(ctx, *it, MON, TIME, T.duration, ENV);
                composite(ctx, *it, MON, TIME, T.duration, ENV);
            }
            g_pHyprRenderer->damageBox(it->global);
        }
        ++it;
    }
}

void CScram::onConfigReloaded() {
    m_caption.reset(); // the caption's text, font, size or colour may differ
}

void CScram::reset() {
    // an unload sends the closes it still owes
    for (const auto& P : m_pending) {
        g_pEventLoopManager->removeTimer(P.timer);
        if (const auto W = P.window.lock())
            W->sendClose();
    }
    m_pending.clear();

    for (auto& e : m_effects) {
        show(e);
        if (e.animOff)
            animations(e.window, false);
    }
    m_effects.clear();
    m_caption.reset();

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

void CScram::composite(Render::CRenderContext& ctx, const SEffect& e, const PHLMONITOR& mon, double elapsed, double duration, float env) {
    const auto TEX = e.target ? e.target->getTexture() : nullptr;
    if (!TEX)
        return;

    // logical orientation, like the buffer the pass draws into: no transform;
    // the fade is already in the shader's (premultiplied) alpha
    CTexPassElement::SRenderData d;
    d.tex    = TEX;
    d.box    = devicePx(e.local, mon->m_scale);
    d.a      = 1.F;
    d.damage = CRegion{d.box};
    g_pHyprRenderer->addPassElement(ctx, makeUnique<CTexPassElement>(d));

    caption(ctx, e, mon, elapsed, duration, env);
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

    Vector2D     size = TEX->m_size / 2.0;
    const double FIT  = std::min({1.0, e.win.w * 0.7 / std::max(size.x, 1.0), e.win.h * 0.3 / std::max(size.y, 1.0)});
    size              = size * FIT;

    const CBox   TEXT{e.win.x + (e.win.w - size.x) / 2.0, e.win.y + (e.win.h - size.y) / 2.0, size.x, size.y};
    const double PAD  = static_cast<double>(std::max<int64_t>(g_captionPadding->value(), 0)) * FIT;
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
