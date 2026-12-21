// hyprland-plugin/shape/HitLogic.hpp
// The decision inside the windowAtInternal hook (plugin:crit_shape:input),
// with Hyprland kept out: the window type, the original function and the
// lookups are template parameters, so tests/hit_logic_test.cpp drives it
// with fakes and ShapeInput.cpp with the real thing.
#pragma once

#include "ShapeGeom.hpp"

#include <algorithm>

namespace CritShape {
    // what the hook needs to know about the window Hyprland found
    struct SHitShape {
        const ShapeGeom* shape = nullptr; // null or empty: not shaped, keep it
        // the box Hyprland itself hit-tested: geometricBox(GEOMETRIC_CURRENT),
        // global logical px (Window.cpp getWindowBoxUnified)
        Vec2 boxPos;
        // where that box sits inside the shape's own frame (0,0 for the
        // plugin: Hyprland 0.57.2 draws and hit-tests a window's main
        // surface from its box's top left)
        Vec2 surfaceOffset;
        // shape px per box px: 1 unless the box is being animated to
        // another size, when the shape stays at the size the client last
        // committed and is stretched to the box, as the surface is
        Vec2 scale{1, 1};
        // Hyprland's BORDER_GRAB_AREA for this window: resize_on_border ?
        // border_size + extend_border_grab_area : 0 (ViewHitTester.cpp:42-48)
        double grab = 0;
    };

    // the point, in the shape's own coordinates
    inline Vec2 hitLocal(const SHitShape& s, const Vec2& pos) {
        return {(pos.x - s.boxPos.x) * s.scale.x + s.surfaceOffset.x, (pos.y - s.boxPos.y) * s.scale.y + s.surfaceOffset.y};
    }

    // whether the window keeps the point: inside its shape, or within the
    // border grab area of its outline (resizing still starts there)
    inline bool keepsPoint(const SHitShape& s, const Vec2& pos) {
        if (!s.shape || s.shape->empty())
            return true;
        const Vec2 L = hitLocal(s, pos);
        if (contains(*s.shape, L))
            return true;
        return s.grab > 0 && distanceOutside(*s.shape, L) <= s.grab * std::max(s.scale.x, s.scale.y);
    }

    // The hook's body.
    //   orig(ignore) -> TWindow : the original windowAtInternal with the
    //                             caller's pos, flags and workspace
    //   shapeOf(w)   -> SHitShape : shape == null when w is not eligible
    //   popupAt(w)   -> bool      : w has a popup under the point
    //   depth                     : the caller's thread_local nesting count
    // A caller that already passes an ignoreWindow (a drag, a move) gets
    // Hyprland's answer untouched: re-asking would have to drop its window
    // or ours, and dropping its one breaks the drag. Only one level: the
    // window under an empty corner is not asked about its own shape.
    template <typename TWindow, typename FOrig, typename FShape, typename FPopup>
    TWindow passThrough(const Vec2& pos, const TWindow& ignore, FOrig&& orig, FShape&& shapeOf, FPopup&& popupAt, int& depth) {
        TWindow r = orig(ignore);
        if (depth > 0 || static_cast<bool>(ignore) || !static_cast<bool>(r))
            return r;
        const SHitShape S = shapeOf(r);
        if (keepsPoint(S, pos) || popupAt(r))
            return r;

        struct SDepth {
            int& d;
            explicit SDepth(int& d_) : d(d_) {
                ++d;
            }
            ~SDepth() {
                --d;
            }
            SDepth(const SDepth&)            = delete;
            SDepth& operator=(const SDepth&) = delete;
        } guard{depth};
        return orig(r);
    }
}
