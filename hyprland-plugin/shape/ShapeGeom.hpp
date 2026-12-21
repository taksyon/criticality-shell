// hyprland-plugin/shape/ShapeGeom.hpp
// The geometry of a window shape (plugin:crit_shape:*): outlines built from
// rect unions, polygons and ellipses, cut or rounded corners, and the queries
// the border and the hit test need. Plain C++ with no Hyprland header, so
// tests/shape_geom_test.cpp runs it on its own. Coordinates are window-local
// logical px, origin at the surface's top left, y down. README.md has the
// shape language; ShapeSpec.hpp parses it.
#pragma once

#include <cstdint>
#include <string>
#include <vector>

namespace CritShape {
    struct Vec2 {
        double x = 0, y = 0;
    };

    struct RectI {
        int x = 0, y = 0, w = 0, h = 0;
    };

    struct BoxD {
        double x = 0, y = 0, w = 0, h = 0;
    };

    // closed, straight segments; the last vertex joins the first. Every
    // contour keeps the filled side on its right (y down), so outer outlines
    // have positive area and holes negative.
    struct Contour {
        std::vector<Vec2> v;
    };

    struct ShapeGeom {
        std::vector<Contour> contours;
        BoxD                 bounds;
        uint64_t             hash = 0;

        bool                 empty() const {
            return contours.empty();
        }
        size_t segments() const;
    };

    struct CornerMods {
        double convex = 0, concave = 0;
        enum eKind : uint8_t {
            CUT,
            ROUND
        } kind = CUT;
    };

    // limits: past them a shape is refused (an error, so the window stays a
    // rectangle) rather than drawn slowly
    inline constexpr size_t MAX_RECTS    = 32; // a union of more becomes its bounding box
    inline constexpr size_t MAX_CONTOURS = 8;
    inline constexpr size_t MAX_SEGMENTS = 256;
    inline constexpr size_t MAX_POINTS   = 64; // of one poly:
    inline constexpr int    ELLIPSE_SEGS = 32;

    // The outline of the union of `rects` minus the union of `holes`, as
    // contours with collinear runs merged. Rects of zero or negative size
    // are skipped. Rects that touch only at a corner come out as separate
    // contours, so even-odd stays right where they meet. More than MAX_RECTS
    // rects: the bounding box of them all (holes then ignored).
    std::vector<Contour> rectsToContours(const std::vector<RectI>& rects, const std::vector<RectI>& holes = {});

    // a polygon as given (closed implicitly), turned so its filled side is
    // on the right; false when it has fewer than 3 distinct points, a
    // non-finite coordinate, or no area
    bool polygonContour(const std::vector<Vec2>& pts, Contour& out);

    // ELLIPSE_SEGS segments inscribed in `box`; false for an empty box
    bool ellipseContour(const BoxD& box, Contour& out);

    // the same contour walked the other way (a hole for even-odd)
    Contour reversed(const Contour& c);

    // Cuts or rounds every corner: convex ones by mods.convex, concave ones
    // by mods.concave (px along each edge from the corner). Each corner's
    // amount is clamped to half of both edges next to it, so neighbouring
    // corners never cross. Nearly straight corners are left alone.
    void applyCorners(std::vector<Contour>& contours, const CornerMods& mods);

    // signed area of one contour (positive: filled side on the right, y down)
    double area(const Contour& c);

    // fills in bounds and hash
    void finish(ShapeGeom& g);

    // "" when the shape is usable; otherwise why not (non-finite, too many
    // contours or segments, degenerate)
    std::string validate(const ShapeGeom& g);

    // even-odd over every contour
    bool contains(const ShapeGeom& g, const Vec2& p);

    // distance to the nearest outline segment: negative inside, positive
    // outside (the CPU twin of the outline shader)
    double signedDistance(const ShapeGeom& g, const Vec2& p);

    // max(0, signedDistance): how far outside the shape a point is
    double distanceOutside(const ShapeGeom& g, const Vec2& p);

    // x0, y0, x1, y1 per segment, every contour in order: the segment
    // texture's texels
    std::vector<float> packSegments(const ShapeGeom& g);

    // a copy moved by d (for global coords in get())
    ShapeGeom translated(const ShapeGeom& g, const Vec2& d);
}
