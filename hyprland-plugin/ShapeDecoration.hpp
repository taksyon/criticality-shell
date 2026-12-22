// hyprland-plugin/ShapeDecoration.hpp
// The border and the shadow of a shaped window (plugin:crit_shape), as two
// window decorations: the border on Hyprland's OVER layer (after the
// window's surfaces, like its own border), the shadow on BOTTOM (before
// them, like its own shadow). Each draws its outline with the program in
// shape/shaders.hpp into a framebuffer of its own, re-rendered only when
// something it depends on changes, and puts that on screen as a texture
// element, so Hyprland does the placing, damage and colour management.
// The outline is drawn in device px, its straight edges on the whole px
// Hyprland's own border would take (CritShape::toDevice).
#pragma once

#include <cstdint>
#include <vector>

#include <GLES3/gl32.h>

#include <hyprland/src/render/decorations/IHyprWindowDecoration.hpp>

#include "shape/ShapeGeom.hpp"

class CShader;
namespace Render {
    class IFramebuffer;
}

class CShapeDecoration : public IHyprWindowDecoration {
  public:
    enum eKind : uint8_t {
        BORDER,
        SHADOW,
    };

    CShapeDecoration(PHLWINDOW w, eKind kind);
    ~CShapeDecoration() override;

    SDecorationPositioningInfo getPositioningInfo() override;
    void                       onPositioningReply(const SDecorationPositioningReply& reply) override;
    void                       draw(Render::CRenderContext& ctx, PHLMONITOR mon, float const& a, const Render::SWindowRenderPresentation& presentation) override;
    eDecorationType            getDecorationType() override;
    void                       updateWindow(PHLWINDOW w) override;
    void                       damageEntire() override;
    eDecorationLayer           getDecorationLayer() override;
    uint64_t                   getDecorationFlags() override;
    std::string                getDisplayName() override;

    // the shape, or something it is drawn with, changed: damages what was
    // drawn and what will be, and gives Hyprland the new extents
    void redraw();

    // frees the GL objects now (the context made current first)
    void release();

  private:
    struct SCache {
        PHLMONITORREF            monitor;
        SP<Render::IFramebuffer> fb;
        uint64_t                 key = 0;
        int                      lastAlpha = 255; // the frame before's, in 255ths (CritShape::splitAlpha)

        // the outline on this monitor's pixel grid (CritShape::toDevice),
        // kept while the shape, the scale and the window's place between
        // two device px stay what they were
        CritShape::ShapeGeom dev;
        uint64_t             devFrom  = 0; // the logical outline's hash
        double               devScale = 0;
        Vector2D             devPhase, devSize;
        bool                 devValid = false;
    };

    SBoxExtents         extentsNow();

    PHLWINDOWREF        m_window;
    eKind               m_kind;
    SBoxExtents         m_extents, m_reported;
    Vector2D            m_failedSize; // a framebuffer that couldn't be had
    CBox                m_lastGlobal; // what was last drawn, layout coordinates

    // the segment texture holds one monitor's device outline at a time
    GLuint              m_segTex  = 0;
    uint64_t            m_segHash = 0;
    int                 m_nseg    = 0;
    std::vector<SCache> m_caches;
};

// The one program both decorations share, made on the first draw (the GL
// context is current there) and freed at exit.
namespace ShapeGL {
    bool ensure();
    void release();
}
