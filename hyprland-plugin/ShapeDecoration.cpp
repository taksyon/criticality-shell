// hyprland-plugin/ShapeDecoration.cpp
// The outline of a shaped window: its border (OVER) and shadow (BOTTOM).
//
// Both are ABSOLUTE and NON_SOLID decorations without ALLOWS_MOUSE_INPUT:
// their extents count for damage and the window's bounding box, never for
// layout or input (DecorationPositioner.cpp:188-201, :310). Hyprland calls
// draw() while it builds the frame's render pass, and only for the main
// pass of a decorated window: not fullscreen, not a standalone capture (a
// window screen-share), not the popup pass (Renderer.cpp:652-659, :703).
//
// An ABSOLUTE decoration gets an empty positioning reply, so it is placed
// the way Hyprland's shadow places itself: from the window's current
// geometry box, moved by the workspace and floating offsets of the frame
// (CHyprDropShadowDecoration.cpp:182-219).
//
// On the pixel grid: Hyprland scales a box to device px and rounds it
// (CBox::scale, CBox::round: CHyprBorderDecoration.cpp:61, the surface's box
// in ElementRenderer.cpp:268-269), so at a fractional scale its border and
// the window's picture sit on whole device px whatever the logical numbers
// are. The outline does the same: it is turned into device px with its
// straight edges on the px those boxes take (CritShape::toDevice) and the
// program draws it in device px, into a framebuffer a whole number of px
// from the window's own rounded origin. A `rect` shape's border is then
// Hyprland's border, px for px, but for the outer corners (round here).
//
// Only the band is drawn: a quad round every segment, as wide as the border
// or the shadow reaches, on a cleared framebuffer. The program asks every
// segment about every fragment, so a full-size quad over a large window
// would cost its whole area times the segment count each time the outline
// is drawn again (every frame of a focus fade). A shadow with an offset is
// solid between the window and that band too: there the quads are the
// paths the segments take from the outline to where the offset puts them
// (CritShape::shadowCover), which is all of the moved shape the window
// does not hide and little else.
//
// No border at border_size 0, as Hyprland (CHyprOpenGLImpl::renderBorder
// returns at borderSize < 1); the shadow is drawn all the same.
//
// The shadow's colour is Hyprland's: decoration:shadow:color and
// color_inactive as the gradients they are, across the box Hyprland's own
// shadow has, mixed in OkLab by the focus fade and premultiplied the way
// its shadow shader does it (in linear light when Hyprland's shaders have
// colour management: CritShape::transferOf).
//
// Hyprland redraws a decoration only where something was damaged. A focus
// change damages every shaped window's decorations (Shape.cpp), and while
// a decoration's picture is still changing (its focus fade runs, the
// window's alpha moves) it damages its own extents in every frame, the
// shadow as much as the border: so all of it is drawn again, not just the
// part a neighbour's damage happens to cover.
#include "ShapeDecoration.hpp"
#include "Shape.hpp"
#include "globals.hpp"
#include "shape/DrawLogic.hpp"
#include "shape/shaders.hpp"

#include <algorithm>
#include <cmath>
#include <cstddef>
#include <cstring>
#include <format>

#include <hyprland/src/config/ConfigValue.hpp>
#include <hyprland/src/config/shared/complex/ComplexDataTypes.hpp>
#include <hyprland/src/debug/log/Logger.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/desktop/view/window/WindowPresentation.hpp>
#include <hyprland/src/helpers/cm/ColorManagement.hpp>
#include <hyprland/src/output/Monitor.hpp>
#include <hyprland/src/render/Context.hpp>
#include <hyprland/src/render/Framebuffer.hpp>
#include <hyprland/src/render/OpenGL.hpp>
#include <hyprland/src/render/Renderer.hpp>
#include <hyprland/src/render/Shader.hpp>
#include <hyprland/src/render/Texture.hpp>
#include <hyprland/src/render/WindowRenderPresentation.hpp>
#include <hyprland/src/render/decorations/DecorationPositioner.hpp>
#include <hyprland/src/render/pass/TexPassElement.hpp>

namespace {
    using CritShape::eDrawMode;

    // CritShape::transferOf takes Hyprland's transfer functions by number
    constexpr bool sameTF(CritShape::eTransfer ours, NColorManagement::eTransferFunction theirs) {
        return static_cast<int>(ours) == static_cast<int>(theirs);
    }
    static_assert(sameTF(CritShape::TF_LINEAR, NColorManagement::CM_TRANSFER_FUNCTION_LINEAR) && sameTF(CritShape::TF_BT1886, NColorManagement::CM_TRANSFER_FUNCTION_BT1886) &&
                  sameTF(CritShape::TF_GAMMA22, NColorManagement::CM_TRANSFER_FUNCTION_GAMMA22) && sameTF(CritShape::TF_GAMMA28, NColorManagement::CM_TRANSFER_FUNCTION_GAMMA28) &&
                  sameTF(CritShape::TF_ST240, NColorManagement::CM_TRANSFER_FUNCTION_ST240) && sameTF(CritShape::TF_EXT_LINEAR, NColorManagement::CM_TRANSFER_FUNCTION_EXT_LINEAR) &&
                  sameTF(CritShape::TF_XVYCC, NColorManagement::CM_TRANSFER_FUNCTION_XVYCC) && sameTF(CritShape::TF_SRGB, NColorManagement::CM_TRANSFER_FUNCTION_SRGB) &&
                  sameTF(CritShape::TF_EXT_SRGB, NColorManagement::CM_TRANSFER_FUNCTION_EXT_SRGB));

    constexpr int MAX_STOPS = 10; // border.frag's gradient[10]

    struct SProgram {
        SP<CShader> program;
        GLuint      vao = 0, vbo = 0; // the band's quads, filled per draw
        double      maxFB = CritShape::MAX_PICTURE;
        struct {
            GLint segs, nseg, res, scale, origin, mode, alpha;
            GLint thick, gradBox, colInactive, nInactive, angleInactive, colActive, nActive, angleActive, fade;
            GLint range, power, shadowOff, tfp;
        } loc = {};
    } g_gl;

    struct SHash {
        uint64_t h = 1469598103934665603ULL;
        void     bytes(const void* p, size_t n) {
            const auto* b = static_cast<const unsigned char*>(p);
            for (size_t i = 0; i < n; ++i) {
                h ^= b[i];
                h *= 1099511628211ULL;
            }
        }
        template <typename T>
        SHash& add(const T& v) {
            bytes(&v, sizeof(T));
            return *this;
        }
    };

    struct SGradient {
        float data[MAX_STOPS * 4] = {};
        int   n                   = 0;
        float angle               = 0.F;
    };

    // a gradient option as Hyprland's border shader takes it (OkLabA stops,
    // the angle cut to whole degrees, OpenGL.cpp:2157)
    SGradient gradient(const CConfigValue<Config::IComplexConfigValue>& v) {
        SGradient   g;
        const auto* G = v.good() ? static_cast<Config::CGradientValueData*>(v.ptr()) : nullptr;
        if (!G)
            return g;
        g.n = std::min<int>({MAX_STOPS, static_cast<int>(G->m_colors.size()), static_cast<int>(G->m_colorsOkLabA.size() / 4)});
        std::memcpy(g.data, G->m_colorsOkLabA.data(), sizeof(float) * 4 * g.n);
        g.angle = static_cast<float>((static_cast<int>(G->m_angle * 180.0 / M_PI) % 360) * M_PI / 180.0);
        return g;
    }

    bool same(const SGradient& a, const SGradient& b) {
        return a.n == b.n && a.angle == b.angle && std::memcmp(a.data, b.data, sizeof(float) * 4 * static_cast<size_t>(std::max(a.n, 0))) == 0;
    }

    // Hyprland's options the outline follows, each read as the type
    // Hyprland itself reads it (ConfigValues.cpp; CHyprDropShadowDecoration)
    struct SOptions {
        CConfigValue<Config::INTEGER>             shadows{"decoration:shadow:enabled"}, range{"decoration:shadow:range"}, power{"decoration:shadow:render_power"};
        CConfigValue<Config::INTEGER>             cm{"render:cm_enabled"}; // as CShaderLoader::getVariantSource
        CConfigValue<Config::VEC2>                offset{"decoration:shadow:offset"};
        CConfigValue<Config::IComplexConfigValue> shadowCol{"decoration:shadow:color"}, shadowColInactive{"decoration:shadow:color_inactive"};
        CConfigValue<Config::IComplexConfigValue> active{"general:col.active_border"}, inactive{"general:col.inactive_border"};
    };
    SOptions& options() {
        static SOptions o;
        return o;
    }

    // what one decoration draws for a window now, and the part of the
    // window's frame that covers: the outline's bounds and what is drawn
    // round them, logical px in the shape's frame
    struct SPlan {
        eDrawMode mode  = CritShape::DRAW_NONE;
        int       bs    = 0;
        int       range = 0;
        Vector2D  off;
        CBox      local;
    };
    SPlan plan(CShapeDecoration::eKind kind, const PHLWINDOW& w, const CritShape::SResolved& r) {
        SPlan p;
        auto& O = options();
        p.range = std::max<int>(0, *O.range);
        p.bs    = std::max(0, w->presentation().borderSize());
        p.mode  = CritShape::drawMode(kind == CShapeDecoration::BORDER,
                                      {
                                          .debug      = r.debug || (g_shapeDebug && g_shapeDebug->value() == 1),
                                          .draw       = g_shapeDraw && g_shapeDraw->value() == 1 && !r.nodraw,
                                          .shadow     = g_shapeShadow && g_shapeShadow->value() == 1 && *O.shadows == 1,
                                          .borderSize = p.bs,
                                          .range      = p.range,
                                      });
        if (p.mode == CritShape::DRAW_NONE)
            return p;
        p.off = Vector2D{(*O.offset).x, (*O.offset).y};
        if (!CritShape::offsetOk(p.off.x, p.off.y)) {
            // (a shadow only: the border's margin has no offset in it)
            if (p.mode == CritShape::DRAW_SHADOW) {
                p.mode = CritShape::DRAW_NONE;
                return p;
            }
            p.off = Vector2D{};
        }
        const auto&  B      = r.geom.bounds;
        const double MARGIN = CritShape::drawMargin(p.mode, p.bs, p.range, p.off.x, p.off.y);
        p.local             = CBox{B.x - MARGIN, B.y - MARGIN, B.w + 2 * MARGIN, B.h + 2 * MARGIN};
        return p;
    }

    // how far that part reaches past the window's box, box px (`k`: box px
    // per shape px)
    SBoxExtents extentsOf(const CBox& local, const Vector2D& k, const Vector2D& boxSize) {
        const double X0 = local.x * k.x, Y0 = local.y * k.y, X1 = (local.x + local.w) * k.x, Y1 = (local.y + local.h) * k.y;
        return {
            .topLeft     = {std::ceil(std::max(0.0, -X0)), std::ceil(std::max(0.0, -Y0))},
            .bottomRight = {std::ceil(std::max(0.0, X1 - boxSize.x)), std::ceil(std::max(0.0, Y1 - boxSize.y))},
        };
    }

    // GL state a draw outside Hyprland's own path touches, put back after
    struct SGLState {
        GLint   activeTex = GL_TEXTURE0, tex2d = 0, vao = 0, unpackBuffer = 0, arrayBuffer = 0;
        GLfloat clear[4] = {};
        GLint align = 4, rowLength = 0, skipPixels = 0, skipRows = 0;
        GLint viewport[4] = {};
        bool  blend       = true;

        void  save() {
            glGetIntegerv(GL_ACTIVE_TEXTURE, &activeTex);
            glActiveTexture(GL_TEXTURE0);
            glGetIntegerv(GL_TEXTURE_BINDING_2D, &tex2d);
            glGetIntegerv(GL_VERTEX_ARRAY_BINDING, &vao);
            glGetIntegerv(GL_PIXEL_UNPACK_BUFFER_BINDING, &unpackBuffer);
            glGetIntegerv(GL_ARRAY_BUFFER_BINDING, &arrayBuffer);
            glGetFloatv(GL_COLOR_CLEAR_VALUE, clear);
            glGetIntegerv(GL_UNPACK_ALIGNMENT, &align);
            glGetIntegerv(GL_UNPACK_ROW_LENGTH, &rowLength);
            glGetIntegerv(GL_UNPACK_SKIP_PIXELS, &skipPixels);
            glGetIntegerv(GL_UNPACK_SKIP_ROWS, &skipRows);
            glGetIntegerv(GL_VIEWPORT, viewport);
            blend = glIsEnabled(GL_BLEND);
        }
        void restore() const {
            glPixelStorei(GL_UNPACK_ALIGNMENT, align);
            glPixelStorei(GL_UNPACK_ROW_LENGTH, rowLength);
            glPixelStorei(GL_UNPACK_SKIP_PIXELS, skipPixels);
            glPixelStorei(GL_UNPACK_SKIP_ROWS, skipRows);
            glBindBuffer(GL_PIXEL_UNPACK_BUFFER, unpackBuffer);
            glClearColor(clear[0], clear[1], clear[2], clear[3]);
            glBindVertexArray(vao);
            glBindBuffer(GL_ARRAY_BUFFER, arrayBuffer);
            glActiveTexture(GL_TEXTURE0);
            glBindTexture(GL_TEXTURE_2D, tex2d);
            glActiveTexture(activeTex);
        }
    };
}

// Compiled on the first draw that needs it (the GL context is current
// there); a failure is final until a config reload.
bool ShapeGL::ensure() {
    // every failure below latches the outlines off (g_shape), and a config
    // reload clears that, so this is tried again once per reload at most
    if (g_gl.program)
        return true;
    if (g_shape.drawFailed())
        return false;

    if (g_pHyprRenderer->type() != Render::IHyprRenderer::RT_GL) {
        g_shape.latchDraw("needs Hyprland's GL renderer");
        return false;
    }

    // dynamic and silent: with the defaults a failed compile or link is a
    // RASSERT in Hyprland (Shader.cpp), which takes the whole session down
    auto program = makeShared<CShader>();
    if (!program->createProgram(SHAPE_VERT, SHAPE_FRAG, true, true)) {
        g_shape.latchDraw("the outline shader failed to compile");
        return false;
    }

    const GLuint P   = program->program();
    const auto   loc = [P](const char* name) { return glGetUniformLocation(P, name); };
    auto&        L   = g_gl.loc;
    L.segs           = loc("segs");
    L.nseg           = loc("nseg");
    L.res            = loc("res");
    L.scale          = loc("scale");
    L.origin         = loc("origin");
    L.mode           = loc("mode");
    L.alpha          = loc("alpha");
    L.thick          = loc("thick");
    L.gradBox        = loc("gradBox");
    L.colInactive    = loc("colInactive");
    L.nInactive      = loc("nInactive");
    L.angleInactive  = loc("angleInactive");
    L.colActive      = loc("colActive");
    L.nActive        = loc("nActive");
    L.angleActive    = loc("angleActive");
    L.fade           = loc("fade");
    L.range          = loc("range");
    L.power          = loc("power");
    L.shadowOff      = loc("shadowOff");
    L.tfp            = loc("tfp");

    // a vertex buffer of our own, as Scram's (nothing depends on CShader's
    // buffers); draw() fills it
    SGLState saved;
    saved.save();
    const GLint POS = glGetAttribLocation(P, "pos");
    const GLint UV  = glGetAttribLocation(P, "texcoord");
    glGenVertexArrays(1, &g_gl.vao);
    glGenBuffers(1, &g_gl.vbo);
    glBindVertexArray(g_gl.vao);
    glBindBuffer(GL_ARRAY_BUFFER, g_gl.vbo);
    glBufferData(GL_ARRAY_BUFFER, sizeof(Render::GL::fullVerts), Render::GL::fullVerts.data(), GL_STREAM_DRAW);
    if (POS >= 0) {
        glEnableVertexAttribArray(POS);
        glVertexAttribPointer(POS, 2, GL_FLOAT, GL_FALSE, sizeof(Render::GL::SVertex), reinterpret_cast<void*>(offsetof(Render::GL::SVertex, x)));
    }
    if (UV >= 0) {
        glEnableVertexAttribArray(UV);
        glVertexAttribPointer(UV, 2, GL_FLOAT, GL_FALSE, sizeof(Render::GL::SVertex), reinterpret_cast<void*>(offsetof(Render::GL::SVertex, u)));
    }
    saved.restore();

    GLint maxTex = 0;
    glGetIntegerv(GL_MAX_TEXTURE_SIZE, &maxTex);
    g_gl.maxFB   = maxTex > 0 ? std::min<double>(CritShape::MAX_PICTURE, maxTex) : CritShape::MAX_PICTURE;
    g_gl.program = program;
    return true;
}

void ShapeGL::release() {
    if (g_gl.program || g_gl.vao || g_gl.vbo) {
        if (Render::GL::g_pHyprOpenGL)
            Render::GL::g_pHyprOpenGL->makeEGLCurrent();
        if (g_gl.vao)
            glDeleteVertexArrays(1, &g_gl.vao);
        if (g_gl.vbo)
            glDeleteBuffers(1, &g_gl.vbo);
        if (g_gl.program)
            g_gl.program->destroy();
    }
    g_gl = SProgram{};
}

CShapeDecoration::CShapeDecoration(PHLWINDOW w, eKind kind) : IHyprWindowDecoration(w), m_window(w), m_kind(kind) {
    ;
}

CShapeDecoration::~CShapeDecoration() {
    release();
}

// Outside a frame (a window going, the plugin going): the context made
// current for the frees, as Scram's teardown does.
void CShapeDecoration::release() {
    if (!m_segTex && m_caches.empty())
        return;
    if (Render::GL::g_pHyprOpenGL)
        Render::GL::g_pHyprOpenGL->makeEGLCurrent();
    if (m_segTex)
        glDeleteTextures(1, &m_segTex);
    m_segTex  = 0;
    m_segHash = 0;
    m_nseg    = 0;
    m_caches.clear();
}

// The extents from the shape as it is now, so Hyprland damages the outline
// from the first frame (a window mapping or moving before its first draw).
SBoxExtents CShapeDecoration::extentsNow() {
    try {
        const auto W = m_window.lock();
        if (!W || g_shape.drawFailed())
            return {};
        Vector2D    k;
        const auto* R = g_shape.shapeFor(W, &k);
        if (!R || R->geom.empty())
            return {};
        const auto P = plan(m_kind, W, *R);
        if (P.mode == CritShape::DRAW_NONE)
            return {};
        return extentsOf(P.local, k, W->size(Desktop::View::IGeometric::GEOMETRIC_CURRENT));
    } catch (...) { return {}; }
}

SDecorationPositioningInfo CShapeDecoration::getPositioningInfo() {
    m_extents = extentsNow();
    SDecorationPositioningInfo info;
    info.policy         = DECORATION_POSITION_ABSOLUTE;
    info.desiredExtents = m_extents;
    info.edges          = DECORATION_EDGE_BOTTOM | DECORATION_EDGE_LEFT | DECORATION_EDGE_RIGHT | DECORATION_EDGE_TOP;
    m_reported          = m_extents;
    return info;
}

void CShapeDecoration::onPositioningReply(const SDecorationPositioningReply&) {
    ; // ABSOLUTE: the reply is empty; draw() places itself
}

eDecorationType CShapeDecoration::getDecorationType() {
    return DECORATION_CUSTOM;
}

void CShapeDecoration::updateWindow(PHLWINDOW) {
    ; // read lazily in draw()
}

eDecorationLayer CShapeDecoration::getDecorationLayer() {
    return m_kind == BORDER ? DECORATION_LAYER_OVER : DECORATION_LAYER_BOTTOM;
}

uint64_t CShapeDecoration::getDecorationFlags() {
    return DECORATION_NON_SOLID;
}

std::string CShapeDecoration::getDisplayName() {
    return m_kind == BORDER ? "crit_shape border" : "crit_shape shadow";
}

void CShapeDecoration::damageEntire() {
    const auto W = m_window.lock();
    if (!W || !g_pHyprRenderer)
        return;
    if (m_lastGlobal.w > 0 && m_lastGlobal.h > 0)
        g_pHyprRenderer->damageBox(m_lastGlobal);
    const auto P   = W->presentation().renderPresentation();
    CBox       box = W->geometricBox(Desktop::View::IGeometric::GEOMETRIC_CURRENT);
    box.translate(P.workspaceOffset + P.floatingOffset);
    box.x -= m_extents.topLeft.x;
    box.y -= m_extents.topLeft.y;
    box.w += m_extents.topLeft.x + m_extents.bottomRight.x;
    box.h += m_extents.topLeft.y + m_extents.bottomRight.y;
    g_pHyprRenderer->damageBox(box);
}

void CShapeDecoration::redraw() {
    try {
        damageEntire(); // the last outline and the extents it had
        m_extents = extentsNow();
        if (m_extents != m_reported && Desktop::View::validMapped(m_window.lock()))
            g_pDecorationPositioner->repositionDeco(this);
        damageEntire(); // the new ones
    } catch (...) { ; } // damage only: a frame later at worst
}

void CShapeDecoration::draw(Render::CRenderContext& ctx, PHLMONITOR mon, float const& a, const Render::SWindowRenderPresentation& presentation) {
    try {
        const auto W = m_window.lock();
        if (!W || !mon || g_shape.drawFailed())
            return;
        Vector2D    k;
        const auto* R = g_shape.shapeFor(W, &k);
        if (!R || R->geom.empty())
            return;

        auto&      O    = options();
        const auto P    = plan(m_kind, W, *R);
        const auto mode = P.mode;
        if (mode == CritShape::DRAW_NONE || !ShapeGL::ensure())
            return;
        const bool IS_BORDER = mode == CritShape::DRAW_BORDER, IS_SHADOW = mode == CritShape::DRAW_SHADOW;

        const double SCALE = mon->m_scale;
        if (!(SCALE > 0))
            return;
        const int    BS    = P.bs;
        const int    RANGE = P.range;
        const auto   OFF   = P.off;
        const CBox&  L     = P.local;
        const double THICK = std::round(BS * SCALE); // as CHyprOpenGLImpl::renderBorder

        // Where Hyprland puts the window on this monitor: its box position
        // scaled and rounded, as the surface's and the border's.
        const CBox     GEOM  = W->geometricBox(Desktop::View::IGeometric::GEOMETRIC_CURRENT);
        const Vector2D LOCAL = GEOM.pos() - mon->m_position + presentation.workspaceOffset + presentation.floatingOffset;
        const Vector2D A{std::round(LOCAL.x * SCALE), std::round(LOCAL.y * SCALE)};
        const Vector2D PHASE{LOCAL.x * SCALE - A.x, LOCAL.y * SCALE - A.y};
        // the size the shape was resolved at (the box's, but for a size animation)
        const Vector2D SIZE = k.x > 0 && k.y > 0 ? Vector2D{GEOM.w / k.x, GEOM.h / k.y} : GEOM.size();

        // device px. The framebuffer starts a whole number of device px
        // from the window's rounded origin and its size comes from the
        // logical outline alone, so it is not allocated again as the window
        // moves between device px; what is drawn in it is (the edges snap
        // differently). While the box is animated to another size, the
        // picture is stretched by `k` as the window's own is, and not drawn
        // again.
        const auto   PIC = CritShape::pictureOf(L.x, L.y, L.w, L.h, SCALE);
        const double X0 = PIC.x0, Y0 = PIC.y0, FW = PIC.w, FH = PIC.h;
        // (first: a size that is not a number is none of the cases below)
        if (!CritShape::sized(PIC))
            return;
        if (CritShape::tooLarge(PIC, g_gl.maxFB)) {
            // nothing of it is drawn at that size; said once a window
            g_shape.warnTooLarge(W, m_kind == BORDER ? "border" : "shadow", FW, FH, g_gl.maxFB);
            return;
        }
        if (Vector2D{FW, FH} == m_failedSize)
            return;
        const CBox DEV{A.x + X0 * k.x, A.y + Y0 * k.y, FW * k.x, FH * k.y};

        // this monitor's framebuffer
        std::erase_if(m_caches, [](const SCache& c) { return c.monitor.expired(); });
        auto it = std::ranges::find_if(m_caches, [&](const SCache& c) { return c.monitor.lock() == mon; });
        if (it == m_caches.end()) {
            SCache fresh;
            fresh.monitor = mon;
            m_caches.push_back(std::move(fresh));
            it = std::prev(m_caches.end());
        }
        auto& cache = *it;

        // the outline on this monitor's pixel grid
        if (!cache.devValid || cache.devFrom != R->geom.hash || cache.devScale != SCALE || cache.devPhase != PHASE || cache.devSize != SIZE) {
            cache.dev      = CritShape::toDevice(R->geom, {.scale = SCALE, .pos = {LOCAL.x, LOCAL.y}, .size = {SIZE.x, SIZE.y}});
            cache.devFrom  = R->geom.hash;
            cache.devScale = SCALE;
            cache.devPhase = PHASE;
            cache.devSize  = SIZE;
            cache.devValid = true;
        }
        const auto& D = cache.dev;
        if (D.empty())
            return;
        const auto& B = D.bounds;

        // the colours: the border's two gradients, or the shadow's (with
        // color_inactive not set the one colour whatever the focus, as
        // CHyprDropShadowDecoration::updateState)
        SGradient act, inact;
        if (IS_BORDER) {
            act   = gradient(O.active);
            inact = gradient(O.inactive);
        } else if (IS_SHADOW) {
            act = gradient(O.shadowCol);
            if (O.shadowColInactive.setByUser())
                inact = gradient(O.shadowColInactive);
        }
        // the focus fade, when there are two colours to fade between
        CritShape::SFade::SAt fade{1.F, false};
        if (act.n > 0 && inact.n > 0 && !same(act, inact))
            fade = g_shape.focusFade(W, IS_SHADOW);
        const float FADE = fade.value;

        // the shadow's own: how its colour is premultiplied (by the
        // framebuffer this frame is drawn into, as Hyprland's shadow), and
        // the window's alpha, which then has to go into the picture
        CritShape::STransfer tf;
        CritShape::SAlpha    alpha{1.F, a, false};
        const int            POWER = std::clamp<int>(*O.power, 1, 4);
        if (IS_SHADOW) {
            int target = CritShape::TF_SRGB;
            if (ctx.m_data.currentFB) {
                // a weak pointer to a uniquely owned description: read
                // through it as Hyprland does, never lock() it (hyprutils
                // ends the process for that)
                if (const auto DESC = ctx.m_data.currentFB->imageDescription(); DESC)
                    target = static_cast<int>(DESC->value().transferFunction);
            }
            tf    = CritShape::transferOf(*O.cm != 0, target);
            alpha = CritShape::splitAlpha(tf.on(), a, cache.lastAlpha);
        }

        // the cache key over all that the picture is drawn from
        SHash key;
        key.add(mode).add(D.hash).add(FW).add(FH).add(X0).add(Y0).add(SCALE).add(BS);
        if (IS_BORDER || IS_SHADOW)
            key.add(act).add(inact).add(FADE); // in whole steps (CritShape::SFade)
        if (IS_SHADOW)
            key.add(RANGE).add(POWER).add(OFF.x).add(OFF.y).add(tf.gamma).add(tf.cut).add(tf.scale).add(tf.alpha).add(alpha.inPicture);

        if (!cache.fb || !cache.fb->isAllocated() || cache.fb->m_size != Vector2D{FW, FH} || cache.key != key.h) {
            if (!cache.fb || !cache.fb->isAllocated() || cache.fb->m_size != Vector2D{FW, FH}) {
                cache.fb = g_pHyprRenderer->createFB("crit_shape");
                if (!cache.fb || !cache.fb->alloc(static_cast<int>(FW), static_cast<int>(FH))) {
                    // not tried again at this size: once logged, skipped
                    cache.fb.reset();
                    m_failedSize = {FW, FH};
                    Log::logger->log(Log::ERR, std::format("[criticality-scram] shape: no {}x{} framebuffer for an outline; not drawn at that size", FW, FH));
                    return;
                }
            }

            SGLState saved;
            saved.save();

            // the outline's segments, device px from the window's origin
            const auto SEGS = CritShape::packSegments(D);
            if (!m_segTex || m_segHash != D.hash) {
                m_nseg          = static_cast<int>(std::min<size_t>(SEGS.size() / 4, CritShape::MAX_SEGMENTS));
                if (!m_segTex)
                    glGenTextures(1, &m_segTex);
                glActiveTexture(GL_TEXTURE0);
                glBindTexture(GL_TEXTURE_2D, m_segTex);
                glBindBuffer(GL_PIXEL_UNPACK_BUFFER, 0);
                glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
                glPixelStorei(GL_UNPACK_ROW_LENGTH, 0);
                glPixelStorei(GL_UNPACK_SKIP_PIXELS, 0);
                glPixelStorei(GL_UNPACK_SKIP_ROWS, 0);
                glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
                glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
                glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
                glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
                glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA32F, std::max(m_nseg, 1), 1, 0, GL_RGBA, GL_FLOAT, m_nseg > 0 ? SEGS.data() : nullptr);
                m_segHash = D.hash;
            }

            // what the program is run over, in the framebuffer's 0..1: a
            // quad round every segment, as far out as anything is drawn;
            // for a shadow round the moved outline, with what lies between
            // it and the window (ShapeGeom.hpp)
            const double REACH  = IS_SHADOW ? THICK + RANGE * SCALE + 2.0 : IS_BORDER ? THICK + 2.0 : 3.0;
            const size_t NSEG   = static_cast<size_t>(std::max(m_nseg, 0));
            const auto   ORIGIN = CritShape::Vec2{-X0, -Y0};
            const auto   COVER  = IS_SHADOW ? CritShape::shadowCover(SEGS, NSEG, ORIGIN, {OFF.x * SCALE, OFF.y * SCALE}, REACH) : CritShape::outlineCover(SEGS, NSEG, ORIGIN, REACH);
            std::vector<GLfloat> verts;
            verts.reserve(COVER.size() * 2);
            for (size_t i = 0; i + 1 < COVER.size(); i += 2) {
                const auto X = static_cast<GLfloat>(COVER[i] / FW), Y = static_cast<GLfloat>(COVER[i + 1] / FH);
                verts.insert(verts.end(), {X, Y, X, Y});
            }

            {
                auto scope = g_pHyprRenderer->bindTempFB(ctx, cache.fb);
                g_pHyprRenderer->setViewport(0, 0, static_cast<int>(FW), static_cast<int>(FH));
                g_pHyprRenderer->disableScissor();
                g_pHyprRenderer->blend(false);
                glClearColor(0.F, 0.F, 0.F, 0.F);
                glClear(GL_COLOR_BUFFER_BIT);
                Render::GL::g_pHyprOpenGL->useShader(g_gl.program);

                glActiveTexture(GL_TEXTURE0);
                glBindTexture(GL_TEXTURE_2D, m_segTex);
                const auto& U = g_gl.loc;
                glUniform1i(U.segs, 0);
                glUniform1i(U.nseg, m_nseg);
                glUniform2f(U.res, FW, FH);
                glUniform1f(U.scale, 1.F); // the segments are device px already
                glUniform2f(U.origin, -X0, -Y0);
                glUniform1i(U.mode, mode);
                // the decoration's own alpha goes on the texture element,
                // but for a shadow premultiplied in linear light
                glUniform1f(U.alpha, alpha.inPicture);
                glUniform1f(U.thick, THICK);
                // the box the colours run across: the built-in border's
                // newBox (the snapped box grown by the border), or the
                // built-in shadow's fullBox (that grown by the range and
                // moved by the offset)
                const double GROW = IS_SHADOW ? THICK + RANGE * SCALE : THICK;
                const auto   MOVE = IS_SHADOW ? Vector2D{OFF.x * SCALE, OFF.y * SCALE} : Vector2D{};
                glUniform4f(U.gradBox, B.x - GROW + MOVE.x, B.y - GROW + MOVE.y, B.w + 2.0 * GROW, B.h + 2.0 * GROW);
                glUniform4fv(U.colInactive, MAX_STOPS, inact.data);
                glUniform1i(U.nInactive, inact.n);
                glUniform1f(U.angleInactive, inact.angle);
                glUniform4fv(U.colActive, MAX_STOPS, act.data);
                glUniform1i(U.nActive, act.n);
                glUniform1f(U.angleActive, act.angle);
                glUniform1f(U.fade, FADE);
                glUniform1f(U.range, RANGE * SCALE);
                glUniform1f(U.power, static_cast<float>(POWER));
                glUniform2f(U.shadowOff, OFF.x * SCALE, OFF.y * SCALE);
                glUniform4f(U.tfp, tf.gamma, tf.cut, tf.scale, tf.alpha);

                if (!verts.empty()) {
                    glBindVertexArray(g_gl.vao);
                    glBindBuffer(GL_ARRAY_BUFFER, g_gl.vbo);
                    glBufferData(GL_ARRAY_BUFFER, static_cast<GLsizeiptr>(verts.size() * sizeof(GLfloat)), verts.data(), GL_STREAM_DRAW);
                    glDrawArrays(GL_TRIANGLES, 0, static_cast<GLsizei>(verts.size() / 4));
                }

                g_pHyprRenderer->setViewport(saved.viewport[0], saved.viewport[1], saved.viewport[2], saved.viewport[3]);
                g_pHyprRenderer->blend(saved.blend);
            }
            saved.restore();
            cache.key = key.h;
        }

        const auto TEX = cache.fb->getTexture();
        if (!TEX)
            return;
        CTexPassElement::SRenderData d;
        d.tex    = TEX;
        d.box    = DEV;
        d.a      = alpha.onPicture;
        d.damage = CRegion{DEV};
        g_pHyprRenderer->addPassElement(ctx, makeUnique<CTexPassElement>(d));

        // where it was drawn, for damage; and the extents Hyprland should
        // know of, round the window's box
        m_lastGlobal = CBox{GEOM.pos() + presentation.workspaceOffset + presentation.floatingOffset + Vector2D{L.x * k.x, L.y * k.y}, Vector2D{L.w * k.x, L.h * k.y}};
        m_extents    = extentsOf(L, k, GEOM.size());
        if (m_extents != m_reported)
            g_pDecorationPositioner->repositionDeco(this);

        // The next frame's picture differs (the focus fade runs, from its
        // very first frame on; the window's alpha has yet to stand still):
        // that frame is asked for, with all of this decoration in it. The
        // fade's last frame is whole because the one before asked.
        if (fade.running || alpha.moving)
            damageEntire();
    } catch (const std::exception& e) { g_shape.latchDraw(std::string{"draw: "} + e.what()); } catch (...) {
        g_shape.latchDraw("draw: unknown exception");
    }
}
