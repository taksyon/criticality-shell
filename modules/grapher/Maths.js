// modules/grapher/Maths.js
.pragma library

// The graphing calculator's mathematics: reading a line and working it out.
// (Editor.js keeps the line as it is typed and set; what it hands over
// here is the line written out flat: a fraction as ((a)/(b)), a power as
// ^(n), a root as √(a), a sum as Σ(n=1;5), an integral as ∫(0;1), d/dx
// as ∂x.)
//
//   analyse(text, known)   what a line is: a curve, a function, a value
//                          with a slider, a point, a sum (or what is wrong)
//   sheet(texts)           every line worked out together
//
// A line is read the way it would be said: 2x, x(x+1) and 3sin x multiply,
// sin 2x is sin(2x), -x^2 is -(x^2), |x| is abs(x). Names are single
// letters (with a subscript: a_1), bar the functions and constants below.
// A list ([1,2,3], [1...10], [0,0.5...3]) goes through any sum an element
// at a time, so one line can draw a family of curves.

function sec(x) { return 1 / Math.cos(x); }
function csc(x) { return 1 / Math.sin(x); }
function cot(x) { return 1 / Math.tan(x); }
var FUNCS = {
    sin: Math.sin, cos: Math.cos, tan: Math.tan,
    asin: Math.asin, acos: Math.acos, atan: Math.atan,
    arcsin: Math.asin, arccos: Math.acos, arctan: Math.atan,
    sinh: Math.sinh, cosh: Math.cosh, tanh: Math.tanh,
    sec: sec, csc: csc, cot: cot,
    ln: Math.log,
    log: function (x) { return Math.log(x) / Math.LN10; },
    exp: Math.exp, sqrt: Math.sqrt, cbrt: Math.cbrt, abs: Math.abs,
    floor: Math.floor, ceil: Math.ceil, round: Math.round,
    sign: function (x) { return x > 0 ? 1 : x < 0 ? -1 : 0; }
};
// two of a kind
var FUNCS2 = {
    mod: function (a, b) { return a - b * Math.floor(a / b); },
    nCr: function (n, r) { return factorial(n) / (factorial(r) * factorial(n - r)); },
    nPr: function (n, r) { return factorial(n) / factorial(n - r); }
};
function numbers(l) {
    return Array.isArray(l) ? l.filter(function (v) { return typeof v === "number"; }) : [l];
}
// a whole list at once
var LISTFUNCS = {
    total: function (l) { return numbers(l).reduce(function (a, b) { return a + b; }, 0); },
    length: function (l) { return numbers(l).length; },
    mean: function (l) { var n = numbers(l); return n.reduce(function (a, b) { return a + b; }, 0) / n.length; },
    median: function (l) {
        var n = numbers(l).slice().sort(function (a, b) { return a - b; }), h = n.length >> 1;
        return n.length === 0 ? NaN : n.length % 2 ? n[h] : (n[h - 1] + n[h]) / 2;
    },
    min: function (l) { return Math.min.apply(null, numbers(l)); },
    max: function (l) { return Math.max.apply(null, numbers(l)); },
    sort: function (l) { return numbers(l).slice().sort(function (a, b) { return a - b; }); }
};
var CONSTS = { "π": Math.PI, "τ": 2 * Math.PI, "e": Math.E, "∞": Infinity };
// a symbol spelt out (the editor turns these to the symbol as they are
// typed; a line from a file or the clipboard may still have the word)
var WORDS = { pi: "π", tau: "τ", theta: "θ", phi: "φ", alpha: "α", beta: "β", gamma: "γ", delta: "δ", lambda: "λ", sigma: "σ", rho: "ρ", omega: "ω", infinity: "∞", infty: "∞" };
var RELS = { "=": 1, "<": 1, ">": 1, "≤": 1, "≥": 1 };

// every name that is a function's, for the editor to set upright
function names() {
    var out = {}, k;
    for (k in FUNCS)
        out[k] = true;
    for (k in FUNCS2)
        out[k] = true;
    for (k in LISTFUNCS)
        out[k] = true;
    return out;
}
function isFunc(n) {
    return FUNCS[n] !== undefined || FUNCS2[n] !== undefined || LISTFUNCS[n] !== undefined;
}

// ---- reading --------------------------------------------------------------

function isLetter(c) {
    return /[A-Za-zα-ω]/.test(c);
}

function tokenize(s) {
    var out = [], i = 0, m;
    while (i < s.length) {
        var c = s[i];
        if (/\s/.test(c)) {
            i++;
        } else if (s.substr(i, 3) === "...") {
            out.push({ t: "op", v: "…" });
            i += 3;
        } else if (/[0-9]/.test(c) || (c === "." && /[0-9]/.test(s[i + 1] || ""))) {
            m = /^(\d+(\.(?!\.)\d*)?|\.\d+)/.exec(s.slice(i));
            out.push({ t: "num", v: Number(m[0]) });
            i += m[0].length;
        } else if (c === "∞") {
            out.push({ t: "id", v: "∞" });
            i++;
        } else if (c === "∂") {
            // d/dx: the letter it is taken against follows
            m = /^∂([A-Za-zα-ω](?:_\{?[A-Za-z0-9]+\}?)?)/.exec(s.slice(i));
            if (!m)
                throw "d/d… needs a letter";
            out.push({ t: "op", v: "∂", n: m[1].replace(/[{}]/g, "") });
            i += m[0].length;
        } else if (isLetter(c)) {
            var e = i;
            while (e < s.length && /[A-Za-z]/.test(s[e]))
                e++;
            var run = s.slice(i, e), name = "";
            // the longest function name the run starts with, else a letter
            var all = [FUNCS, FUNCS2, LISTFUNCS, WORDS];
            for (var a = 0; a < all.length; a++)
                for (var f in all[a])
                    if (run.indexOf(f) === 0 && f.length > name.length)
                        name = f;
            if (name.length > 1) {
                out.push({ t: "id", v: WORDS[name] || name });
                i += name.length;
            } else {
                var id = c;
                i++;
                // a subscript: a_1, a_{12}
                m = /^_(\{[A-Za-z0-9]+\}|[A-Za-z0-9])/.exec(s.slice(i));
                if (m) {
                    id += "_" + m[1].replace(/[{}]/g, "");
                    i += m[0].length;
                }
                out.push({ t: "id", v: id });
            }
        } else if ("+-−·×/÷^()|,!√=<>≤≥*[]{}:;'ΣΠ∫…".indexOf(c) >= 0) {
            var v = c === "*" || c === "×" ? "·" : c === "÷" ? "/" : c === "−" ? "-" : c;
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
    // inside an integral, d and a letter end what is integrated
    this.stopD = false;
}
Parser.prototype.peek = function () { return this.toks[this.pos]; };
Parser.prototype.isOp = function (v) {
    var t = this.toks[this.pos];
    return !!t && t.t === "op" && t.v === v;
};
Parser.prototype.isRel = function () {
    var t = this.toks[this.pos];
    return !!t && t.t === "op" && RELS[t.v] === 1;
};
Parser.prototype.take = function (v) {
    if (!this.isOp(v))
        throw v === ")" ? "a bracket isn't closed" : this.peek() ? "expected " + v : "something is missing at the end";
    this.pos++;
};
Parser.prototype.atD = function () {
    var t = this.toks[this.pos], n = this.toks[this.pos + 1];
    return this.stopD && !!t && t.t === "id" && t.v === "d" && !!n && n.t === "id";
};
Parser.prototype.startsOperand = function () {
    var t = this.peek();
    if (!t || this.atD())
        return false;
    if (t.t === "num" || t.t === "id")
        return true;
    return t.v === "(" || t.v === "√" || t.v === "{" || t.v === "Σ" || t.v === "Π" || t.v === "∫" || t.v === "∂" || (t.v === "|" && this.bars === 0);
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
    while (this.startsOperand() && !(this.peek().t === "id" && isFunc(this.peek().v)))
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
    for (;;) {
        if (this.isOp("!")) {
            this.pos++;
            a = { k: "fact", a: a };
        } else if (this.isOp("[") && (a.k === "var" || a.k === "list" || a.k === "range" || a.k === "index")) {
            // the nth of a list, counted from 1
            this.pos++;
            var at = this.expr();
            this.take("]");
            a = { k: "index", a: a, i: at };
        } else {
            return a;
        }
    }
};
// (a, b, c): commas, with brackets' own rules inside
Parser.prototype.args = function () {
    var stop = this.stopD, bars = this.bars;
    this.stopD = false;
    this.bars = 0;
    var list = [this.expr()];
    while (this.isOp(",")) {
        this.pos++;
        list.push(this.expr());
    }
    this.stopD = stop;
    this.bars = bars;
    return list;
};
// a < b, a < b < c
Parser.prototype.conds = function (left) {
    var out = [];
    while (this.isRel()) {
        var op = this.toks[this.pos++].v, right = this.expr();
        out.push({ op: op, a: left, b: right });
        left = right;
    }
    return out;
};
// {x > 0}, {x < 0: -x, x}
Parser.prototype.piecewise = function () {
    var stop = this.stopD, bars = this.bars, branches = [], other = null;
    this.stopD = false;
    this.bars = 0;
    for (;;) {
        var e = this.expr();
        if (this.isRel()) {
            var c = this.conds(e), value = null;
            if (this.isOp(":")) {
                this.pos++;
                value = this.expr();
            }
            branches.push({ conds: c, value: value });
        } else {
            other = e;
            break;
        }
        if (!this.isOp(","))
            break;
        this.pos++;
    }
    if (!this.isOp("}"))
        throw this.peek() ? "a condition is a < b; the last of them may be a plain value" : "a brace isn't closed";
    this.pos++;
    this.stopD = stop;
    this.bars = bars;
    if (branches.length === 0)
        throw "braces hold a condition: {x > 0}";
    return { k: "pw", branches: branches, other: other };
};
Parser.prototype.primary = function () {
    var t = this.peek();
    if (!t)
        throw "something is missing at the end";
    if (t.t === "num") {
        this.pos++;
        return { k: "num", v: t.v };
    }
    if (t.t === "id") {
        this.pos++;
        if (isFunc(t.v)) {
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
                return { k: "bin", op: "^", a: { k: "call", f: t.v, args: [this.chain()] }, b: p };
            }
            return { k: "call", f: t.v, args: [this.chain()] };
        }
        if (this.known.funcs && this.known.funcs[t.v]) {
            // f'(x), f''(x)
            var primes = 0;
            while (this.isOp("'")) {
                this.pos++;
                primes++;
            }
            if (this.isOp("(")) {
                this.pos++;
                var ua = this.args();
                this.take(")");
                return primes ? { k: "dcall", f: t.v, n: primes, args: ua } : { k: "ucall", f: t.v, args: ua };
            }
            if (primes)
                throw t.v + "' needs brackets after it";
        }
        return { k: "var", n: t.v };
    }
    if (t.v === "(") {
        this.pos++;
        var list = this.args();
        this.take(")");
        return list.length === 1 ? list[0] : { k: "tuple", items: list };
    }
    if (t.v === "[") {
        this.pos++;
        if (this.isOp("]")) {
            this.pos++;
            return { k: "list", items: [] };
        }
        var items = this.args(), end = null;
        if (this.isOp("…")) {
            this.pos++;
            end = this.expr();
        }
        this.take("]");
        return end ? { k: "range", items: items, end: end } : { k: "list", items: items };
    }
    if (t.v === "{") {
        this.pos++;
        return this.piecewise();
    }
    if (t.v === "√") {
        this.pos++;
        return { k: "call", f: "sqrt", args: [this.postfix()] };
    }
    if (t.v === "Σ" || t.v === "Π") {
        // Σ(n=1;5) and then what is summed: a term, up to the next + or −
        this.pos++;
        this.take("(");
        var v = this.peek();
        if (!v || v.t !== "id" || isFunc(v.v))
            throw "under the " + t.v + " goes n = 1";
        this.pos++;
        this.take("=");
        var lo = this.args()[0];
        this.take(";");
        var hi = this.args()[0];
        this.take(")");
        return { k: "big", op: t.v, v: v.v, lo: lo, hi: hi, body: this.term() };
    }
    if (t.v === "∫") {
        // ∫(a;b) and then what is integrated, up to its dx
        this.pos++;
        this.take("(");
        var from = this.args()[0];
        this.take(";");
        var to = this.args()[0];
        this.take(")");
        var stop = this.stopD;
        this.stopD = true;
        var body = this.expr();
        this.stopD = stop;
        var d = this.peek(), by = this.toks[this.pos + 1];
        if (!d || d.t !== "id" || d.v !== "d" || !by || by.t !== "id")
            throw "an integral ends in dx";
        this.pos += 2;
        return { k: "int", v: by.v, lo: from, hi: to, body: body };
    }
    if (t.v === "∂") {
        this.pos++;
        return { k: "deriv", v: t.n, body: this.term() };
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
    throw t.v === ")" || t.v === "]" || t.v === "}" || t.v === ";" ? "something is missing" : "didn't expect " + t.v;
};

// "lhs rel rhs" or a bare expression: {lhs, rel, rhs}
function parse(text, known) {
    var p = new Parser(tokenize(text), known);
    if (p.toks.length === 0)
        return null;
    var lhs = p.expr(), rel = "", rhs = null;
    if (p.isRel()) {
        rel = p.toks[p.pos++].v;
        rhs = p.expr();
    }
    if (p.pos < p.toks.length)
        throw p.isRel() ? "one = or < to a line (a condition goes in braces: {0 < x < 1})" : "didn't expect " + p.peek().v;
    return { lhs: lhs, rel: rel, rhs: rhs };
}

// the names a tree leans on (a sum's counter and an integral's letter are
// its own)
function vars(ast, into) {
    into = into || {};
    if (!ast)
        return into;
    var inner, k;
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
    case "index":
        vars(ast.a, into);
        vars(ast.i, into);
        break;
    case "call": case "ucall": case "dcall":
        ast.args.forEach(function (a) { vars(a, into); });
        break;
    case "tuple": case "list":
        ast.items.forEach(function (a) { vars(a, into); });
        break;
    case "range":
        ast.items.forEach(function (a) { vars(a, into); });
        vars(ast.end, into);
        break;
    case "pw":
        ast.branches.forEach(function (b) {
            b.conds.forEach(function (c) {
                vars(c.a, into);
                vars(c.b, into);
            });
            vars(b.value, into);
        });
        vars(ast.other, into);
        break;
    case "big": case "int":
        vars(ast.lo, into);
        vars(ast.hi, into);
        inner = vars(ast.body);
        delete inner[ast.v];
        for (k in inner)
            into[k] = true;
        break;
    case "deriv":
        vars(ast.body, into);
        into[ast.v] = true;
        break;
    }
    return into;
}

// ---- working out ----------------------------------------------------------

function factorial(n) {
    if (n < 0 || Math.round(n) !== n || n > 170)
        return NaN;
    var r = 1;
    for (var i = 2; i <= n; i++)
        r *= i;
    return r;
}
function power(base, ex) {
    var r = Math.pow(base, ex);
    // an odd root of a negative number: x^(1/3)
    if (isNaN(r) && base < 0) {
        var q = Math.round(1 / ex);
        if (q % 2 !== 0 && Math.abs(1 / ex - q) < 1e-9)
            return -Math.pow(-base, ex);
    }
    return r;
}
// a sum of one thing, or of each thing in a list
function map1(f, a) {
    if (typeof a === "number")
        return f(a);
    if (Array.isArray(a))
        return a.map(function (x) { return typeof x === "number" ? f(x) : NaN; });
    return NaN;
}
// of two: lists go together an element at a time, as far as the shorter
function map2(f, a, b) {
    var na = typeof a === "number", nb = typeof b === "number";
    if (na && nb)
        return f(a, b);
    var aa = Array.isArray(a), ab = Array.isArray(b);
    if (!(na || aa) || !(nb || ab))
        return NaN;
    var n = aa && ab ? Math.min(a.length, b.length) : aa ? a.length : b.length, out = new Array(n);
    for (var i = 0; i < n; i++)
        out[i] = f(aa ? a[i] : a, ab ? b[i] : b);
    return out;
}
function add(a, b) { return a + b; }
function sub(a, b) { return a - b; }
function mul(a, b) { return a * b; }
function div(a, b) { return a / b; }
function neg(a) { return -a; }
function holds(op, a, b) {
    return op === "<" ? a < b : op === ">" ? a > b : op === "≤" ? a <= b : op === "≥" ? a >= b : a === b;
}

// the slope of g at x: a five-point difference
function slope(g, x) {
    var h = 1e-3 * Math.max(1, Math.abs(x));
    return (-g(x + 2 * h) + 8 * g(x + h) - 8 * g(x - h) + g(x - 2 * h)) / (12 * h);
}
// the area under g: Gauss-Legendre, five points to a panel
var GLX = [0, 0.5384693101056831, -0.5384693101056831, 0.906179845938664, -0.906179845938664];
var GLW = [0.5688888888888889, 0.4786286704993665, 0.4786286704993665, 0.2369268850561891, 0.2369268850561891];
function quad(g, a, b, panels) {
    var s = 0, w = (b - a) / panels;
    for (var p = 0; p < panels; p++) {
        var mid = a + (p + 0.5) * w;
        for (var k = 0; k < 5; k++)
            s += GLW[k] * g(mid + GLX[k] * w / 2);
    }
    return s * w / 2;
}
function integrate(g, a, b) {
    if (typeof a !== "number" || typeof b !== "number" || isNaN(a) || isNaN(b))
        return NaN;
    if (a === b)
        return 0;
    if (a > b)
        return -integrate(g, b, a);
    if (isFinite(a) && isFinite(b))
        return quad(g, a, b, 24);
    // out to infinity: the far end folded into 0..1
    if (isFinite(a))
        return quad(function (t) { var u = 1 - t; return g(a + t / u) / (u * u); }, 0, 1, 48);
    if (isFinite(b))
        return quad(function (t) { var u = 1 - t; return g(b - t / u) / (u * u); }, 0, 1, 48);
    return integrate(g, -Infinity, 0) + integrate(g, 0, Infinity);
}

// a function of the environment ({x, y, a, ...}); scope.funcs holds the
// functions defined on other lines as {params, fn}
function compile(ast, scope) {
    var a, b, f, args, body, name;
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
        a = compile(ast.a, scope);
        return function (env) { return map1(neg, a(env)); };
    case "abs":
        a = compile(ast.a, scope);
        return function (env) { return map1(Math.abs, a(env)); };
    case "fact":
        a = compile(ast.a, scope);
        return function (env) { return map1(factorial, a(env)); };
    case "bin":
        a = compile(ast.a, scope);
        b = compile(ast.b, scope);
        f = ast.op === "+" ? add : ast.op === "-" ? sub : ast.op === "·" ? mul : ast.op === "/" ? div : power;
        return function (env) { return map2(f, a(env), b(env)); };
    case "call":
        args = ast.args.map(function (x) { return compile(x, scope); });
        name = ast.f;
        if (LISTFUNCS[name] && (args.length !== 1 || !FUNCS[name])) {
            // min(a, b, c) is of its arguments, min(L) of the list
            f = LISTFUNCS[name];
            return function (env) {
                var got = args.map(function (g) { return g(env); });
                return f(got.length === 1 ? got[0] : got);
            };
        }
        if (FUNCS2[name]) {
            if (args.length !== 2)
                throw name + " takes two: " + name + "(a, b)";
            f = FUNCS2[name];
            return function (env) { return map2(f, args[0](env), args[1](env)); };
        }
        if (args.length !== 1)
            throw name + " takes one";
        f = FUNCS[name];
        a = args[0];
        return function (env) { return map1(f, a(env)); };
    case "ucall": case "dcall":
        name = ast.f;
        args = ast.args.map(function (x) { return compile(x, scope); });
        var order = ast.k === "dcall" ? ast.n : 0;
        return function (env) {
            var def = scope.funcs[name];
            if (!def || env.__depth > 40 || args.length !== def.params.length)
                return NaN;
            var inner = Object.create(env);
            inner.__depth = (env.__depth || 0) + 1;
            for (var i = 0; i < args.length; i++)
                inner[def.params[i]] = args[i](env);
            if (order === 0)
                return def.fn(inner);
            // f'(x): against its first letter
            var p = def.params[0], g = function (u) {
                inner[p] = u;
                return def.fn(inner);
            };
            for (var k = 1; k < order; k++)
                g = (function (lower) { return function (u) { return slope(lower, u); }; })(g);
            return map1(function (x) { return slope(g, x); }, inner[p]);
        };
    case "deriv":
        body = compile(ast.body, scope);
        name = ast.v;
        return function (env) {
            var inner = Object.create(env);
            return map1(function (x) {
                return slope(function (u) {
                    inner[name] = u;
                    return body(inner);
                }, x);
            }, env[name]);
        };
    case "int":
        body = compile(ast.body, scope);
        a = compile(ast.lo, scope);
        b = compile(ast.hi, scope);
        name = ast.v;
        return function (env) {
            var inner = Object.create(env);
            return integrate(function (u) {
                inner[name] = u;
                var r = body(inner);
                return typeof r === "number" ? r : NaN;
            }, a(env), b(env));
        };
    case "big":
        body = compile(ast.body, scope);
        a = compile(ast.lo, scope);
        b = compile(ast.hi, scope);
        name = ast.v;
        f = ast.op === "Σ" ? add : mul;
        var start = ast.op === "Σ" ? 0 : 1;
        return function (env) {
            var lo = a(env), hi = b(env);
            if (typeof lo !== "number" || typeof hi !== "number" || isNaN(lo) || isNaN(hi) || hi - lo > 100000)
                return NaN;
            var inner = Object.create(env), acc = start;
            for (var k = Math.round(lo); k <= hi; k++) {
                inner[name] = k;
                acc = map2(f, acc, body(inner));
            }
            return acc;
        };
    case "pw":
        var branches = ast.branches.map(function (br) {
            return {
                conds: br.conds.map(function (c) { return { op: c.op, a: compile(c.a, scope), b: compile(c.b, scope) }; }),
                value: br.value ? compile(br.value, scope) : null
            };
        });
        var other = ast.other ? compile(ast.other, scope) : null;
        return function (env) {
            for (var i = 0; i < branches.length; i++) {
                var br = branches[i], ok = true;
                for (var j = 0; ok && j < br.conds.length; j++)
                    ok = holds(br.conds[j].op, br.conds[j].a(env), br.conds[j].b(env));
                if (ok)
                    return br.value ? br.value(env) : 1;
            }
            return other ? other(env) : NaN;
        };
    case "list":
        args = ast.items.map(function (x) { return compile(x, scope); });
        return function (env) { return args.map(function (g) { return g(env); }); };
    case "range":
        args = ast.items.map(function (x) { return compile(x, scope); });
        b = compile(ast.end, scope);
        return function (env) {
            var got = args.map(function (g) { return g(env); }), end = b(env), first = got[0];
            var step = got.length > 1 ? got[got.length - 1] - got[got.length - 2] : end >= first ? 1 : -1;
            if (typeof end !== "number" || typeof step !== "number" || !isFinite(step) || step === 0 || !isFinite(end - first))
                return [];
            var out = got.slice(0, got.length - 1), last = got[got.length - 1];
            var count = Math.floor((end - last) / step + 1e-9);
            if (count > 10000)
                return [];
            for (var i = 0; i <= count; i++)
                out.push(last + i * step);
            return out;
        };
    case "index":
        a = compile(ast.a, scope);
        b = compile(ast.i, scope);
        return function (env) {
            var l = a(env);
            if (!Array.isArray(l))
                return NaN;
            return map1(function (i) {
                var got = l[Math.round(i) - 1];
                return typeof got === "number" ? got : NaN;
            }, b(env));
        };
    case "tuple":
        throw "a point stands on its own line";
    }
    throw "can't work that out";
}

// A line that begins f(x) = or g(x, y) =, with f not a name of ours
var DEF = /^\s*([A-Za-zα-ω](?:_\{?[A-Za-z0-9]+\}?)?)\s*\(\s*([A-Za-zα-ω](?:\s*,\s*[A-Za-zα-ω])*)\s*\)\s*=(.*)$/;
function defOf(text) {
    var m = DEF.exec(text);
    if (!m)
        return null;
    var name = m[1].replace(/[{}]/g, "");
    if (isFunc(name) || CONSTS[name] !== undefined || name === "x" || name === "y" || name === "d")
        return null;
    return { name: name, params: m[2].split(",").map(function (p) { return p.trim(); }), rest: m[3] };
}

// What a line is. `known` = {funcs: {f: true}}, the names other lines
// define. Returns {kind, ...}:
//   empty
//   error      {message}
//   def        {name, params, body}         f(x) = ...  (drawn as y = f(x))
//   param      {name, body, literal}        a = 2       (literal: a slider)
//   curve      {axis: "y"|"x", rel, body}   y = f(x), x = g(y), y < f(x)
//   implicit   {body, rel}                  x^2 + y^2 = 4 (body: lhs - rhs)
//   polar      {body}                       r = 1 + cos θ
//   parametric {px, py, guard}              (cos t, sin t)
//   point      {px, py, guard}              (1, 2), (L, L^2)
//   value      {body}                       2 + 2
// and `needs`: the names it uses, bar the ones it is drawn along
function analyse(text, known) {
    var st, def;
    try {
        def = defOf(text);
        if (def) {
            var body = parse(def.rest, known);
            if (!body || body.rel)
                return { kind: "error", message: def.name + "(" + def.params.join(", ") + ") = needs a sum after it" };
            var need = vars(body.lhs);
            def.params.forEach(function (p) { delete need[p]; });
            return { kind: "def", name: def.name, params: def.params, body: body.lhs, needs: Object.keys(need) };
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
    function res(o, along) {
        if (along)
            delete all[along];
        o.needs = Object.keys(all);
        return o;
    }
    if (!st.rel) {
        // a point, or a curve drawn by t; either may carry a condition
        var pt = st.lhs, guard = null;
        if (pt.k === "bin" && pt.implied && pt.a.k === "tuple" && pt.b.k === "pw") {
            guard = pt.b;
            pt = pt.a;
        }
        if (pt.k === "tuple") {
            if (pt.items.length !== 2 || hasX || hasY)
                return res({ kind: "error", message: "a point is (a, b); a curve by t is (cos t, sin t)" });
            if (all.t)
                return res({ kind: "parametric", px: pt.items[0], py: pt.items[1], guard: guard }, "t");
            return res({ kind: "point", px: pt.items[0], py: pt.items[1], guard: guard });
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
    if (lv === "r" && st.rel === "=" && rhsVars["θ"] && !hasX && !hasY) {
        delete all.r;
        return res({ kind: "polar", body: st.rhs }, "θ");
    }
    if (lv === "y" && !rhsVars.y)
        return res({ kind: "curve", axis: "y", rel: st.rel, body: st.rhs });
    if (rv === "y" && !lhsVars.y)
        return res({ kind: "curve", axis: "y", rel: flip[st.rel], body: st.lhs });
    if (lv === "x" && !rhsVars.x)
        return res({ kind: "curve", axis: "x", rel: st.rel, body: st.rhs });
    if (rv === "x" && !lhsVars.x)
        return res({ kind: "curve", axis: "x", rel: flip[st.rel], body: st.lhs });
    if (lv && st.rel === "=" && !hasX && !hasY && CONSTS[lv] === undefined) {
        all = rhsVars;
        var lit = st.rhs.k === "num" ? st.rhs.v : st.rhs.k === "neg" && st.rhs.a.k === "num" ? -st.rhs.a.v : null;
        return res({ kind: "param", name: lv, body: st.rhs, literal: lit });
    }
    if (!hasX && !hasY)
        return res({ kind: "error", message: "nothing to draw: no x or y in it" });
    return res({ kind: "implicit", rel: st.rel, body: { k: "bin", op: "-", a: st.lhs, b: st.rhs } });
}

// ---- the sheet: every line worked out together ----------------------------

function settled(v) {
    return typeof v === "number" ? !isNaN(v) : Array.isArray(v);
}

// texts: the lines. Returns {lines: [info...], env, scope}: each info as
// analyse() gave it, plus `fn` (compiled; `fx`, `fy` and `ok` for a point
// or a curve by t), `value` (what a value, a slider line or a point comes
// to) and `missing` (names nothing defines).
function sheet(texts) {
    var known = { funcs: {} };
    // the functions first, so a line above its definition can use it
    texts.forEach(function (t) {
        var d = defOf(t);
        if (d)
            known.funcs[d.name] = true;
    });
    var scope = { funcs: {} }, env = {};
    var lines = texts.map(function (t) { return analyse(t, known); });
    lines.forEach(function (l) {
        try {
            if (l.kind === "def") {
                l.fn = compile(l.body, scope);
                scope.funcs[l.name] = { params: l.params, fn: l.fn };
            } else if (l.kind === "point" || l.kind === "parametric") {
                l.fx = compile(l.px, scope);
                l.fy = compile(l.py, scope);
                l.ok = l.guard ? compile(l.guard, scope) : null;
            } else if (l.body) {
                l.fn = compile(l.body, scope);
            }
        } catch (e) {
            l.kind = "error";
            l.message = String(e);
        }
    });
    // values may lean on each other, in any order
    var params = lines.filter(function (l) { return l.kind === "param"; });
    for (var pass = 0; pass < 6; pass++)
        params.forEach(function (l) {
            var v = l.fn(env);
            if (settled(v))
                env[l.name] = v;
            l.value = v;
        });
    lines.forEach(function (l) {
        if (!l.needs)
            return;
        l.missing = l.needs.filter(function (n) { return env[n] === undefined && !(l.kind === "param" && n === l.name); });
        if (l.missing.length > 0)
            return;
        try {
            if (l.kind === "value")
                l.value = l.fn(env);
            if (l.kind === "point")
                l.value = points(l.fx(env), l.fy(env), l.ok ? l.ok(env) : 1);
        } catch (e) {
            l.value = NaN;
        }
    });
    return { lines: lines, env: env, scope: scope };
}

// the points of (a, b), either of which may be a list: [[x, y]...]
function points(x, y, ok) {
    if (typeof ok === "number" && isNaN(ok))
        return [];
    var got = map2(function (a, b) { return [a, b]; }, x, y);
    if (!Array.isArray(got))
        return [];
    if (typeof x === "number" && typeof y === "number")
        got = [got];
    return got.filter(function (p) { return Array.isArray(p) && isFinite(p[0]) && isFinite(p[1]); });
}

// a sum with no letters in it but the sheet's own, worked out: for a
// field that takes a number (a slider's end, the span of t)
function constant(text, env) {
    try {
        var st = parse(String(text), {});
        if (!st || st.rel)
            return NaN;
        var v = compile(st.lhs, { funcs: {} })(env || {});
        return typeof v === "number" ? v : NaN;
    } catch (e) {
        return NaN;
    }
}

// a number as it is shown: 6 significant figures, no trailing noughts
function show(v) {
    if (Array.isArray(v)) {
        var some = v.slice(0, 8).map(show).join(", ");
        return "[" + some + (v.length > 8 ? ", … " + v.length + " in all" : "") + "]";
    }
    if (typeof v !== "number" || isNaN(v))
        return "undefined";
    if (!isFinite(v))
        return v > 0 ? "∞" : "−∞";
    var a = Math.abs(v), s;
    if (a !== 0 && (a >= 1e9 || a < 1e-5))
        s = v.toExponential(4).replace(/\.?0+e/, "e").replace("e+", "e").replace(/e(-?\d+)/, " × 10^$1");
    else
        s = String(Number(v.toPrecision(6)));
    return s.replace(/-/g, "−");
}

// grid steps: 1, 2 or 5 times a power of ten, at least `least` units
function niceStep(least) {
    var p = Math.pow(10, Math.floor(Math.log(least) / Math.LN10)), m = least / p;
    return (m <= 1 ? 1 : m <= 2 ? 2 : m <= 5 ? 5 : 10) * p;
}
