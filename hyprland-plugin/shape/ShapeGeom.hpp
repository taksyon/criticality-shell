// hyprland-plugin/shape/ShapeGeom.hpp
// The geometry of a window shape (plugin:crit_shape:*): outlines built from
// rect unions, polygons and ellipses, cut or rounded corners, and the queries
// the border and the hit test need. Plain C++ with no Hyprland header, so
// tests/shape_geom_test.cpp runs it on its own. Coordinates are window-local
// logical px, origin at the surface's top left, y down. README.md has the
// shape language; ShapeSpec.hpp parses it.
#pragma once

#include <cstddef>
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
    inline constexpr size_t MAX_SEGMENTS = 512;
    inline constexpr size_t MAX_POINTS   = 64; // of one poly:

    // Curves (an ellipse, a round: corner) are straight segments, as many
    // as keep them within `flatness` px of the true curve: the plugin asks
    // for a quarter of a device px (0.25 / the monitor's scale), so a curve
    // is a curve at any size a screen can hold. The counts are capped; past
    // MAX_SEGMENTS in all, ShapeSpec's resolve() tries again coarser.
    inline constexpr double FLATNESS         = 0.25;
    inline constexpr int    ELLIPSE_MIN_SEGS = 16;
    inline constexpr int    ELLIPSE_MAX_SEGS = 256;
    inline constexpr int    CORNER_MAX_STEPS = 64; // of one round: corner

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

    // how many segments an ellipse of these radii takes to stay within
    // `flatness` of the curve: a multiple of 4 (so its four extremes are
    // vertices), ELLIPSE_MIN_SEGS..ELLIPSE_MAX_SEGS
    int ellipseSegments(double rx, double ry, double flatness = FLATNESS);

    // how many segments an arc of radius `r` turning by `angle` (radians)
    // takes: 2..CORNER_MAX_STEPS
    int arcSteps(double r, double angle, double flatness = FLATNESS);

    // ellipseSegments() segments inscribed in `box`; false for an empty box
    bool ellipseContour(const BoxD& box, Contour& out, double flatness = FLATNESS);

    // the same contour walked the other way (a hole for even-odd)
    Contour reversed(const Contour& c);

    // Cuts or rounds every corner: convex ones by mods.convex, concave ones
    // by mods.concave. A cut takes that many px of each edge from the
    // corner. A rounded corner is an arc of that radius touching both
    // edges, whatever the corner's angle: it leaves them at
    // radius * tan(turn / 2) from the corner (the radius itself at a right
    // angle, more at a sharper corner). Either way a corner takes at most
    // half of both edges next to it, so neighbouring corners never cross;
    // a rounded corner without that much room gets the largest radius that
    // fits. Nearly straight corners are left alone, a corner turning back
    // by more than 170 degrees is cut across. Rounded ones take arcSteps()
    // segments each.
    void applyCorners(std::vector<Contour>& contours, const CornerMods& mods, double flatness = FLATNESS);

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

    // What the outline's program has to be run over, as triangles: x, y
    // pairs, three a triangle, in px of the target the segments are drawn
    // into. `segs` are packSegments()'s (the first `n` of them), `origin`
    // is where their 0,0 lies in the target. The triangles overlap; the
    // program's answer for a px does not depend on which one it came from.
    //
    // outlineCover(): a quad round every segment, `reach` px to every side
    // of it: every point within `reach` of the outline (a border, the debug
    // line).
    std::vector<float> outlineCover(const std::vector<float>& segs, size_t n, const Vec2& origin, double reach);

    // shadowCover(): everything the shadow of the shape moved by `offset`
    // can colour outside the shape itself: all of the moved shape that the
    // shape does not hide, and `reach` px round the moved outline (the
    // border's width, the falloff and a margin). Three sets of quads:
    // round every segment of the moved outline as outlineCover(); over what
    // every segment passes on its way from the outline to the moved one
    // (a point of the moved shape outside the shape is on such a path: go
    // back from it against the offset and the shape's edge is crossed
    // before the offset is used up), a px wider all round so neighbouring
    // ones overlap; and 2 px round the outline where it stands, for the
    // antialiased px on the shape's own edge. With no offset the first set
    // is all of it. Drawn px outside all of that would come out clear.
    std::vector<float> shadowCover(const std::vector<float>& segs, size_t n, const Vec2& origin, const Vec2& offset, double reach);

    // a copy moved by d (for global coords in get())
    ShapeGeom translated(const ShapeGeom& g, const Vec2& d);

    // Where a monitor puts the shape's frame on its pixel grid.
    struct SDeviceFrame {
        double scale = 1; // device px per logical px
        Vec2   pos;       // the frame's top left, monitor-local logical px
        Vec2   size;      // the frame: the window size the shape was resolved at
    };

    // One edge at `u` logical px from the frame's origin, in device px from
    // the frame's device origin round(pos * scale): the whole device px
    // Hyprland's own boxes land on (CBox::scale then CBox::round, as
    // CHyprBorderDecoration and the surface's box do: the far edge is the
    // origin plus round(x * scale + w * scale - round(x * scale))).
    double snapEdge(double pos, double u, double scale);

    // The outline in device px, measured from the frame's device origin.
    // Every axis-aligned edge of it, and the frame's own four edges, sit on
    // the whole device px snapEdge() gives, so at a fractional scale a
    // straight edge is as crisp as Hyprland's border and exactly where that
    // would be; what lies between two such edges (a cut, a curve) is
    // stretched evenly between them, by half a px at most. hash and bounds
    // are of the device outline.
    ShapeGeom toDevice(const ShapeGeom& g, const SDeviceFrame& f);
}
