// modules/osk/Swipe.js
.pragma library

// Swipe typing: which word a finger's path over the letter keys spells.
//
// A word's template is the line through its letters' key centres (a letter
// twice running counts once: a finger doesn't move for it). The path and
// each template are cut into the same number of evenly spaced points, and a
// word scores by how far apart they run, the ends counted double (a swipe
// starts and stops on its letters but cuts the corners between), plus how
// common the word is. Only words that start and end near where the path
// does are looked at, which is what keeps it fast: a few hundred out of
// tens of thousands.
//
// All distances are in key widths (the caller divides by a key's pitch).

var N = 40;                 // points a path is cut into
var SIGMA = 0.42;           // key widths: how far off a good swipe runs
var END_REACH = 1.45;       // how far from an end's letter a path may start/stop
var FREQ = 1.15;            // weight of a word's Zipf frequency
var buckets = ({});         // "ab" -> [entry], by first and last letter
var count = 0;
// word -> template, for the centres below (no prototype: "constructor"
// is a word)
var templates = Object.create(null);
var templatesFor = "";

// "word zipf" lines (the frequency optional), commonest first
function load(text) {
    buckets = ({});
    templates = Object.create(null);
    count = 0;
    var lines = text.split("\n");
    for (var i = 0; i < lines.length; i++) {
        var l = lines[i].trim();
        if (!l || l.charAt(0) === "#")
            continue;
        var sp = l.indexOf(" ");
        var w = (sp < 0 ? l : l.slice(0, sp)).toLowerCase();
        var f = sp < 0 ? NaN : parseFloat(l.slice(sp + 1));
        // unranked lists: by place in the file
        if (isNaN(f))
            f = Math.max(1, 6 - Math.log(i + 1) / Math.LN10);
        var letters = "";
        var prev = "";
        for (var j = 0; j < w.length; j++) {
            var c = w.charAt(j);
            if (c < "a" || c > "z")
                continue;
            if (c !== prev)
                letters += c;
            prev = c;
        }
        // one key: a tap, not a swipe
        if (letters.length < 2)
            continue;
        var key = letters.charAt(0) + letters.charAt(letters.length - 1);
        (buckets[key] || (buckets[key] = [])).push({
            w: w,
            f: f,
            l: letters
        });
        count++;
    }
    return count;
}

function ready() {
    return count > 0;
}

function pathLength(p) {
    var d = 0;
    for (var i = 1; i < p.length; i++)
        d += Math.hypot(p[i][0] - p[i - 1][0], p[i][1] - p[i - 1][1]);
    return d;
}

// n points evenly spaced along the polyline, as a flat [x0, y0, x1, y1, …]
function resample(p, n) {
    var out = new Array(n * 2);
    var total = pathLength(p);
    if (total <= 0 || p.length < 2) {
        for (var k = 0; k < n; k++) {
            out[k * 2] = p[0][0];
            out[k * 2 + 1] = p[0][1];
        }
        return out;
    }
    var step = total / (n - 1);
    var seg = 0, walked = 0, at = 0;
    var segLen = Math.hypot(p[1][0] - p[0][0], p[1][1] - p[0][1]);
    for (var i = 0; i < n; i++) {
        var want = i * step;
        while (seg < p.length - 2 && walked + segLen < want) {
            walked += segLen;
            seg++;
            segLen = Math.hypot(p[seg + 1][0] - p[seg][0], p[seg + 1][1] - p[seg][1]);
        }
        at = segLen > 0 ? Math.min(1, (want - walked) / segLen) : 0;
        out[i * 2] = p[seg][0] + (p[seg + 1][0] - p[seg][0]) * at;
        out[i * 2 + 1] = p[seg][1] + (p[seg + 1][1] - p[seg][1]) * at;
    }
    return out;
}

function template(entry, centres) {
    var t = templates[entry.w];
    if (t)
        return t;
    var pts = [];
    for (var i = 0; i < entry.l.length; i++) {
        var c = centres[entry.l.charAt(i)];
        if (!c)
            return null;
        pts.push(c);
    }
    t = {
        len: pathLength(pts),
        pts: resample(pts, N)
    };
    templates[entry.w] = t;
    return t;
}

// path: [[x, y], …] and centres: { a: [x, y], … }, both in key widths.
// Returns up to `max` of [{ word, score }], best first.
function decode(path, centres, max) {
    if (!ready() || path.length < 2)
        return [];
    // templates are kept per layout
    var sig = "";
    for (var k in centres)
        sig += k + Math.round(centres[k][0] * 20) + "," + Math.round(centres[k][1] * 20) + ";";
    if (sig !== templatesFor) {
        templates = Object.create(null);
        templatesFor = sig;
    }
    var len = pathLength(path);
    var p = resample(path, N);
    var first = path[0], last = path[path.length - 1];
    var starts = [], ends = [];
    for (var c in centres) {
        var ds = Math.hypot(centres[c][0] - first[0], centres[c][1] - first[1]);
        var de = Math.hypot(centres[c][0] - last[0], centres[c][1] - last[1]);
        if (ds <= END_REACH)
            starts.push(c);
        if (de <= END_REACH)
            ends.push(c);
    }
    var found = [];
    var inv = 1 / (2 * SIGMA * SIGMA);
    for (var a = 0; a < starts.length; a++) {
        for (var b = 0; b < ends.length; b++) {
            var list = buckets[starts[a] + ends[b]];
            if (!list)
                continue;
            for (var i = 0; i < list.length; i++) {
                var e = list[i];
                var t = template(e, centres);
                if (!t)
                    continue;
                // a swipe cuts corners (shorter than the template) and
                // wobbles (longer), within reason
                if (len < t.len * 0.55 - 0.8 || len > t.len * 1.35 + 1.5)
                    continue;
                var q = t.pts;
                var sum = 0;
                for (var j = 0; j < N * 2; j += 2) {
                    var dx = p[j] - q[j], dy = p[j + 1] - q[j + 1];
                    sum += dx * dx + dy * dy;
                }
                var ex = p[0] - q[0], ey = p[1] - q[1];
                var fx = p[N * 2 - 2] - q[N * 2 - 2], fy = p[N * 2 - 1] - q[N * 2 - 1];
                var d2 = (sum + ex * ex + ey * ey + fx * fx + fy * fy) / (N + 2);
                found.push({
                    word: e.w,
                    score: -d2 * inv * 6 + e.f * FREQ
                });
            }
        }
    }
    found.sort(function (x, y) {
        return y.score - x.score;
    });
    return found.slice(0, max || 4);
}
