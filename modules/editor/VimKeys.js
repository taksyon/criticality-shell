// modules/editor/VimKeys.js
.pragma library

// Vim's keys for the editor's text (editor.vim): the modes, counts,
// registers, motions, operators, text objects, searches, marks, the dot and
// the : line, over whatever text a host hands it. CodeBuffer is the host
// in the shell; tests drive it with a plain string.
//
//   create(host)   one buffer's keys. feed(key) takes a key by its Vim name
//                  ("d", "<Esc>", "<C-r>") and says whether it was taken
//                  (in insert mode the host types what isn't).
//   keysOf(text)   "ci(<Esc>" as the keys it names
//   registers      shared by every buffer (yank in one file, put in another)
//
// The host (all positions are offsets into text()):
//   text() cursor() setCursor(p) selection() -> {start, end}
//   select(anchor, cursor)       the selection shown; equal ends clear it
//   replace(start, end, text)    one undo step
//   undoSteps() redoSteps() undo() redo()
//   setClipboard(text) getClipboard(callback)
//   indentUnit() view() -> {top, bottom, rows} (positions of the first and
//   last line shown) scrollLines(n) scrollTo(pos, "top"|"centre"|"bottom")
//   setOverwrite(on) highlight(pattern, caseSensitive) comment(start, end)
//   action(name, arg)            what the editor does: "save", "quit",
//                                "definition", "set", ... (see ACTIONS in
//                                CodeBuffer); returns a message or ""
//   changed()                    the mode, the pending keys, the : line or
//                                the message changed: show them again
//   timer(ms)                    call timeout() then (a map's wait), 0 stops
//
// The commands are tables (MOTIONS, OBJECTS, OPERATORS, NORMAL, VISUAL,
// EX): a key sequence is parsed against them from its start each time a
// key comes, and runs when it is whole.

var registers = {};
// the last search, shared like the registers: {source, flags, forward}
var lastSearch = null;
// the last f/F/t/T: {key, ch}
var lastFind = null;
var history = {
    ":": [],
    "/": []
};

// ---- keys --------------------------------------------------------------------
var KEY = /<(?:[CSA]-)*(?:[A-Za-z0-9]+|.)>|[\s\S]/g;
function keysOf(text) {
    var out = [];
    var m;
    KEY.lastIndex = 0;
    while ((m = KEY.exec(text)) !== null)
        out.push(m[0] === "<lt>" ? "<" : m[0] === "<Space>" ? " " : m[0] === "<Bar>" ? "|" : m[0]);
    return out;
}

// A Qt key event's name, as Vim writes it ("x", "<C-d>", "<Esc>"), or ""
// for one that names nothing (a modifier alone, a dead key). Q is the Qt
// global (Qt.Key_Escape ...), passed in from QML.
function keyName(Q, e) {
    var ctrl = (e.modifiers & Q.ControlModifier) !== 0;
    var shift = (e.modifiers & Q.ShiftModifier) !== 0;
    var alt = (e.modifiers & Q.AltModifier) !== 0;
    var k = e.key;
    var named = {};
    named[Q.Key_Escape] = "Esc";
    named[Q.Key_Return] = "CR";
    named[Q.Key_Enter] = "CR";
    named[Q.Key_Backspace] = "BS";
    named[Q.Key_Tab] = "Tab";
    named[Q.Key_Backtab] = "Tab";
    named[Q.Key_Delete] = "Del";
    named[Q.Key_Insert] = "Insert";
    named[Q.Key_Up] = "Up";
    named[Q.Key_Down] = "Down";
    named[Q.Key_Left] = "Left";
    named[Q.Key_Right] = "Right";
    named[Q.Key_Home] = "Home";
    named[Q.Key_End] = "End";
    named[Q.Key_PageUp] = "PageUp";
    named[Q.Key_PageDown] = "PageDown";
    var mods = (ctrl ? "C-" : "") + (alt ? "A-" : "");
    if (k === Q.Key_Backtab)
        shift = true;
    var name = named[k];
    if (!name && k >= Q.Key_F1 && k <= Q.Key_F12)
        name = "F" + (k - Q.Key_F1 + 1);
    if (name)
        return "<" + mods + (shift ? "S-" : "") + name + ">";
    if (k === Q.Key_Shift || k === Q.Key_Control || k === Q.Key_Alt || k === Q.Key_Meta || k === Q.Key_AltGr || k === Q.Key_Super_L || k === Q.Key_Super_R || k === Q.Key_CapsLock)
        return "";
    if (ctrl || alt) {
        // the key's own character: Ctrl turns the text into a control code
        var ch = "";
        if (k >= Q.Key_A && k <= Q.Key_Z)
            ch = String.fromCharCode(97 + k - Q.Key_A);
        else if (k === Q.Key_Space)
            ch = "Space";
        else if (k >= 0x21 && k <= 0x7e)
            ch = String.fromCharCode(k);
        else if (e.text && e.text.length === 1 && e.text >= " ")
            ch = e.text;
        if (ch === "")
            return "";
        if (ch === "<")
            ch = "lt";
        return "<" + mods + (shift && ch.length === 1 && /[a-z]/.test(ch) ? "S-" : "") + ch + ">";
    }
    var t = e.text || "";
    if (t.length === 1 && t >= " ")
        return t;
    if (k === Q.Key_Space)
        return " ";
    return "";
}

// ---- the text ------------------------------------------------------------------
function bol(t, p) {
    // (lastIndexOf takes -1 as 0, and would find a line break there)
    return p <= 0 ? 0 : t.lastIndexOf("\n", p - 1) + 1;
}
function eol(t, p) {
    var i = t.indexOf("\n", p);
    return i < 0 ? t.length : i;
}
function isBlank(c) {
    return c === " " || c === "\t";
}
function isSpace(c) {
    return c === " " || c === "\t" || c === "\n";
}
function firstNonBlank(t, p) {
    var i = bol(t, p);
    while (i < t.length && isBlank(t[i]))
        i++;
    return i;
}
// the last place a normal-mode cursor may be on p's line
function lastOn(t, p) {
    var b = bol(t, p);
    return Math.max(b, eol(t, p) - 1);
}
function lineOf(t, p) {
    var n = 0;
    for (var i = t.indexOf("\n"); i >= 0 && i < p; i = t.indexOf("\n", i + 1))
        n++;
    return n;
}
// the lines there are: a last line break ends the last line, it doesn't
// start another (a file's text, as Vim reads it)
function lineCount(t) {
    return lineOf(t, t.length + 1) + (t.length > 0 && t[t.length - 1] === "\n" ? 0 : 1);
}
// where the last line ends (before a last line break)
function textEnd(t) {
    return t.length > 0 && t[t.length - 1] === "\n" ? t.length - 1 : t.length;
}
// the start of line n (0-based), the last line's for one past the end
function lineStart(t, n) {
    var p = 0;
    for (var i = 0; i < n; i++) {
        var e = t.indexOf("\n", p);
        if (e < 0)
            break;
        p = e + 1;
    }
    return p;
}
function wordClass(c, big) {
    if (c === undefined || isSpace(c))
        return 0;
    if (big)
        return 1;
    return /[A-Za-z0-9_\u00c0-\uffff]/.test(c) ? 1 : 2;
}
function isUpper(c) {
    return c !== c.toLowerCase();
}

// ---- motions -------------------------------------------------------------------
// each: (c) -> a position, or -1 when it can't go. c: {t, p, n (count), had
// (a count was typed), arg, vim, op (an operator waits)}
function nextWord(t, p, big) {
    var n = t.length;
    var i = p;
    var c = wordClass(t[i], big);
    if (c !== 0)
        while (i < n && wordClass(t[i], big) === c)
            i++;
    while (i < n && isSpace(t[i])) {
        i++;
        // an empty line is a word
        if (i < n && t[i] === "\n" && t[i - 1] === "\n")
            return i;
    }
    return i;
}
function prevWord(t, p, big) {
    var i = p - 1;
    while (i >= 0 && isSpace(t[i])) {
        if (t[i] === "\n" && (i === 0 || t[i - 1] === "\n"))
            return i;
        i--;
    }
    if (i < 0)
        return 0;
    var c = wordClass(t[i], big);
    while (i > 0 && wordClass(t[i - 1], big) === c)
        i--;
    return i;
}
function wordEnd(t, p, big) {
    var n = t.length;
    var i = p + 1;
    while (i < n && isSpace(t[i]))
        i++;
    if (i >= n)
        return Math.max(0, n - 1);
    var c = wordClass(t[i], big);
    while (i + 1 < n && wordClass(t[i + 1], big) === c)
        i++;
    return i;
}
function prevWordEnd(t, p, big) {
    var i = p;
    var c = wordClass(t[i], big);
    if (c !== 0)
        while (i > 0 && wordClass(t[i - 1], big) === c)
            i--;
    i--;
    while (i >= 0 && isSpace(t[i])) {
        if (t[i] === "\n" && (i === 0 || t[i - 1] === "\n"))
            return i;
        i--;
    }
    return Math.max(0, i);
}
function paraForward(t, p) {
    var n = t.length;
    var i = bol(t, p);
    while (i < n && t[i] === "\n")
        i++;
    while (i < n) {
        var e = eol(t, i);
        if (e >= n)
            return n;
        i = e + 1;
        if (i >= n || t[i] === "\n")
            return i;
    }
    return n;
}
function paraBack(t, p) {
    var i = bol(t, p);
    var empty = function (q) {
        return q >= t.length || t[q] === "\n";
    };
    while (i > 0 && empty(i))
        i = bol(t, i - 1);
    while (i > 0) {
        i = bol(t, i - 1);
        if (empty(i))
            return i;
    }
    return 0;
}
var PAIRS = {
    "(": ")",
    "[": "]",
    "{": "}",
    "<": ">"
};
var CLOSERS = {
    ")": "(",
    "]": "[",
    "}": "{",
    ">": "<"
};
// the bracket matching the one at p (-1 when there is none)
function matchAt(t, p) {
    var c = t[p];
    var other, dir;
    if (PAIRS[c] && c !== "<") {
        other = PAIRS[c];
        dir = 1;
    } else if (CLOSERS[c] && c !== ">") {
        other = CLOSERS[c];
        dir = -1;
    } else
        return -1;
    var depth = 0;
    for (var i = p; i >= 0 && i < t.length; i += dir) {
        if (t[i] === c)
            depth++;
        else if (t[i] === other && --depth === 0)
            return i;
    }
    return -1;
}
function percent(c) {
    var t = c.t;
    if (c.had) {
        // N%: that far down the file
        var line = Math.min(lineCount(t) - 1, Math.max(0, Math.ceil(c.n * lineCount(t) / 100) - 1));
        return firstNonBlank(t, lineStart(t, line));
    }
    var e = eol(t, c.p);
    for (var i = c.p; i < e; i++)
        if ("()[]{}".indexOf(t[i]) >= 0)
            return matchAt(t, i);
    return -1;
}
function findChar(t, p, key, ch, n, repeat) {
    var b = bol(t, p), e = eol(t, p);
    var i = p;
    var fwd = key === "f" || key === "t";
    var till = key === "t" || key === "T";
    // a repeated t or T doesn't stick on the character it stands before
    if (repeat && till) {
        if (fwd && t[i + 1] === ch)
            i++;
        else if (!fwd && t[i - 1] === ch)
            i--;
    }
    for (var k = 0; k < n; k++) {
        if (fwd) {
            i = t.indexOf(ch, i + 1);
            if (i < 0 || i >= e)
                return -1;
        } else {
            i = i > 0 ? t.lastIndexOf(ch, i - 1) : -1;
            if (i < b)
                return -1;
        }
    }
    return till ? (fwd ? i - 1 : i + 1) : i;
}
function vertical(c, by) {
    var t = c.t;
    var v = c.vim;
    var col = v.wantCol;
    if (col === null || col === undefined)
        col = c.p - bol(t, c.p);
    var line = lineOf(t, c.p);
    var to = Math.max(0, Math.min(lineCount(t) - 1, line + by));
    if (to === line && by !== 0)
        return -1;
    var s = lineStart(t, to);
    c.keepCol = col;
    return Math.min(s + col, c.op || v.visual() ? eol(t, s) : lastOn(t, s));
}
function toLine(c, line) {
    var t = c.t;
    return firstNonBlank(t, lineStart(t, Math.max(0, Math.min(lineCount(t) - 1, line))));
}
// down or up by lines to the first non-blank (+ - _): as far as there are
// lines, and nowhere when there are none
function byLines(c, by) {
    var t = c.t;
    var line = lineOf(t, c.p);
    var to = Math.max(0, Math.min(lineCount(t) - 1, line + by));
    if (to === line && by !== 0)
        return -1;
    return toLine(c, to);
}
function repeatMotion(f) {
    return function (c) {
        var p = c.p;
        for (var i = 0; i < c.n; i++) {
            var q = f(c.t, p, c);
            if (q === p || q < 0)
                break;
            p = q;
        }
        // (one that can't go anywhere fails, as b at the top does)
        return p === c.p ? -1 : p;
    };
}
// type: "x" exclusive, "i" inclusive, "l" linewise; jump: the place left
// goes on the jump list
var MOTIONS = {
    "h": {
        type: "x",
        go: function (c) {
            var p = Math.max(bol(c.t, c.p), c.p - c.n);
            return p === c.p ? -1 : p;
        }
    },
    "l": {
        type: "x",
        go: function (c) {
            var end = c.op || c.vim.visual() ? eol(c.t, c.p) : lastOn(c.t, c.p);
            var p = Math.min(end, c.p + c.n);
            return p === c.p ? -1 : p;
        }
    },
    "j": {
        type: "l",
        go: function (c) {
            return vertical(c, c.n);
        }
    },
    "k": {
        type: "l",
        go: function (c) {
            return vertical(c, -c.n);
        }
    },
    "+": {
        type: "l",
        go: function (c) {
            return byLines(c, c.n);
        }
    },
    "-": {
        type: "l",
        go: function (c) {
            return byLines(c, -c.n);
        }
    },
    "_": {
        type: "l",
        go: function (c) {
            return byLines(c, c.n - 1);
        }
    },
    "0": {
        type: "x",
        go: function (c) {
            return bol(c.t, c.p);
        }
    },
    "^": {
        type: "x",
        go: function (c) {
            return firstNonBlank(c.t, c.p);
        }
    },
    "$": {
        type: "i",
        go: function (c) {
            var p = c.p;
            for (var i = 1; i < c.n; i++)
                p = Math.min(c.t.length, eol(c.t, p) + 1);
            c.keepCol = Infinity;
            var e = eol(c.t, p);
            // (an operator takes up to the line's end: one before it, inclusive)
            return c.op ? Math.max(bol(c.t, p), e - 1) : c.vim.visual() ? e : lastOn(c.t, p);
        },
        // d$ on an empty line takes nothing
        empty: function (c) {
            return eol(c.t, c.p) === bol(c.t, c.p);
        }
    },
    "g_": {
        type: "i",
        go: function (c) {
            var e = eol(c.t, c.p);
            var b = bol(c.t, c.p);
            while (e > b && isBlank(c.t[e - 1]))
                e--;
            return Math.max(b, e - 1);
        }
    },
    "|": {
        type: "x",
        go: function (c) {
            return Math.min(lastOn(c.t, c.p), bol(c.t, c.p) + c.n - 1);
        }
    },
    "gg": {
        type: "l",
        jump: true,
        go: function (c) {
            return toLine(c, c.had ? c.n - 1 : 0);
        }
    },
    "G": {
        type: "l",
        jump: true,
        go: function (c) {
            return toLine(c, c.had ? c.n - 1 : lineCount(c.t) - 1);
        }
    },
    "w": {
        type: "x",
        word: true,
        go: repeatMotion(function (t, p) {
            return nextWord(t, p, false);
        })
    },
    "W": {
        type: "x",
        word: true,
        go: repeatMotion(function (t, p) {
            return nextWord(t, p, true);
        })
    },
    "b": {
        type: "x",
        go: repeatMotion(function (t, p) {
            return prevWord(t, p, false);
        })
    },
    "B": {
        type: "x",
        go: repeatMotion(function (t, p) {
            return prevWord(t, p, true);
        })
    },
    "e": {
        type: "i",
        go: repeatMotion(function (t, p) {
            return wordEnd(t, p, false);
        })
    },
    "E": {
        type: "i",
        go: repeatMotion(function (t, p) {
            return wordEnd(t, p, true);
        })
    },
    "ge": {
        type: "i",
        go: repeatMotion(function (t, p) {
            return prevWordEnd(t, p, false);
        })
    },
    "gE": {
        type: "i",
        go: repeatMotion(function (t, p) {
            return prevWordEnd(t, p, true);
        })
    },
    "}": {
        type: "x",
        jump: true,
        go: repeatMotion(paraForward)
    },
    "{": {
        type: "x",
        jump: true,
        go: repeatMotion(paraBack)
    },
    "%": {
        type: "i",
        jump: true,
        go: percent
    },
    "f": {
        type: "i",
        arg: true,
        go: function (c) {
            lastFind = {
                key: c.key,
                ch: c.arg
            };
            return findChar(c.t, c.p, c.key, c.arg, c.n, false);
        }
    },
    "t": {
        type: "i",
        arg: true,
        go: function (c) {
            lastFind = {
                key: c.key,
                ch: c.arg
            };
            return findChar(c.t, c.p, c.key, c.arg, c.n, false);
        }
    },
    "F": {
        type: "x",
        arg: true,
        go: function (c) {
            lastFind = {
                key: c.key,
                ch: c.arg
            };
            return findChar(c.t, c.p, c.key, c.arg, c.n, false);
        }
    },
    "T": {
        type: "x",
        arg: true,
        go: function (c) {
            lastFind = {
                key: c.key,
                ch: c.arg
            };
            return findChar(c.t, c.p, c.key, c.arg, c.n, false);
        }
    },
    ";": {
        type: "i",
        go: function (c) {
            if (!lastFind)
                return -1;
            c.type = lastFind.key === "f" || lastFind.key === "t" ? "i" : "x";
            return findChar(c.t, c.p, lastFind.key, lastFind.ch, c.n, true);
        }
    },
    ",": {
        type: "i",
        go: function (c) {
            if (!lastFind)
                return -1;
            var back = {
                f: "F",
                F: "f",
                t: "T",
                T: "t"
            }[lastFind.key];
            c.type = back === "f" || back === "t" ? "i" : "x";
            return findChar(c.t, c.p, back, lastFind.ch, c.n, true);
        }
    },
    "H": {
        type: "l",
        jump: true,
        go: function (c) {
            var v = c.vim.host.view();
            return toLine(c, Math.min(lineOf(c.t, v.bottom), lineOf(c.t, v.top) + c.n - 1));
        }
    },
    "M": {
        type: "l",
        jump: true,
        go: function (c) {
            var v = c.vim.host.view();
            return toLine(c, Math.floor((lineOf(c.t, v.top) + lineOf(c.t, v.bottom)) / 2));
        }
    },
    "L": {
        type: "l",
        jump: true,
        go: function (c) {
            var v = c.vim.host.view();
            return toLine(c, Math.max(lineOf(c.t, v.top), lineOf(c.t, v.bottom) - c.n + 1));
        }
    },
    "n": {
        type: "x",
        jump: true,
        go: function (c) {
            return c.vim.searchNext(c.p, c.n, false);
        }
    },
    "N": {
        type: "x",
        jump: true,
        go: function (c) {
            return c.vim.searchNext(c.p, c.n, true);
        }
    },
    "*": {
        type: "x",
        jump: true,
        go: function (c) {
            return c.vim.searchWord(c.p, c.n, true, true);
        }
    },
    "#": {
        type: "x",
        jump: true,
        go: function (c) {
            return c.vim.searchWord(c.p, c.n, false, true);
        }
    },
    "g*": {
        type: "x",
        jump: true,
        go: function (c) {
            return c.vim.searchWord(c.p, c.n, true, false);
        }
    },
    "g#": {
        type: "x",
        jump: true,
        go: function (c) {
            return c.vim.searchWord(c.p, c.n, false, false);
        }
    },
    "'": {
        type: "l",
        arg: true,
        jump: true,
        go: function (c) {
            var p = c.vim.markAt(c.arg);
            return p < 0 ? -1 : firstNonBlank(c.t, Math.min(p, c.t.length));
        }
    },
    "`": {
        type: "x",
        arg: true,
        jump: true,
        go: function (c) {
            var p = c.vim.markAt(c.arg);
            return p < 0 ? -1 : Math.min(p, c.t.length);
        }
    }
};
// cw and cW on a word: to its end, staying on a last character
function changeWord(big) {
    return {
        type: "i",
        go: function (c) {
            var t = c.t;
            var p = c.p;
            for (var i = 0; i < c.n; i++) {
                if (i === 0 && wordClass(t[p], big) !== 0 && wordClass(t[p + 1], big) !== wordClass(t[p], big))
                    continue;
                p = wordEnd(t, p, big);
            }
            return p;
        }
    };
}
var CHANGE_WORD = changeWord(false);
var CHANGE_BIG_WORD = changeWord(true);
// a search after an operator (d/pat<CR>): the line opens, the operator
// runs when it is entered
var SEARCH_MOTIONS = {
    "/": {
        type: "x",
        search: true
    },
    "?": {
        type: "x",
        search: true
    }
};
// other names for the same motions
var ALIASES = {
    "<Left>": "h",
    "<BS>": "h",
    "<C-h>": "h",
    "<Right>": "l",
    " ": "l",
    "<Down>": "j",
    "<C-n>": "j",
    "<C-j>": "j",
    "gj": "j",
    "<Up>": "k",
    "<C-p>": "k",
    "gk": "k",
    "<CR>": "+",
    "<Home>": "0",
    "<End>": "$",
    "g0": "0",
    "g$": "$",
    "g^": "^"
};

// ---- text objects ------------------------------------------------------------
// each: (t, p, around, count) -> {start, end (one past), lines} or null
function wordObject(big) {
    return function (t, p, around, count) {
        var b = bol(t, p), e = eol(t, p);
        if (b === e)
            return null;
        p = Math.min(p, e - 1);
        // the run of one class (a word, other characters, blanks) round i
        var back = function (i) {
            var cl = wordClass(t[i], big);
            while (i > b && wordClass(t[i - 1], big) === cl)
                i--;
            return i;
        };
        var past = function (i) {
            var cl = wordClass(t[i], big);
            while (i < e && wordClass(t[i], big) === cl)
                i++;
            return i;
        };
        var s = back(p), x = p;
        if (!around) {
            // iw: each run counts, blanks too
            for (var n = 0; n < count && x < e; n++)
                x = past(x);
            return {
                start: s,
                end: x
            };
        }
        var trailing = false;
        if (wordClass(t[p], big) === 0) {
            // on blanks: they and the word after, then words with their blanks
            x = past(x);
            for (var k = 0; k < count && x < e; k++) {
                x = past(x);
                if (k < count - 1 && x < e && wordClass(t[x], big) === 0)
                    x = past(x);
            }
            trailing = true;
        } else {
            for (var m = 0; m < count && x < e; m++) {
                if (wordClass(t[x], big) === 0)
                    x = past(x);
                x = past(x);
                trailing = x < e && wordClass(t[x], big) === 0;
                if (trailing)
                    x = past(x);
            }
        }
        // no blanks after the last word: the ones before the first instead
        if (!trailing && s > b && wordClass(t[s - 1], big) === 0)
            s = back(s - 1);
        return {
            start: s,
            end: x
        };
    };
}
// the quote at or after i on the line [i, e) that isn't escaped, -1 if none
function nextQuote(t, i, e, q) {
    for (; i < e; i++) {
        if (t[i] === "\\" && q !== "`")
            i++;
        else if (t[i] === q)
            return i;
    }
    return -1;
}
function quoteObject(q) {
    // as Vim finds a quoted string: on a quote, the pairs are counted from
    // the line's start; off one, the quotes either side of the cursor (or
    // the first pair after it, with none before)
    return function (t, p, around) {
        var b = bol(t, p), e = eol(t, p);
        var open = -1, close = -1;
        var escaped = function (i) {
            var n = 0;
            while (i - 1 - n >= b && t[i - 1 - n] === "\\")
                n++;
            return q !== "`" && n % 2 === 1;
        };
        if (t[p] === q && !escaped(p)) {
            var i = b;
            while (true) {
                open = nextQuote(t, i, e, q);
                if (open < 0 || open > p)
                    return null;
                close = nextQuote(t, open + 1, e, q);
                if (close < 0)
                    return null;
                if (open <= p && p <= close)
                    break;
                i = close + 1;
            }
        } else {
            for (var k = p - 1; k >= b; k--)
                if (t[k] === q && !escaped(k)) {
                    open = k;
                    break;
                }
            if (open < 0)
                open = nextQuote(t, p, e, q);
            if (open < 0)
                return null;
            close = nextQuote(t, open + 1, e, q);
            if (close < 0)
                return null;
        }
        if (!around)
            return {
                start: open + 1,
                end: close
            };
        var s = open, x = close + 1;
        if (x < e && isBlank(t[x]))
            while (x < e && isBlank(t[x]))
                x++;
        else
            while (s > b && isBlank(t[s - 1]))
                s--;
        return {
            start: s,
            end: x
        };
    };
}
function bracketObject(open) {
    var close = PAIRS[open];
    return function (t, p, around, count) {
        var s = -1;
        var from = p;
        for (var n = 0; n < count; n++) {
            var depth = 0;
            s = -1;
            for (var i = from; i >= 0; i--) {
                if (t[i] === close && i !== from)
                    depth++;
                else if (t[i] === open) {
                    if (depth === 0) {
                        s = i;
                        break;
                    }
                    depth--;
                }
            }
            if (s < 0) {
                // not inside one: the next on the line (as Vim does now)
                if (n > 0)
                    return null;
                var at = t.indexOf(open, p);
                if (at < 0 || at >= eol(t, p))
                    return null;
                s = at;
            }
            from = s - 1;
        }
        var d = 0, x = -1;
        for (var j = s; j < t.length; j++) {
            if (t[j] === open)
                d++;
            else if (t[j] === close && --d === 0) {
                x = j;
                break;
            }
        }
        if (x < 0)
            return null;
        if (around)
            return {
                start: s,
                end: x + 1
            };
        var a = s + 1, z = x;
        // a block on lines of its own: the lines inside
        if (t[a] === "\n") {
            var k = z;
            while (k > a && isBlank(t[k - 1]))
                k--;
            if (k > a + 1 && t[k - 1] === "\n")
                return {
                    start: a + 1,
                    end: k - 1,
                    lines: true
                };
        }
        return {
            start: a,
            end: z
        };
    };
}
function tagObject(t, p, around, count) {
    var re = /<(\/?)([A-Za-z][\w:.-]*)(?:"[^"]*"|'[^']*'|[^>"'])*?(\/?)>/g;
    var stack = [];
    var pairs = [];
    var m;
    while ((m = re.exec(t)) !== null) {
        if (m[3] === "/")
            continue;
        if (m[1] === "") {
            stack.push({
                name: m[2],
                start: m.index,
                inner: m.index + m[0].length
            });
        } else {
            for (var i = stack.length - 1; i >= 0; i--)
                if (stack[i].name === m[2]) {
                    pairs.push({
                        start: stack[i].start,
                        inner: stack[i].inner,
                        innerEnd: m.index,
                        end: m.index + m[0].length
                    });
                    stack.length = i;
                    break;
                }
        }
    }
    // the pairs round the cursor, innermost first
    var round = pairs.filter(function (q) {
        return q.start <= p && p < q.end;
    }).sort(function (a, b) {
        return (a.end - a.start) - (b.end - b.start);
    });
    var q = round[count - 1];
    if (!q)
        return null;
    return around ? {
        start: q.start,
        end: q.end
    } : {
        start: q.inner,
        end: q.innerEnd
    };
}
function paragraphObject(t, p, around, count) {
    // by lines: runs of blank and of non-blank ones
    var lines = t.split("\n");
    // (the empty line after a last line break is no line)
    if (lines.length > 1 && lines[lines.length - 1] === "")
        lines.pop();
    var blank = function (i) {
        return /^[ \t]*$/.test(lines[i]);
    };
    var n = lines.length;
    var first = Math.min(lineOf(t, p), n - 1);
    var runEnd = function (i) {
        var k = blank(i);
        while (i < n && blank(i) === k)
            i++;
        return i;
    };
    var s = first;
    while (s > 0 && blank(s - 1) === blank(first))
        s--;
    var x = s;
    var units = around ? count * 2 : count;
    var ran = 0;
    for (; ran < units && x < n; ran++)
        x = runEnd(x);
    // ap with no blank lines after the paragraph: the ones before it
    if (around && !blank(first) && ran < units && s > 0) {
        while (s > 0 && blank(s - 1))
            s--;
    }
    var start = lineStart(t, s);
    var end = x >= n ? t.length : lineStart(t, x);
    return {
        start: start,
        end: end,
        lines: true
    };
}
var OBJECTS = {
    "w": wordObject(false),
    "W": wordObject(true),
    "\"": quoteObject("\""),
    "'": quoteObject("'"),
    "`": quoteObject("`"),
    "(": bracketObject("("),
    ")": bracketObject("("),
    "b": bracketObject("("),
    "[": bracketObject("["),
    "]": bracketObject("["),
    "{": bracketObject("{"),
    "}": bracketObject("{"),
    "B": bracketObject("{"),
    "<": bracketObject("<"),
    ">": bracketObject("<"),
    "t": tagObject,
    "p": paragraphObject
};

// ---- patterns -----------------------------------------------------------------
// A Vim pattern (magic, or \v very magic) as a JavaScript one: \( \) \| \+
// \? \= \{ are the operators and the bare characters themselves, \< and \>
// are word edges. {source, flags (case)}; \c and \C set the case, else
// smartcase or ignorecase as given.
function pattern(p, ignoreCase, smartCase) {
    var out = "";
    var very = false;
    var ci = ignoreCase && !(smartCase && /[A-Z]/.test(p.replace(/\\./g, "")));
    for (var i = 0; i < p.length; i++) {
        var c = p[i];
        if (c === "\\") {
            var d = p[++i];
            if (d === undefined) {
                out += "\\\\";
                break;
            }
            if (d === "v")
                very = true;
            else if (d === "m" || d === "M" || d === "V")
                very = false;
            else if (d === "c")
                ci = true;
            else if (d === "C")
                ci = false;
            else if (d === "<" || d === ">")
                out += very ? "\\" + d : "\\b";
            else if ("(){}|+?=".indexOf(d) >= 0)
                out += very ? "\\" + d : d === "=" ? "?" : d;
            else if (d === "/")
                out += "\\/";
            else
                out += "\\" + d;
        } else if (very) {
            out += c === "<" || c === ">" ? "\\b" : c === "=" ? "?" : c;
        } else if ("(){}|+?".indexOf(c) >= 0)
            out += "\\" + c;
        else
            out += c;
    }
    return {
        source: out,
        ci: ci
    };
}
function escapeRegex(s) {
    return s.replace(/[.*+?^${}()|[\]\\\/]/g, "\\$&");
}
// a Vim replacement as a JavaScript one: & and \0 the match, \1 a group,
// \n a line break, \r too
function replacement(r) {
    var out = "";
    for (var i = 0; i < r.length; i++) {
        var c = r[i];
        if (c === "\\") {
            var d = r[++i];
            if (d === undefined)
                out += "\\";
            else if (d >= "1" && d <= "9")
                out += "$" + d;
            else if (d === "0")
                out += "$&";
            else if (d === "n" || d === "r")
                out += "\n";
            else if (d === "t")
                out += "\t";
            else if (d === "&")
                out += "&";
            else
                out += d;
        } else if (c === "&")
            out += "$&";
        else if (c === "$")
            out += "$$";
        else
            out += c;
    }
    return out;
}

// ---- the tables' trees --------------------------------------------------------
function tree(tables) {
    var root = {
        next: {}
    };
    tables.forEach(function (table) {
        Object.keys(table.entries).forEach(function (name) {
            var keys = keysOf(name);
            var node = root;
            keys.forEach(function (k) {
                if (!node.next[k])
                    node.next[k] = {
                        next: {}
                    };
                node = node.next[k];
            });
            if (!node.entry)
                node.entry = {
                    kind: table.kind,
                    name: name,
                    def: table.entries[name]
                };
        });
    });
    return root;
}
// the command at keys[i]: {entry, next}, "more" (it isn't whole yet) or null
function lookup(root, keys, i) {
    var node = root;
    for (var k = i; k < keys.length; k++) {
        node = node.next[keys[k]];
        if (!node)
            return null;
        if (node.entry)
            return {
                entry: node.entry,
                next: k + 1
            };
    }
    return "more";
}

// ---- operators ----------------------------------------------------------------
// each: (vim, range, c) with range {start, end (one past), lines}; they
// leave the cursor where Vim does
var OPERATORS = {
    "d": {
        run: function (v, r, c) {
            var t = v.text();
            // over more than one line, from the first line's indentation to
            // the last one's end: whole lines (2D, d/x in some places)
            if (!r.lines && !c.visual && lineOf(t, r.start) < lineOf(t, Math.max(r.start, r.end - 1)) && /^[ \t]*$/.test(t.slice(r.end, eol(t, r.end))) && r.start <= firstNonBlank(t, r.start))
                r = {
                    start: bol(t, r.start),
                    end: Math.min(t.length, eol(t, r.end) + 1),
                    lines: true
                };
            v.remove(r, c.reg);
        }
    },
    "y": {
        keep: true,
        run: function (v, r, c) {
            var t = v.text();
            v.store(c.reg, v.taken(t, r), r.lines, true);
            var p = v.pos;
            // (from visual mode: to the start of what was taken)
            if (c.visual)
                p = r.start;
            else if (r.lines) {
                if (bol(t, p) !== bol(t, r.start))
                    p = Math.min(bol(t, r.start) + (p - bol(t, p)), lastOn(t, r.start));
            } else
                p = r.start;
            v.place(p);
        }
    },
    "c": {
        insert: true,
        run: function (v, r, c) {
            var t = v.text();
            if (r.lines) {
                // the lines' text goes, one line stays with the first's indentation
                var s = bol(t, r.start);
                var e = eol(t, Math.max(r.start, r.end - 1));
                if (r.end > r.start && t[r.end - 1] === "\n")
                    e = r.end - 1;
                var indent = t.slice(s, firstNonBlank(t, s));
                v.store(c.reg, t.slice(s, e) + "\n", true, false);
                v.edit(s, e, indent);
                v.pos = s + indent.length;
                v.autoIndent = indent !== "" ? s : -1;
            } else {
                v.store(c.reg, t.slice(r.start, r.end), false, false);
                v.edit(r.start, r.end, "");
                v.pos = r.start;
            }
            v.startInsert("insert");
        }
    },
    ">": {
        lines: true,
        run: function (v, r, c) {
            v.shift(r, c.times || 1);
        }
    },
    "<": {
        lines: true,
        run: function (v, r, c) {
            v.shift(r, -(c.times || 1));
        }
    },
    "=": {
        lines: true,
        run: function (v, r) {
            var t = v.text();
            v.place(firstNonBlank(t, r.start));
            v.say(v.host.action("format") || "");
        }
    },
    "gu": {
        run: function (v, r) {
            v.mapText(r, function (s) {
                return s.toLowerCase();
            });
        }
    },
    "gU": {
        run: function (v, r) {
            v.mapText(r, function (s) {
                return s.toUpperCase();
            });
        }
    },
    "g~": {
        run: function (v, r) {
            v.mapText(r, swapCase);
        }
    },
    "gc": {
        lines: true,
        run: function (v, r) {
            var t = v.text();
            var last = Math.max(r.start, r.end - 1);
            v.host.comment(bol(t, r.start), eol(t, t[last] === "\n" && last > r.start ? last - 1 : last));
            v.touch();
            v.place(firstNonBlank(v.text(), Math.min(r.start, v.text().length)));
        }
    }
};
function swapCase(s) {
    var out = "";
    for (var i = 0; i < s.length; i++) {
        var c = s[i];
        var u = c.toUpperCase();
        out += c === u ? c.toLowerCase() : u;
    }
    return out;
}

// ---- normal mode's own commands -------------------------------------------------
// change: it edits (the dot repeats it, u undoes it)
var NORMAL = {
    "x": {
        change: true,
        run: function (v, c) {
            var t = v.text();
            var e = eol(t, v.pos);
            if (v.pos >= e)
                return false;
            v.remove({
                start: v.pos,
                end: Math.min(e, v.pos + c.n)
            }, c.reg);
        }
    },
    "<Del>": {
        change: true,
        run: function (v, c) {
            return NORMAL["x"].run(v, c);
        }
    },
    "X": {
        change: true,
        run: function (v, c) {
            var t = v.text();
            var b = bol(t, v.pos);
            if (v.pos <= b)
                return false;
            v.remove({
                start: Math.max(b, v.pos - c.n),
                end: v.pos
            }, c.reg);
        }
    },
    "s": {
        change: true,
        run: function (v, c) {
            var t = v.text();
            var e = eol(t, v.pos);
            OPERATORS["c"].run(v, {
                start: v.pos,
                end: Math.min(e, v.pos + c.n)
            }, c);
        }
    },
    "S": {
        change: true,
        run: function (v, c) {
            OPERATORS["c"].run(v, v.linesFrom(v.pos, c.n), c);
        }
    },
    "D": {
        change: true,
        run: function (v, c) {
            var t = v.text();
            var p = v.pos;
            for (var i = 1; i < c.n; i++)
                p = Math.min(t.length, eol(t, p) + 1);
            OPERATORS["d"].run(v, {
                start: v.pos,
                end: eol(t, p)
            }, c);
        }
    },
    "C": {
        change: true,
        run: function (v, c) {
            var t = v.text();
            var p = v.pos;
            for (var i = 1; i < c.n; i++)
                p = Math.min(t.length, eol(t, p) + 1);
            OPERATORS["c"].run(v, {
                start: v.pos,
                end: eol(t, p)
            }, c);
        }
    },
    "Y": {
        run: function (v, c) {
            OPERATORS["y"].run(v, v.linesFrom(v.pos, c.n), c);
        }
    },
    "p": {
        change: true,
        run: function (v, c) {
            v.put(c, true);
        }
    },
    "P": {
        change: true,
        run: function (v, c) {
            v.put(c, false);
        }
    },
    "gp": {
        change: true,
        run: function (v, c) {
            v.put(c, true, true);
        }
    },
    "gP": {
        change: true,
        run: function (v, c) {
            v.put(c, false, true);
        }
    },
    "r": {
        change: true,
        arg: true,
        run: function (v, c) {
            var t = v.text();
            var e = eol(t, v.pos);
            if (v.pos + c.n > e)
                return false;
            if (c.arg === "<CR>") {
                v.edit(v.pos, v.pos + c.n, "\n");
                v.place(v.pos + 1);
                return;
            }
            if (c.arg.length !== 1)
                return false;
            v.edit(v.pos, v.pos + c.n, c.arg.repeat(c.n));
            v.place(v.pos + c.n - 1);
        }
    },
    "R": {
        change: true,
        run: function (v, c) {
            v.insertCount = c.n;
            v.startInsert("replace");
        }
    },
    "i": {
        change: true,
        run: function (v, c) {
            v.insertCount = c.n;
            v.startInsert("insert");
        }
    },
    "<Insert>": {
        change: true,
        run: function (v, c) {
            v.insertCount = c.n;
            v.startInsert("insert");
        }
    },
    "a": {
        change: true,
        run: function (v, c) {
            var t = v.text();
            v.insertCount = c.n;
            v.pos = Math.min(eol(t, v.pos), v.pos + 1);
            v.startInsert("insert");
        }
    },
    "I": {
        change: true,
        run: function (v, c) {
            v.insertCount = c.n;
            v.pos = firstNonBlank(v.text(), v.pos);
            v.startInsert("insert");
        }
    },
    "gI": {
        change: true,
        run: function (v, c) {
            v.insertCount = c.n;
            v.pos = bol(v.text(), v.pos);
            v.startInsert("insert");
        }
    },
    "A": {
        change: true,
        run: function (v, c) {
            v.insertCount = c.n;
            v.pos = eol(v.text(), v.pos);
            v.startInsert("insert");
        }
    },
    "o": {
        change: true,
        run: function (v, c) {
            var t = v.text();
            var e = eol(t, v.pos);
            var indent = t.slice(bol(t, v.pos), firstNonBlank(t, v.pos));
            // one level more after an opener, as Enter gives
            if (/[{(\[][ \t]*$/.test(t.slice(bol(t, v.pos), e)))
                indent += v.host.indentUnit();
            v.edit(e, e, "\n" + indent);
            v.pos = e + 1 + indent.length;
            v.autoIndent = indent !== "" ? e + 1 : -1;
            v.insertCount = c.n;
            v.insertLines = true;
            v.startInsert("insert");
        }
    },
    "O": {
        change: true,
        run: function (v, c) {
            var t = v.text();
            var b = bol(t, v.pos);
            var indent = t.slice(b, firstNonBlank(t, v.pos));
            v.edit(b, b, indent + "\n");
            v.pos = b + indent.length;
            v.autoIndent = indent !== "" ? b : -1;
            v.insertCount = c.n;
            v.insertLines = true;
            v.startInsert("insert");
        }
    },
    "J": {
        change: true,
        run: function (v, c) {
            v.join(v.pos, Math.max(2, c.n), true);
        }
    },
    "gJ": {
        change: true,
        run: function (v, c) {
            v.join(v.pos, Math.max(2, c.n), false);
        }
    },
    "~": {
        change: true,
        run: function (v, c) {
            var t = v.text();
            var e = eol(t, v.pos);
            if (v.pos >= e)
                return false;
            var x = Math.min(e, v.pos + c.n);
            v.edit(v.pos, x, swapCase(t.slice(v.pos, x)));
            v.place(x);
        }
    },
    "<C-a>": {
        change: true,
        run: function (v, c) {
            return v.addTo(c.n);
        }
    },
    "<C-x>": {
        change: true,
        run: function (v, c) {
            return v.addTo(-c.n);
        }
    },
    "u": {
        run: function (v, c) {
            for (var i = 0; i < c.n; i++)
                v.undo();
        }
    },
    "<C-r>": {
        run: function (v, c) {
            for (var i = 0; i < c.n; i++)
                v.redo();
        }
    },
    ".": {
        run: function (v, c) {
            return v.repeat(c.had ? c.n : 0);
        }
    },
    "v": {
        run: function (v) {
            v.startVisual("visual");
        }
    },
    "V": {
        run: function (v) {
            v.startVisual("vline");
        }
    },
    "gn": {
        run: function (v) {
            return v.selectMatch(false);
        }
    },
    "gN": {
        run: function (v) {
            return v.selectMatch(true);
        }
    },
    "gv": {
        run: function (v) {
            if (!v.lastVisual)
                return false;
            var n = v.text().length;
            v.anchor = Math.min(n, v.lastVisual.anchor);
            v.pos = Math.min(n, v.lastVisual.pos);
            v.mode = v.lastVisual.mode;
            v.show();
        }
    },
    "m": {
        arg: true,
        run: function (v, c) {
            if (!/^[a-zA-Z]$/.test(c.arg))
                return false;
            v.marks[c.arg] = v.pos;
        }
    },
    ":": {
        run: function (v, c) {
            v.openLine(":", c.had ? ".,.+" + (c.n - 1) : "");
        }
    },
    "/": {
        run: function (v) {
            v.openLine("/", "");
        }
    },
    "?": {
        run: function (v) {
            v.openLine("?", "");
        }
    },
    "<C-d>": {
        run: function (v, c) {
            v.page(c.had ? c.n : Math.max(1, Math.floor(v.host.view().rows / 2)));
        }
    },
    "<C-u>": {
        run: function (v, c) {
            v.page(-(c.had ? c.n : Math.max(1, Math.floor(v.host.view().rows / 2))));
        }
    },
    "<C-f>": {
        run: function (v, c) {
            v.page(c.n * Math.max(1, v.host.view().rows - 2));
        }
    },
    "<C-b>": {
        run: function (v, c) {
            v.page(-c.n * Math.max(1, v.host.view().rows - 2));
        }
    },
    "<PageDown>": {
        run: function (v, c) {
            v.page(c.n * Math.max(1, v.host.view().rows - 2));
        }
    },
    "<PageUp>": {
        run: function (v, c) {
            v.page(-c.n * Math.max(1, v.host.view().rows - 2));
        }
    },
    "<C-e>": {
        run: function (v, c) {
            v.scroll(c.n);
        }
    },
    "<C-y>": {
        run: function (v, c) {
            v.scroll(-c.n);
        }
    },
    "zz": {
        run: function (v) {
            v.host.scrollTo(v.pos, "centre");
        }
    },
    "z.": {
        run: function (v) {
            v.host.scrollTo(v.pos, "centre");
            v.place(firstNonBlank(v.text(), v.pos));
        }
    },
    "zt": {
        run: function (v) {
            v.host.scrollTo(v.pos, "top");
        }
    },
    "z<CR>": {
        run: function (v) {
            v.host.scrollTo(v.pos, "top");
            v.place(firstNonBlank(v.text(), v.pos));
        }
    },
    "zb": {
        run: function (v) {
            v.host.scrollTo(v.pos, "bottom");
        }
    },
    "z-": {
        run: function (v) {
            v.host.scrollTo(v.pos, "bottom");
            v.place(firstNonBlank(v.text(), v.pos));
        }
    },
    "gt": {
        run: function (v, c) {
            v.host.action(c.had ? "tab" : "tabNext", c.n);
        }
    },
    "gT": {
        run: function (v, c) {
            for (var i = 0; i < c.n; i++)
                v.host.action("tabPrev");
        }
    },
    "gd": {
        run: function (v) {
            v.jumped();
            v.host.action("definition", v.pos);
        }
    },
    "gD": {
        run: function (v) {
            v.jumped();
            v.host.action("definition", v.pos);
        }
    },
    "<C-]>": {
        run: function (v) {
            v.jumped();
            v.host.action("definition", v.pos);
        }
    },
    "K": {
        run: function (v) {
            v.host.action("hover", v.pos);
        }
    },
    "gl": {
        run: function (v) {
            v.host.action("faultCard", v.pos);
        }
    },
    "]d": {
        run: function (v) {
            v.jumped();
            v.host.action("faultNext");
            v.sync();
        }
    },
    "[d": {
        run: function (v) {
            v.jumped();
            v.host.action("faultPrev");
            v.sync();
        }
    },
    "<C-o>": {
        run: function (v) {
            v.host.action("jumpBack");
            v.sync();
        }
    },
    "<C-i>": {
        run: function (v) {
            v.host.action("jumpForward");
            v.sync();
        }
    },
    "<Tab>": {
        run: function (v) {
            v.host.action("jumpForward");
            v.sync();
        }
    },
    // windows: the editor's split panes (EditorPane.windowKey), and past
    // them the tree (h) and the vty (j)
    "<C-w>h": {
        run: function (v) {
            v.say(v.host.action("window", "left") || "");
        }
    },
    "<C-w><C-h>": {
        run: function (v) {
            v.say(v.host.action("window", "left") || "");
        }
    },
    "<C-w>j": {
        run: function (v) {
            v.say(v.host.action("window", "down") || "");
        }
    },
    "<C-w><C-j>": {
        run: function (v) {
            v.say(v.host.action("window", "down") || "");
        }
    },
    "<C-w>k": {
        run: function (v) {
            v.say(v.host.action("window", "up") || "");
        }
    },
    "<C-w><C-k>": {
        run: function (v) {
            v.say(v.host.action("window", "up") || "");
        }
    },
    "<C-w>l": {
        run: function (v) {
            v.say(v.host.action("window", "right") || "");
        }
    },
    "<C-w><C-l>": {
        run: function (v) {
            v.say(v.host.action("window", "right") || "");
        }
    },
    "<C-w>w": {
        run: function (v) {
            v.say(v.host.action("window", "next") || "");
        }
    },
    "<C-w><C-w>": {
        run: function (v) {
            v.say(v.host.action("window", "next") || "");
        }
    },
    "<C-w>W": {
        run: function (v) {
            v.say(v.host.action("window", "next") || "");
        }
    },
    "<C-w>p": {
        run: function (v) {
            v.say(v.host.action("window", "next") || "");
        }
    },
    "<C-w><C-p>": {
        run: function (v) {
            v.say(v.host.action("window", "next") || "");
        }
    },
    "<C-w>v": {
        run: function (v) {
            v.say(v.host.action("window", "beside") || "");
        }
    },
    "<C-w><C-v>": {
        run: function (v) {
            v.say(v.host.action("window", "beside") || "");
        }
    },
    "<C-w>s": {
        run: function (v) {
            v.say(v.host.action("window", "below") || "");
        }
    },
    "<C-w><C-s>": {
        run: function (v) {
            v.say(v.host.action("window", "below") || "");
        }
    },
    "<C-w>o": {
        run: function (v) {
            v.say(v.host.action("window", "only") || "");
        }
    },
    "<C-w><C-o>": {
        run: function (v) {
            v.say(v.host.action("window", "only") || "");
        }
    },
    "<C-w>c": {
        run: function (v) {
            v.say(v.host.action("window", "close") || "");
        }
    },
    "<C-w><C-c>": {
        run: function (v) {
            v.say(v.host.action("window", "close") || "");
        }
    },
    "<C-w>q": {
        run: function (v) {
            v.say(v.host.action("window", "close") || "");
        }
    },
    "<C-w><C-q>": {
        run: function (v) {
            v.say(v.host.action("window", "close") || "");
        }
    },
    "ZZ": {
        run: function (v) {
            v.say(v.host.action("saveClose") || "");
        }
    },
    // q{register} records the keys into it (q again stops), @{register}
    // plays them, @@ the last again, @: the last : line
    "q": {
        arg: true,
        run: function (v, c) {
            if (!/^[a-zA-Z0-9"]$/.test(c.arg))
                return false;
            v.macro = c.arg;
            v.macroKeys = [];
        }
    },
    "@": {
        arg: true,
        run: function (v, c) {
            var reg = c.arg === "@" ? v.lastMacro : c.arg;
            if (!reg)
                return false;
            if (reg === ":") {
                var h = history[":"];
                if (h.length === 0)
                    return false;
                v.lastMacro = ":";
                for (var n = 0; n < c.n; n++)
                    v.ex(h[h.length - 1]);
                return;
            }
            var item = registers[reg.toLowerCase()] || (reg === "\"" ? registers["\""] : null);
            if (!item || (v.playing || 0) > 20)
                return false;
            v.lastMacro = reg;
            var keys = keysOf(item.text);
            v.playing = (v.playing || 0) + 1;
            try {
                for (var i = 0; i < c.n; i++)
                    v.run(keys);
            } finally {
                v.playing--;
            }
        }
    },
    "ZQ": {
        run: function (v) {
            v.host.action("closeNow");
        }
    },
    "<C-l>": {
        run: function (v) {
            v.host.highlight("", false);
        }
    },
    "<C-g>": {
        run: function (v) {
            var t = v.text();
            v.say("\"" + v.host.action("name") + "\" " + lineCount(t) + " lines --" + Math.round(100 * (lineOf(t, v.pos) + 1) / lineCount(t)) + "%--");
        }
    },
    "ga": {
        run: function (v) {
            var ch = v.text()[v.pos];
            if (ch === undefined || ch === "\n")
                return false;
            var n = v.text().codePointAt(v.pos);
            v.say("<" + String.fromCodePoint(n) + "> " + n + ", Hex " + n.toString(16) + ", Oct " + n.toString(8));
        }
    },
    "&": {
        change: true,
        run: function (v) {
            return v.ex("s");
        }
    }
};
// visual mode's own (the motions, the objects and the operators besides)
var VISUAL = {
    "<Esc>": {
        run: function (v) {
            v.endVisual();
        }
    },
    "<C-[>": {
        run: function (v) {
            v.endVisual();
        }
    },
    "<C-c>": {
        run: function (v) {
            v.endVisual();
        }
    },
    "v": {
        run: function (v) {
            if (v.mode === "visual")
                v.endVisual();
            else {
                v.mode = "visual";
                v.show();
            }
        }
    },
    "V": {
        run: function (v) {
            if (v.mode === "vline")
                v.endVisual();
            else {
                v.mode = "vline";
                v.show();
            }
        }
    },
    "o": {
        run: function (v) {
            var a = v.anchor;
            v.anchor = v.pos;
            v.pos = a;
            v.show();
        }
    },
    "O": {
        run: function (v) {
            VISUAL["o"].run(v);
        }
    },
    "x": {
        op: "d"
    },
    "<Del>": {
        op: "d"
    },
    "X": {
        op: "d",
        lines: true
    },
    "D": {
        op: "d",
        lines: true
    },
    "s": {
        op: "c"
    },
    "S": {
        op: "c",
        lines: true
    },
    "C": {
        op: "c",
        lines: true
    },
    "R": {
        op: "c",
        lines: true
    },
    "Y": {
        op: "y",
        lines: true
    },
    "u": {
        op: "gu"
    },
    "U": {
        op: "gU"
    },
    "~": {
        op: "g~"
    },
    "J": {
        change: true,
        run: function (v) {
            var t = v.text();
            var r = v.visualRange();
            var lines = lineOf(t, Math.max(r.start, r.end - 1)) - lineOf(t, r.start) + 1;
            v.endVisual();
            v.join(r.start, Math.max(2, lines), true);
        }
    },
    "gJ": {
        change: true,
        run: function (v) {
            var t = v.text();
            var r = v.visualRange();
            var lines = lineOf(t, Math.max(r.start, r.end - 1)) - lineOf(t, r.start) + 1;
            v.endVisual();
            v.join(r.start, Math.max(2, lines), false);
        }
    },
    "r": {
        change: true,
        arg: true,
        run: function (v, c) {
            if (c.arg.length !== 1)
                return false;
            var r = v.visualRange();
            v.endVisual();
            v.mapText(r, function (s) {
                return s.replace(/[^\n]/g, c.arg);
            });
        }
    },
    "p": {
        change: true,
        run: function (v, c) {
            v.putOver(c, true);
        }
    },
    "P": {
        change: true,
        run: function (v, c) {
            v.putOver(c, false);
        }
    },
    "I": {
        change: true,
        run: function (v) {
            // (as Vim: at the area's start, a line's start in V)
            var r = v.visualRange();
            v.endVisual();
            v.pos = r.start;
            v.startInsert("insert");
        }
    },
    "A": {
        change: true,
        run: function (v) {
            // (as Vim: after the area's end, unless it starts and ends in
            // one column; in V at the last line's start)
            var t = v.text();
            var r = v.visualRange();
            var last = Math.max(r.start, r.end - 1);
            var same = r.lines || (r.start - bol(t, r.start)) === (last - bol(t, last));
            v.endVisual();
            v.pos = r.lines ? bol(t, last) : same ? last : Math.min(r.end, eol(t, last));
            v.startInsert("insert");
        }
    },
    ":": {
        run: function (v) {
            v.openLine(":", "'<,'>");
        }
    },
    "/": {
        run: function (v) {
            v.openLine("/", "");
        }
    },
    "?": {
        run: function (v) {
            v.openLine("?", "");
        }
    },
    "*": {
        run: function (v) {
            var r = v.visualRange();
            var word = v.text().slice(r.start, r.end);
            v.endVisual();
            v.jumped();
            var p = v.searchFor(escapeRegex(word).replace(/\n/g, "\\n"), true, r.start, false);
            if (p >= 0)
                v.place(p);
        }
    },
    "<C-d>": NORMAL["<C-d>"],
    "<C-u>": NORMAL["<C-u>"],
    "<C-f>": NORMAL["<C-f>"],
    "<C-b>": NORMAL["<C-b>"],
    "<PageDown>": NORMAL["<PageDown>"],
    "<PageUp>": NORMAL["<PageUp>"],
    "<C-e>": NORMAL["<C-e>"],
    "<C-y>": NORMAL["<C-y>"],
    "zz": NORMAL["zz"],
    "zt": NORMAL["zt"],
    "zb": NORMAL["zb"],
    "K": NORMAL["K"],
    "gv": {
        run: function (v) {
            if (!v.lastVisual)
                return false;
            var was = {
                anchor: v.anchor,
                pos: v.pos,
                mode: v.mode
            };
            NORMAL["gv"].run(v);
            v.lastVisual = was;
        }
    }
};

var motionTable = {};
Object.keys(MOTIONS).forEach(function (k) {
    motionTable[k] = MOTIONS[k];
});
Object.keys(ALIASES).forEach(function (k) {
    motionTable[k] = MOTIONS[ALIASES[k]];
});
// gn and gN: the next (previous) match of the last search, from the
// cursor (a match the cursor is in counts)
function searchObject(back) {
    return function (t, p) {
        if (!lastSearch)
            return null;
        var re;
        try {
            re = new RegExp(lastSearch.source, "gm" + (lastSearch.ci ? "i" : ""));
        } catch (e) {
            return null;
        }
        var m, first = null, best = null;
        while ((m = re.exec(t)) !== null) {
            if (m[0] === "") {
                re.lastIndex++;
                continue;
            }
            var hit = {
                start: m.index,
                end: m.index + m[0].length
            };
            if (!first)
                first = hit;
            if (!back && hit.end > p) {
                best = hit;
                break;
            }
            if (back && hit.start <= p)
                best = hit;
        }
        if (!best && !back)
            best = first;
        if (!best && back && first) {
            // round the top: the last one
            re.lastIndex = 0;
            while ((m = re.exec(t)) !== null) {
                if (m[0] === "") {
                    re.lastIndex++;
                    continue;
                }
                best = {
                    start: m.index,
                    end: m.index + m[0].length
                };
            }
        }
        return best;
    };
}
var objectTable = {};
Object.keys(OBJECTS).forEach(function (k) {
    objectTable["i" + k] = {
        object: OBJECTS[k],
        around: false
    };
    objectTable["a" + k] = {
        object: OBJECTS[k],
        around: true
    };
});
objectTable["gn"] = {
    object: searchObject(false),
    around: false
};
objectTable["gN"] = {
    object: searchObject(true),
    around: false
};
var T_MOTION = {
    kind: "motion",
    entries: motionTable
};
var T_OBJECT = {
    kind: "object",
    entries: objectTable
};
var T_OP = {
    kind: "op",
    entries: OPERATORS
};
var normalTree = tree([{
        kind: "act",
        entries: NORMAL
    }, T_OP, T_MOTION]);
var visualTree = tree([{
        kind: "act",
        entries: VISUAL
    }, T_OP, T_OBJECT, T_MOTION]);
var pendingTree = tree([T_OBJECT, T_MOTION, {
        kind: "motion",
        entries: SEARCH_MOTIONS
    }]);

// ---- one buffer's keys -----------------------------------------------------------
function Vim(host) {
    this.host = host;
    // "normal", "insert", "replace", "visual", "vline"
    this.mode = "normal";
    this.pos = 0;
    this.anchor = 0;
    // the keys of the command being typed
    this.keys = [];
    // the column j and k keep to (Infinity after $)
    this.wantCol = null;
    this.marks = {};
    // the : / ? line being typed: {type, text, at (the caret), from (where
    // the cursor was), hist}
    this.line = null;
    this.message = "";
    this.messageBad = false;
    // undo: the stack's depth before each change, newest last; and for redo
    this.undone = [];
    this.changes = [];
    this.changeBase = -1;
    // the insert under way: {start, tail} bound what was typed
    this.ins = null;
    this.insertCount = 1;
    // the insert came with o or O: a count repeats the line
    this.insertLines = false;
    // the start of a line given only its indentation by o, O or cc (it
    // goes if nothing is typed); -1 none
    this.autoIndent = -1;
    // replace mode: what each character typed went over (null: nothing)
    this.replaced = [];
    this.changeCursor = -1;
    this.inserted = "";
    // the last change, for the dot: {keys, text (typed in its insert),
    // visual: {lines, chars}}
    this.last = null;
    this.recording = null;
    this.replaying = false;
    this.lastVisual = null;
    // options: ignorecase, smartcase, hlsearch
    this.ic = true;
    this.scs = true;
    this.hls = true;
    // {mode: {lhs: [keys]}} (editor.vimMaps), and the keys held for one
    this.maps = {};
    this.held = [];
    this.cache = null;
    this.cacheRev = -1;
    this.lastSub = null;
    // q: the register being recorded into and the keys so far; @: the last
    // played
    this.macro = null;
    // insert mode's Ctrl+O: {eol} while its one command is typed
    this.oneShot = null;
    this.macroKeys = [];
    this.lastMacro = null;
    this.playing = 0;
}
Vim.prototype = {
    text: function () {
        return this.host.text();
    },
    visual: function () {
        return this.mode === "visual" || this.mode === "vline";
    },
    inserting: function () {
        return this.mode === "insert" || this.mode === "replace";
    },
    say: function (m, bad) {
        this.message = m || "";
        this.messageBad = !!bad;
    },
    // what the status strip shows
    modeName: function () {
        return {
            normal: "NORMAL",
            insert: "INSERT",
            replace: "REPLACE",
            visual: "VISUAL",
            vline: "V-LINE"
        }[this.mode];
    },
    pending: function () {
        return this.held.concat(this.keys).join("");
    },
    // a register's contents ({text, lines}), for the editor and tests
    register: function (name) {
        return registers[name] || null;
    },
    // "recording @a", while q records
    recordingName: function () {
        return this.macro ? "recording @" + this.macro : "";
    },

    // ---- the cursor and the selection shown ---------------------------------
    clamp: function (p, t) {
        if (t === undefined)
            t = this.text();
        p = Math.max(0, Math.min(t.length, p));
        // (not past a last line break, on the line it would start)
        if (this.mode === "normal" && p > textEnd(t))
            p = textEnd(t);
        if (this.mode === "normal")
            p = Math.min(p, lastOn(t, p));
        return p;
    },
    // the cursor to p (in normal mode, on a character), the selection shown
    place: function (p) {
        this.pos = this.clamp(p);
        this.show();
    },
    show: function () {
        var t = this.text();
        this.pos = this.clamp(this.pos, t);
        if (this.mode === "visual") {
            this.anchor = Math.max(0, Math.min(t.length, this.anchor));
            if (this.pos >= this.anchor)
                this.host.select(this.anchor, Math.min(t.length, this.pos + 1));
            else
                this.host.select(Math.min(t.length, this.anchor + 1), this.pos);
        } else if (this.mode === "vline") {
            this.anchor = Math.max(0, Math.min(t.length, this.anchor));
            if (this.pos >= this.anchor)
                this.host.select(bol(t, this.anchor), Math.min(t.length, eol(t, this.pos) + 1));
            else
                this.host.select(Math.min(t.length, eol(t, this.anchor) + 1), bol(t, this.pos));
        } else
            this.host.select(this.pos, this.pos);
    },
    // the host's cursor and selection moved without the keys (the mouse)
    sync: function () {
        if (this.line)
            return;
        var sel = this.host.selection();
        var cur = this.host.cursor();
        var t = this.text();
        if (this.inserting()) {
            this.pos = cur;
            return;
        }
        if (sel.start !== sel.end) {
            if (!this.visual())
                this.mode = "visual";
            if (this.mode === "visual") {
                if (cur <= sel.start) {
                    this.anchor = Math.max(sel.start, sel.end - 1);
                    this.pos = sel.start;
                } else {
                    this.anchor = sel.start;
                    this.pos = Math.max(sel.start, sel.end - 1);
                }
            }
        } else {
            if (this.visual())
                this.mode = "normal";
            this.pos = this.clamp(cur, t);
            if (this.pos !== cur)
                this.host.select(this.pos, this.pos);
        }
    },
    visualRange: function () {
        var t = this.text();
        var a = Math.min(this.anchor, this.pos), b = Math.max(this.anchor, this.pos);
        if (this.mode === "vline")
            return {
                start: bol(t, a),
                end: Math.min(t.length, eol(t, b) + 1),
                lines: true
            };
        return {
            start: a,
            end: Math.min(t.length, b + 1)
        };
    },
    startVisual: function (mode) {
        this.anchor = this.pos;
        this.mode = mode;
        this.show();
    },
    // whole lines picked by the host (their numbers dragged over): V from
    // the line of one place to the line of another, where the cursor is
    selectLines: function (from, to) {
        this.keys = [];
        this.wantCol = null;
        this.mode = "vline";
        this.anchor = from;
        this.pos = to;
        this.show();
    },
    endVisual: function () {
        if (this.visual()) {
            this.lastVisual = {
                anchor: this.anchor,
                pos: this.pos,
                mode: this.mode
            };
            this.marks["<"] = Math.min(this.anchor, this.pos);
            this.marks[">"] = Math.max(this.anchor, this.pos);
        }
        this.mode = "normal";
        this.place(this.pos);
    },
    // gn in normal mode: the match selected
    selectMatch: function (back) {
        var o = searchObject(back)(this.text(), this.pos);
        if (!o || o.end <= o.start)
            return false;
        this.mode = "visual";
        this.anchor = back ? o.end - 1 : o.start;
        this.pos = back ? o.start : o.end - 1;
        this.show();
    },
    // count lines from p's, as a linewise range
    linesFrom: function (p, count) {
        var t = this.text();
        var e = p;
        for (var i = 1; i < count; i++)
            e = Math.min(t.length, eol(t, e) + 1);
        return {
            start: bol(t, p),
            end: Math.min(t.length, eol(t, e) + 1),
            lines: true
        };
    },
    markAt: function (name) {
        if (name === "'" || name === "`")
            name = "'";
        var p = this.marks[name];
        return p === undefined ? -1 : p;
    },
    // the place left by a jump: '' goes back, and the editor's jump list
    jumped: function () {
        this.marks["'"] = this.pos;
        this.host.action("pushJump", this.pos);
    },

    // ---- edits ------------------------------------------------------------------
    // every edit of a change goes through here, so the change is one undo
    // step (and where the cursor was before it is kept, for u)
    touch: function () {
        if (this.changeBase < 0) {
            this.changeBase = this.host.undoSteps();
            this.changeCursor = this.pos;
        }
    },
    edit: function (start, end, text) {
        if (this.host.readOnly && this.host.readOnly()) {
            this.say("E21: Cannot make changes: the file is read only", true);
            return;
        }
        this.touch();
        this.host.replace(start, end, text);
        this.marks["."] = start;
    },
    // the change is whole: remembered for u
    settle: function () {
        if (this.changeBase < 0 || this.inserting())
            return;
        if (this.host.undoSteps() > this.changeBase) {
            this.changes.push({
                base: this.changeBase,
                cursor: this.changeCursor
            });
            this.undone = [];
        }
        this.changeBase = -1;
    },
    undo: function () {
        var h = this.host;
        var now = h.undoSteps();
        while (this.changes.length > 0 && this.changes[this.changes.length - 1].base >= now)
            this.changes.pop();
        if (now === 0) {
            this.say("Already at oldest change");
            return;
        }
        var c = this.changes.length > 0 ? this.changes.pop() : {
            base: now - 1,
            cursor: -1
        };
        var before = this.text();
        this.undone.push({
            to: now,
            cursor: c.cursor
        });
        var guard = 0;
        while (h.undoSteps() > c.base && guard++ < 100000) {
            var at = h.undoSteps();
            h.undo();
            if (h.undoSteps() === at)
                break;
        }
        this.after(before, c.cursor);
    },
    redo: function () {
        var h = this.host;
        var now = h.undoSteps();
        // (the count is only trusted between changes; with one undone on
        // record a redo is tried, and one that moves nothing says so below)
        if (h.redoSteps() === 0 && this.undone.length === 0) {
            this.say("Already at newest change");
            return;
        }
        var u = this.undone.length > 0 ? this.undone.pop() : {
            to: now + 1,
            cursor: -1
        };
        var before = this.text();
        this.changes.push({
            base: now,
            cursor: u.cursor
        });
        // QTextDocument counts commands, and its redo count can read 0
        // inside a change it is halfway through putting back, so this goes
        // on until the depth is reached or a redo stops moving it
        var guard = 0;
        while (h.undoSteps() < u.to && guard++ < 100000) {
            var at = h.undoSteps();
            h.redo();
            if (h.undoSteps() === at)
                break;
        }
        if (h.undoSteps() === now) {
            this.changes.pop();
            this.undone = [];
            this.say("Already at newest change");
            return;
        }
        this.after(before, u.cursor);
    },
    // the cursor after u or Ctrl+R, where Vim puts it: on the first line
    // that changed, where it was before the change if that was on it (or
    // just above it, as after o), else on the line's first non-blank
    after: function (before, saved) {
        var t = this.text();
        var was = before.split("\n"), now = t.split("\n");
        var top = 0;
        while (top < was.length && top < now.length && was[top] === now[top])
            top++;
        var bottom = now.length - 1, ob = was.length - 1;
        while (bottom > top && ob > top && was[ob] === now[bottom]) {
            bottom--;
            ob--;
        }
        var lines = lineCount(t);
        var line = Math.min(top, lines - 1);
        var sl = saved >= 0 && saved <= before.length ? lineOf(before, saved) : -2;
        if (sl >= top && sl <= bottom + 1)
            line = Math.min(sl, lines - 1);
        if (sl + 1 === line && line > 0)
            line--;
        if (sl === line && sl >= 0) {
            var col = saved - bol(before, saved);
            var s0 = lineStart(t, line);
            this.place(Math.min(s0 + col, lastOn(t, s0)));
        } else
            this.place(firstNonBlank(t, lineStart(t, line)));
    },
    taken: function (t, r) {
        var s = t.slice(r.start, r.end);
        if (r.lines && s[s.length - 1] !== "\n")
            s += "\n";
        return s;
    },
    // a register filled. `yank`: by y (register 0), else by a delete (1..9
    // and the small one)
    store: function (reg, text, lines, yank) {
        if (reg === "_")
            return;
        var item = {
            text: text,
            lines: !!lines
        };
        if (reg && /^[A-Z]$/.test(reg)) {
            var name = reg.toLowerCase();
            var old = registers[name];
            if (old) {
                item = {
                    text: old.text + (lines && !old.lines ? "\n" : "") + text,
                    lines: old.lines || !!lines
                };
            }
            registers[name] = item;
        } else if (reg === "+" || reg === "*") {
            this.host.setClipboard(text);
            registers["+"] = item;
        } else if (reg && reg !== "\"")
            registers[reg] = item;
        else if (yank)
            registers["0"] = item;
        else if (lines || text.indexOf("\n") >= 0) {
            for (var i = 9; i > 1; i--)
                if (registers[String(i - 1)])
                    registers[String(i)] = registers[String(i - 1)];
            registers["1"] = item;
        } else
            registers["-"] = item;
        registers["\""] = item;
    },
    // delete a range into a register, the cursor where Vim leaves it
    remove: function (r, reg) {
        var t = this.text();
        if (r.end <= r.start && !r.lines)
            return;
        this.store(reg, this.taken(t, r), r.lines, false);
        var s = r.start, e = r.end;
        if (r.lines) {
            // the last lines of the text: the line break before them goes
            if ((e >= t.length && t[e - 1] !== "\n") && s > 0)
                s--;
            this.edit(s, e, "");
            var u = this.text();
            // the first non-blank of the line that took their place (the
            // new last line's, when they were the last)
            var line = Math.max(0, Math.min(lineOf(u, Math.min(r.start, u.length)), lineCount(u) - 1));
            this.place(firstNonBlank(u, lineStart(u, line)));
        } else {
            this.edit(s, e, "");
            this.place(s);
        }
    },
    mapText: function (r, f) {
        var t = this.text();
        var was = t.slice(r.start, r.end);
        var now = f(was);
        if (now !== was)
            this.edit(r.start, r.end, now);
        this.place(r.lines ? firstNonBlank(this.text(), r.start) : r.start);
    },
    shift: function (r, by) {
        var t = this.text();
        var unit = this.host.indentUnit();
        var s = bol(t, r.start);
        var last = Math.max(r.start, r.end - 1);
        var e = eol(t, t[last] === "\n" && last > r.start ? last - 1 : last);
        var lines = t.slice(s, e).split("\n");
        var width = unit === "\t" ? 1 : unit.length;
        for (var i = 0; i < lines.length; i++) {
            var l = lines[i];
            if (by > 0) {
                if (l !== "")
                    lines[i] = unit.repeat(by) + l;
            } else {
                for (var k = 0; k < -by; k++) {
                    if (l[0] === "\t")
                        l = l.slice(1);
                    else {
                        var n = 0;
                        while (n < width && l[n] === " ")
                            n++;
                        // (a tab after a few spaces goes with them)
                        if (n < width && unit !== "\t" && l[n] === "\t")
                            n++;
                        l = l.slice(n);
                    }
                }
                lines[i] = l;
            }
        }
        var now = lines.join("\n");
        if (now !== t.slice(s, e))
            this.edit(s, e, now);
        this.place(firstNonBlank(this.text(), s));
    },
    join: function (p, count, spaces) {
        var t = this.text();
        var at = -1;
        var done = false;
        var from = bol(t, p);
        var out = t.slice(from, eol(t, p));
        var e = eol(t, p);
        for (var i = 1; i < count && e < textEnd(t); i++) {
            var ne = eol(t, e + 1);
            var next = t.slice(e + 1, ne);
            if (spaces) {
                next = next.replace(/^[ \t]+/, "");
                out = out.replace(/[ \t]+$/, function (m) {
                    return next === "" ? "" : m;
                });
                at = out.length;
                if (next !== "" && next[0] !== ")" && out !== "" && !/[ \t]$/.test(out))
                    out += " ";
            } else
                at = out.length;
            out += next;
            e = ne;
            done = true;
        }
        if (!done)
            return false;
        this.edit(from, e, out);
        this.place(from + Math.max(0, Math.min(at, out.length - 1)));
    },
    // the number at or after the cursor on its line, plus n
    addTo: function (n) {
        var t = this.text();
        var b = bol(t, this.pos), e = eol(t, this.pos);
        var re = /-?\d+/g;
        var line = t.slice(b, e);
        var m;
        while ((m = re.exec(line)) !== null) {
            if (b + m.index + m[0].length > this.pos) {
                var now = String(parseInt(m[0], 10) + n);
                this.edit(b + m.index, b + m.index + m[0].length, now);
                this.place(b + m.index + now.length - 1);
                return;
            }
        }
        return false;
    },
    // a register's contents: (item) through `then`, the clipboard's when it
    // comes
    fetch: function (reg, then) {
        var self = this;
        if (reg === "+" || reg === "*") {
            this.host.getClipboard(function (text) {
                text = text || "";
                then(text === "" ? null : {
                    text: text,
                    lines: text.length > 1 && text[text.length - 1] === "\n" && (registers["+"] ? registers["+"].text === text && registers["+"].lines : false)
                });
                // (it came after the key: the change is whole now)
                self.settle();
                self.host.changed();
            });
            return;
        }
        if (reg === "/")
            return then(lastSearch ? {
                text: lastSearch.typed,
                lines: false
            } : null);
        if (reg === ".")
            return then(this.inserted !== "" ? {
                text: this.inserted,
                lines: false
            } : null);
        if (reg === "%")
            return then({
                text: this.host.action("name") || "",
                lines: false
            });
        if (reg === ":")
            return then(history[":"].length > 0 ? {
                text: history[":"][history[":"].length - 1],
                lines: false
            } : null);
        var name = reg && reg !== "\"" ? reg.toLowerCase() : "\"";
        then(registers[name] || null);
    },
    put: function (c, after, beyond) {
        var self = this;
        this.fetch(c.reg, function (item) {
            if (!item) {
                self.say("Nothing in register " + (c.reg || "\""), true);
                return;
            }
            var t = self.text();
            var text = item.text;
            if (item.lines) {
                if (text[text.length - 1] !== "\n")
                    text += "\n";
                var all = text.repeat(c.n);
                var at;
                if (after) {
                    var e = eol(t, self.pos);
                    if (e >= t.length) {
                        // after the last line: the break goes before
                        self.edit(e, e, "\n" + all.slice(0, -1));
                        at = e + 1;
                    } else {
                        self.edit(e + 1, e + 1, all);
                        at = e + 1;
                    }
                } else {
                    at = bol(t, self.pos);
                    self.edit(at, at, all);
                }
                self.place(beyond ? Math.min(self.text().length, at + all.length) : firstNonBlank(self.text(), at));
            } else {
                var all2 = text.repeat(c.n);
                var p = after && eol(t, self.pos) > self.pos ? self.pos + 1 : self.pos;
                self.edit(p, p, all2);
                if (beyond)
                    self.place(p + all2.length);
                else
                    self.place(all2.indexOf("\n") >= 0 ? p : p + all2.length - 1);
            }
        });
    },
    // p in visual mode: the register in place of the selection
    putOver: function (c, swap) {
        var self = this;
        var r = this.visualRange();
        this.fetch(c.reg, function (item) {
            if (!item) {
                self.say("Nothing in register " + (c.reg || "\""), true);
                return;
            }
            var t = self.text();
            var was = self.taken(t, r);
            self.mode = "normal";
            var text = item.text.repeat(c.n);
            if (r.lines && !item.lines)
                text += "\n";
            else if (!r.lines && item.lines)
                text = "\n" + text;
            if (r.lines && r.end >= t.length && t[r.end - 1] !== "\n" && text[text.length - 1] === "\n")
                text = text.slice(0, -1);
            self.edit(r.start, r.end, text);
            if (swap)
                self.store(null, was, r.lines, false);
            var at = r.start + (!r.lines && item.lines ? 1 : 0);
            self.place(item.lines || r.lines ? firstNonBlank(self.text(), at) : Math.max(r.start, r.start + text.length - 1));
        });
    },

    // ---- insert mode ----------------------------------------------------------------
    startInsert: function (mode) {
        this.touch();
        this.mode = mode;
        this.host.setOverwrite(mode === "replace");
        var t = this.text();
        this.pos = Math.max(0, Math.min(t.length, this.pos));
        this.host.select(this.pos, this.pos);
        this.ins = {
            start: this.pos,
            tail: t.length - this.pos
        };
        this.replaced = [];
    },
    // the text changed (the host says so, for typing too): what an insert
    // typed is bounded, and the marks keep to their text
    textChanged: function (pos, removed, added) {
        var by = added - removed;
        for (var k in this.marks) {
            var m = this.marks[k];
            if (m >= pos + removed)
                this.marks[k] = m + by;
            else if (m > pos)
                this.marks[k] = pos;
        }
        if (!this.ins || !this.inserting())
            return;
        var len = this.text().length;
        var before = len - by;
        var end = before - this.ins.tail;
        if (pos > end || pos + removed < this.ins.start) {
            // somewhere else (the cursor was moved): typing starts again there
            this.ins = {
                start: pos,
                tail: len - (pos + added)
            };
            return;
        }
        this.ins.start = Math.min(this.ins.start, pos);
        this.ins.tail = Math.min(this.ins.tail, before - (pos + removed));
    },
    endInsert: function () {
        var t = this.text();
        var typed = "";
        if (this.ins) {
            var end = t.length - this.ins.tail;
            if (end >= this.ins.start)
                typed = t.slice(this.ins.start, end);
        }
        this.ins = null;
        var replace = this.mode === "replace";
        this.host.setOverwrite(false);
        var p = this.host.cursor();
        // 3ihi: twice more; 3oab: two more lines of it
        if (this.insertCount > 1 && typed !== "" && !replace) {
            var more;
            if (this.insertLines) {
                var ind = t.slice(bol(t, p), firstNonBlank(t, p));
                more = ("\n" + ind + typed).repeat(this.insertCount - 1);
                p = eol(t, p);
            } else
                more = typed.repeat(this.insertCount - 1);
            this.edit(p, p, more);
            p += more.length;
        }
        this.insertCount = 1;
        this.insertLines = false;
        // a line left as only the indentation it was given: it goes
        t = this.text();
        if (typed === "" && this.autoIndent >= 0 && p === eol(t, p) && bol(t, p) === this.autoIndent && /^[ \t]+$/.test(t.slice(bol(t, p), p))) {
            var from = bol(t, p);
            this.edit(from, p, "");
            p = from;
        }
        this.autoIndent = -1;
        this.inserted = typed;
        if (this.recording)
            this.recording.text = typed;
        this.mode = "normal";
        this.marks["^"] = p;
        t = this.text();
        this.place(p > bol(t, p) ? p - 1 : p);
        this.wantCol = null;
        this.host.action("closePopups");
    },
    // keys in insert mode; false leaves the key to the host's typing
    insertKey: function (k) {
        var t, p;
        if (this.regWait) {
            this.regWait = false;
            var self = this;
            if (k.length === 1 || k === "<C-w>") {
                if (k === "<C-w>") {
                    t = this.text();
                    p = this.host.cursor();
                    var w = OBJECTS["w"](t, p, false, 1);
                    if (w)
                        this.typeText(t.slice(w.start, w.end));
                } else
                    this.fetch(k, function (item) {
                        if (item)
                            self.typeText(item.text);
                    });
            }
            return true;
        }
        if (k === "<Esc>" || k === "<C-[>" || k === "<C-c>") {
            this.endInsert();
            this.settle();
            return true;
        }
        if (k === "<C-r>") {
            this.regWait = true;
            return true;
        }
        if (k === "<C-w>" || k === "<C-u>") {
            t = this.text();
            p = this.host.cursor();
            var s = k === "<C-u>" ? Math.min(p, firstNonBlank(t, p) < p ? firstNonBlank(t, p) : bol(t, p)) : p;
            if (k === "<C-w>") {
                var b = bol(t, p);
                while (s > b && isBlank(t[s - 1]))
                    s--;
                if (s > b)
                    s = Math.max(b, prevWord(t, s, false));
                else if (s === p && s > 0)
                    s--;
            }
            // (they stop once at where the insert started)
            if (this.ins && p > this.ins.start && s < this.ins.start)
                s = this.ins.start;
            if (s < p)
                this.edit(s, p, "");
            return true;
        }
        if (k === "<C-n>" || k === "<C-p>") {
            this.host.action(k === "<C-n>" ? "completeNext" : "completePrev");
            return true;
        }
        if (k === "<C-o>") {
            // one normal-mode command, then back to typing where it leaves
            // the cursor (at a line's end, after the last character)
            p = this.host.cursor();
            t = this.text();
            this.oneShot = {
                eol: p === eol(t, p) && p > bol(t, p),
                line: bol(t, p)
            };
            this.endInsert();
            this.settle();
            this.place(p);
            return true;
        }
        if (k === "<C-t>" || k === "<C-d>") {
            p = this.host.cursor();
            var keep = this.text().length - p;
            this.mode = "normal";
            this.shift({
                start: p,
                end: p
            }, k === "<C-t>" ? 1 : -1);
            this.mode = "insert";
            this.pos = this.text().length - keep;
            this.host.select(this.pos, this.pos);
            return true;
        }
        if (k === "<C-h>") {
            p = this.host.cursor();
            if (p > 0)
                this.edit(p - 1, p, "");
            return true;
        }
        if (k === "<C-j>" || k === "<C-m>") {
            this.typeText("\n");
            return true;
        }
        // replace mode: each character over the one there, which Backspace
        // brings back
        if (this.mode === "replace" && (k.length === 1 || k === "<BS>")) {
            t = this.text();
            p = this.host.cursor();
            if (k === "<BS>") {
                if (this.replaced.length > 0 && p > 0) {
                    var was = this.replaced.pop();
                    this.edit(p - 1, p, was === null ? "" : was);
                }
                p = Math.max(bol(t, p), p - 1);
                this.host.setCursor(p);
                this.pos = p;
                return true;
            }
            var over = p < eol(t, p);
            this.replaced.push(over ? t[p] : null);
            this.edit(p, over ? p + 1 : p, k);
            this.host.setCursor(p + 1);
            this.pos = p + 1;
            return true;
        }
        // replayed (the dot, a map): typed here, the host isn't
        if (this.replaying && k.length === 1) {
            this.typeText(k);
            return true;
        }
        return false;
    },
    // text put in at the cursor, as if typed
    typeText: function (s) {
        var p = this.host.cursor();
        var t = this.text();
        var e = this.mode === "replace" ? Math.min(eol(t, p), p + s.length) : p;
        this.edit(p, e, s);
        this.host.setCursor(p + s.length);
        this.pos = p + s.length;
    },

    // ---- scrolling ----------------------------------------------------------------
    page: function (lines) {
        var t = this.text();
        var line = lineOf(t, this.pos);
        var to = Math.max(0, Math.min(lineCount(t) - 1, line + lines));
        if (to === line)
            return;
        this.host.scrollLines(to - line);
        this.place(firstNonBlank(t, lineStart(t, to)));
    },
    scroll: function (lines) {
        this.host.scrollLines(lines);
        var t = this.text();
        var v = this.host.view();
        if (this.pos < v.top)
            this.place(Math.min(v.top + (this.pos - bol(t, this.pos)), lastOn(t, v.top)));
        else if (this.pos > eol(t, v.bottom))
            this.place(Math.min(v.bottom + (this.pos - bol(t, this.pos)), lastOn(t, v.bottom)));
    },

    // ---- searching ------------------------------------------------------------------
    regexOf: function (s) {
        try {
            return new RegExp(s.source, "gm" + (s.ci ? "i" : ""));
        } catch (e) {
            return null;
        }
    },
    // the match after p (before it, backward), round the ends; -1 for none
    matchFrom: function (s, p, backward) {
        var re = this.regexOf(s);
        if (!re)
            return -1;
        var t = this.text();
        var m;
        if (!backward) {
            re.lastIndex = p + 1;
            m = p + 1 <= t.length ? re.exec(t) : null;
            if (!m) {
                re.lastIndex = 0;
                m = re.exec(t);
                if (m)
                    this.say("search hit BOTTOM, continuing at TOP");
            }
            return m ? m.index : -1;
        }
        var best = -1, lastAt = -1;
        re.lastIndex = 0;
        while ((m = re.exec(t)) !== null) {
            if (m.index < p)
                best = m.index;
            lastAt = m.index;
            if (m[0] === "")
                re.lastIndex++;
            if (m.index >= t.length)
                break;
        }
        if (best < 0 && lastAt >= 0) {
            this.say("search hit TOP, continuing at BOTTOM");
            return lastAt;
        }
        return best;
    },
    // search for a pattern typed; the position, or -1
    searchFor: function (typed, forward, from, raw) {
        var s = raw ? pattern(typed, this.ic, this.scs) : {
            source: typed,
            ci: false
        };
        s.typed = typed;
        s.forward = forward;
        if (!this.regexOf(s)) {
            this.say("E486: Bad pattern: " + typed, true);
            return -1;
        }
        lastSearch = s;
        registers["/"] = {
            text: typed,
            lines: false
        };
        if (this.hls)
            this.host.highlight(s.source, !s.ci);
        var p = this.matchFrom(s, from, !forward);
        if (p < 0)
            this.say("E486: Pattern not found: " + typed, true);
        return p;
    },
    searchNext: function (p, count, reverse) {
        if (!lastSearch) {
            this.say("E35: No previous search", true);
            return -1;
        }
        if (this.hls)
            this.host.highlight(lastSearch.source, !lastSearch.ci);
        var back = lastSearch.forward === reverse;
        for (var i = 0; i < count; i++) {
            var q = this.matchFrom(lastSearch, p, back);
            if (q < 0) {
                this.say("E486: Pattern not found: " + lastSearch.typed, true);
                return -1;
            }
            p = q;
        }
        return p;
    },
    searchWord: function (p, count, forward, whole) {
        var t = this.text();
        var e = eol(t, p);
        var i = p;
        while (i < e && wordClass(t[i], false) !== 1)
            i++;
        if (i >= e) {
            this.say("E348: No string under cursor", true);
            return -1;
        }
        var w = OBJECTS["w"](t, i, false, 1);
        var word = t.slice(w.start, w.end);
        var s = {
            source: whole ? "\\b" + escapeRegex(word) + "\\b" : escapeRegex(word),
            ci: this.ic && !(this.scs && /[A-Z]/.test(word)),
            typed: whole ? "\\<" + word + "\\>" : word,
            forward: forward
        };
        // (* is not smartcase in Vim: it follows ignorecase alone)
        s.ci = this.ic;
        lastSearch = s;
        registers["/"] = {
            text: s.typed,
            lines: false
        };
        if (this.hls)
            this.host.highlight(s.source, !s.ci);
        var q = w.start;
        for (var k = 0; k < count; k++) {
            q = this.matchFrom(s, q, !forward);
            if (q < 0)
                return -1;
        }
        return q;
    },

    // ---- the : / ? line ---------------------------------------------------------------
    openLine: function (type, text) {
        this.line = {
            type: type,
            text: text,
            at: text.length,
            from: this.pos,
            hist: -1,
            visual: this.visual() ? {
                anchor: this.anchor,
                pos: this.pos,
                mode: this.mode
            } : null
        };
        this.say("");
    },
    lineKey: function (k) {
        var l = this.line;
        var h = history[l.type === ":" ? ":" : "/"];
        if (l.regWait) {
            l.regWait = false;
            var self = this;
            var putIn = function (s) {
                s = s.replace(/\n/g, "");
                l.text = l.text.slice(0, l.at) + s + l.text.slice(l.at);
                l.at += s.length;
                self.preview();
            };
            if (k === "<C-w>") {
                var t = this.text();
                var w = OBJECTS["w"](t, l.from, false, 1);
                if (w)
                    putIn(t.slice(w.start, w.end));
            } else if (k.length === 1)
                this.fetch(k, function (item) {
                    if (item)
                        putIn(item.text);
                });
            return;
        }
        if (k === "<Esc>" || k === "<C-[>" || k === "<C-c>") {
            this.closeLine(false);
            return;
        }
        if (k === "<CR>" || k === "<C-m>" || k === "<C-j>") {
            this.closeLine(true);
            return;
        }
        if (k === "<BS>" || k === "<C-h>") {
            if (l.text === "") {
                this.closeLine(false);
                return;
            }
            if (l.at > 0) {
                l.text = l.text.slice(0, l.at - 1) + l.text.slice(l.at);
                l.at--;
            }
        } else if (k === "<Del>")
            l.text = l.text.slice(0, l.at) + l.text.slice(l.at + 1);
        else if (k === "<C-u>") {
            l.text = l.text.slice(l.at);
            l.at = 0;
        } else if (k === "<C-w>") {
            var s = l.at;
            while (s > 0 && l.text[s - 1] === " ")
                s--;
            while (s > 0 && l.text[s - 1] !== " ")
                s--;
            l.text = l.text.slice(0, s) + l.text.slice(l.at);
            l.at = s;
        } else if (k === "<Left>")
            l.at = Math.max(0, l.at - 1);
        else if (k === "<Right>")
            l.at = Math.min(l.text.length, l.at + 1);
        else if (k === "<Home>" || k === "<C-b>")
            l.at = 0;
        else if (k === "<End>" || k === "<C-e>")
            l.at = l.text.length;
        else if (k === "<Up>" || k === "<C-p>" || k === "<Down>" || k === "<C-n>") {
            var up = k === "<Up>" || k === "<C-p>";
            if (l.hist < 0)
                l.typed = l.text;
            var i = l.hist < 0 ? h.length : l.hist;
            i += up ? -1 : 1;
            if (i < 0)
                i = 0;
            if (i >= h.length) {
                l.hist = -1;
                l.text = l.typed || "";
            } else {
                l.hist = i;
                l.text = h[i];
            }
            l.at = l.text.length;
        } else if (k === "<C-r>") {
            l.regWait = true;
            return;
        } else if (k === "<C-v>") {
            var me = this;
            this.host.getClipboard(function (text) {
                if (!me.line)
                    return;
                text = (text || "").split("\n")[0];
                l.text = l.text.slice(0, l.at) + text + l.text.slice(l.at);
                l.at += text.length;
                me.preview();
                me.host.changed();
            });
            return;
        } else if (k === "<Tab>")
            return;
        else if (k.length === 1) {
            l.text = l.text.slice(0, l.at) + k + l.text.slice(l.at);
            l.at++;
        } else
            return;
        this.preview();
    },
    // a search as it is typed: the matches lit, the cursor on the first
    preview: function () {
        var l = this.line;
        if (!l || l.type === ":")
            return;
        if (l.text === "") {
            this.host.highlight("", false);
            this.peek(l.from);
            return;
        }
        var s = pattern(l.text, this.ic, this.scs);
        if (!this.regexOf(s))
            return;
        this.host.highlight(s.source, !s.ci);
        var p = this.matchFrom(s, l.from, l.type === "?");
        this.say("");
        this.peek(p < 0 ? l.from : p);
    },
    // the cursor shown somewhere while the line is typed
    peek: function (p) {
        var l = this.line;
        if (l.visual) {
            this.pos = p;
            this.show();
        } else {
            this.host.select(p, p);
            this.host.setCursor(p);
        }
    },
    closeLine: function (run) {
        var l = this.line;
        this.line = null;
        if (l.visual) {
            this.anchor = l.visual.anchor;
            this.mode = l.visual.mode;
        }
        this.pos = l.from;
        var h = history[l.type === ":" ? ":" : "/"];
        if (run && l.text !== "") {
            var at = h.indexOf(l.text);
            if (at >= 0)
                h.splice(at, 1);
            h.push(l.text);
            if (h.length > 100)
                h.shift();
        }
        if (!run) {
            if (l.type !== ":" && (!lastSearch || !this.hls))
                this.host.highlight("", false);
            else if (l.type !== ":" && lastSearch)
                this.host.highlight(lastSearch.source, !lastSearch.ci);
            this.show();
            return;
        }
        if (l.type === ":") {
            if (l.visual)
                this.endVisual();
            var bad = this.ex(l.text);
            if (bad === false)
                this.say("E492: Not an editor command: " + l.text, true);
            this.settle();
            this.backToInsert();
            if (!this.line && !this.inserting())
                this.show();
            return;
        }
        var typed = l.text;
        if (typed === "" && lastSearch)
            typed = lastSearch.typed;
        if (typed === "") {
            this.show();
            return;
        }
        var p = this.searchFor(typed, l.type === "/", l.from, true);
        if (l.op) {
            if (p >= 0)
                this.searchOp(l.op, p, l.text, l.type);
            this.settle();
            if (!this.inserting())
                this.show();
            return;
        }
        if (p >= 0) {
            this.jumped();
            this.pos = p;
        }
        this.show();
        if (!l.visual)
            this.host.scrollTo(this.pos, "into");
    },

    // ---- : commands -------------------------------------------------------------------
    // a line address at s[i]: {line (0-based), next} or null
    address: function (s, i, t) {
        var line = null;
        var c = s[i];
        var m;
        if (c === ".") {
            line = lineOf(t, this.pos);
            i++;
        } else if (c === "$") {
            line = lineCount(t) - 1;
            i++;
        } else if (c === "'") {
            var p = this.markAt(s[i + 1]);
            if (p < 0)
                return {
                    error: "E20: Mark not set"
                };
            line = lineOf(t, p);
            i += 2;
        } else if ((m = /^\d+/.exec(s.slice(i)))) {
            line = Math.max(0, parseInt(m[0], 10) - 1);
            i += m[0].length;
        }
        while ((m = /^\s*([+-])(\d*)/.exec(s.slice(i)))) {
            if (line === null)
                line = lineOf(t, this.pos);
            line += (m[1] === "+" ? 1 : -1) * (m[2] === "" ? 1 : parseInt(m[2], 10));
            i += m[0].length;
        }
        return line === null ? null : {
            line: line,
            next: i
        };
    },
    // run a : line. false: no such command; otherwise done (a message said)
    ex: function (input) {
        var t = this.text();
        var s = input.replace(/^[\s:]+/, "");
        var i = 0;
        var from = null, to = null;
        if (s[0] === "%") {
            from = 0;
            to = lineCount(t) - 1;
            i = 1;
        } else {
            var a = this.address(s, 0, t);
            if (a && a.error) {
                this.say(a.error, true);
                return true;
            }
            if (a) {
                from = to = a.line;
                i = a.next;
                if (s[i] === "," || s[i] === ";") {
                    var b = this.address(s, i + 1, t);
                    if (b && b.error) {
                        this.say(b.error, true);
                        return true;
                    }
                    if (b) {
                        to = b.line;
                        i = b.next;
                    } else
                        i++;
                }
            }
        }
        var rest = s.slice(i).replace(/^\s+/, "");
        var last = lineCount(t) - 1;
        var ranged = from !== null;
        if (ranged) {
            from = Math.max(0, Math.min(last, from));
            to = Math.max(0, Math.min(last, to));
            if (to < from) {
                var sw = from;
                from = to;
                to = sw;
            }
        }
        // a number alone: to that line
        if (rest === "") {
            if (!ranged)
                return true;
            this.jumped();
            this.pos = firstNonBlank(t, lineStart(t, to));
            return true;
        }
        var m = /^([a-zA-Z]+|[&<>!=#])(!?)\s*([\s\S]*)$/.exec(rest);
        // s/a/b/ may follow its name with any punctuation
        var sub = /^(s|su|sub|subs|substitute)(?=[^a-zA-Z0-9\s"|])([\s\S]*)$/.exec(rest);
        if (sub)
            return this.substitute(sub[2], ranged ? from : lineOf(t, this.pos), ranged ? to : lineOf(t, this.pos));
        // :s and :& again (& in normal mode), :&& with the last flags
        var again = /^(?:(s|su|sub|substitute)|&(&?))\s*$/.exec(rest);
        if (again)
            return this.substitute(again[2] === "&" ? null : "", ranged ? from : lineOf(t, this.pos), ranged ? to : lineOf(t, this.pos));
        if (!m)
            return false;
        var name = m[1], bang = m[2] === "!", arg = m[3].trim();
        var cmd = null;
        for (var k = 0; k < EX.length && !cmd; k++) {
            var e = EX[k];
            if (name.length >= e.min.length && e.name.indexOf(name) === 0 && name.indexOf(e.min) === 0)
                cmd = e;
        }
        if (!cmd)
            return false;
        var cur = lineOf(t, this.pos);
        var out = cmd.run(this, {
            from: ranged ? from : cur,
            to: ranged ? to : cur,
            ranged: ranged,
            bang: bang,
            arg: arg,
            t: t
        });
        if (typeof out === "string" && out !== "")
            this.say(out, /^E\d+|^Can't|^No |^Not /.test(out));
        return true;
    },
    // :s/pat/rep/flags over lines from..to, one undo step
    substitute: function (spec, from, to) {
        var t = this.text();
        var pat, rep, flags;
        if (spec === "" || spec === null || spec === undefined) {
            if (!this.lastSub) {
                this.say("E35: No previous regular expression", true);
                return true;
            }
            pat = this.lastSub.pat;
            rep = this.lastSub.rep;
            flags = spec === null ? this.lastSub.flags : "";
        } else {
            var d = spec[0];
            var parts = [];
            var cur = "";
            for (var i = 1; i < spec.length; i++) {
                if (spec[i] === "\\" && i + 1 < spec.length) {
                    cur += spec[i + 1] === d ? d : spec[i] + spec[i + 1];
                    i++;
                } else if (spec[i] === d && parts.length < 2) {
                    parts.push(cur);
                    cur = "";
                } else
                    cur += spec[i];
            }
            parts.push(cur);
            pat = parts[0];
            rep = parts.length > 1 ? parts[1] : "";
            flags = parts.length > 2 ? parts[2] : "";
            if (pat === "" && lastSearch)
                pat = lastSearch.typed;
            if (rep === "~" && this.lastSub)
                rep = this.lastSub.rep;
        }
        if (!pat) {
            this.say("E35: No previous regular expression", true);
            return true;
        }
        var fm = /^([&cegiInp#lr]*)\s*(\d*)$/.exec(flags.trim());
        if (!fm) {
            this.say("E488: Trailing characters: " + flags, true);
            return true;
        }
        var f = fm[1];
        if (fm[2] !== "") {
            // a count: that many lines from the last of the range
            from = to;
            to = Math.min(lineCount(t) - 1, to + parseInt(fm[2], 10) - 1);
        }
        var s = pattern(pat, this.ic, this.scs);
        if (f.indexOf("i") >= 0)
            s.ci = true;
        if (f.indexOf("I") >= 0)
            s.ci = false;
        var re;
        try {
            re = new RegExp(s.source, (f.indexOf("g") >= 0 ? "g" : "") + "m" + (s.ci ? "i" : ""));
        } catch (e) {
            this.say("E486: Bad pattern: " + pat, true);
            return true;
        }
        this.lastSub = {
            pat: pat,
            rep: rep,
            flags: flags
        };
        lastSearch = {
            source: s.source,
            ci: s.ci,
            typed: pat,
            forward: true
        };
        var a = lineStart(t, from);
        var z = eol(t, lineStart(t, to));
        var lines = t.slice(a, z).split("\n");
        var with_ = replacement(rep);
        var count = 0, changed = 0, lastLine = -1;
        var only = f.indexOf("n") >= 0;
        for (var k = 0; k < lines.length; k++) {
            var hit = 0;
            var now = lines[k].replace(re, function () {
                hit++;
                var args = arguments;
                return with_.replace(/\$(\$|&|\d)/g, function (m0, g) {
                    if (g === "$")
                        return "$";
                    if (g === "&")
                        return args[0];
                    var v = args[parseInt(g, 10)];
                    return typeof v === "string" ? v : "";
                });
            });
            if (hit > 0) {
                count += hit;
                changed++;
                lastLine = k;
                if (!only)
                    lines[k] = now;
            }
        }
        if (count === 0) {
            // (the e flag keeps quiet about it)
            if (flags.indexOf("e") < 0)
                this.say("E486: Pattern not found: " + pat, true);
            return true;
        }
        if (only) {
            this.say(count + (count === 1 ? " match on " : " matches on ") + changed + (changed === 1 ? " line" : " lines"));
            return true;
        }
        this.jumped();
        this.edit(a, z, lines.join("\n"));
        // the cursor on the last line changed (lines a \n in the
        // replacement made count)
        var before = lines.slice(0, lastLine + 1).join("\n");
        var u = this.text();
        this.pos = firstNonBlank(u, Math.min(u.length, a + before.length));
        if (count > 2 || f.indexOf("c") >= 0)
            this.say(count + " substitutions on " + changed + (changed === 1 ? " line" : " lines") + (f.indexOf("c") >= 0 ? " (the c flag isn't asked here)" : ""));
        return true;
    },

    // ---- the dot --------------------------------------------------------------------
    repeat: function (count) {
        var l = this.last;
        if (!l)
            return false;
        var keys = l.keys.slice();
        if (count > 0) {
            // a new count takes the old one's place
            var i = 0;
            while (keys[i] === "\"")
                i += 2;
            var j = i;
            while (j < keys.length && /^[0-9]$/.test(keys[j]) && (j > i || keys[j] !== "0"))
                j++;
            keys.splice.apply(keys, [i, j - i].concat(String(count).split("")));
        }
        this.replaying = true;
        try {
            if (l.visual) {
                // the same reach from here
                var t = this.text();
                this.anchor = this.pos;
                if (l.visual.lines) {
                    var e = this.pos;
                    for (var n = 1; n < l.visual.count; n++)
                        e = Math.min(t.length, eol(t, e) + 1);
                    this.pos = e;
                    this.mode = "vline";
                } else {
                    this.pos = Math.min(eol(t, this.pos), this.pos + l.visual.count - 1);
                    this.mode = "visual";
                }
            }
            for (var k = 0; k < keys.length; k++)
                this.take(keys[k]);
            if (this.inserting()) {
                if (l.text)
                    this.typeText(l.text);
                this.endInsert();
            }
        } finally {
            this.replaying = false;
        }
        // (the dot leaves the change it repeats as the last one)
        this.last = l;
        this.settle();
    },

    // ---- the keys ---------------------------------------------------------------------
    // A key, by its name. True when it was taken; false leaves it to the
    // host (typing in insert mode, and what Vim has no use for).
    feed: function (k) {
        // q while recording: the recording ends (into its register)
        if (this.macro && k === "q" && this.mode === "normal" && !this.line && this.keys.length === 0 && this.held.length === 0) {
            var name = this.macro;
            var text = this.macroKeys.join("");
            this.macro = null;
            // (not the unnamed register: p after q puts what it did before)
            var low = name.toLowerCase();
            this.lastMacro = low;
            registers[low] = {
                text: (name !== low && registers[low] ? registers[low].text : "") + text,
                lines: false
            };
            this.host.changed();
            return true;
        }
        if (this.macro && !this.replaying)
            this.macroKeys.push(k.length === 1 ? (k === "<" ? "<lt>" : k) : k);
        var taken = this.mapped(k);
        this.host.changed();
        return taken;
    },
    // editor.vimMaps: a key that may start a map is held until the map is
    // whole (it runs), can't be (the held keys go on as themselves), or the
    // wait runs out
    mapped: function (k) {
        var mode = this.line ? "" : this.inserting() ? "insert" : this.visual() ? "visual" : "normal";
        var maps = this.maps[mode];
        // (no maps in the middle of a command: an operator's motion, f's
        // character)
        if (!maps || this.replaying || (this.keys.length > 0 && this.held.length === 0) || this.regWait)
            return this.take(k);
        var held = this.held.concat([k]);
        var exact = null, longer = false;
        for (var lhs in maps) {
            var keys = maps[lhs].lhs;
            if (keys.length < held.length)
                continue;
            var same = true;
            for (var i = 0; i < held.length && same; i++)
                same = keys[i] === held[i];
            if (!same)
                continue;
            if (keys.length === held.length)
                exact = maps[lhs];
            else
                longer = true;
        }
        if (longer) {
            this.held = held;
            this.host.timer(1000);
            return true;
        }
        this.host.timer(0);
        this.held = [];
        if (exact) {
            this.run(exact.rhs);
            return true;
        }
        // not a map: the keys held go on as themselves, then this one
        if (held.length > 1)
            this.run(held.slice(0, -1));
        return this.take(k);
    },
    timeout: function () {
        var held = this.held;
        this.held = [];
        if (held.length > 0) {
            this.run(held);
            this.host.changed();
        }
    },
    // keys run as typed, without maps; what insert mode would leave to the
    // host is typed here
    run: function (keys) {
        var was = this.replaying;
        this.replaying = true;
        try {
            for (var i = 0; i < keys.length; i++) {
                if (!this.take(keys[i]) && this.inserting()) {
                    var k = keys[i];
                    if (k === "<CR>")
                        this.typeText("\n");
                    else if (k === "<Tab>")
                        this.typeText("\t");
                    else if (k === "<BS>") {
                        var p = this.host.cursor();
                        if (p > 0)
                            this.edit(p - 1, p, "");
                    }
                }
            }
        } finally {
            this.replaying = was;
        }
        this.settle();
    },
    take: function (k) {
        if (this.line) {
            this.lineKey(k);
            return true;
        }
        this.say("");
        if (this.inserting()) {
            this.pos = this.host.cursor();
            return this.insertKey(k);
        }
        // a key for the editor, not for Vim: only between commands
        if (this.keys.length === 0 && PASS[k])
            return false;
        if ((k === "<Esc>" || k === "<C-[>" || k === "<C-c>") && this.mode === "normal") {
            var had = this.keys.length > 0;
            this.keys = [];
            // (with nothing pending, Escape is the editor's: it puts away
            // what is up)
            return had;
        }
        this.keys.push(k);
        var r = this.parse(this.keys);
        if (r === "more")
            return true;
        var keys = this.keys;
        this.keys = [];
        // a key Vim has no use for, between commands: the editor's (Ctrl+Tab,
        // F8, Alt+Left...); a plain character is swallowed, never typed
        if (r === null)
            return !(keys.length === 1 && k.length > 1);
        this.execute(r, keys);
        this.settle();
        this.backToInsert();
        return true;
    },
    // after insert mode's Ctrl+O command: typing again
    backToInsert: function () {
        var o = this.oneShot;
        if (!o || this.mode !== "normal" || this.line || this.keys.length > 0)
            return;
        this.oneShot = null;
        // as Vim: back after the last character only if the command left
        // the cursor on it, on the line it started from
        var t = this.text();
        if (o.eol && bol(t, this.pos) === o.line && this.pos + 1 === eol(t, this.pos))
            this.pos = eol(t, this.pos);
        this.startInsert("insert");
    },
    // the keys so far as a command: {reg, n, had, entry, arg, ...}, "more"
    // when more keys are needed, null when they are no command
    parse: function (keys) {
        var i = 0;
        var reg = null;
        var visual = this.visual();
        var count = function () {
            var s = "";
            while (i < keys.length && /^[0-9]$/.test(keys[i]) && (s !== "" || keys[i] !== "0"))
                s += keys[i++];
            return s === "" ? null : Math.min(parseInt(s, 10), 100000);
        };
        var n1 = count();
        while (keys[i] === "\"") {
            if (i + 1 >= keys.length)
                return "more";
            reg = keys[i + 1];
            if (reg.length !== 1)
                return null;
            i += 2;
            var again = count();
            if (again !== null)
                n1 = (n1 || 1) * again;
        }
        if (i >= keys.length)
            return "more";
        var found = lookup(visual ? visualTree : normalTree, keys, i);
        if (found === "more" || found === null)
            return found;
        var cmd = {
            reg: reg,
            n: n1 === null ? 1 : n1,
            had: n1 !== null,
            entry: found.entry,
            key: found.entry.name
        };
        i = found.next;
        var def = found.entry.def;
        if (found.entry.kind === "op" && !visual) {
            // doubled: whole lines (gUU and gUgU both)
            var n2 = count();
            if (i >= keys.length)
                return "more";
            var opKeys = keysOf(found.entry.name);
            var lastKey = opKeys[opKeys.length - 1];
            var whole = false;
            if (keys[i] === lastKey && (opKeys.length === 1 || i + 1 === keys.length || keys[i + 1] !== lastKey && true)) {
                // dd, >>, guu
                whole = opKeys.length === 1 || keys.length === i + 1;
                if (whole)
                    i++;
            }
            if (!whole && opKeys.length === 2 && keys[i] === opKeys[0]) {
                // gugu
                if (i + 1 >= keys.length)
                    return "more";
                if (keys[i + 1] === opKeys[1]) {
                    whole = true;
                    i += 2;
                }
            }
            if (n2 !== null) {
                cmd.n = cmd.n * n2;
                cmd.had = true;
            }
            if (whole) {
                cmd.whole = true;
                return i === keys.length ? cmd : null;
            }
            var target = lookup(pendingTree, keys, i);
            if (target === "more" || target === null)
                return target;
            cmd.target = target.entry;
            cmd.targetKey = target.entry.name;
            i = target.next;
            def = target.entry.def;
        }
        if (def.arg) {
            if (i >= keys.length)
                return "more";
            cmd.arg = keys[i++];
        }
        return i === keys.length ? cmd : null;
    },
    // a motion's result: {pos, type} or null
    move: function (entry, cmd, op) {
        var t = this.text();
        var def = entry.def;
        var c = {
            t: t,
            p: this.pos,
            n: cmd.n,
            had: cmd.had,
            arg: cmd.arg,
            key: keysOf(entry.name)[0],
            vim: this,
            op: op,
            type: def.type,
            keepCol: null
        };
        if (def.arg && (c.arg === undefined || c.arg.length !== 1))
            return null;
        var p = def.go(c);
        if (p < 0 || p === undefined)
            return null;
        return {
            pos: p,
            type: c.type,
            keepCol: c.keepCol,
            def: def,
            c: c
        };
    },
    execute: function (cmd, keys) {
        var entry = cmd.entry;
        var def = entry.def;
        var visual = this.visual();
        var t = this.text();
        var self = this;
        var record = function (extra) {
            if (self.replaying)
                return;
            self.last = {
                keys: keys.slice(),
                text: "",
                visual: extra || null
            };
            self.recording = self.inserting() ? self.last : null;
        };
        if (entry.kind === "motion") {
            var m = this.move(entry, cmd, false);
            if (!m)
                return;
            if (def.jump && m.pos !== this.pos)
                this.jumped();
            this.pos = m.pos;
            this.wantCol = m.keepCol;
            this.show();
            return;
        }
        if (entry.kind === "object") {
            // (visual mode only: an operator's object comes with the operator)
            var o = def.object(t, this.pos, def.around, cmd.n);
            if (!o)
                return;
            if (o.lines)
                this.mode = "vline";
            if (o.end <= o.start)
                return;
            this.anchor = o.start;
            this.pos = o.end - 1;
            this.wantCol = null;
            this.show();
            return;
        }
        this.wantCol = null;
        if (entry.kind === "act") {
            if (def.op) {
                // visual x, D, u...: an operator by another name
                cmd.entry = {
                    kind: "op",
                    name: def.op,
                    def: OPERATORS[def.op]
                };
                if (def.lines)
                    this.mode = "vline";
                this.execute(cmd, keys);
                return;
            }
            var vis = null;
            if (visual && def.change) {
                var vr = this.visualRange();
                vis = this.reach(vr);
            }
            var ok = def.run(this, cmd);
            if (def.change && ok !== false)
                record(vis);
            if (!this.line && !this.inserting() && !this.visual() && ok !== false)
                this.show();
            return;
        }
        // an operator
        var op = def;
        var range = null;
        if (visual) {
            range = this.visualRange();
            var reach = this.reach(range);
            this.endVisual();
            cmd.times = cmd.n;
            cmd.visual = true;
            if (range.end > range.start) {
                op.run(this, range, cmd);
                if (!op.keep)
                    record(reach);
            }
            return;
        }
        if (cmd.whole) {
            range = this.linesFrom(this.pos, cmd.n);
            if (lineOf(t, this.pos) + cmd.n > lineCount(t))
                return;
        } else if (cmd.target.kind === "object") {
            var ob = cmd.target.def.object(t, this.pos, cmd.target.def.around, cmd.n);
            if (!ob)
                return;
            range = ob;
            if (ob.lines)
                range = {
                    start: bol(t, ob.start),
                    end: Math.min(t.length, eol(t, Math.max(ob.start, ob.end - 1)) + 1),
                    lines: true
                };
        } else if (cmd.target.def.search) {
            // d/pat<CR>: the operator waits for the search line
            this.openLine(cmd.targetKey, "");
            this.line.op = {
                cmd: cmd,
                keys: keys
            };
            return;
        } else {
            var mdef = cmd.target.def;
            var target = cmd.target;
            // cw on a word is ce, and stays on a word's last character: the
            // gap after it stays
            if (entry.name === "c" && mdef.word && wordClass(t[this.pos], false) !== 0)
                target = {
                    kind: "motion",
                    name: "e",
                    def: cmd.targetKey === "w" ? CHANGE_WORD : CHANGE_BIG_WORD
                };
            mdef = target.def;
            if (mdef.empty && mdef.empty({
                    t: t,
                    p: this.pos
                }) && entry.name !== "c")
                return;
            var mv = this.move(target, cmd, true);
            if (!mv) {
                // c$ and cw at a line's end still start an insert
                if (!(entry.name === "c" && (mdef.empty || mdef.word)))
                    return;
                mv = {
                    pos: this.pos,
                    type: "x"
                };
            }
            range = this.motionRange(this.pos, mv, mdef, op);
        }
        if (!range || (range.end <= range.start && !range.lines && entry.name !== "c"))
            return;
        if (cmd.target && cmd.target.def.jump)
            this.marks["'"] = this.pos;
        op.run(this, range, cmd);
        if (!op.keep)
            record(null);
    },
    // what an operator takes from `from` to a motion's end, by Vim's rules
    motionRange: function (from, mv, mdef, op) {
        var t = this.text();
        var a = Math.min(from, mv.pos), b = Math.max(from, mv.pos);
        if (mv.type === "l" || op.lines)
            return {
                start: bol(t, a),
                end: Math.min(t.length, eol(t, b) + 1),
                lines: true
            };
        if (mv.type === "i")
            b = Math.min(t.length, b + 1);
        // dw on a line's last word stops at the line's end
        if (mdef.word && b > a) {
            var z = b;
            while (z > a && isSpace(t[z - 1]))
                z--;
            if (t.slice(z, b).indexOf("\n") >= 0)
                b = z > a ? eol(t, z) : eol(t, a);
        } else if (mv.type === "x" && b > a && b === bol(t, b) && lineOf(t, b) > lineOf(t, a)) {
            // exclusive, ending at a line's start: it ends at the line
            // before's end instead, and from the start of the first
            // line's text or before it is whole lines (d} and d{)
            if (a <= firstNonBlank(t, a))
                return {
                    start: bol(t, a),
                    end: b,
                    lines: true
                };
            b = b - 1;
        }
        return {
            start: a,
            end: b
        };
    },
    // the operator a search line was opened for, to the match found
    searchOp: function (pending, p, typed, type) {
        var cmd = pending.cmd;
        var range = this.motionRange(this.pos, {
            pos: p,
            type: "x"
        }, {}, cmd.entry.def);
        if (range.end <= range.start && !range.lines && cmd.entry.name !== "c")
            return;
        this.marks["'"] = this.pos;
        cmd.entry.def.run(this, range, cmd);
        if (!cmd.entry.def.keep && !this.replaying) {
            this.last = {
                keys: pending.keys.concat(keysOf(typed), ["<CR>"]),
                text: "",
                visual: null
            };
            this.recording = this.inserting() ? this.last : null;
        }
    },
    // what a visual range covers, for the dot
    reach: function (r) {
        var t = this.text();
        if (r.lines)
            return {
                lines: true,
                count: lineOf(t, Math.max(r.start, r.end - 1)) - lineOf(t, r.start) + 1
            };
        return {
            lines: false,
            count: r.end - r.start
        };
    },
    // editor.vimMaps: {"i jk": "<Esc>", "n H": "^", "nv L": "$"}: the
    // modes (n normal, i insert, v visual; none is n), a space, the keys
    // typed, and the keys they stand for, in Vim's names
    setMaps: function (maps) {
        var out = {};
        var names = {
            n: "normal",
            i: "insert",
            v: "visual",
            x: "visual"
        };
        for (var key in maps || {}) {
            var rhs = maps[key];
            if (typeof rhs !== "string")
                continue;
            var m = /^([nivx]+) +(\S.*)$/.exec(key);
            var modes = m ? m[1].split("") : ["n"];
            var lhs = m ? m[2] : key;
            if (lhs === "")
                continue;
            for (var i = 0; i < modes.length; i++) {
                var mode = names[modes[i]];
                if (!out[mode])
                    out[mode] = {};
                out[mode][lhs] = {
                    lhs: keysOf(lhs),
                    rhs: keysOf(rhs)
                };
            }
        }
        this.maps = out;
    }
};

// keys Vim leaves to the editor in normal and visual mode (false from feed)
var PASS = {
    "<C-s>": true,
    "<C-/>": true
};

// ---- the : commands ---------------------------------------------------------------
// name, and `min`, the least of it that will do; run(vim, {from, to (lines),
// ranged, bang, arg, t}) -> a message, or nothing
var EX = [{
        name: "write",
        min: "w",
        run: function (v, a) {
            return v.host.action(a.arg ? "saveAs" : "save", a.arg);
        }
    }, {
        name: "wall",
        min: "wa",
        run: function (v) {
            return v.host.action("saveAll");
        }
    }, {
        name: "update",
        min: "up",
        run: function (v) {
            return v.host.action("save");
        }
    }, {
        name: "quit",
        min: "q",
        run: function (v, a) {
            return v.host.action("window", a.bang ? "closeNow" : "close");
        }
    }, {
        name: "close",
        min: "clo",
        run: function (v, a) {
            return v.host.action("window", a.bang ? "closeNow" : "close");
        }
    }, {
        name: "qall",
        min: "qa",
        run: function (v, a) {
            return v.host.action(a.bang ? "quitAllNow" : "quitAll");
        }
    }, {
        name: "wq",
        min: "wq",
        run: function (v) {
            return v.host.action("saveClose");
        }
    }, {
        name: "wqall",
        min: "wqa",
        run: function (v) {
            return v.host.action("saveAll") || v.host.action("quitAll");
        }
    }, {
        name: "xall",
        min: "xa",
        run: function (v) {
            return v.host.action("saveAll") || v.host.action("quitAll");
        }
    }, {
        name: "xit",
        min: "x",
        run: function (v) {
            return v.host.action("saveClose");
        }
    }, {
        name: "exit",
        min: "exi",
        run: function (v) {
            return v.host.action("saveClose");
        }
    }, {
        name: "split",
        min: "sp",
        run: function (v, a) {
            return v.host.action("split", {
                dir: "below",
                path: a.arg
            });
        }
    }, {
        name: "vsplit",
        min: "vs",
        run: function (v, a) {
            return v.host.action("split", {
                dir: "beside",
                path: a.arg
            });
        }
    }, {
        name: "only",
        min: "on",
        run: function (v) {
            return v.host.action("window", "only");
        }
    }, {
        name: "edit",
        min: "e",
        run: function (v, a) {
            if (a.arg === "")
                return v.host.action(a.bang ? "revert" : "name");
            return v.host.action("edit", a.arg);
        }
    }, {
        name: "tabedit",
        min: "tabe",
        run: function (v, a) {
            return a.arg === "" ? "E471: Argument required" : v.host.action("edit", a.arg);
        }
    }, {
        name: "tabnew",
        min: "tabnew",
        run: function (v, a) {
            return a.arg === "" ? "E471: Argument required" : v.host.action("edit", a.arg);
        }
    }, {
        name: "bnext",
        min: "bn",
        run: function (v) {
            return v.host.action("tabNext");
        }
    }, {
        name: "bprevious",
        min: "bp",
        run: function (v) {
            return v.host.action("tabPrev");
        }
    }, {
        name: "bNext",
        min: "bN",
        run: function (v) {
            return v.host.action("tabPrev");
        }
    }, {
        name: "tabnext",
        min: "tabn",
        run: function (v) {
            return v.host.action("tabNext");
        }
    }, {
        name: "tabprevious",
        min: "tabp",
        run: function (v) {
            return v.host.action("tabPrev");
        }
    }, {
        name: "tabclose",
        min: "tabc",
        run: function (v, a) {
            return v.host.action(a.bang ? "closeNow" : "close");
        }
    }, {
        name: "bdelete",
        min: "bd",
        run: function (v, a) {
            return v.host.action(a.bang ? "closeNow" : "close");
        }
    }, {
        name: "bwipeout",
        min: "bw",
        run: function (v, a) {
            return v.host.action(a.bang ? "closeNow" : "close");
        }
    }, {
        name: "buffer",
        min: "b",
        run: function (v, a) {
            return /^\d+$/.test(a.arg) ? v.host.action("tab", parseInt(a.arg, 10)) : v.host.action("edit", a.arg);
        }
    }, {
        name: "nohlsearch",
        min: "noh",
        run: function (v) {
            v.host.highlight("", false);
        }
    }, {
        name: "format",
        min: "fo",
        run: function (v) {
            return v.host.action("format");
        }
    }, {
        name: "terminal",
        min: "te",
        run: function (v) {
            return v.host.action("term");
        }
    }, {
        name: "tree",
        min: "tree",
        run: function (v) {
            return v.host.action("tree");
        }
    }, {
        name: "Explore",
        min: "Ex",
        run: function (v) {
            return v.host.action("focusTree");
        }
    }, {
        name: "delete",
        min: "d",
        run: function (v, a) {
            var s = lineStart(a.t, a.from);
            v.remove({
                start: s,
                end: Math.min(a.t.length, eol(a.t, lineStart(a.t, a.to)) + 1),
                lines: true
            }, /^[a-zA-Z0-9"+*_]$/.test(a.arg) ? a.arg : null);
        }
    }, {
        name: "yank",
        min: "y",
        run: function (v, a) {
            var s = lineStart(a.t, a.from);
            v.store(/^[a-zA-Z0-9"+*_]$/.test(a.arg) ? a.arg : null, v.taken(a.t, {
                start: s,
                end: Math.min(a.t.length, eol(a.t, lineStart(a.t, a.to)) + 1),
                lines: true
            }), true, true);
        }
    }, {
        name: "join",
        min: "j",
        run: function (v, a) {
            v.join(lineStart(a.t, a.from), Math.max(2, a.to - a.from + 1), !a.bang);
            v.place(firstNonBlank(v.text(), lineStart(v.text(), a.from)));
        }
    }, {
        name: ">",
        min: ">",
        // (:>> shifts twice)
        run: function (v, a) {
            v.shift({
                start: lineStart(a.t, a.from),
                end: eol(a.t, lineStart(a.t, a.to))
            }, 1 + /^>*/.exec(a.arg)[0].length);
            v.place(firstNonBlank(v.text(), lineStart(v.text(), a.to)));
        }
    }, {
        name: "<",
        min: "<",
        run: function (v, a) {
            v.shift({
                start: lineStart(a.t, a.from),
                end: eol(a.t, lineStart(a.t, a.to))
            }, -(1 + /^<*/.exec(a.arg)[0].length));
            v.place(firstNonBlank(v.text(), lineStart(v.text(), a.to)));
        }
    }, {
        name: "sort",
        min: "sor",
        run: function (v, a) {
            var from = a.ranged ? a.from : 0;
            var to = a.ranged ? a.to : lineCount(a.t) - 1;
            var s = lineStart(a.t, from), e = eol(a.t, lineStart(a.t, to));
            // (the empty line after a last line break is no line to sort)
            if (!a.ranged && e === a.t.length && a.t[e - 1] === "\n")
                e--;
            var lines = a.t.slice(s, e).split("\n");
            var num = /n/.test(a.arg);
            lines.sort(function (x, y) {
                if (num) {
                    var p = parseFloat((/-?\d+(\.\d+)?/.exec(x) || ["0"])[0]), q = parseFloat((/-?\d+(\.\d+)?/.exec(y) || ["0"])[0]);
                    return p - q;
                }
                if (/i/.test(a.arg)) {
                    x = x.toLowerCase();
                    y = y.toLowerCase();
                }
                return x < y ? -1 : x > y ? 1 : 0;
            });
            if (a.bang)
                lines.reverse();
            if (/u/.test(a.arg))
                lines = lines.filter(function (l, i) {
                    return i === 0 || l !== lines[i - 1];
                });
            v.edit(s, e, lines.join("\n"));
            v.pos = s;
        }
    }, {
        name: "undo",
        min: "u",
        run: function (v) {
            v.undo();
        }
    }, {
        name: "redo",
        min: "red",
        run: function (v) {
            v.redo();
        }
    }, {
        name: "normal",
        min: "norm",
        run: function (v, a) {
            var keys = keysOf(a.arg);
            var lines = a.ranged ? a.to - a.from + 1 : 1;
            // (each line by its number: the keys may add or take text above)
            for (var i = 0; i < lines; i++) {
                var t = v.text();
                if (a.ranged)
                    v.pos = lineStart(t, a.from + i);
                v.mode = "normal";
                v.run(keys);
                if (v.inserting())
                    v.endInsert();
                v.keys = [];
            }
        }
    }, {
        name: "marks",
        min: "marks",
        run: function (v) {
            var t = v.text();
            return Object.keys(v.marks).filter(function (k) {
                return /[a-zA-Z]/.test(k);
            }).sort().map(function (k) {
                return k + ":" + (lineOf(t, v.marks[k]) + 1);
            }).join("  ") || "No marks set";
        }
    }, {
        name: "registers",
        min: "reg",
        run: function () {
            return Object.keys(registers).sort().map(function (k) {
                return "\"" + k + " " + registers[k].text.replace(/\n/g, "^J").slice(0, 24);
            }).join("   ") || "Nothing in the registers";
        }
    }, {
        name: "display",
        min: "di",
        run: function (v, a) {
            return EX.filter(function (e) {
                return e.name === "registers";
            })[0].run(v, a);
        }
    }, {
        name: "set",
        min: "se",
        run: function (v, a) {
            var out = "";
            a.arg.split(/\s+/).forEach(function (word) {
                if (word === "" || out !== "")
                    return;
                var m = /^(no|inv)?([a-z]+)([!?]|[=:](.*))?$/.exec(word);
                if (!m) {
                    out = "E518: Unknown option: " + word;
                    return;
                }
                var name = OPTIONS[m[2]];
                if (!name && m[1] === undefined && /^no/.test(m[2]) && OPTIONS[m[2].slice(2)]) {
                    name = OPTIONS[m[2].slice(2)];
                    m[1] = "no";
                }
                if (!name) {
                    out = "E518: Unknown option: " + m[2];
                    return;
                }
                var local = name === "ic" || name === "scs" || name === "hls";
                var now = local ? v[name] : v.host.action("get", name);
                if (m[3] === "?") {
                    out = typeof now === "boolean" ? (now ? "  " : "no") + m[2] : m[2] + "=" + now;
                    return;
                }
                var value;
                if (typeof now === "boolean") {
                    if (m[4] !== undefined) {
                        out = "E474: Invalid argument: " + word;
                        return;
                    }
                    value = m[1] === "inv" || m[3] === "!" ? !now : m[1] !== "no";
                } else {
                    if (m[4] === undefined) {
                        out = m[2] + "=" + now;
                        return;
                    }
                    value = parseInt(m[4], 10);
                    if (!(value > 0)) {
                        out = "E521: Number required after =: " + word;
                        return;
                    }
                }
                if (local) {
                    v[name] = value;
                    if (name === "hls" && !value)
                        v.host.highlight("", false);
                } else
                    out = v.host.action("set", {
                        name: name,
                        value: value
                    }) || "";
            });
            return out;
        }
    }];
// :set's names: the host's options (number, wrap, tabWidth, expandTab) and
// the keys' own
var OPTIONS = {
    number: "number",
    nu: "number",
    wrap: "wrap",
    tabstop: "tabWidth",
    ts: "tabWidth",
    shiftwidth: "tabWidth",
    sw: "tabWidth",
    softtabstop: "tabWidth",
    sts: "tabWidth",
    expandtab: "expandTab",
    et: "expandTab",
    ignorecase: "ic",
    ic: "ic",
    smartcase: "scs",
    scs: "scs",
    hlsearch: "hls",
    hls: "hls"
};

function create(host) {
    return new Vim(host);
}

// ---- the file tree's keys -------------------------------------------------------
// The tree has no text: its keys are commands with counts. treeKeys(state,
// key) -> {command, count, arg} when a command is whole, "more" while one
// is being typed, null for none (the state, {keys: []}, keeps what is
// typed between calls).
var TREE = {
    "j": "down",
    "<Down>": "down",
    "<C-n>": "down",
    "k": "up",
    "<Up>": "up",
    "<C-p>": "up",
    "h": "collapse",
    "<Left>": "collapse",
    "l": "open",
    "<Right>": "into",
    "<CR>": "open",
    "o": "open",
    "gg": "first",
    "<Home>": "first",
    "G": "last",
    "<End>": "last",
    "<C-d>": "halfDown",
    "<C-u>": "halfUp",
    "<C-f>": "pageDown",
    "<PageDown>": "pageDown",
    "<C-b>": "pageUp",
    "<PageUp>": "pageUp",
    "/": "filter",
    "n": "next",
    "N": "previous",
    "a": "newFile",
    "A": "newFolder",
    "r": "rename",
    "dd": "delete",
    "yy": "copy",
    "x": "cut",
    "p": "paste",
    "zc": "fold",
    "zo": "unfold",
    "za": "toggleFold",
    "zM": "foldAll",
    "-": "parent",
    "u": "parent",
    "<BS>": "parent",
    "R": "refresh",
    "q": "text",
    "<C-w>l": "text",
    "<C-w><C-l>": "text",
    "<C-w>w": "text",
    "<C-w><C-w>": "text",
    "<C-w>j": "term",
    "<C-w><C-j>": "term",
    "<C-w>h": "stay",
    "<C-w>k": "stay",
    ".": "hidden",
    "gh": "hidden",
    "<Esc>": "escape",
    "<Space>": "choose",
    " ": "choose",
    "D": "trash"
};
var treeRoot = tree([{
        kind: "tree",
        entries: TREE
    }]);
function treeKeys(state, key) {
    state.keys = (state.keys || []).concat([key]);
    var keys = state.keys;
    var i = 0, n = "";
    while (i < keys.length && /^[0-9]$/.test(keys[i]) && (n !== "" || keys[i] !== "0"))
        n += keys[i++];
    if (i >= keys.length)
        return "more";
    var found = lookup(treeRoot, keys, i);
    if (found === "more")
        return "more";
    state.keys = [];
    if (found === null || found.next !== keys.length)
        return null;
    return {
        command: found.entry.def,
        count: n === "" ? 1 : Math.min(10000, parseInt(n, 10)),
        had: n !== ""
    };
}
