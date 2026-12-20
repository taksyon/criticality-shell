// modules/grapher/Editor.js
.pragma library

// A line of mathematics as it is typed: kept as it is written on paper,
// not as a string. A row is a list of nodes:
//   {t: "c", c: "x"}                 a character
//   {t: "frac", num: [], den: []}    a fraction
//   {t: "sup", a: []}, {t: "sub"}    a power, a subscript (of what is before)
//   {t: "sqrt", a: []}               a root
//   {t: "big", op: "Σ", lo: [], hi: []}   a sum, a product (Π), an integral (∫)
// and the cursor is a place in one of the rows: {row, i}.
//
// Typing builds it: / puts what is before it over a new denominator, ^
// opens a power, sqrt a root, sum, prod and int their signs; brackets come
// in pairs; pi, theta and the rest turn to their letters. Tab (or Right at
// the end) steps out of where the cursor is.
//
//   create(names) / load / dump     a state: {root, cur, anchor}
//   key(st, ch), backspace, del, left, right, up, down, tab, home, end
//   typeText(st, text)              a string, as if typed
//   toExpr(row)                     the line written out flat for Maths.js
//   measure, place, draw, cursor, hit    on a Canvas

var OPEN = { "(": ")", "[": "]", "{": "}" };
var CLOSE = { ")": "(", "]": "[", "}": "{" };
var GREEK = { alpha: "α", beta: "β", gamma: "γ", delta: "δ", theta: "θ", lambda: "λ", sigma: "σ", rho: "ρ", phi: "φ", omega: "ω", tau: "τ", pi: "π", infinity: "∞", infty: "∞" };
var BIG = { sum: "Σ", prod: "Π", int: "∫" };
// what a fraction's top stops at, going back
var BREAK = "+-=<>≤≥,·:;";

function ch(c) {
    return { t: "c", c: c };
}
function slots(n) {
    return n.t === "c" ? [] : n.t === "frac" ? ["num", "den"] : n.t === "big" ? ["lo", "hi"] : ["a"];
}
function isChar(n, c) {
    return !!n && n.t === "c" && (c === undefined || n.c === c);
}
function isLatin(n) {
    return !!n && n.t === "c" && /^[A-Za-z]$/.test(n.c);
}

function create(names) {
    var root = [];
    return { root: root, cur: { row: root, i: 0 }, anchor: -1, names: names || {} };
}
function load(st, json) {
    var root = [];
    try {
        var got = JSON.parse(json);
        if (Array.isArray(got))
            root = got;
    } catch (e) {}
    st.root = root;
    st.cur = { row: root, i: root.length };
    st.anchor = -1;
}
function dump(st) {
    return JSON.stringify(st.root, function (k, v) { return k.charAt(0) === "_" ? undefined : v; });
}

// where a row hangs: {row: the row it is in, i, node, slot, slots}
function parentOf(row, target) {
    for (var i = 0; i < row.length; i++) {
        var n = row[i], ss = slots(n);
        for (var k = 0; k < ss.length; k++) {
            var r = n[ss[k]];
            if (r === target)
                return { row: row, i: i, node: n, slot: k, slots: ss };
            var f = parentOf(r, target);
            if (f)
                return f;
        }
    }
    return null;
}

// ---- written out ----------------------------------------------------------

function chars(row) {
    var s = "";
    for (var i = 0; i < row.length; i++)
        s += row[i].t === "c" ? row[i].c : "?";
    return s;
}
// flat, for Maths.js to read
function toExpr(row) {
    var s = "";
    for (var i = 0; i < row.length; i++) {
        var n = row[i];
        switch (n.t) {
        case "c":
            s += n.c;
            break;
        case "frac":
            // d over dx is "the slope of what follows, against x"
            var top = chars(n.num), under = chars(n.den);
            if (top === "d" && /^d[A-Za-zα-ω]$/.test(under))
                s += "∂" + under.charAt(1);
            else
                s += "((" + toExpr(n.num) + ")/(" + toExpr(n.den) + "))";
            break;
        case "sup":
            s += "^(" + toExpr(n.a) + ")";
            break;
        case "sub":
            s += "_{" + chars(n.a) + "}";
            break;
        case "sqrt":
            s += "√(" + toExpr(n.a) + ")";
            break;
        case "big":
            s += n.op + "(" + toExpr(n.lo) + ";" + toExpr(n.hi) + ")";
            break;
        }
    }
    return s;
}
// as it would be typed, for the clipboard
function toText(row) {
    var s = "";
    for (var i = 0; i < row.length; i++) {
        var n = row[i];
        switch (n.t) {
        case "c":
            s += n.c;
            break;
        case "frac":
            s += "(" + toText(n.num) + ")/(" + toText(n.den) + ")";
            break;
        case "sup":
            s += "^(" + toText(n.a) + ")";
            break;
        case "sub":
            s += "_{" + toText(n.a) + "}";
            break;
        case "sqrt":
            s += "sqrt(" + toText(n.a) + ")";
            break;
        case "big":
            s += (n.op === "Σ" ? "sum" : n.op === "Π" ? "prod" : "int") + "(" + toText(n.lo) + "," + toText(n.hi) + ")";
            break;
        }
    }
    return s;
}

// ---- moving ---------------------------------------------------------------

function selection(st) {
    if (st.anchor < 0 || st.anchor === st.cur.i)
        return null;
    return { from: Math.min(st.anchor, st.cur.i), to: Math.max(st.anchor, st.cur.i) };
}
function right(st) {
    var c = st.cur;
    st.anchor = -1;
    if (c.i < c.row.length) {
        var n = c.row[c.i], ss = slots(n);
        if (ss.length)
            st.cur = { row: n[ss[0]], i: 0 };
        else
            c.i++;
        return true;
    }
    return tab(st, false);
}
function left(st) {
    var c = st.cur;
    st.anchor = -1;
    if (c.i > 0) {
        var n = c.row[c.i - 1], ss = slots(n);
        if (ss.length) {
            var r = n[ss[ss.length - 1]];
            st.cur = { row: r, i: r.length };
        } else {
            c.i--;
        }
        return true;
    }
    return tab(st, true);
}
// out of where the cursor is: to the next part of the thing (the bottom of
// a fraction after its top), or past it
function tab(st, back) {
    var p = parentOf(st.root, st.cur.row);
    st.anchor = -1;
    if (!p)
        return false;
    if (!back) {
        if (p.slot < p.slots.length - 1)
            st.cur = { row: p.node[p.slots[p.slot + 1]], i: 0 };
        else
            st.cur = { row: p.row, i: p.i + 1 };
    } else {
        if (p.slot > 0) {
            var r = p.node[p.slots[p.slot - 1]];
            st.cur = { row: r, i: r.length };
        } else {
            st.cur = { row: p.row, i: p.i };
        }
    }
    return true;
}
// between the top and bottom of a fraction, the ends of a sum; false when
// there is nowhere to go (the next line, then)
function vertical(st, up) {
    var row = st.cur.row, p;
    st.anchor = -1;
    while ((p = parentOf(st.root, row))) {
        if (p.node.t === "frac" && p.slot === (up ? 1 : 0)) {
            var to = up ? p.node.num : p.node.den;
            st.cur = { row: to, i: to.length };
            return true;
        }
        if (p.node.t === "big" && p.slot === (up ? 0 : 1)) {
            var end = up ? p.node.hi : p.node.lo;
            st.cur = { row: end, i: end.length };
            return true;
        }
        row = p.row;
    }
    return false;
}
function home(st) {
    st.anchor = -1;
    if (st.cur.i === 0)
        st.cur = { row: st.root, i: 0 };
    else
        st.cur.i = 0;
}
function end(st) {
    st.anchor = -1;
    if (st.cur.i === st.cur.row.length)
        st.cur = { row: st.root, i: st.root.length };
    else
        st.cur.i = st.cur.row.length;
}
// Shift and an arrow: a stretch of the row the cursor is in
function select(st, by) {
    if (st.anchor < 0)
        st.anchor = st.cur.i;
    st.cur.i = Math.max(0, Math.min(st.cur.row.length, st.cur.i + by));
}
function selectAll(st) {
    st.cur = { row: st.root, i: st.root.length };
    st.anchor = 0;
}
function selectedText(st) {
    var s = selection(st);
    return s ? toText(st.cur.row.slice(s.from, s.to)) : "";
}
function removeSelection(st) {
    var s = selection(st);
    st.anchor = -1;
    if (!s)
        return false;
    st.cur.row.splice(s.from, s.to - s.from);
    st.cur.i = s.from;
    return true;
}

// ---- typing ---------------------------------------------------------------

function put(st, node) {
    st.cur.row.splice(st.cur.i, 0, node);
    st.cur.i++;
}
// the run of plain letters before the cursor, cut into names: the longest
// function or word at each place, else a letter
function words(st) {
    var row = st.cur.row, k = st.cur.i;
    while (k > 0 && isLatin(row[k - 1]))
        k--;
    var run = "";
    for (var j = k; j < st.cur.i; j++)
        run += row[j].c;
    var out = [], at = 0;
    while (at < run.length) {
        var best = run.charAt(at), all = [st.names, GREEK, BIG, { sqrt: 1 }];
        for (var a = 0; a < all.length; a++)
            for (var w in all[a])
                if (w.length > best.length && run.substr(at, w.length) === w)
                    best = w;
        out.push({ s: best, at: k + at });
        at += best.length;
    }
    return out;
}
// pi to π, sqrt to a root, sum to a Σ: when the word just finished is one
function autoWord(st) {
    var ws = words(st);
    if (ws.length === 0)
        return;
    var w = ws[ws.length - 1], row = st.cur.row;
    if (w.s.length < 2 || (!GREEK[w.s] && !BIG[w.s] && w.s !== "sqrt"))
        return;
    row.splice(w.at, w.s.length);
    st.cur.i = w.at;
    if (GREEK[w.s]) {
        put(st, ch(GREEK[w.s]));
    } else if (w.s === "sqrt") {
        var root = { t: "sqrt", a: [] };
        put(st, root);
        st.cur = { row: root.a, i: 0 };
    } else {
        var big = { t: "big", op: BIG[w.s], lo: BIG[w.s] === "∫" ? [] : [ch("n"), ch("=")], hi: [] };
        put(st, big);
        st.cur = { row: big.lo, i: big.lo.length };
    }
}
// / : what is before it becomes the top
function fraction(st) {
    var row = st.cur.row, sel = selection(st), from, to = st.cur.i;
    if (sel) {
        from = sel.from;
        to = sel.to;
        st.anchor = -1;
    } else {
        var depth = 0;
        from = to;
        while (from > 0) {
            var n = row[from - 1];
            if (n.t === "big")
                break;
            if (n.t === "c") {
                if (CLOSE[n.c]) {
                    depth++;
                } else if (OPEN[n.c]) {
                    if (depth === 0)
                        break;
                    depth--;
                } else if (n.c === "|" && depth === 0) {
                    // |x| whole, if it is closed; else it is where we stop
                    var bar = from - 2;
                    while (bar >= 0 && !isChar(row[bar], "|"))
                        bar--;
                    if (bar < 0 || from !== to)
                        break;
                    from = bar + 1;
                } else if (depth === 0 && BREAK.indexOf(n.c) >= 0) {
                    break;
                }
            }
            from--;
        }
    }
    var top = row.splice(from, to - from);
    // (a + b)/ : the brackets were only to say what goes on top
    if (top.length >= 2 && isChar(top[0], "(") && isChar(top[top.length - 1], ")")) {
        var d = 0, whole = true;
        for (var k = 0; k < top.length - 1; k++) {
            if (isChar(top[k], "("))
                d++;
            else if (isChar(top[k], ")"))
                d--;
            if (d === 0) {
                whole = false;
                break;
            }
        }
        if (whole)
            top = top.slice(1, top.length - 1);
    }
    var f = { t: "frac", num: top, den: [] };
    row.splice(from, 0, f);
    st.cur = top.length ? { row: f.den, i: 0 } : { row: f.num, i: 0 };
}
// one key. Returns false for a key that does nothing here.
function key(st, c) {
    var row, next, prev;
    if (c === " ")
        return false;
    if (c === "/") {
        fraction(st);
        return true;
    }
    var sel = selection(st), held = null;
    if (sel && (OPEN[c] || c === "|")) {
        // a bracket about what is picked out
        held = st.cur.row.splice(sel.from, sel.to - sel.from);
        st.cur.i = sel.from;
        st.anchor = -1;
        put(st, ch(c));
        for (var h = 0; h < held.length; h++)
            put(st, held[h]);
        put(st, ch(OPEN[c] || "|"));
        return true;
    }
    removeSelection(st);
    row = st.cur.row;
    next = row[st.cur.i];
    prev = row[st.cur.i - 1];
    if (c === "^" || c === "_") {
        var s = { t: c === "^" ? "sup" : "sub", a: [] };
        put(st, s);
        st.cur = { row: s.a, i: 0 };
        return true;
    }
    if (c === "√") {
        var r = { t: "sqrt", a: [] };
        put(st, r);
        st.cur = { row: r.a, i: 0 };
        return true;
    }
    if (OPEN[c]) {
        put(st, ch(c));
        put(st, ch(OPEN[c]));
        st.cur.i--;
        return true;
    }
    if (CLOSE[c]) {
        // over the one that came with its opener
        if (isChar(next, c))
            st.cur.i++;
        else
            put(st, ch(c));
        return true;
    }
    if (c === "|") {
        if (isChar(next, "|")) {
            st.cur.i++;
        } else {
            put(st, ch("|"));
            put(st, ch("|"));
            st.cur.i--;
        }
        return true;
    }
    if (c === "=" && (isChar(prev, "<") || isChar(prev, ">"))) {
        prev.c = prev.c === "<" ? "≤" : "≥";
        return true;
    }
    if (c === "*" || c === "×")
        c = "·";
    if (c === "−")
        c = "-";
    if (c === "÷") {
        fraction(st);
        return true;
    }
    put(st, ch(c));
    if (/^[A-Za-z]$/.test(c))
        autoWord(st);
    return true;
}
// "empty" when there was nothing left to rub out (the line can go)
function backspace(st) {
    if (removeSelection(st))
        return true;
    var c = st.cur, row = c.row;
    if (c.i > 0) {
        var n = row[c.i - 1], ss = slots(n);
        if (ss.length === 0) {
            // a bracket and the one it brought, together
            if (n.t === "c" && (OPEN[n.c] || n.c === "|") && isChar(row[c.i], OPEN[n.c] || "|"))
                row.splice(c.i - 1, 2);
            else
                row.splice(c.i - 1, 1);
            c.i--;
            return true;
        }
        var hollow = ss.every(function (s) { return n[s].length === 0; });
        if (hollow) {
            row.splice(c.i - 1, 1);
            c.i--;
        } else {
            var last = n[ss[ss.length - 1]];
            st.cur = { row: last, i: last.length };
        }
        return true;
    }
    var p = parentOf(st.root, row);
    if (!p)
        return st.root.length === 0 ? "empty" : false;
    // at the start of a part: the thing comes apart, its pieces left in
    // the row
    var pieces = [], before = 0;
    for (var k = 0; k < p.slots.length; k++) {
        if (k < p.slot)
            before += p.node[p.slots[k]].length;
        pieces = pieces.concat(p.node[p.slots[k]]);
    }
    Array.prototype.splice.apply(p.row, [p.i, 1].concat(pieces));
    st.cur = { row: p.row, i: p.i + before };
    return true;
}
function del(st) {
    if (removeSelection(st))
        return true;
    if (st.cur.i >= st.cur.row.length)
        return false;
    st.cur.row.splice(st.cur.i, 1);
    return true;
}

// a string, as if typed: for a line from the clipboard or an old file.
// After a / ^ _ or sqrt, a bracketed group or the one thing that follows
// goes inside and the cursor comes back out.
function typeText(st, s) {
    var i = 0;
    function group(open, close) {
        var d = 0, j = i;
        for (; j < s.length; j++) {
            if (s[j] === open)
                d++;
            else if (s[j] === close && --d === 0)
                break;
        }
        var inner = s.slice(i + 1, j);
        i = Math.min(s.length, j + 1);
        return inner;
    }
    function atom(wide) {
        var m = wide ? /^(\d+\.?\d*|\.\d+|[A-Za-zα-ωπτ]+)/.exec(s.slice(i)) : /^(-?(\d+\.?\d*|\.\d+)|-?[A-Za-zα-ωπτ])/.exec(s.slice(i));
        var got = m ? m[0] : "";
        i += got.length;
        return got;
    }
    function leave(slot) {
        var p = parentOf(st.root, slot);
        if (p)
            st.cur = { row: p.row, i: p.i + 1 };
    }
    while (i < s.length) {
        var c = s[i++], before = st.cur.row;
        if (c === "\n" || c === "\r" || c === "\t")
            continue;
        key(st, c);
        var slot = st.cur.row;
        if (slot === before)
            continue;
        var p = parentOf(st.root, slot);
        if (!p)
            continue;
        if (p.node.t === "big") {
            if (s[i] !== "(")
                continue;
            var parts = group("(", ")"), cut = -1, depth = 0;
            for (var k = 0; k < parts.length; k++) {
                if ("([{".indexOf(parts[k]) >= 0)
                    depth++;
                else if (")]}".indexOf(parts[k]) >= 0)
                    depth--;
                else if (parts[k] === "," && depth === 0) {
                    cut = k;
                    break;
                }
            }
            p.node.lo.length = 0;
            st.cur = { row: p.node.lo, i: 0 };
            typeText(st, cut < 0 ? parts : parts.slice(0, cut));
            st.cur = { row: p.node.hi, i: 0 };
            typeText(st, cut < 0 ? "" : parts.slice(cut + 1));
            leave(p.node.hi);
        } else if (c === "/" && p.slot === 0) {
            // nothing to go on top: the top is typed next
            continue;
        } else if (s[i] === "(" || (p.node.t === "sub" && s[i] === "{")) {
            typeText(st, s[i] === "(" ? group("(", ")") : group("{", "}"));
            leave(slot);
        } else {
            var got = atom(p.node.t === "frac");
            if (got !== "") {
                typeText(st, got);
                // (and its own brackets, for sin(x) under a bar)
                var slope = p.node.t === "frac" && chars(p.node.num) === "d" && /^d.$/.test(got);
                if (p.node.t === "frac" && s[i] === "(" && /[A-Za-z]$/.test(got) && !slope) {
                    var inner = group("(", ")");
                    key(st, "(");
                    typeText(st, inner);
                    key(st, ")");
                }
                while (s[i] === "!")
                    key(st, s[i++]);
                leave(slot);
            }
        }
    }
}

// ---- setting --------------------------------------------------------------

// `look`: {names, colour, dim, mark, least, italic, widthOf(text, px,
// slanted), font(px, slanted)}. With `italic` the face has the letters of
// mathematics of its own (𝑥, 𝜃) and they are used; without, the face is
// slanted.
function italicise(s) {
    var c = s.charCodeAt(0);
    if (s === "h")
        return "ℎ";
    if (c >= 97 && c <= 122)
        return String.fromCodePoint(0x1D44E + c - 97);
    if (c >= 65 && c <= 90)
        return String.fromCodePoint(0x1D434 + c - 65);
    if (c >= 0x3B1 && c <= 0x3C9)
        return String.fromCodePoint(0x1D6FC + c - 0x3B1);
    return s;
}
var BINARY = "+-=<>≤≥·:";
var SHOWN = { "-": "−", "'": "′", "*": "·" };

// how each character of a row is set: {s, it, l, r} (l, r: room either
// side, in ems)
function classify(row, look) {
    var out = new Array(row.length), i = 0;
    while (i < row.length) {
        var n = row[i];
        if (n.t !== "c") {
            i++;
            continue;
        }
        if (isLatin(n)) {
            var e = i, run = "";
            while (e < row.length && isLatin(row[e]))
                run += row[e++].c;
            var at = 0;
            while (at < run.length) {
                var best = run.charAt(at);
                for (var w in look.names)
                    if (w.length > best.length && run.substr(at, w.length) === w)
                        best = w;
                for (var k = 0; k < best.length; k++)
                    out[i + at + k] = { s: best.charAt(k), it: best.length === 1, l: 0, r: 0 };
                if (best.length > 1) {
                    // sin x: a little air about a name
                    var before = row[i + at - 1], after = row[i + at + best.length];
                    if (before && !(before.t === "c" && (BINARY + "([{,|").indexOf(before.c) >= 0))
                        out[i + at].l = 0.16;
                    if (after && !(after.t === "c" && "([,)]}|".indexOf(after.c) >= 0) && after.t !== "sup" && after.t !== "sub")
                        out[i + at + best.length - 1].r = 0.16;
                }
                at += best.length;
            }
            i = e;
            continue;
        }
        var c = n.c, o = { s: SHOWN[c] || c, it: /[α-ω]/.test(c), l: 0, r: 0 };
        if (BINARY.indexOf(c) >= 0) {
            var prev = row[i - 1];
            var lone = (c === "+" || c === "-") && (!prev || (prev.t === "c" && (BINARY + "([{,;").indexOf(prev.c) >= 0));
            if (!lone)
                o.l = o.r = c === "·" ? 0.14 : c === ":" ? 0.12 : 0.24;
        } else if (c === ",") {
            o.r = 0.26;
        }
        out[i] = o;
        i++;
    }
    return out;
}

// sizes a row and all in it; leaves row._l = {w, up, down, size, xs} (xs:
// where the cursor stands at each place) and node._b on each node
function measure(row, size, look) {
    var cls = classify(row, look), x = 0, up = size * 0.72, down = size * 0.22, xs = [0];
    var px = Math.max(6, Math.round(size));
    for (var i = 0; i < row.length; i++) {
        var n = row[i], b = { x: x }, prev = i > 0 ? row[i - 1]._b : null;
        switch (n.t) {
        case "c":
            var c = cls[i];
            b.s = c.it && look.italic ? italicise(c.s) : c.s;
            b.slant = c.it && !look.italic;
            b.l = c.l * size;
            b.w = look.widthOf(b.s, px, b.slant) + (c.l + c.r) * size;
            b.up = size * 0.72;
            b.down = size * 0.22;
            break;
        case "frac":
            var fs = Math.min(size, Math.max(size * 0.9, look.least));
            measure(n.num, fs, look);
            measure(n.den, fs, look);
            b.pad = size * 0.2;
            b.axis = size * 0.27;
            b.gap = size * 0.13;
            b.w = Math.max(n.num._l.w, n.den._l.w) + b.pad * 2;
            b.up = b.axis + b.gap + n.num._l.up + n.num._l.down;
            b.down = b.gap + n.den._l.up + n.den._l.down - b.axis;
            break;
        case "sup": case "sub":
            var es = Math.min(size, Math.max(size * 0.7, look.least));
            measure(n.a, es, look);
            b.w = n.a._l.w + size * 0.08;
            if (n.t === "sup") {
                b.rise = Math.max(size * 0.36, (prev ? prev.up : size * 0.72) - es * 0.45);
                b.up = b.rise + n.a._l.up;
                b.down = size * 0.22;
            } else {
                b.rise = -size * 0.24;
                b.up = size * 0.72;
                b.down = -b.rise + n.a._l.down;
            }
            break;
        case "sqrt":
            measure(n.a, size, look);
            b.hook = size * 0.6;
            b.over = size * 0.16;
            b.w = b.hook + n.a._l.w + size * 0.12;
            b.up = n.a._l.up + b.over;
            b.down = n.a._l.down;
            break;
        case "big":
            var ls = Math.min(size, Math.max(size * 0.7, look.least));
            measure(n.lo, ls, look);
            measure(n.hi, ls, look);
            b.os = Math.round(size * 1.55);
            b.ow = look.widthOf(n.op, b.os, false);
            b.above = size * 1.02;
            b.below = size * 0.5;
            b.w = Math.max(b.ow, n.lo._l.w, n.hi._l.w) + size * 0.24;
            b.up = b.above + n.hi._l.up + n.hi._l.down + 1;
            b.down = b.below + n.lo._l.up + n.lo._l.down + 1;
            break;
        }
        n._b = b;
        x += b.w;
        xs.push(x);
        up = Math.max(up, b.up);
        down = Math.max(down, b.down);
    }
    // brackets as tall as what they hold
    var stack = [];
    for (var j = 0; j < row.length; j++) {
        var m = row[j];
        if (m.t !== "c")
            continue;
        var opens = OPEN[m.c] !== undefined || (m.c === "|" && !(stack.length && row[stack[stack.length - 1]].c === "|"));
        if (opens) {
            stack.push(j);
        } else if (CLOSE[m.c] || m.c === "|") {
            if (stack.length === 0)
                continue;
            var o = stack.pop(), tu = 0, td = 0;
            for (var q = o + 1; q < j; q++) {
                tu = Math.max(tu, row[q]._b.up);
                td = Math.max(td, row[q]._b.down);
            }
            if (tu > size * 0.95 || td > size * 0.42) {
                row[o]._b.tall = row[j]._b.tall = true;
                row[o]._b.up = row[j]._b.up = tu;
                row[o]._b.down = row[j]._b.down = td;
            }
        }
    }
    var hollow = row.length === 0;
    if (hollow)
        xs[0] = size * 0.12;
    row._l = { w: hollow ? size * 0.6 : x, up: up, down: down, size: size, xs: xs, hollow: hollow };
    return row._l;
}

// where everything is, the row's left end at x on the line y
function place(row, x, y) {
    var l = row._l;
    l.x = x;
    l.y = y;
    for (var i = 0; i < row.length; i++) {
        var n = row[i], b = n._b, bx = x + b.x;
        switch (n.t) {
        case "frac":
            var bar = y - b.axis;
            place(n.num, bx + (b.w - n.num._l.w) / 2, bar - b.gap - n.num._l.down);
            place(n.den, bx + (b.w - n.den._l.w) / 2, bar + b.gap + n.den._l.up);
            break;
        case "sup": case "sub":
            place(n.a, bx + l.size * 0.05, y - b.rise);
            break;
        case "sqrt":
            place(n.a, bx + b.hook, y);
            break;
        case "big":
            place(n.hi, bx + (b.w - n.hi._l.w) / 2, y - b.above - n.hi._l.down - 1);
            place(n.lo, bx + (b.w - n.lo._l.w) / 2, y + b.below + n.lo._l.up + 1);
            break;
        }
    }
}

function draw(ctx, row, look, st) {
    var l = row._l, size = l.size, x = l.x, y = l.y, px = Math.max(6, Math.round(size));
    if (st && st.cur.row === row) {
        var sel = selection(st);
        if (sel) {
            ctx.fillStyle = look.mark;
            ctx.fillRect(x + l.xs[sel.from], y - l.up, l.xs[sel.to] - l.xs[sel.from], l.up + l.down);
        }
    }
    if (l.hollow && (!st || st.root !== row)) {
        // a place waiting for something
        ctx.strokeStyle = look.dim;
        ctx.lineWidth = 1;
        ctx.strokeRect(Math.round(x) + 0.5, Math.round(y - size * 0.66) + 0.5, Math.round(l.w), Math.round(size * 0.8));
    }
    for (var i = 0; i < row.length; i++) {
        var n = row[i], b = n._b, bx = x + b.x;
        ctx.fillStyle = look.colour;
        ctx.strokeStyle = look.colour;
        switch (n.t) {
        case "c":
            ctx.font = look.font(px, b.slant);
            if (b.tall) {
                // the glyph, drawn out to the height of what it holds
                var f = (b.up + b.down) / (size * 0.94);
                ctx.save();
                ctx.translate(bx + b.l, y + (b.down - b.up) / 2);
                ctx.scale(1, f);
                ctx.fillText(b.s, 0, size * 0.25);
                ctx.restore();
            } else {
                ctx.fillText(b.s, bx + b.l, y);
            }
            break;
        case "frac":
            draw(ctx, n.num, look, st);
            draw(ctx, n.den, look, st);
            ctx.strokeStyle = look.colour;
            ctx.lineWidth = Math.max(1, size * 0.06);
            ctx.beginPath();
            ctx.moveTo(bx + b.pad * 0.35, y - b.axis);
            ctx.lineTo(bx + b.w - b.pad * 0.35, y - b.axis);
            ctx.stroke();
            break;
        case "sup": case "sub":
            draw(ctx, n.a, look, st);
            break;
        case "sqrt":
            var top = y - b.up + size * 0.05, bottom = y + b.down - size * 0.02;
            ctx.lineWidth = Math.max(1, size * 0.065);
            ctx.lineJoin = "miter";
            ctx.beginPath();
            ctx.moveTo(bx + b.hook * 0.08, y - size * 0.22);
            ctx.lineTo(bx + b.hook * 0.3, y - size * 0.3);
            ctx.lineTo(bx + b.hook * 0.55, bottom);
            ctx.lineTo(bx + b.hook * 0.92, top);
            ctx.lineTo(bx + b.w - size * 0.04, top);
            ctx.stroke();
            draw(ctx, n.a, look, st);
            break;
        case "big":
            ctx.font = look.font(b.os, false);
            ctx.fillText(n.op, bx + (b.w - b.ow) / 2, y + size * 0.3);
            draw(ctx, n.lo, look, st);
            draw(ctx, n.hi, look, st);
            break;
        }
    }
}

// the cursor: {x, y, h}
function cursor(st) {
    var l = st.cur.row._l;
    if (!l || l.x === undefined)
        return { x: 0, y: 0, h: 0 };
    var i = Math.min(st.cur.i, l.xs.length - 1);
    return { x: l.x + l.xs[i], y: l.y - l.size * 0.8, h: l.size * 1.06 };
}
// the place nearest a point: the innermost row it is in
function hit(row, px, py) {
    var l = row._l;
    for (var i = 0; i < row.length; i++) {
        var n = row[i], ss = slots(n);
        for (var k = 0; k < ss.length; k++) {
            var r = n[ss[k]], rl = r._l;
            if (px >= rl.x - 3 && px <= rl.x + rl.w + 3 && py >= rl.y - rl.up - 2 && py <= rl.y + rl.down + 2)
                return hit(r, px, py);
        }
    }
    var best = 0, least = Infinity;
    for (var j = 0; j < l.xs.length; j++) {
        var d = Math.abs(l.x + l.xs[j] - px);
        if (d < least) {
            least = d;
            best = j;
        }
    }
    return { row: row, i: best };
}
