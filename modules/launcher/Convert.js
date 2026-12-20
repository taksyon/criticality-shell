// modules/launcher/Convert.js
.pragma library
.import "../grapher/Maths.js" as Maths

// The launcher's quick answers: a sum worked out (by the graphing
// calculator's mathematics), and a conversion between units or currencies.
//
//   sum(text)                  {value, text} or null: "2^10", "sqrt 2 * pi"
//   convert(text, rates)       {value, text, from, to, kind} or null:
//                              "10 km in mi", "100f to c", "$20 in eur",
//                              "3 GiB to MB", "90 km/h in mph"
//
// `rates` is {CODE: units of it to one euro} (the ECB's reference rates, as
// Frankfurter gives them), or null when none have been fetched: then a
// currency conversion is null, and `wantsRates(text)` says one was asked for.

// a number as the launcher shows it: up to 8 significant figures, no
// trailing noughts, and a plain minus
function show(v) {
    if (typeof v !== "number" || isNaN(v))
        return "";
    if (!isFinite(v))
        return v > 0 ? "∞" : "−∞";
    var a = Math.abs(v), s;
    if (a !== 0 && (a >= 1e12 || a < 1e-6))
        s = v.toExponential(6).replace(/\.?0+e/, "e");
    else
        s = String(Number(v.toPrecision(8)));
    return s.replace(/-/g, "−");
}

// ---- sums ---------------------------------------------------------------

var OPS = /[+\-*\/^×÷−·!()√%]/;
var WORDY = /\b(sqrt|cbrt|sin|cos|tan|asin|acos|atan|arcsin|arccos|arctan|sinh|cosh|tanh|ln|log|exp|abs|floor|ceil|round|mod|nCr|nPr|pi|tau)\b/;

function sum(text) {
    var t = String(text).trim();
    // a sum has a digit in it, and something done to it: a lone number,
    // or a word with a digit (7zip), is no sum
    if (!/[0-9]/.test(t) && !/\b(pi|tau)\b/.test(t))
        return null;
    if (!OPS.test(t) && !WORDY.test(t))
        return null;
    // "15% of 80", "20%" (of nothing: a fraction)
    var pc = /^([0-9.]+)\s*%\s*of\s+(.+)$/i.exec(t);
    var v;
    if (pc)
        v = Maths.constant(pc[1], {}) / 100 * Maths.constant(pc[2], {});
    else
        v = Maths.constant(t.replace(/(\d)\s*%/g, "($1/100)"), {});
    if (typeof v !== "number" || isNaN(v))
        return null;
    return { value: v, text: show(v) };
}

// ---- units ----------------------------------------------------------------

// kind: {unit: factor to the kind's base, or [scale, offset] for temperature}
var UNITS = {
    length: {
        nm: 1e-9, "µm": 1e-6, um: 1e-6, mm: 1e-3, cm: 1e-2, dm: 0.1, m: 1, km: 1e3,
        "in": 0.0254, inch: 0.0254, inches: 0.0254, '"': 0.0254,
        ft: 0.3048, foot: 0.3048, feet: 0.3048, "'": 0.3048,
        yd: 0.9144, yard: 0.9144, yards: 0.9144,
        mi: 1609.344, mile: 1609.344, miles: 1609.344,
        nmi: 1852, au: 149597870700, ly: 9460730472580800, pc: 3.0856775814913673e16
    },
    mass: {
        "µg": 1e-9, ug: 1e-9, mg: 1e-6, g: 1e-3, kg: 1, t: 1000, tonne: 1000, tonnes: 1000,
        oz: 0.028349523125, ounce: 0.028349523125, ounces: 0.028349523125,
        lb: 0.45359237, lbs: 0.45359237, pound: 0.45359237, pounds: 0.45359237,
        st: 6.35029318, stone: 6.35029318
    },
    volume: {
        ml: 1e-3, cl: 1e-2, dl: 0.1, l: 1, litre: 1, liter: 1, litres: 1, liters: 1, m3: 1000, "m³": 1000, cm3: 1e-3, cc: 1e-3,
        tsp: 0.00492892159375, tbsp: 0.01478676478125, floz: 0.0295735295625,
        cup: 0.2365882365, cups: 0.2365882365, pt: 0.473176473, pint: 0.473176473, qt: 0.946352946, quart: 0.946352946,
        gal: 3.785411784, gallon: 3.785411784, gallons: 3.785411784, ukgal: 4.54609, impgal: 4.54609
    },
    time: {
        ns: 1e-9, "µs": 1e-6, us: 1e-6, ms: 1e-3, s: 1, sec: 1, secs: 1, second: 1, seconds: 1,
        min: 60, mins: 60, minute: 60, minutes: 60, h: 3600, hr: 3600, hrs: 3600, hour: 3600, hours: 3600,
        d: 86400, day: 86400, days: 86400, wk: 604800, week: 604800, weeks: 604800,
        month: 2629746, months: 2629746, yr: 31556952, year: 31556952, years: 31556952
    },
    data: {
        // bytes before bits: typed in any case, "mb" is megabytes
        B: 1, byte: 1, bytes: 1, kB: 1e3, KB: 1e3, MB: 1e6, GB: 1e9, TB: 1e12, PB: 1e15,
        KiB: 1024, MiB: 1048576, GiB: 1073741824, TiB: 1099511627776, PiB: 1125899906842624,
        bit: 0.125, bits: 0.125, b: 0.125, kbit: 125, mbit: 125e3, gbit: 125e6, Kb: 125, Mb: 125e3, Gb: 125e6
    },
    speed: {
        "m/s": 1, mps: 1, "km/h": 1 / 3.6, kph: 1 / 3.6, kmh: 1 / 3.6, mph: 0.44704, "mi/h": 0.44704,
        kn: 0.514444, kt: 0.514444, knot: 0.514444, knots: 0.514444, "ft/s": 0.3048, fps: 0.3048, mach: 340.29
    },
    area: {
        mm2: 1e-6, cm2: 1e-4, m2: 1, "m²": 1, km2: 1e6, "km²": 1e6, ha: 1e4, hectare: 1e4, hectares: 1e4,
        in2: 0.00064516, ft2: 0.09290304, sqft: 0.09290304, yd2: 0.83612736, acre: 4046.8564224, acres: 4046.8564224, mi2: 2589988.110336
    },
    energy: {
        J: 1, j: 1, kJ: 1e3, kj: 1e3, MJ: 1e6, mj: 1e6, cal: 4.184, kcal: 4184, Cal: 4184, Wh: 3600, wh: 3600, kWh: 3.6e6, kwh: 3.6e6, MWh: 3.6e9,
        eV: 1.602176634e-19, ev: 1.602176634e-19, BTU: 1055.05585262, btu: 1055.05585262
    },
    power: { mW: 1e-3, W: 1, w: 1, kW: 1e3, kw: 1e3, MW: 1e6, mw: 1e6, GW: 1e9, hp: 745.69987158227022, ps: 735.49875 },
    pressure: { Pa: 1, pa: 1, hPa: 100, hpa: 100, kPa: 1e3, kpa: 1e3, MPa: 1e6, bar: 1e5, mbar: 100, atm: 101325, psi: 6894.757293168, mmHg: 133.322387415, mmhg: 133.322387415, torr: 133.322368421, inHg: 3386.389, inhg: 3386.389 },
    angle: { deg: Math.PI / 180, "°": Math.PI / 180, degree: Math.PI / 180, degrees: Math.PI / 180, rad: 1, radian: 1, radians: 1, grad: Math.PI / 200, turn: 2 * Math.PI, turns: 2 * Math.PI, arcmin: Math.PI / 10800, arcsec: Math.PI / 648000 },
    temperature: {
        c: "C", "°c": "C", celsius: "C", C: "C", "°C": "C",
        f: "F", "°f": "F", fahrenheit: "F", F: "F", "°F": "F",
        k: "K", kelvin: "K", K: "K"
    }
};

// the currencies Frankfurter carries, and the signs for the common ones
var SIGNS = { "$": "USD", "€": "EUR", "£": "GBP", "¥": "JPY", "₹": "INR", "₩": "KRW", "₽": "RUB", "₺": "TRY", "₪": "ILS", "₱": "PHP", "฿": "THB", "zł": "PLN" };
var WORDS = { dollar: "USD", dollars: "USD", euro: "EUR", euros: "EUR", pound: "GBP", pounds: "GBP", yen: "JPY", rupee: "INR", rupees: "INR", franc: "CHF", francs: "CHF", yuan: "CNY", rmb: "CNY" };

// a unit by name: case as typed first (MB vs Mb), then any case
function unit(name) {
    var n = String(name).trim(), kind, u;
    for (kind in UNITS)
        if (UNITS[kind][n] !== undefined)
            return { kind: kind, name: n, f: UNITS[kind][n] };
    var lower = n.toLowerCase();
    for (kind in UNITS)
        for (u in UNITS[kind])
            if (u.toLowerCase() === lower)
                return { kind: kind, name: u, f: UNITS[kind][u] };
    return null;
}

function currency(name, rates) {
    var n = String(name).trim();
    var code = SIGNS[n] || WORDS[n.toLowerCase()] || n.toUpperCase();
    if (!/^[A-Z]{3}$/.test(code))
        return null;
    if (code === "EUR" || (rates && rates[code] !== undefined) || (!rates && KNOWN.indexOf(code) >= 0))
        return code;
    return null;
}
// what Frankfurter (the ECB) quotes, for telling a currency before the
// rates are in
var KNOWN = ["AUD", "BGN", "BRL", "CAD", "CHF", "CNY", "CZK", "DKK", "EUR", "GBP", "HKD", "HUF", "IDR", "ILS", "INR", "ISK", "JPY", "KRW", "MXN", "MYR", "NOK", "NZD", "PHP", "PLN", "RON", "SEK", "SGD", "THB", "TRY", "USD", "ZAR"];

function toKelvin(v, s) {
    return s === "C" ? v + 273.15 : s === "F" ? (v - 32) * 5 / 9 + 273.15 : v;
}
function fromKelvin(v, s) {
    return s === "C" ? v - 273.15 : s === "F" ? (v - 273.15) * 9 / 5 + 32 : v;
}

// "<amount> <unit> in <unit>": the amount, the two units, as typed
function parts(text) {
    var m = /^(.*?)\s+(?:in|to|as|into|->|→|=)\s+(\S+)\s*$/i.exec(String(text).trim());
    if (!m)
        return null;
    var left = m[1].trim(), to = m[2];
    // a sign before the amount: $20, € 5
    var pre = /^([$€£¥₹₩₽₺₪₱฿])\s*(.+)$/.exec(left);
    if (pre)
        return { amount: pre[2], from: pre[1], to: to };
    var u = /^(.*?[0-9).π])\s*([^\s0-9()][^\s]*)$/.exec(left);
    if (!u)
        return null;
    return { amount: u[1], from: u[2], to: to };
}

function wantsRates(text) {
    var p = parts(text);
    return !!p && !!currency(p.from, null) && !!currency(p.to, null);
}

function convert(text, rates) {
    var p = parts(text);
    if (!p)
        return null;
    var amount = Maths.constant(p.amount, {});
    if (typeof amount !== "number" || isNaN(amount))
        return null;
    var a = unit(p.from), b = unit(p.to);
    if (a && b && a.kind === b.kind) {
        var v;
        if (a.kind === "temperature")
            v = fromKelvin(toKelvin(amount, a.f), b.f);
        else
            v = amount * a.f / b.f;
        var shownTo = a.kind === "temperature" ? "°" + b.f : b.name;
        return { value: v, text: show(v) + " " + shownTo, from: show(amount) + " " + (a.kind === "temperature" ? "°" + a.f : a.name), to: shownTo, kind: a.kind };
    }
    var ca = currency(p.from, rates), cb = currency(p.to, rates);
    if (ca && cb && rates) {
        var ra = ca === "EUR" ? 1 : rates[ca], rb = cb === "EUR" ? 1 : rates[cb];
        if (!(ra > 0) || !(rb > 0))
            return null;
        var c = amount / ra * rb;
        return { value: c, text: c.toFixed(2).replace(/-/g, "−") + " " + cb, from: show(amount) + " " + ca, to: cb, kind: "currency" };
    }
    return null;
}
