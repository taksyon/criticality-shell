.pragma library

// The graphing calculator's mathematics: reading what is typed, working it
// out, and setting it as it is written on paper.
//
//   analyse(text, known)   what a line is: a curve, a function, a
//                          parameter, a point, a value (or what is wrong)
//   typeset(ast)           a tree of boxes: rows, fractions, roots, powers
//   measure / draw         those boxes on a Canvas 2D context
//
// A line is read the way it would be said: 2x, x(x+1) and 3sin x multiply,
// sin 2x is sin(2x), -x^2 is -(x^2), |x| is abs(x). Names are single
// letters (with a subscript: a_1), bar the functions and constants below.

var FUNCS = {
    sin: Math.sin, cos: Math.cos, tan: Math.tan,
    asin: Math.asin, acos: Math.acos, atan: Math.atan,
    arcsin: Math.asin, arccos: Math.acos, arctan: Math.atan,
    sinh: Math.sinh, cosh: Math.cosh, tanh: Math.tanh,
    sec: function (x) { return 1 / Math.cos(x); },
    csc: function (x) { return 1 / Math.sin(x); },
    cot: function (x) { return 1 / Math.tan(x); },
    ln: Math.log,
    log: function (x) { return Math.log(x) / Math.LN10; },
    exp: Math.exp, sqrt: Math.sqrt, cbrt: Math.cbrt, abs: Math.abs,
    floor: Math.floor, ceil: Math.ceil, round: Math.round,
    sign: function (x) { return x > 0 ? 1 : x < 0 ? -1 : 0; },
    min: Math.min, max: Math.max,
    mod: function (a, b) { return a - b * Math.floor(a / b); }
};
var CONSTS = { "π": Math.PI, "τ": 2 * Math.PI, "e": Math.E };
// what may be typed for a symbol; the line is rewritten as it is typed
var WORDS = { pi: "π", tau: "τ", theta: "θ", phi: "φ", alpha: "α", beta: "β", gamma: "γ", lambda: "λ", omega: "ω", sqrt: "√" };
var SHORTHAND = [["<=", "≤"], [">=", "≥"], ["*", "·"]];
var RELS = { "=": 1, "<": 1, ">": 1, "≤": 1, "≥": 1 };

// ---- typing ---------------------------------------------------------------

// The line with its words turned to symbols (pi → π, sqrt → √, <= → ≤),
// and where the cursor has gone: {text, cursor}
function smarten(text, cursor) {
    var out = text, cur = cursor;
    function swap(from, to) {
        var i;
        while ((i = out.indexOf(from)) >= 0) {
            // not inside a longer word that means something (a-sin-h...)
            out = out.slice(0, i) + to + out.slice(i + from.length);
            if (cur > i)
                cur = Math.max(i + to.length, cur - (from.length - to.length));
        }
    }
    for (var w in WORDS)
        swap(w, WORDS[w]);
    for (var k = 0; k < SHORTHAND.length; k++)
        swap(SHORTHAND[k][0], SHORTHAND[k][1]);
    return { text: out, cursor: cur };
}

// ---- reading --------------------------------------------------------------

function isLetter(c) {
    return /[A-Za-zα-ωΑ-Ω]/.test(c);
}

function tokenize(s) {
    var out = [], i = 0;
    while (i < s.length) {
        var c = s[i];
        if (/\s/.test(c)) {
            i++;
        } else if (/[0-9.]/.test(c)) {
            var j = i;
            while (j < s.length && /[0-9.]/.test(s[j]))
                j++;
            var n = Number(s.slice(i, j));
            if (isNaN(n))
                throw "not a number: " + s.slice(i, j);
            out.push({ t: "num", v: n, s: s.slice(i, j) });
            i = j;
        } else if (isLetter(c)) {
            var e = i;
            while (e < s.length && /[A-Za-z]/.test(s[e]))
                e++;
            var run = s.slice(i, e), name = "";
            // the longest function name the run starts with, else a letter
            for (var f in FUNCS)
                if (run.indexOf(f) === 0 && f.length > name.length)
                    name = f;
            for (var w in WORDS)
                if (run.indexOf(w) === 0 && w.length > name.length)
                    name = w;
            if (name.length > 1) {
                out.push(WORDS[name] === "√" ? { t: "op", v: "√" } : { t: "id", v: WORDS[name] || name });
                i += name.length;
            } else {
                var id = c;
                i++;
                // a subscript: a_1, a_{12}
                if (s[i] === "_") {
                    var m = /^_(\{[A-Za-z0-9]+\}|[A-Za-z0-9])/.exec(s.slice(i));
                    if (m) {
                        id += "_" + m[1].replace(/[{}]/g, "");
                        i += m[0].length;
                    }
                }
                out.push({ t: "id", v: id });
            }
        } else if ("+-·×/÷^()|,!√=<>≤≥*".indexOf(c) >= 0) {
            var v = c === "*" || c === "×" ? "·" : c === "÷" ? "/" : c;
            if ((c === "<" || c === ">") && s[i + 1] === "=") {
                v = c === "<" ? "≤" : "≥";
                i++;
            }
            out.push({ t: "op", v: v });
            i++;
        } else {
            throw "can't read “" + c + "”";
        }
    }
    return out;
}

// known: {funcs: {name: true}} the functions defined on other lines
function Parser(tokens, known) {
    this.toks = tokens;
    this.pos = 0;
    this.known = known || {};
    this.bars = 0;
}
Parser.prototype.peek = function () { return this.toks[this.pos]; };
Parser.prototype.isOp = function (v) {
    var t = this.toks[this.pos];
    return !!t && t.t === "op" && t.v === v;
};
Parser.prototype.take = function (v) {
    if (!this.isOp(v))
        throw v === ")" ? "a bracket isn't closed" : "expected " + v;
    this.pos++;
};
Parser.prototype.startsOperand = function () {
    var t = this.peek();
    if (!t)
        return false;
    if (t.t === "num" || t.t === "id")
        return true;
    return t.v === "(" || t.v === "√" || (t.v === "|" && this.bars === 0);
};
Parser.prototype.expr = function () {
    var a = this.term();
    while (this.isOp("+") || this.isOp("-")) {
        var op = this.toks[this.pos++].v;
        a = { k: "bin", op: op, a: a, b: this.term() };
    }
    return a;
};
Parser.prototype.term = function () {
    var a = this.unary();
    for (;;) {
        if (this.isOp("·") || this.isOp("/")) {
            var op = this.toks[this.pos++].v;
            a = { k: "bin", op: op, a: a, b: this.unary() };
        } else if (this.startsOperand()) {
            a = { k: "bin", op: "·", a: a, b: this.power(), implied: true };
        } else {
            return a;
        }
    }
};
// what a function without brackets takes: sin 2x, but not sin x + 1
Parser.prototype.chain = function () {
    var a = this.unary();
    while (this.startsOperand() && !(this.peek().t === "id" && FUNCS[this.peek().v]))
        a = { k: "bin", op: "·", a: a, b: this.power(), implied: true };
    return a;
};
Parser.prototype.unary = function () {
    if (this.isOp("-")) {
        this.pos++;
        return { k: "neg", a: this.unary() };
    }
    if (this.isOp("+")) {
        this.pos++;
        return this.unary();
    }
    return this.power();
};
Parser.prototype.power = function () {
    var a = this.postfix();
    if (this.isOp("^")) {
        this.pos++;
        // right to left, and the exponent may be signed: 2^-x
        var b = this.isOp("-") ? (this.pos++, { k: "neg", a: this.power() }) : this.power();
        return { k: "bin", op: "^", a: a, b: b };
    }
    return a;
};
Parser.prototype.postfix = function () {
    var a = this.primary();
    while (this.isOp("!")) {
        this.pos++;
        a = { k: "fact", a: a };
    }
    return a;
};
Parser.prototype.args = function () {
    var list = [this.expr()];
    while (this.isOp(",")) {
        this.pos++;
        list.push(this.expr());
    }
    return list;
};
Parser.prototype.primary = function () {
    var t = this.peek();
    if (!t)
        throw "something is missing at the end";
    if (t.t === "num") {
        this.pos++;
        return { k: "num", v: t.v, s: t.s };
    }
    if (t.t === "id") {
        this.pos++;
        if (FUNCS[t.v]) {
            if (this.isOp("(")) {
                this.pos++;
                var a = this.args();
                this.take(")");
                return { k: "call", f: t.v, args: a };
            }
            // sin^2 x
            if (this.isOp("^")) {
                this.pos++;
                var p = this.postfix();
                return { k: "bin", op: "^", a: { k: "call", f: t.v, args: [this.chain()], bare: true }, b: p, funcPower: true };
            }
            return { k: "call", f: t.v, args: [this.chain()], bare: true };
        }
        if (this.known.funcs && this.known.funcs[t.v] && this.isOp("(")) {
            this.pos++;
            var ua = this.args();
            this.take(")");
            return { k: "ucall", f: t.v, args: ua };
        }
        return { k: "var", n: t.v };
    }
    if (t.v === "(") {
        this.pos++;
        var list = this.args();
        this.take(")");
        return list.length === 1 ? list[0] : { k: "tuple", items: list };
    }
    if (t.v === "√") {
        this.pos++;
        return { k: "call", f: "sqrt", args: [this.postfix()] };
    }
    if (t.v === "|" && this.bars === 0) {
        this.pos++;
        this.bars++;
        var inner = this.expr();
        this.bars--;
        if (!this.isOp("|"))
            throw "an absolute value isn't closed";
        this.pos++;
        return { k: "abs", a: inner };
    }
    throw "didn't expect " + t.v;
};

// "lhs rel rhs" or a bare expression: {lhs, rel, rhs}
function parse(text, known) {
    var p = new Parser(tokenize(text), known);
    if (p.toks.length === 0)
        return null;
    var lhs = p.expr(), rel = "", rhs = null;
    var t = p.peek();
    if (t && t.t === "op" && RELS[t.v]) {
        rel = t.v;
        p.pos++;
        rhs = p.expr();
    }
    if (p.pos < p.toks.length)
        throw "didn't expect " + (p.peek().v !== undefined ? p.peek().v : "that");
    return { lhs: lhs, rel: rel, rhs: rhs };
}

function vars(ast, into) {
    into = into || {};
    if (!ast)
        return into;
    switch (ast.k) {
    case "var":
        if (CONSTS[ast.n] === undefined)
            into[ast.n] = true;
        break;
    case "bin":
        vars(ast.a, into);
        vars(ast.b, into);
        break;
    case "neg": case "fact": case "abs":
        vars(ast.a, into);
        break;
    case "call": case "ucall":
        ast.args.forEach(function (a) { vars(a, into); });
        break;
    case "tuple":
        ast.items.forEach(function (a) { vars(a, into); });
        break;
    }
    return into;
}

function factorial(n) {
    if (n < 0 || Math.round(n) !== n || n > 170)
        return NaN;
    var r = 1;
    for (var i = 2; i <= n; i++)
        r *= i;
    return r;
}

// a function of the environment ({x, y, a, ...}); scope.funcs holds the
// functions defined on other lines as {param, fn}
function compile(ast, scope) {
    switch (ast.k) {
    case "num":
        var v = ast.v;
        return function () { return v; };
    case "var":
        var n = ast.n;
        if (CONSTS[n] !== undefined) {
            var c = CONSTS[n];
            return function () { return c; };
        }
        return function (env) { return env[n]; };
    case "neg":
        var na = compile(ast.a, scope);
        return function (env) { return -na(env); };
    case "abs":
        var aa = compile(ast.a, scope);
        return function (env) { return Math.abs(aa(env)); };
    case "fact":
        var fa = compile(ast.a, scope);
        return function (env) { return factorial(fa(env)); };
    case "bin":
        var a = compile(ast.a, scope), b = compile(ast.b, scope);
        switch (ast.op) {
        case "+": return function (env) { return a(env) + b(env); };
        case "-": return function (env) { return a(env) - b(env); };
        case "·": return function (env) { return a(env) * b(env); };
        case "/": return function (env) { return a(env) / b(env); };
        case "^": return function (env) {
            var base = a(env), ex = b(env), r = Math.pow(base, ex);
            // an odd root of a negative number: x^(1/3)
            if (isNaN(r) && base < 0) {
                var q = Math.round(1 / ex);
                if (q % 2 !== 0 && Math.abs(1 / ex - q) < 1e-9)
                    return -Math.pow(-base, ex);
            }
            return r;
        };
        }
        throw "unknown operator";
    case "call":
        var f = FUNCS[ast.f], args = ast.args.map(function (x) { return compile(x, scope); });
        if (args.length === 1) {
            var a0 = args[0];
            return function (env) { return f(a0(env)); };
        }
        return function (env) { return f.apply(null, args.map(function (g) { return g(env); })); };
    case "ucall":
        var name = ast.f, uargs = ast.args.map(function (x) { return compile(x, scope); });
        return function (env) {
            var def = scope.funcs[name];
            if (!def || env.__depth > 40)
                return NaN;
            var inner = Object.create(env);
            inner[def.param] = uargs[0](env);
            inner.__depth = (env.__depth || 0) + 1;
            return def.fn(inner);
        };
    case "tuple":
        throw "a point can't be used in a sum";
    }
    throw "can't work that out";
}

// What a line is. `known` = {funcs: {f: true}}, the names other lines
// define. Returns {kind, ...}:
//   empty
//   error    {message}
//   def      {name, param, body}           f(x) = ...   (drawn as y = f(x))
//   param    {name, body, literal}         a = 2        (literal: a slider)
//   curve    {axis: "y"|"x", rel, body}    y = f(x), x = g(y), y < f(x)
//   implicit {body, rel}                   x^2 + y^2 = 4 (body: lhs - rhs)
//   point    {px, py}                      (1, 2)
//   value    {body}                        2 + 2
// and always `needs`: the names it uses, bar x and y; `st`: what was read
function analyse(text, known) {
    var st;
    try {
        var m = /^\s*([A-Za-z](?:_[A-Za-z0-9]+)?)\s*\(\s*([A-Za-z])\s*\)\s*=(.*)$/.exec(text);
        if (m && !FUNCS[m[1]] && m[1] !== "x" && m[1] !== "y" && m[1] !== "e") {
            var body = parse(m[3], known);
            if (!body || body.rel)
                return { kind: "error", message: "f(x) = needs something after it" };
            var need = vars(body.lhs);
            delete need[m[2]];
            return { kind: "def", name: m[1], param: m[2], body: body.lhs, needs: Object.keys(need), st: { def: m[1], param: m[2], rhs: body.lhs } };
        }
        st = parse(text, known);
    } catch (e) {
        return { kind: "error", message: String(e) };
    }
    if (!st)
        return { kind: "empty" };
    var all = vars(st.lhs);
    if (st.rhs)
        vars(st.rhs, all);
    var hasX = !!all.x, hasY = !!all.y;
    delete all.x;
    delete all.y;
    var needs = Object.keys(all);
    function res(o) {
        o.needs = needs;
        o.st = st;
        return o;
    }
    if (!st.rel) {
        if (st.lhs.k === "tuple") {
            if (st.lhs.items.length !== 2 || hasX || hasY)
                return res({ kind: "error", message: "a point is (a, b)" });
            return res({ kind: "point", px: st.lhs.items[0], py: st.lhs.items[1] });
        }
        if (hasY)
            return res({ kind: "error", message: "write it as x = … or y = …" });
        return hasX ? res({ kind: "curve", axis: "y", rel: "=", body: st.lhs }) : res({ kind: "value", body: st.lhs });
    }
    if (st.lhs.k === "tuple" || st.rhs.k === "tuple")
        return res({ kind: "error", message: "a point stands on its own line" });
    var lv = st.lhs.k === "var" ? st.lhs.n : "", rv = st.rhs.k === "var" ? st.rhs.n : "";
    var lhsVars = vars(st.lhs), rhsVars = vars(st.rhs);
    var flip = { "<": ">", ">": "<", "≤": "≥", "≥": "≤", "=": "=" };
    if (lv === "y" && !rhsVars.y)
        return res({ kind: "curve", axis: "y", rel: st.rel, body: st.rhs });
    if (rv === "y" && !lhsVars.y)
        return res({ kind: "curve", axis: "y", rel: flip[st.rel], body: st.lhs });
    if (lv === "x" && !rhsVars.x)
        return res({ kind: "curve", axis: "x", rel: st.rel, body: st.rhs });
    if (rv === "x" && !lhsVars.x)
        return res({ kind: "curve", axis: "x", rel: flip[st.rel], body: st.lhs });
    if (lv && st.rel === "=" && !hasX && !hasY && CONSTS[lv] === undefined) {
        needs = Object.keys(rhsVars);
        var lit = st.rhs.k === "num" ? st.rhs.v : st.rhs.k === "neg" && st.rhs.a.k === "num" ? -st.rhs.a.v : null;
        return res({ kind: "param", name: lv, body: st.rhs, literal: lit });
    }
    if (!hasX && !hasY)
        return res({ kind: "error", message: "nothing to draw: no x or y in it" });
    return res({ kind: "implicit", rel: st.rel, body: { k: "bin", op: "-", a: st.lhs, b: st.rhs } });
}

// ---- setting --------------------------------------------------------------

var PREC = { "+": 1, "-": 1, "·": 2, "/": 2, "^": 4 };

function txt(s, italic) {
    return { t: "txt", s: s, it: !!italic };
}
function wrap(ast, min) {
    var b = setting(ast);
    var p = ast.k === "bin" ? PREC[ast.op] : ast.k === "neg" ? 1.5 : 9;
    // a fraction is its own bracket
    if (ast.k === "bin" && ast.op === "/")
        p = 9;
    return p < min ? { t: "par", b: b } : b;
}
function name(n) {
    var i = n.indexOf("_");
    if (i < 0)
        return txt(n, true);
    return { t: "sub", b: txt(n.slice(0, i), true), e: txt(n.slice(i + 1), false) };
}
function setting(ast) {
    switch (ast.k) {
    case "num":
        return txt(ast.s !== undefined ? ast.s : String(ast.v));
    case "var":
        return name(ast.n);
    case "neg":
        return { t: "row", c: [txt("−"), wrap(ast.a, 2)] };
    case "abs":
        return { t: "abs", b: setting(ast.a) };
    case "fact":
        return { t: "row", c: [wrap(ast.a, 5), txt("!")] };
    case "tuple":
        var items = [];
        ast.items.forEach(function (it, i) {
            if (i)
                items.push(txt(", "));
            items.push(setting(it));
        });
        return { t: "par", b: { t: "row", c: items } };
    case "call":
        if (ast.f === "sqrt")
            return { t: "sqrt", b: setting(ast.args[0]) };
        if (ast.f === "abs")
            return { t: "abs", b: setting(ast.args[0]) };
        var inside = [];
        ast.args.forEach(function (a, i) {
            if (i)
                inside.push(txt(", "));
            inside.push(setting(a));
        });
        return { t: "row", c: [txt(ast.f), { t: "par", b: { t: "row", c: inside } }] };
    case "ucall":
        return { t: "row", c: [name(ast.f), { t: "par", b: setting(ast.args[0]) }] };
    case "bin":
        if (ast.op === "/")
            return { t: "frac", n: setting(ast.a), d: setting(ast.b) };
        if (ast.op === "^") {
            if (ast.funcPower)
                return { t: "row", c: [{ t: "sup", b: txt(ast.a.f), e: setting(ast.b) }, { t: "par", b: setting(ast.a.args[0]) }] };
            // a power of a power, a fraction or a sum is bracketed
            var base = ast.a.k === "bin" || ast.a.k === "neg" || (ast.a.k === "call" && ast.a.f !== "sqrt" && ast.a.f !== "abs" && false) ? { t: "par", b: setting(ast.a) } : setting(ast.a);
            return { t: "sup", b: base, e: setting(ast.b) };
        }
        if (ast.op === "·") {
            var l = wrap(ast.a, 2), r = wrap(ast.b, 2);
            // 2x and x(x+1) are written side by side; 2·3 needs its dot
            // (and a·sin x, which side by side would read as arcsin)
            var named = function (n) { return n.k === "call" && n.f !== "sqrt" && n.f !== "abs"; };
            var dot = ast.b.k === "num" || (ast.b.k === "bin" && ast.b.op === "^" && (ast.b.a.k === "num" || (named(ast.b.a) && ast.a.k !== "num"))) || ast.b.k === "neg" || (named(ast.b) && ast.a.k !== "num");
            return { t: "row", c: dot ? [l, txt(" · "), r] : [l, r] };
        }
        return { t: "row", c: [wrap(ast.a, 1), txt(ast.op === "-" ? " − " : " + "), wrap(ast.b, ast.op === "-" ? 2 : 1)] };
    }
    return txt("?");
}

// the boxes for a whole line as analyse() read it
function typeset(info) {
    if (!info || !info.st)
        return null;
    var st = info.st;
    if (st.def)
        return { t: "row", c: [name(st.def), { t: "par", b: name(st.param) }, txt(" = "), setting(st.rhs)] };
    if (!st.rel)
        return setting(st.lhs);
    return { t: "row", c: [setting(st.lhs), txt(" " + st.rel + " "), setting(st.rhs)] };
}

// `look`: {family, mathItalic, colour, least, widthOf}. With a mathematics
// font (mathItalic) the letters are its own italics (𝑥); without, the
// face is slanted. `least` is the smallest a fraction or an exponent is
// set; `widthOf(text, px, italic)` measures where there is no context to
// measure with.
function italicise(s) {
    var out = "";
    for (var i = 0; i < s.length; i++) {
        var c = s.charCodeAt(i);
        if (s[i] === "h")
            out += "ℎ";
        else if (c >= 97 && c <= 122)
            out += String.fromCodePoint(0x1D44E + c - 97);
        else if (c >= 65 && c <= 90)
            out += String.fromCodePoint(0x1D434 + c - 65);
        else if (c >= 0x3B1 && c <= 0x3C9)
            out += String.fromCodePoint(0x1D6FC + c - 0x3B1);
        else
            out += s[i];
    }
    return out;
}
function font(ctx, box, size, look) {
    var slant = box.it && !look.mathItalic ? "italic " : "";
    ctx.font = slant + Math.max(6, Math.round(size)) + "px \"" + look.family + "\"";
}
function shown(box, look) {
    return box.it && look.mathItalic ? italicise(box.s) : box.s;
}

// sizes each box in place (w, up, down: the reach above and below the
// line it is written on) and returns the box
function measure(ctx, box, size, look) {
    box.size = size;
    switch (box.t) {
    case "txt":
        if (look.widthOf) {
            box.w = look.widthOf(shown(box, look), Math.max(6, Math.round(size)), box.it && !look.mathItalic);
        } else {
            font(ctx, box, size, look);
            box.w = ctx.measureText(shown(box, look)).width;
        }
        box.up = size * 0.74;
        box.down = size * 0.24;
        break;
    case "row":
        box.w = 0;
        box.up = size * 0.74;
        box.down = size * 0.24;
        box.c.forEach(function (c) {
            measure(ctx, c, size, look);
            box.w += c.w;
            box.up = Math.max(box.up, c.up);
            box.down = Math.max(box.down, c.down);
        });
        break;
    case "frac":
        var fs = Math.max(size * 0.86, look.least || 9);
        measure(ctx, box.n, fs, look);
        measure(ctx, box.d, fs, look);
        box.pad = size * 0.18;
        box.axis = size * 0.27;
        box.gap = size * 0.14;
        box.w = Math.max(box.n.w, box.d.w) + box.pad * 2;
        box.up = box.axis + box.gap + box.n.up + box.n.down;
        box.down = box.gap + box.d.up + box.d.down - box.axis;
        break;
    case "sup": case "sub":
        var es = Math.max(size * 0.7, look.least || 9);
        measure(ctx, box.b, size, look);
        measure(ctx, box.e, es, look);
        box.w = box.b.w + box.e.w + size * 0.04;
        if (box.t === "sup") {
            box.rise = Math.max(size * 0.38, box.b.up - es * 0.42);
            box.up = Math.max(box.b.up, box.rise + box.e.up);
            box.down = box.b.down;
        } else {
            box.rise = -size * 0.2;
            box.up = box.b.up;
            box.down = Math.max(box.b.down, -box.rise + box.e.down);
        }
        break;
    case "sqrt":
        measure(ctx, box.b, size, look);
        box.hook = size * 0.62;
        box.over = size * 0.16;
        box.w = box.hook + box.b.w + size * 0.12;
        box.up = box.b.up + box.over;
        box.down = box.b.down;
        break;
    case "par": case "abs":
        measure(ctx, box.b, size, look);
        box.side = box.t === "par" ? size * 0.3 : size * 0.22;
        box.w = box.b.w + box.side * 2;
        box.up = box.b.up;
        box.down = box.b.down;
        break;
    }
    return box;
}

// draws a measured box with its left end at x on the line y
function draw(ctx, box, x, y, look) {
    var size = box.size;
    ctx.fillStyle = look.colour;
    ctx.strokeStyle = look.colour;
    switch (box.t) {
    case "txt":
        font(ctx, box, size, look);
        ctx.fillText(shown(box, look), x, y);
        break;
    case "row":
        box.c.forEach(function (c) {
            draw(ctx, c, x, y, look);
            x += c.w;
        });
        break;
    case "frac":
        var bar = y - box.axis;
        draw(ctx, box.n, x + (box.w - box.n.w) / 2, bar - box.gap - box.n.down, look);
        draw(ctx, box.d, x + (box.w - box.d.w) / 2, bar + box.gap + box.d.up, look);
        ctx.lineWidth = Math.max(1, size * 0.06);
        ctx.beginPath();
        ctx.moveTo(x + box.pad * 0.4, bar);
        ctx.lineTo(x + box.w - box.pad * 0.4, bar);
        ctx.stroke();
        break;
    case "sup": case "sub":
        draw(ctx, box.b, x, y, look);
        draw(ctx, box.e, x + box.b.w + size * 0.04, y - box.rise, look);
        break;
    case "sqrt":
        var top = y - box.up + size * 0.05, bottom = y + box.down - size * 0.02;
        ctx.lineWidth = Math.max(1, size * 0.065);
        ctx.lineJoin = "miter";
        ctx.beginPath();
        ctx.moveTo(x + box.hook * 0.08, y - size * 0.22);
        ctx.lineTo(x + box.hook * 0.3, y - size * 0.3);
        ctx.lineTo(x + box.hook * 0.55, bottom);
        ctx.lineTo(x + box.hook * 0.92, top);
        ctx.lineTo(x + box.w - size * 0.04, top);
        ctx.stroke();
        draw(ctx, box.b, x + box.hook, y, look);
        break;
    case "par": case "abs":
        var t = y - box.up + size * 0.02, b = y + box.down - size * 0.02, s = box.side;
        ctx.lineWidth = Math.max(1, size * 0.065);
        ctx.beginPath();
        if (box.t === "par") {
            ctx.moveTo(x + s * 0.8, t);
            ctx.quadraticCurveTo(x + s * 0.05, (t + b) / 2, x + s * 0.8, b);
            ctx.moveTo(x + box.w - s * 0.8, t);
            ctx.quadraticCurveTo(x + box.w - s * 0.05, (t + b) / 2, x + box.w - s * 0.8, b);
        } else {
            ctx.moveTo(x + s * 0.5, t);
            ctx.lineTo(x + s * 0.5, b);
            ctx.moveTo(x + box.w - s * 0.5, t);
            ctx.lineTo(x + box.w - s * 0.5, b);
        }
        ctx.stroke();
        draw(ctx, box.b, x + s, y, look);
        break;
    }
}

// ---- the sheet: every line worked out together ----------------------------

// texts: the lines. Returns {lines: [info...], env, scope}: each info as
// analyse() gave it, plus `fn` (compiled), `value` (params, values and
// points) and `missing` (names nothing defines).
function sheet(texts) {
    var known = { funcs: {} };
    // the functions first, so a line above its definition can use it
    texts.forEach(function (t) {
        var m = /^\s*([A-Za-z](?:_[A-Za-z0-9]+)?)\s*\(\s*([A-Za-z])\s*\)\s*=/.exec(t);
        if (m && !FUNCS[m[1]] && m[1] !== "x" && m[1] !== "y" && m[1] !== "e")
            known.funcs[m[1]] = true;
    });
    var scope = { funcs: {} }, env = {};
    var lines = texts.map(function (t) { return analyse(t, known); });
    lines.forEach(function (l) {
        try {
            if (l.kind === "def") {
                l.fn = compile(l.body, scope);
                scope.funcs[l.name] = { param: l.param, fn: l.fn };
            } else if (l.kind === "point") {
                l.fx = compile(l.px, scope);
                l.fy = compile(l.py, scope);
            } else if (l.body) {
                l.fn = compile(l.body, scope);
            }
        } catch (e) {
            l.kind = "error";
            l.message = String(e);
        }
    });
    // parameters may lean on each other, in any order
    var params = lines.filter(function (l) { return l.kind === "param"; });
    for (var pass = 0; pass < 6; pass++)
        params.forEach(function (l) {
            var v = l.fn(env);
            if (isFinite(v))
                env[l.name] = v;
            l.value = v;
        });
    lines.forEach(function (l) {
        if (!l.needs)
            return;
        l.missing = l.needs.filter(function (n) { return env[n] === undefined && !(l.kind === "param" && n === l.name); });
        if (l.kind === "value" && l.missing.length === 0)
            l.value = l.fn(env);
        if (l.kind === "point" && l.missing.length === 0)
            l.value = [l.fx(env), l.fy(env)];
    });
    return { lines: lines, env: env, scope: scope };
}

// a number as it is shown: 6 significant figures, no trailing noughts
function show(v) {
    if (v === undefined || v === null || isNaN(v))
        return "undefined";
    if (!isFinite(v))
        return v > 0 ? "∞" : "−∞";
    var a = Math.abs(v), s;
    if (a !== 0 && (a >= 1e9 || a < 1e-5))
        s = v.toExponential(4).replace(/\.?0+e/, "e").replace("e+", "e").replace(/e(-?\d+)/, " × 10^$1");
    else
        s = String(Number(v.toPrecision(6)));
    return s.replace("-", "−");
}

// grid steps: 1, 2 or 5 times a power of ten, at least `least` units
function niceStep(least) {
    var p = Math.pow(10, Math.floor(Math.log(least) / Math.LN10)), m = least / p;
    return (m <= 1 ? 1 : m <= 2 ? 2 : m <= 5 ? 5 : 10) * p;
}
