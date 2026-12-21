// hyprland-plugin/shape/ShapeSpec.cpp
#include "ShapeSpec.hpp"

#include <algorithm>
#include <charconv>
#include <cmath>
#include <functional>

namespace CritShape {
    namespace {
        bool space(char c) {
            return c == ' ' || c == '\t' || c == '\n' || c == '\r';
        }

        std::string_view trim(std::string_view s) {
            while (!s.empty() && space(s.front()))
                s.remove_prefix(1);
            while (!s.empty() && space(s.back()))
                s.remove_suffix(1);
            return s;
        }

        std::vector<std::string_view> split(std::string_view s, char sep) {
            std::vector<std::string_view> out;
            size_t                        start = 0;
            for (size_t i = 0; i <= s.size(); ++i)
                if (i == s.size() || s[i] == sep) {
                    out.push_back(trim(s.substr(start, i - start)));
                    start = i + 1;
                }
            return out;
        }

        // a plain non-negative decimal
        bool number(std::string_view s, double& v) {
            if (s.empty() || s.front() == '+' || s.front() == '-')
                return false;
            const auto [ptr, ec] = std::from_chars(s.data(), s.data() + s.size(), v);
            return ec == std::errc{} && ptr == s.data() + s.size() && std::isfinite(v) && v <= 1e6;
        }

        bool num(std::string_view s, SNum& n, std::string& err) {
            s = trim(s);
            const std::string WHOLE{s};
            n = {};
            if (!s.empty() && s.front() == '-') {
                n.fromEnd = true;
                s.remove_prefix(1);
            }
            if (!s.empty() && s.back() == '%') {
                n.pct = true;
                s.remove_suffix(1);
            }
            if (!number(s, n.v)) {
                err = "not a number: \"" + WHOLE + "\"";
                return false;
            }
            return true;
        }

        bool box(std::string_view s, std::vector<SNum>& out, std::string& err) {
            const auto F = split(s, ',');
            if (F.size() != 4) {
                err = "a box is x,y,w,h: \"" + std::string{s} + "\"";
                return false;
            }
            for (const auto& f : F) {
                SNum n;
                if (!num(f, n, err))
                    return false;
                out.push_back(n);
            }
            return true;
        }

        bool startsWith(std::string_view s, std::string_view p) {
            return s.substr(0, p.size()) == p;
        }

        // cut:N or cut:N/M
        bool corner(std::string_view arg, SSpec& spec, CornerMods::eKind kind, std::string& err) {
            if (spec.hasMods) {
                err = "only one of cut: and round:";
                return false;
            }
            const auto SLASH = arg.find('/');
            double     a = 0, b = 0;
            if (!number(arg.substr(0, SLASH), a) || (SLASH != std::string_view::npos && !number(arg.substr(SLASH + 1), b))) {
                err = "cut: and round: take N or N/M (px): \"" + std::string{arg} + "\"";
                return false;
            }
            spec.hasMods      = true;
            spec.mods.kind    = kind;
            spec.mods.convex  = a;
            spec.mods.concave = b;
            return true;
        }

        // the trailing mods of one part peeled off; true if any were there
        bool peelMods(std::string_view& part, SSpec& spec, bool& any, std::string& err) {
            any = false;
            while (true) {
                part           = trim(part);
                const auto SP  = part.find_last_of(" \t");
                const auto TOK = SP == std::string_view::npos ? part : part.substr(SP + 1);
                bool       mod = true;
                if (TOK == "nodraw")
                    spec.nodraw = true;
                else if (TOK == "debug")
                    spec.debug = true;
                else if (startsWith(TOK, "cut:")) {
                    if (!corner(TOK.substr(4), spec, CornerMods::CUT, err))
                        return false;
                } else if (startsWith(TOK, "round:")) {
                    if (!corner(TOK.substr(6), spec, CornerMods::ROUND, err))
                        return false;
                } else
                    mod = false;
                if (!mod)
                    return true;
                any  = true;
                part = SP == std::string_view::npos ? std::string_view{} : part.substr(0, SP);
            }
        }

        double coord(const SNum& n, double total) {
            const double V = n.pct ? n.v * total / 100.0 : n.v;
            return n.fromEnd ? total - V : V;
        }

        // x,y,w,h; a "-" size reaches to that far from the far edge
        BoxD resolveBox(const SNum* n, double w, double h) {
            BoxD b;
            b.x             = coord(n[0], w);
            b.y             = coord(n[1], h);
            const double BW = n[2].pct ? n[2].v * w / 100.0 : n[2].v;
            const double BH = n[3].pct ? n[3].v * h / 100.0 : n[3].v;
            b.w             = n[2].fromEnd ? w - BW - b.x : BW;
            b.h             = n[3].fromEnd ? h - BH - b.y : BH;
            return b;
        }

        // to whole px, clipped to the window: a shape has nothing to say
        // about what lies outside the surface
        RectI snap(const BoxD& b, double w, double h) {
            const double X0 = std::clamp(std::round(b.x), 0.0, std::ceil(w)), Y0 = std::clamp(std::round(b.y), 0.0, std::ceil(h));
            const double X1 = std::clamp(std::round(b.x + b.w), 0.0, std::ceil(w)), Y1 = std::clamp(std::round(b.y + b.h), 0.0, std::ceil(h));
            return {static_cast<int>(X0), static_cast<int>(Y0), static_cast<int>(X1 - X0), static_cast<int>(Y1 - Y0)};
        }

        bool overlaps(const BoxD& a, const BoxD& b) {
            return a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h;
        }

        bool inside(const BoxD& in, const BoxD& out) {
            return in.x >= out.x && in.y >= out.y && in.x + in.w <= out.x + out.w && in.y + in.h <= out.y + out.h;
        }

        BoxD boundsOf(const Contour& c) {
            ShapeGeom g;
            g.contours = {c};
            finish(g);
            return g.bounds;
        }

        void mix(uint64_t& h, uint64_t x) {
            h ^= x + 0x9e3779b97f4a7c15ULL + (h << 6U) + (h >> 2U);
        }
    }

    bool SSpec::usesInput() const {
        return std::ranges::any_of(parts, [](const SPart& p) { return p.type == SPart::INPUT; });
    }

    SParsed parseSpec(std::string_view text) {
        SParsed r;
        auto&   err  = r.error;
        auto&   spec = r.spec;
        text         = trim(text);
        if (text.empty()) {
            err = "empty spec";
            return r;
        }
        if (text.size() > MAX_SPEC_LENGTH) {
            err = "spec longer than " + std::to_string(MAX_SPEC_LENGTH) + " characters";
            return r;
        }

        auto parts = split(text, '|');
        if (parts.size() > MAX_PARTS) {
            err = "more than " + std::to_string(MAX_PARTS) + " parts";
            return r;
        }
        for (size_t i = 0; i < parts.size(); ++i) {
            auto p   = parts[i];
            bool any = false;
            if (!peelMods(p, spec, any, err))
                return r;
            if (any && i + 1 != parts.size()) {
                err = "cut:, round:, nodraw and debug go at the end";
                return r;
            }
            if (p.empty()) {
                err = "an empty part";
                return r;
            }

            SPart part;
            if (p == "off") {
                spec.off = true;
                continue;
            } else if (p == "input")
                part.type = SPart::INPUT;
            else if (p == "rect")
                part.type = SPart::RECT;
            else if (p == "ellipse")
                part.type = SPart::ELLIPSE;
            else if (startsWith(p, "rects:")) {
                part.type = SPart::RECTS;
                for (const auto& b : split(p.substr(6), ';'))
                    if (!box(b, part.nums, err))
                        return r;
                if (part.nums.size() / 4 > MAX_RECTS) {
                    err = "more than " + std::to_string(MAX_RECTS) + " rects";
                    return r;
                }
            } else if (startsWith(p, "hole:")) {
                part.type = SPart::HOLE;
                if (!box(p.substr(5), part.nums, err))
                    return r;
            } else if (startsWith(p, "ellipse:")) {
                part.type = SPart::ELLIPSE;
                if (!box(p.substr(8), part.nums, err))
                    return r;
            } else if (startsWith(p, "poly:")) {
                part.type      = SPart::POLY;
                const auto PTS = split(p.substr(5), ',');
                if (PTS.size() < 3 || PTS.size() > MAX_POINTS) {
                    err = "poly: takes 3 to " + std::to_string(MAX_POINTS) + " points";
                    return r;
                }
                for (const auto& pt : PTS) {
                    const auto SP = pt.find_first_of(" \t");
                    SNum       x, y;
                    if (SP == std::string_view::npos || !num(pt.substr(0, SP), x, err) || !num(pt.substr(SP + 1), y, err)) {
                        if (err.empty())
                            err = "a poly: point is \"x y\": \"" + std::string{pt} + "\"";
                        return r;
                    }
                    part.nums.push_back(x);
                    part.nums.push_back(y);
                }
            } else if (startsWith(p, "cross:")) {
                part.type    = SPart::CROSS;
                const auto F = split(p.substr(6), ',');
                if (F.size() != 2) {
                    err = "cross: takes W,H";
                    return r;
                }
                for (const auto& f : F) {
                    SNum n;
                    if (!num(f, n, err))
                        return r;
                    if (n.fromEnd) {
                        err = "cross: sizes cannot be negative";
                        return r;
                    }
                    part.nums.push_back(n);
                }
            } else {
                err = "unknown part: \"" + std::string{p} + "\"";
                return r;
            }
            spec.parts.push_back(std::move(part));
        }

        if (spec.off && (!spec.parts.empty() || spec.hasMods || spec.nodraw || spec.debug)) {
            err = "off stands alone";
            return r;
        }
        if (!spec.off && std::ranges::all_of(spec.parts, [](const SPart& p) { return p.type == SPart::HOLE; })) {
            err = "only holes: nothing to cut them from";
            return r;
        }
        return r;
    }

    uint64_t regionHash(const SInputRegion& r) {
        uint64_t h = r.infinite ? 1 : 2;
        for (const auto& x : r.rects) {
            mix(h, static_cast<uint32_t>(x.x));
            mix(h, static_cast<uint32_t>(x.y));
            mix(h, static_cast<uint32_t>(x.w));
            mix(h, static_cast<uint32_t>(x.h));
        }
        return h;
    }

    // one try at one flatness; tooMany: it came out past MAX_SEGMENTS
    static SResolved resolveAt(const SSpec& spec, double w, double h, const SInputRegion& region, double flatness, bool& tooMany);

    SResolved resolve(const SSpec& spec, double w, double h, const SInputRegion& region, double flatness) {
        if (!(flatness > 0) || !std::isfinite(flatness))
            flatness = FLATNESS;
        // past the segment limit: the curves coarser, step by step (down to
        // their floor of segments), before the shape is refused
        SResolved r;
        for (int attempt = 0; attempt < 24; ++attempt, flatness *= 2) {
            bool tooMany = false;
            r            = resolveAt(spec, w, h, region, flatness, tooMany);
            if (!tooMany)
                break;
        }
        return r;
    }

    static SResolved resolveAt(const SSpec& spec, double w, double h, const SInputRegion& region, double flatness, bool& tooMany) {
        SResolved r;
        r.nodraw = spec.nodraw;
        r.debug  = spec.debug;
        if (spec.off)
            return r;
        if (!(w > 0 && h > 0) || !std::isfinite(w) || !std::isfinite(h)) {
            r.error = "the window has no size";
            return r;
        }
        if (spec.usesInput() && region.infinite) {
            r.error   = "input: the window sets no input region";
            r.pending = true;
            return r;
        }

        const BoxD           WINDOW{0, 0, w, h};
        std::vector<RectI>   rects, holes;
        std::vector<BoxD>    rectBoxes, holeBoxes;
        std::vector<Contour> curves; // poly and ellipse parts
        for (const auto& p : spec.parts) {
            switch (p.type) {
                case SPart::INPUT:
                    for (const auto& x : region.rects) {
                        // clipped to the surface
                        const int X0 = std::max(x.x, 0), Y0 = std::max(x.y, 0);
                        const int X1 = std::min(x.x + x.w, static_cast<int>(std::ceil(w))), Y1 = std::min(x.y + x.h, static_cast<int>(std::ceil(h)));
                        if (X1 > X0 && Y1 > Y0) {
                            rects.push_back({X0, Y0, X1 - X0, Y1 - Y0});
                            rectBoxes.push_back({double(X0), double(Y0), double(X1 - X0), double(Y1 - Y0)});
                        }
                    }
                    break;
                case SPart::RECT:
                    rects.push_back(snap(WINDOW, w, h));
                    rectBoxes.push_back(WINDOW);
                    break;
                case SPart::RECTS:
                    for (size_t i = 0; i + 3 < p.nums.size(); i += 4) {
                        const BoxD B = resolveBox(&p.nums[i], w, h);
                        rects.push_back(snap(B, w, h));
                        rectBoxes.push_back(B);
                    }
                    break;
                case SPart::HOLE: {
                    const BoxD B = resolveBox(p.nums.data(), w, h);
                    holes.push_back(snap(B, w, h));
                    holeBoxes.push_back(B);
                    break;
                }
                case SPart::CROSS: {
                    const double VW = p.nums[0].pct ? p.nums[0].v * w / 100.0 : p.nums[0].v;
                    const double HH = p.nums[1].pct ? p.nums[1].v * h / 100.0 : p.nums[1].v;
                    const BoxD   V{(w - VW) / 2, 0, VW, h}, H{0, (h - HH) / 2, w, HH};
                    rects.push_back(snap(V, w, h));
                    rects.push_back(snap(H, w, h));
                    rectBoxes.push_back(V);
                    rectBoxes.push_back(H);
                    break;
                }
                case SPart::ELLIPSE: {
                    Contour c;
                    if (!ellipseContour(p.nums.empty() ? WINDOW : resolveBox(p.nums.data(), w, h), c, flatness)) {
                        r.error = "ellipse: an empty box";
                        return r;
                    }
                    curves.push_back(std::move(c));
                    break;
                }
                case SPart::POLY: {
                    std::vector<Vec2> pts;
                    for (size_t i = 0; i + 1 < p.nums.size(); i += 2)
                        pts.push_back({coord(p.nums[i], w), coord(p.nums[i + 1], h)});
                    Contour c;
                    if (!polygonContour(pts, c)) {
                        r.error = "poly: no area";
                        return r;
                    }
                    curves.push_back(std::move(c));
                    break;
                }
            }
        }

        for (const auto& c : curves)
            if (!overlaps(boundsOf(c), WINDOW)) {
                r.error = "poly: or ellipse outside the window";
                return r;
            }

        // even-odd: a poly or an ellipse overlapping anything else would cut
        // a hole there instead of joining it, so that is refused
        std::vector<BoxD> curveBoxes;
        for (const auto& c : curves)
            curveBoxes.push_back(boundsOf(c));
        for (size_t i = 0; i < curveBoxes.size(); ++i) {
            for (size_t j = i + 1; j < curveBoxes.size(); ++j)
                if (overlaps(curveBoxes[i], curveBoxes[j])) {
                    r.error = "poly: and ellipse parts may not overlap each other";
                    return r;
                }
            for (const auto& b : rectBoxes)
                if (overlaps(curveBoxes[i], b)) {
                    r.error = "poly: and ellipse parts may not overlap rect parts";
                    return r;
                }
            if (!rects.empty())
                for (const auto& b : holeBoxes)
                    if (overlaps(curveBoxes[i], b)) {
                        r.error = "hole: only cuts rect parts when there are any";
                        return r;
                    }
        }

        ShapeGeom g;
        g.contours = rectsToContours(rects, holes);
        if (rects.empty())
            // no rects: holes are cut from the curves by even-odd, so each
            // must sit inside one of them
            for (size_t i = 0; i < holeBoxes.size(); ++i) {
                if (!std::ranges::any_of(curveBoxes, [&](const BoxD& c) { return inside(holeBoxes[i], c); })) {
                    r.error = "hole: outside every part";
                    return r;
                }
                const auto& H = holes[i];
                if (H.w > 0 && H.h > 0) {
                    Contour c;
                    c.v = {{double(H.x), double(H.y)}, {double(H.x), double(H.y + H.h)}, {double(H.x + H.w), double(H.y + H.h)}, {double(H.x + H.w), double(H.y)}};
                    g.contours.push_back(std::move(c));
                }
            }
        for (auto& c : curves)
            g.contours.push_back(std::move(c));

        if (spec.hasMods)
            applyCorners(g.contours, spec.mods, flatness);
        finish(g);
        tooMany = g.segments() > MAX_SEGMENTS;

        if (g.empty()) {
            r.error = "the shape is empty";
            return r;
        }
        if (auto e = validate(g); !e.empty()) {
            r.error = e;
            return r;
        }
        r.geom = std::move(g);
        r.none = false;
        return r;
    }

    const SResolved& CShapeCache::get(const std::string& spec, double w, double h, const SInputRegion& region, double flatness) {
        const uint64_t RH  = regionHash(region);
        uint64_t       key = std::hash<std::string>{}(spec);
        mix(key, std::hash<double>{}(w));
        mix(key, std::hash<double>{}(h));
        mix(key, RH);
        mix(key, std::hash<double>{}(flatness));
        if (auto it = m_entries.find(key);
            it != m_entries.end() && it->second.spec == spec && it->second.w == w && it->second.h == h && it->second.region == RH && it->second.flatness == flatness)
            return it->second.result;

        if (m_entries.size() >= MAX_ENTRIES)
            m_entries.clear();
        SEntry     e{.spec = spec, .w = w, .h = h, .region = RH, .flatness = flatness, .result = {}};
        const auto PARSED = parseSpec(spec);
        if (!PARSED.error.empty())
            e.result.error = PARSED.error;
        else
            e.result = resolve(PARSED.spec, w, h, region, flatness);
        auto& slot = m_entries[key];
        slot       = std::move(e);
        return slot.result;
    }

    void CShapeCache::clear() {
        m_entries.clear();
    }
}
