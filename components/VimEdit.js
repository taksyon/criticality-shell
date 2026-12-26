// components/VimEdit.js
.pragma library

// Basic Vim editing for the shell's text fields (windows.vimFields), over
// whatever text a host hands it: normal, insert and visual modes, the
// motions h j k l w b e 0 ^ $ gg G, i a I A o O, x X D C s S, the
// operators d c y with a motion or doubled (dd cc yy), p P, u and Ctrl+R,
// v and V, and counts. components/VimField.qml is the host in the shell;
// the rig drives it with plain strings (feedAll). The editor's own Vim
// (modules/editor/VimKeys.js) is far larger and needs a whole editor
// round it: this is the small one every field can carry.
//
//   create()              one field's state, in insert mode
//   feed(st, host, key)   a key by its Vim name ("x", "<Esc>", "<C-r>");
//                         true when Vim took it, false when the field's own
//                         handling should have it (all of insert mode but
//                         Escape, Enter and Tab and Ctrl keys in normal mode,
//                         and Escape in normal mode with nothing pending)
//   resume(st, host)      the field has the keys again
//   keyName(Q, e)         a Qt key event's Vim name
//
// The host (positions are offsets into text()): text() cursor()
// selection() -> {start, end} select(a, b) setCursor(p) replace(s, e, t)
// and the flags multiline and readOnly.

// the unnamed register, shared by every field: {text, lines}
var register = {
    text: "",
    lines: false
};

function create() {
    return {
        mode: "insert",
        pos: 0,
        anchor: 0,
        // the keys of the command being typed
        keys: [],
        // what j and k keep to (-1: the cursor's own column)
        want: -1,
        // snapshots {text, pos}, newest last
        undo: [],
        redo: [],
        // the text as the insert under way found it (one undo step)
        before: null,
        // the selection last shown: one moved by the pointer differs
        shown: null
    };
}

// ---- keys --------------------------------------------------------------------
function keyName(Q, e) {
    var ctrl = (e.modifiers & Q.ControlModifier) !== 0;
    var alt = (e.modifiers & Q.AltModifier) !== 0;
    var shift = (e.modifiers & Q.ShiftModifier) !== 0;
    var k = e.key;
    var named = {};
    named[Q.Key_Escape] = "Esc";
    named[Q.Key_Return] = "CR";
    named[Q.Key_Enter] = "CR";
    named[Q.Key_Backspace] = "BS";
    named[Q.Key_Tab] = "Tab";
    named[Q.Key_Backtab] = "Tab";
    named[Q.Key_Delete] = "Del";
    named[Q.Key_Up] = "Up";
    named[Q.Key_Down] = "Down";
    named[Q.Key_Left] = "Left";
    named[Q.Key_Right] = "Right";
    named[Q.Key_Home] = "Home";
    named[Q.Key_End] = "End";
    var mods = (ctrl ? "C-" : "") + (alt ? "A-" : "");
    if (k === Q.Key_Backtab)
        shift = true;
    if (named[k])
        return "<" + mods + (shift ? "S-" : "") + named[k] + ">";
    if (k === Q.Key_Shift || k === Q.Key_Control || k === Q.Key_Alt || k === Q.Key_Meta || k === Q.Key_AltGr || k === Q.Key_Super_L || k === Q.Key_Super_R || k === Q.Key_CapsLock)
        return "";
    if (ctrl || alt) {
        var ch = k >= Q.Key_A && k <= Q.Key_Z ? String.fromCharCode(97 + k - Q.Key_A) : k >= 0x21 && k <= 0x7e ? String.fromCharCode(k) : "?";
        return "<" + mods + ch + ">";
    }
    var t = e.text || "";
    if (t.length === 1 && t >= " ")
        return t;
    if (k >= Q.Key_F1 && k <= Q.Key_F35)
        return "<F" + (k - Q.Key_F1 + 1) + ">";
    return "";
}

// "3dw<Esc>" as its keys
function keysOf(s) {
    var out = [];
    var re = /<[^<>]+>|[\s\S]/g;
    var m;
    while ((m = re.exec(s)) !== null)
        out.push(m[0]);
    return out;
}

// ---- the text ----------------------------------------------------------------
function bol(t, p) {
    return p <= 0 ? 0 : t.lastIndexOf("\n", p - 1) + 1;
}
function eol(t, p) {
    var i = t.indexOf("\n", p);
    return i < 0 ? t.length : i;
}
// the last character of p's line (where normal mode's cursor can go)
function lastOn(t, p) {
    return Math.max(bol(t, p), eol(t, p) - 1);
}
function firstNonBlank(t, p) {
    var i = bol(t, p), e = eol(t, p);
    while (i < e && (t[i] === " " || t[i] === "\t"))
        i++;
    return i;
}
function lineOf(t, p) {
    var n = 0;
    for (var i = t.indexOf("\n"); i >= 0 && i < p; i = t.indexOf("\n", i + 1))
        n++;
    return n;
}
function lineStart(t, n) {
    var p = 0;
    for (var i = 0; i < n; i++) {
        var j = t.indexOf("\n", p);
        if (j < 0)
            break;
        p = j + 1;
    }
    return p;
}
function lines(t) {
    return t.split("\n").length;
}
// 0 blank, 1 a word's letters, 2 punctuation
function cls(c) {
    if (c === undefined || /\s/.test(c))
        return 0;
    return /\w/.test(c) ? 1 : 2;
}
function nextWord(t, p) {
    var c = cls(t[p]);
    if (c !== 0)
        while (p < t.length && cls(t[p]) === c)
            p++;
    while (p < t.length && cls(t[p]) === 0)
        p++;
    return p;
}
function prevWord(t, p) {
    while (p > 0 && cls(t[p - 1]) === 0)
        p--;
    if (p === 0)
        return 0;
    var c = cls(t[p - 1]);
    while (p > 0 && cls(t[p - 1]) === c)
        p--;
    return p;
}
function wordEnd(t, p) {
    p++;
    while (p < t.length && cls(t[p]) === 0)
        p++;
    if (p >= t.length)
        return Math.max(0, t.length - 1);
    var c = cls(t[p]);
    while (p + 1 < t.length && cls(t[p + 1]) === c)
        p++;
    return p;
}
function column(t, p) {
    return p - bol(t, p);
}
// line n's position nearest the column (normal mode: on a character)
function onLine(t, n, col) {
    var s = lineStart(t, n);
    var e = eol(t, s);
    return Math.min(s + col, Math.max(s, e - 1));
}

// ---- motions -----------------------------------------------------------------
// m(st, t, p, n, op) -> {to, incl, lines} or null for none; op is the
// operator waiting for it ("" for a plain move)
var MOTIONS = {
    "h": function (st, t, p, n) {
        return {
            to: Math.max(bol(t, p), p - n)
        };
    },
    "l": function (st, t, p, n, op) {
        return {
            to: Math.min(op ? eol(t, p) : lastOn(t, p), p + n)
        };
    },
    "j": function (st, t, p, n) {
        return vertical(st, t, p, n);
    },
    "k": function (st, t, p, n) {
        return vertical(st, t, p, -n);
    },
    "w": function (st, t, p, n, op) {
        var q = p;
        for (var i = 0; i < n; i++) {
            var was = q;
            q = nextWord(t, q);
            // the last word on a line: an operator stops at its end, not
            // on the next line
            if (op && i === n - 1 && lineOf(t, q) > lineOf(t, was))
                q = Math.max(was, eol(t, was));
        }
        return {
            to: q
        };
    },
    "b": function (st, t, p, n) {
        for (var i = 0; i < n; i++)
            p = prevWord(t, p);
        return {
            to: p
        };
    },
    "e": function (st, t, p, n) {
        for (var i = 0; i < n; i++)
            p = wordEnd(t, p);
        return {
            to: p,
            incl: true
        };
    },
    "0": function (st, t, p) {
        return {
            to: bol(t, p)
        };
    },
    "^": function (st, t, p) {
        return {
            to: firstNonBlank(t, p)
        };
    },
    "$": function (st, t, p, n, op) {
        var q = p;
        for (var i = 1; i < n && eol(t, q) < t.length; i++)
            q = eol(t, q) + 1;
        st.want = Infinity;
        return {
            to: op ? eol(t, q) : lastOn(t, q),
            incl: false
        };
    },
    "gg": function (st, t, p, n, op, counted) {
        return {
            to: firstNonBlank(t, lineStart(t, counted ? n - 1 : 0)),
            lines: true
        };
    },
    "G": function (st, t, p, n, op, counted) {
        return {
            to: firstNonBlank(t, lineStart(t, counted ? n - 1 : lines(t) - 1)),
            lines: true
        };
    }
};
// (the arrows, Home and End stay the field's: many search lines step
// through their results with them)
var ARROWS = {
    "<BS>": "h"
};

function vertical(st, t, p, by) {
    var line = lineOf(t, p);
    var to = Math.max(0, Math.min(lines(t) - 1, line + by));
    if (st.want < 0)
        st.want = column(t, p);
    return {
        to: onLine(t, to, st.want === Infinity ? 1e9 : st.want),
        lines: true,
        keepWant: true
    };
}

// ---- the parser --------------------------------------------------------------
// keys -> {kind: "more"} still being typed, {kind: "bad"}, or the whole
// command: {kind: "motion"|"op"|"cmd", count, counted, name, op, motion}
function parse(keys, visual) {
    var i = 0;
    var digits = "";
    while (i < keys.length && /[0-9]/.test(keys[i]) && !(keys[i] === "0" && digits === ""))
        digits += keys[i++];
    if (i >= keys.length)
        return {
            kind: "more"
        };
    var count = digits === "" ? 1 : parseInt(digits, 10);
    var counted = digits !== "";
    var k = keys[i++];
    var mo = motionAt(keys, i - 1);
    if (mo.more)
        return {
            kind: "more"
        };
    if (mo.name)
        return {
            kind: "motion",
            count: count,
            counted: counted,
            name: mo.name
        };
    if (!visual && (k === "d" || k === "c" || k === "y")) {
        if (i >= keys.length)
            return {
                kind: "more"
            };
        if (keys[i] === k)
            return {
                kind: "op",
                op: k,
                count: count,
                counted: counted,
                motion: k
            };
        var d2 = "";
        while (i < keys.length && /[0-9]/.test(keys[i]) && !(keys[i] === "0" && d2 === ""))
            d2 += keys[i++];
        if (i >= keys.length)
            return {
                kind: "more"
            };
        var m2 = motionAt(keys, i);
        if (m2.more)
            return {
                kind: "more"
            };
        if (!m2.name)
            return {
                kind: "bad"
            };
        return {
            kind: "op",
            op: k,
            count: count * (d2 === "" ? 1 : parseInt(d2, 10)),
            counted: counted || d2 !== "",
            motion: m2.name
        };
    }
    return {
        kind: "cmd",
        name: k,
        count: count,
        counted: counted
    };
}
function motionAt(keys, i) {
    var k = keys[i];
    if (k === "g") {
        if (i + 1 >= keys.length)
            return {
                more: true
            };
        return keys[i + 1] === "g" ? {
            name: "gg"
        } : {};
    }
    if (ARROWS[k])
        k = ARROWS[k];
    return MOTIONS[k] ? {
        name: k
    } : {};
}

// ---- the edits ---------------------------------------------------------------
function clampNormal(t, p) {
    p = Math.max(0, Math.min(t.length, p));
    return Math.min(p, lastOn(t, p));
}
function show(st, host) {
    var t = host.text();
    var a, b;
    if (st.mode === "visual" || st.mode === "vline") {
        st.pos = Math.max(0, Math.min(t.length, st.pos));
        a = Math.min(st.pos, st.anchor);
        b = Math.max(st.pos, st.anchor);
        if (st.mode === "vline") {
            a = bol(t, a);
            b = eol(t, b);
        } else
            b = Math.min(t.length, b + 1);
        host.select(a, b);
    } else if (st.mode === "normal") {
        st.pos = clampNormal(t, st.pos);
        a = st.pos;
        // the character under the cursor picked: the block cursor
        b = st.pos < t.length && t[st.pos] !== "\n" ? st.pos + 1 : st.pos;
        if (b > a)
            host.select(a, b);
        else
            host.setCursor(a);
    } else {
        host.setCursor(st.pos);
        a = b = st.pos;
    }
    st.shown = [a, b];
}
// the pointer (or the field itself) moved the cursor since Vim last did
function sync(st, host) {
    var s = host.selection();
    if (st.shown && s.start === st.shown[0] && s.end === st.shown[1])
        return;
    st.pos = s.start !== s.end ? s.start : host.cursor();
    if (st.mode === "visual" || st.mode === "vline")
        st.mode = "normal";
    // (past the last letter is no place for the normal mode's cursor)
    st.pos = clampNormal(host.text(), st.pos);
    st.want = -1;
}
// The field has the keys again. It lets go of its selection as it loses
// them, which leaves its cursor at the selection's end, one past the letter
// Vim's is on: the selection is put back.
function resume(st, host) {
    if (st.mode === "insert" || !st.shown)
        return;
    var s = host.selection();
    if (s.start === s.end && host.cursor() === st.shown[1])
        show(st, host);
}
function save(st, host) {
    st.undo.push({
        text: host.text(),
        pos: st.pos
    });
    if (st.undo.length > 100)
        st.undo.shift();
    st.redo = [];
}
function insert(st, host, p) {
    st.before = {
        text: host.text(),
        pos: st.pos
    };
    st.mode = "insert";
    st.pos = p;
    show(st, host);
}
function yank(text, asLines) {
    register = {
        text: text,
        lines: !!asLines
    };
}
// whole lines from line `a` to line `b` of t: the range to take out with
// its line break, and the lines' own text
function lineRange(t, from, to) {
    var s = bol(t, Math.min(from, to));
    var e = eol(t, Math.max(from, to));
    var text = t.slice(s, e);
    var rs = s, re = e;
    if (re < t.length)
        re++;
    else if (rs > 0)
        rs--;
    return {
        s: rs,
        e: re,
        ls: s,
        le: e,
        text: text
    };
}
function nthLineDown(t, p, n) {
    for (var i = 1; i < n && eol(t, p) < t.length; i++)
        p = eol(t, p) + 1;
    return p;
}
// an operator over [s, e) (whole lines when `asLines`)
function operate(st, host, op, s, e, asLines) {
    var t = host.text();
    if (asLines) {
        var r = lineRange(t, s, e);
        yank(r.text, true);
        if (op === "y") {
            // (yk: the cursor goes up to where the lines start)
            if (e < s)
                st.pos = e;
            return;
        }
        if (host.readOnly)
            return;
        if (op === "c") {
            // (the insert's own undo step takes in what is cut)
            insert(st, host, r.ls);
            host.replace(r.ls, r.le, "");
            st.pos = r.ls;
            show(st, host);
            return;
        }
        save(st, host);
        host.replace(r.s, r.e, "");
        var nt = host.text();
        st.pos = firstNonBlank(nt, Math.min(r.s === r.ls ? r.s : r.s + 1, nt.length));
        return;
    }
    var a = Math.min(s, e), b = Math.max(s, e);
    yank(t.slice(a, b), false);
    if (op === "y") {
        st.pos = a;
        return;
    }
    if (host.readOnly)
        return;
    if (op === "c") {
        insert(st, host, a);
        host.replace(a, b, "");
        st.pos = a;
        show(st, host);
        return;
    }
    save(st, host);
    host.replace(a, b, "");
    st.pos = a;
}
function put(st, host, before, n) {
    if (host.readOnly || register.text === "" && !register.lines)
        return;
    var t = host.text();
    var many = "";
    save(st, host);
    if (register.lines && host.multiline) {
        var block = [];
        for (var i = 0; i < n; i++)
            block.push(register.text);
        many = block.join("\n");
        if (before) {
            var s = bol(t, st.pos);
            host.replace(s, s, many + "\n");
            st.pos = firstNonBlank(host.text(), s);
        } else {
            var e = eol(t, st.pos);
            host.replace(e, e, "\n" + many);
            st.pos = firstNonBlank(host.text(), e + 1);
        }
        return;
    }
    for (var j = 0; j < n; j++)
        many += register.text;
    var at = before || t.length === 0 || t[st.pos] === "\n" ? st.pos : Math.min(st.pos + 1, eol(t, st.pos));
    host.replace(at, at, many);
    st.pos = at + many.length - 1;
}
function restore(st, host, from, to, n) {
    for (var i = 0; i < n && from.length > 0; i++) {
        var snap = from.pop();
        to.push({
            text: host.text(),
            pos: st.pos
        });
        host.replace(0, host.text().length, snap.text);
        st.pos = snap.pos;
    }
}

// ---- the keys ----------------------------------------------------------------
function feed(st, host, key) {
    if (st.mode === "insert") {
        if (st.before === null)
            st.before = {
                text: host.text(),
                pos: host.cursor()
            };
        if (key !== "<Esc>" && key !== "<C-[>")
            return false;
        var t0 = host.text();
        if (st.before.text !== t0) {
            st.undo.push(st.before);
            st.redo = [];
        }
        st.before = null;
        st.mode = "normal";
        var c = host.cursor();
        st.pos = c > bol(t0, c) ? c - 1 : c;
        st.keys = [];
        st.want = -1;
        show(st, host);
        return true;
    }
    sync(st, host);
    var visual = st.mode === "visual" || st.mode === "vline";
    if (key === "<Esc>" || key === "<C-[>") {
        if (visual) {
            st.mode = "normal";
            st.keys = [];
            show(st, host);
            return true;
        }
        if (st.keys.length > 0) {
            st.keys = [];
            return true;
        }
        // nothing pending: the field's own Escape, as without Vim
        return false;
    }
    // Enter, Tab, the arrows and the Ctrl and Alt keys stay the field's
    // (and the window's); Ctrl+R is redo
    if (key.length > 1 && key !== "<C-r>" && key !== "<Del>" && !ARROWS[key])
        return false;
    st.keys.push(key);
    var cmd = parse(st.keys, visual);
    if (cmd.kind === "more")
        return true;
    st.keys = [];
    if (cmd.kind === "bad")
        return true;
    run(st, host, cmd, visual);
    if (st.mode !== "insert")
        show(st, host);
    return true;
}

function run(st, host, cmd, visual) {
    var t = host.text();
    var p = st.pos;
    var n = cmd.count;
    if (cmd.kind === "motion" || cmd.kind === "op") {
        var mname = cmd.motion || cmd.name;
        if (!host.multiline && (mname === "j" || mname === "k"))
            return;
        if (cmd.kind === "op" && mname === cmd.op) {
            // dd cc yy: n whole lines
            operate(st, host, cmd.op, p, nthLineDown(t, p, n), true);
            return;
        }
        var opName = cmd.kind === "op" ? cmd.op : "";
        // cw on a word is ce, as in Vim
        if (opName === "c" && mname === "w" && cls(t[p]) !== 0)
            mname = "ce";
        var m = mname === "ce" ? MOTIONS.e(st, t, p, n) : MOTIONS[mname](st, t, p, n, opName, cmd.counted);
        if (!m.keepWant)
            st.want = mname === "$" ? Infinity : -1;
        if (!opName) {
            st.pos = m.to;
            return;
        }
        if (m.lines)
            operate(st, host, opName, p, m.to, true);
        else
            operate(st, host, opName, p, m.incl ? Math.min(t.length, m.to + 1) : m.to, false);
        return;
    }
    var k = cmd.name;
    if (visual) {
        var a = Math.min(st.pos, st.anchor), b = Math.max(st.pos, st.anchor);
        var asLines = st.mode === "vline";
        if (k === "d" || k === "x" || k === "y" || k === "c" || k === "s") {
            st.mode = "normal";
            operate(st, host, k === "x" ? "d" : k === "s" ? "c" : k, a, asLines ? b : Math.min(t.length, b + 1), asLines);
        } else if (k === "v")
            st.mode = st.mode === "visual" ? "normal" : "visual";
        else if (k === "V")
            st.mode = st.mode === "vline" ? "normal" : "vline";
        else if (k === "o") {
            st.anchor = p;
            st.pos = a === p ? b : a;
        }
        return;
    }
    var e = eol(t, p);
    switch (k) {
    case "i":
        insert(st, host, p);
        break;
    case "a":
        insert(st, host, Math.min(p + 1, e));
        break;
    case "I":
        insert(st, host, firstNonBlank(t, p));
        break;
    case "A":
        insert(st, host, e);
        break;
    case "o":
    case "O":
        if (host.readOnly)
            break;
        if (!host.multiline) {
            insert(st, host, k === "o" ? e : firstNonBlank(t, p));
            break;
        }
        var at = k === "o" ? e : bol(t, p);
        insert(st, host, at);
        host.replace(at, at, "\n");
        st.pos = k === "o" ? at + 1 : at;
        show(st, host);
        break;
    case "x":
    case "<Del>":
        if (e > p)
            operate(st, host, "d", p, Math.min(e, p + n), false);
        break;
    case "X":
        if (p > bol(t, p))
            operate(st, host, "d", Math.max(bol(t, p), p - n), p, false);
        break;
    case "s":
        operate(st, host, "c", p, Math.min(e, p + n), false);
        break;
    case "D":
    case "C":
        operate(st, host, k === "D" ? "d" : "c", p, eol(t, nthLineDown(t, p, n)), false);
        break;
    case "S":
        operate(st, host, "c", p, nthLineDown(t, p, n), true);
        break;
    case "p":
    case "P":
        put(st, host, k === "P", n);
        break;
    case "u":
        restore(st, host, st.undo, st.redo, n);
        break;
    case "<C-r>":
        restore(st, host, st.redo, st.undo, n);
        break;
    case "v":
    case "V":
        st.mode = k === "v" ? "visual" : "vline";
        st.anchor = p;
        break;
    }
}

// keys as a string ("3dw", "ihello<Esc>") one after another, as typed:
// what a field that does nothing itself would show (insert mode's keys
// typed at the cursor); for the rig
function feedAll(st, host, s) {
    var ks = keysOf(s);
    for (var i = 0; i < ks.length; i++) {
        if (feed(st, host, ks[i]))
            continue;
        if (st.mode !== "insert")
            continue;
        var k = ks[i] === "<CR>" ? "\n" : ks[i];
        if (k.length !== 1)
            continue;
        var c = host.cursor();
        host.replace(c, c, k);
        host.setCursor(c + 1);
    }
}
