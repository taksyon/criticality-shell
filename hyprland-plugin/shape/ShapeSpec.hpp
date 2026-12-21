// hyprland-plugin/shape/ShapeSpec.hpp
// The shape language of the crit_shape rule effect and hl.plugin.shape.set:
// parsing (errors come back as values, never thrown) and resolving a spec
// against a window's size and input region into a ShapeGeom. Plain C++, no
// Hyprland header; tests/shape_spec_test.cpp runs it. README.md has the
// language for users:
//   spec := part (" | " part)* mod*
//   part := input | rect | rects:B;B.. | poly:X Y,X Y.. | hole:B | ellipse
//         | ellipse:B | cross:W,H | off
//   B    := X,Y,W,H     num := N | N% | -N   (% of the window's width or
//           height; negative or -0: measured from the right or bottom edge)
//   mod  := cut:N[/M] | round:N[/M] | nodraw | debug   (N convex, M concave)
// cross:W,H is a centred vertical bar W wide and a centred horizontal bar H
// high, each the full length of the window.
#pragma once

#include "ShapeGeom.hpp"

#include <cstdint>
#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>

namespace CritShape {
    struct SNum {
        double v       = 0;
        bool   pct     = false;
        bool   fromEnd = false; // written with a leading "-"
    };

    struct SPart {
        enum eType : uint8_t {
            INPUT,
            RECT,
            RECTS,
            POLY,
            HOLE,
            ELLIPSE,
            CROSS,
        } type = RECT;
        // RECTS, HOLE, ELLIPSE: 4 per box; POLY: 2 per point; CROSS: 2;
        // RECT, INPUT, bare ELLIPSE: none
        std::vector<SNum> nums;
    };

    struct SSpec {
        std::vector<SPart> parts;
        bool               off     = false; // "off": explicitly no shape
        bool               hasMods = false;
        CornerMods         mods;
        bool               nodraw = false;
        bool               debug  = false;

        bool               usesInput() const;
    };

    struct SParsed {
        SSpec       spec;
        std::string error; // "" when it parsed
    };

    inline constexpr size_t MAX_SPEC_LENGTH = 4096;
    inline constexpr size_t MAX_PARTS       = 16;

    SParsed                 parseSpec(std::string_view text);

    // the surface's input region, surface-local logical px
    struct SInputRegion {
        bool               infinite = true;
        std::vector<RectI> rects;
    };
    uint64_t regionHash(const SInputRegion& r);

    struct SResolved {
        ShapeGeom   geom;
        bool        none = true; // no shape: the window stays a rectangle
        std::string error;       // why not, when it should have had one
        // `error` is no fault but a wait: an `input` shape whose window has
        // not set an input region yet (every such window's first state,
        // before its first commit with one)
        bool pending = false;
        bool        nodraw = false;
        bool        debug  = false;
    };

    // Resolves against a window w x h (logical px). An empty result, an
    // infinite input region under `input`, or any error gives none: a
    // window is never made invisible by its shape. Curves are cut into
    // segments that stay within `flatness` logical px of them (ShapeGeom.hpp);
    // a shape that would pass MAX_SEGMENTS that way is made coarser until it
    // fits.
    SResolved resolve(const SSpec& spec, double w, double h, const SInputRegion& region, double flatness = FLATNESS);

    // parse + resolve, remembered by (spec, w, h, region): the draw and the
    // hit test ask every frame and every motion. The reference returned is
    // good until the next get() or clear(): copy what must outlive that.
    class CShapeCache {
      public:
        const SResolved& get(const std::string& spec, double w, double h, const SInputRegion& region, double flatness = FLATNESS);
        void             clear();
        size_t           size() const {
            return m_entries.size();
        }

      private:
        struct SEntry {
            std::string spec;
            double      w = 0, h = 0;
            uint64_t    region = 0;
            double      flatness = FLATNESS;
            SResolved   result;
        };
        static constexpr size_t              MAX_ENTRIES = 64;
        std::unordered_map<uint64_t, SEntry> m_entries;
    };
}
