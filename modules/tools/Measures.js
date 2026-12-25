// modules/tools/Measures.js
// The converter's units (modules/tools/ConverterWindow.qml), by family:
// each unit its key, its name and how many of the family's base unit it
// is, by the definition (the inch is 0.0254 m exactly, the pound
// 0.45359237 kg). A temperature also has the offset added before scaling
// to kelvin. tools/rig/checks/check_converter.py reads these tables
// (one unit a line, as written here) and checks them case by case.
.pragma library

// [key, name, factor to the base, offset (temperature only)]
var families = [
    {
        key: "length",
        name: "LENGTH",
        units: [
            ["nm", "nanometre", 1e-9],
            ["um", "micrometre", 1e-6],
            ["mm", "millimetre", 0.001],
            ["cm", "centimetre", 0.01],
            ["m", "metre", 1],
            ["km", "kilometre", 1000],
            ["in", "inch", 0.0254],
            ["ft", "foot", 0.3048],
            ["yd", "yard", 0.9144],
            ["mi", "mile", 1609.344],
            ["nmi", "nautical mile", 1852],
            ["au", "astronomical unit", 149597870700],
            ["ly", "light year", 9460730472580800],
        ]
    },
    {
        key: "mass",
        name: "MASS",
        units: [
            ["mg", "milligram", 1e-6],
            ["g", "gram", 0.001],
            ["kg", "kilogram", 1],
            ["t", "tonne", 1000],
            ["oz", "ounce", 0.028349523125],
            ["lb", "pound", 0.45359237],
            ["st", "stone", 6.35029318],
            ["ton", "short ton (US)", 907.18474],
            ["lton", "long ton (UK)", 1016.0469088],
        ]
    },
    {
        key: "temperature",
        name: "TEMPERATURE",
        units: [
            ["C", "degree Celsius", 1, 273.15],
            ["F", "degree Fahrenheit", 5 / 9, 459.67],
            ["K", "kelvin", 1, 0],
            ["R", "degree Rankine", 5 / 9, 0],
        ]
    },
    {
        key: "data",
        name: "DATA",
        units: [
            ["bit", "bit", 0.125],
            ["B", "byte", 1],
            ["kbit", "kilobit", 125],
            ["Mbit", "megabit", 125000],
            ["Gbit", "gigabit", 125000000],
            ["kB", "kilobyte", 1000],
            ["MB", "megabyte", 1000000],
            ["GB", "gigabyte", 1000000000],
            ["TB", "terabyte", 1000000000000],
            ["PB", "petabyte", 1000000000000000],
            ["KiB", "kibibyte", 1024],
            ["MiB", "mebibyte", 1048576],
            ["GiB", "gibibyte", 1073741824],
            ["TiB", "tebibyte", 1099511627776],
            ["PiB", "pebibyte", 1125899906842624],
        ]
    },
    {
        key: "area",
        name: "AREA",
        units: [
            ["mm2", "square millimetre", 1e-6],
            ["cm2", "square centimetre", 1e-4],
            ["m2", "square metre", 1],
            ["ha", "hectare", 10000],
            ["km2", "square kilometre", 1000000],
            ["in2", "square inch", 0.00064516],
            ["ft2", "square foot", 0.09290304],
            ["yd2", "square yard", 0.83612736],
            ["acre", "acre", 4046.8564224],
            ["mi2", "square mile", 2589988.110336],
        ]
    },
    {
        key: "volume",
        name: "VOLUME",
        units: [
            ["ml", "millilitre", 1e-6],
            ["l", "litre", 0.001],
            ["m3", "cubic metre", 1],
            ["in3", "cubic inch", 0.000016387064],
            ["ft3", "cubic foot", 0.028316846592],
            ["usfloz", "US fluid ounce", 0.0000295735295625],
            ["uscup", "US cup", 0.0002365882365],
            ["uspt", "US pint", 0.000473176473],
            ["usqt", "US quart", 0.000946352946],
            ["usgal", "US gallon", 0.003785411784],
            ["ukpt", "imperial pint", 0.00056826125],
            ["ukgal", "imperial gallon", 0.00454609],
        ]
    },
    {
        key: "speed",
        name: "SPEED",
        units: [
            ["mps", "metre a second", 1],
            ["kmh", "kilometre an hour", 1000 / 3600],
            ["mph", "mile an hour", 0.44704],
            ["kn", "knot", 1852 / 3600],
            ["fps", "foot a second", 0.3048],
        ]
    },
    {
        key: "time",
        name: "TIME",
        units: [
            ["ns", "nanosecond", 1e-9],
            ["us", "microsecond", 1e-6],
            ["ms", "millisecond", 0.001],
            ["s", "second", 1],
            ["min", "minute", 60],
            ["h", "hour", 3600],
            ["d", "day", 86400],
            ["wk", "week", 604800],
            ["yr", "year (365.25 days)", 31557600],
        ]
    },
    {
        key: "pressure",
        name: "PRESSURE",
        units: [
            ["Pa", "pascal", 1],
            ["hPa", "hectopascal", 100],
            ["kPa", "kilopascal", 1000],
            ["MPa", "megapascal", 1000000],
            ["mbar", "millibar", 100],
            ["bar", "bar", 100000],
            ["atm", "standard atmosphere", 101325],
            ["torr", "torr", 101325 / 760],
            ["mmHg", "millimetre of mercury", 133.322387415],
            ["inHg", "inch of mercury", 3386.389],
            ["psi", "pound-force a square inch", 0.45359237 * 9.80665 / 0.00064516],
        ]
    },
    {
        key: "energy",
        name: "ENERGY",
        units: [
            ["J", "joule", 1],
            ["kJ", "kilojoule", 1000],
            ["MJ", "megajoule", 1000000],
            ["cal", "calorie (thermochemical)", 4.184],
            ["kcal", "kilocalorie", 4184],
            ["Wh", "watt-hour", 3600],
            ["kWh", "kilowatt-hour", 3600000],
            ["eV", "electronvolt", 1.602176634e-19],
            ["BTU", "British thermal unit (IT)", 1055.05585262],
            ["ftlbf", "foot-pound force", 0.3048 * 0.45359237 * 9.80665],
        ]
    },
];

function family(key) {
    for (var i = 0; i < families.length; i++)
        if (families[i].key === key)
            return families[i];
    return null;
}

function unit(fam, key) {
    var f = typeof fam === "string" ? family(fam) : fam;
    if (!f)
        return null;
    for (var i = 0; i < f.units.length; i++)
        if (f.units[i][0] === key)
            return f.units[i];
    return null;
}

// `value` of unit `from` in unit `to`, of family `fam`; NaN if either is
// not of it. A unit to itself gives back what it was given, untouched by
// the round trip through the base.
function convert(fam, value, from, to) {
    var a = unit(fam, from);
    var b = unit(fam, to);
    if (!a || !b)
        return NaN;
    if (a === b)
        return value;
    var base = (value + (a[3] || 0)) * a[2];
    return base / b[2] - (b[3] || 0);
}

// a number as it is read: at most ten significant digits, no trailing
// zeros, and a power of ten past what reads as a plain number
function show(x) {
    if (typeof x !== "number" || isNaN(x))
        return "-";
    if (!isFinite(x))
        return x > 0 ? "∞" : "-∞";
    if (x === 0)
        return "0";
    var a = Math.abs(x);
    if (a >= 1e15 || a < 1e-6) {
        var e = x.toExponential(9).split("e");
        var m = e[0].indexOf(".") >= 0 ? e[0].replace(/0+$/, "").replace(/\.$/, "") : e[0];
        return m + "e" + e[1].replace("+", "");
    }
    var s = x.toPrecision(10);
    if (s.indexOf("e") >= 0)
        s = String(Number(s));
    if (s.indexOf(".") >= 0)
        s = s.replace(/0+$/, "").replace(/\.$/, "");
    return s;
}

// a typed number: a comma for the decimal point, spaces and thin spaces
// between thousands, an exponent; NaN for anything else
function read(text) {
    var t = String(text).trim().replace(/[\s  _]/g, "").replace(",", ".");
    if (!/^[-+]?(\d+\.?\d*|\.\d+)(e[-+]?\d+)?$/i.test(t))
        return NaN;
    // (a number past what a double holds, 1e400, is no number to show)
    var n = Number(t);
    return isFinite(n) ? n : NaN;
}
