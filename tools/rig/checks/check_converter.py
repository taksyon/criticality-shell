# tools/rig/checks/check_converter.py
"""The tool rack's converter: the unit tables of modules/tools/Measures.js
checked case by case against the definitions, the conversion as the shell
does it (ipc instruments unitconvert), and times across time zones from
Qt's zone data (ZoneClock), summer time, a skipped hour and a day over
included; the window opens from the rack's IPC and Escape leaves it."""

import ast
import os
import re
from fractions import Fraction

from rig import on_rig, static

RIG = {"group": "converter", "timeout": 150}

TITLE = "Converter"
MEASURES = os.path.join(os.path.dirname(__file__), "..", "..", "..", "modules", "tools", "Measures.js")
FAMILIES = ["length", "mass", "temperature", "data", "area", "volume", "speed", "time", "pressure", "energy"]


def _exact(src):
    """A factor as written (numbers, * and /) as an exact fraction."""
    def ev(n):
        if isinstance(n, ast.Expression):
            return ev(n.body)
        if isinstance(n, ast.Constant) and isinstance(n.value, (int, float)):
            return Fraction(ast.get_source_segment(src, n))
        if isinstance(n, ast.BinOp) and isinstance(n.op, (ast.Mult, ast.Div)):
            a, b = ev(n.left), ev(n.right)
            return a * b if isinstance(n.op, ast.Mult) else a / b
        raise ValueError("not a plain factor: %r" % src)
    return ev(ast.parse(src.strip(), mode="eval"))


def _tables():
    with open(MEASURES) as f:
        text = f.read()
    out = {}
    fam = None
    for line in text.splitlines():
        m = re.match(r'\s*key: "(\w+)",', line)
        if m:
            fam = m.group(1)
            out[fam] = {}
            continue
        m = re.match(r'\s*\["(\w+)", "([^"]+)", ([^,\]]+)(?:, ([^\]]+))?\],?$', line)
        if m:
            assert fam, line
            key = m.group(1)
            assert key not in out[fam], "%s twice in %s" % (key, fam)
            out[fam][key] = (_exact(m.group(3)), _exact(m.group(4)) if m.group(4) else Fraction(0))
    return out


def _conv(t, fam, v, a, b):
    fa, oa = t[fam][a]
    fb, ob = t[fam][b]
    return (Fraction(v) + oa) * fa / fb - ob


# (family, value, from, to, what it is by definition)
CASES = [
    ("length", 1, "mi", "m", 1609.344), ("length", 1, "in", "cm", 2.54), ("length", 1, "ft", "in", 12),
    ("length", 1, "yd", "ft", 3), ("length", 1, "mi", "yd", 1760), ("length", 1, "nmi", "m", 1852),
    ("length", 1, "km", "mi", 0.621371192237334), ("length", 1, "ly", "km", 9460730472580.8),
    ("mass", 1, "lb", "kg", 0.45359237), ("mass", 1, "st", "lb", 14), ("mass", 1, "lb", "oz", 16),
    ("mass", 1, "ton", "lb", 2000), ("mass", 1, "lton", "lb", 2240), ("mass", 1, "t", "kg", 1000),
    ("temperature", 100, "C", "F", 212), ("temperature", -40, "C", "F", -40), ("temperature", 0, "C", "K", 273.15),
    ("temperature", 0, "F", "R", 459.67), ("temperature", 32, "F", "C", 0), ("temperature", 0, "K", "F", -459.67),
    ("data", 1, "GiB", "B", 1073741824), ("data", 1, "MiB", "KiB", 1024), ("data", 1, "TiB", "GiB", 1024),
    ("data", 1, "GB", "MB", 1000), ("data", 1, "Mbit", "kB", 125), ("data", 1, "B", "bit", 8),
    ("data", 1, "GiB", "GB", 1.073741824), ("data", 1, "PiB", "TiB", 1024),
    ("area", 1, "acre", "ft2", 43560), ("area", 1, "mi2", "acre", 640), ("area", 1, "ha", "m2", 10000),
    ("area", 1, "yd2", "ft2", 9), ("area", 1, "ft2", "in2", 144), ("area", 1, "km2", "ha", 100),
    ("volume", 1, "usgal", "in3", 231), ("volume", 1, "usgal", "uspt", 8), ("volume", 1, "uspt", "usfloz", 16),
    ("volume", 1, "uscup", "usfloz", 8), ("volume", 1, "usqt", "uspt", 2), ("volume", 1, "ukgal", "ukpt", 8),
    ("volume", 1, "ukpt", "ml", 568.26125), ("volume", 1, "l", "ml", 1000), ("volume", 1, "ft3", "in3", 1728),
    ("speed", 3.6, "kmh", "mps", 1), ("speed", 1, "kn", "kmh", 1.852), ("speed", 1, "mph", "kmh", 1.609344),
    ("speed", 1, "fps", "mps", 0.3048), ("speed", 60, "mph", "fps", 88),
    ("time", 1, "wk", "d", 7), ("time", 1, "d", "h", 24), ("time", 1, "yr", "d", 365.25), ("time", 1, "h", "s", 3600),
    ("time", 1, "s", "ms", 1000), ("time", 1, "ms", "us", 1000),
    ("pressure", 1, "atm", "Pa", 101325), ("pressure", 1, "atm", "torr", 760), ("pressure", 1, "bar", "kPa", 100),
    ("pressure", 1, "psi", "Pa", 6894.757293168361), ("pressure", 1, "atm", "psi", 14.695948775513449),
    ("pressure", 1, "hPa", "mbar", 1), ("pressure", 1, "inHg", "Pa", 3386.389),
    ("energy", 1, "kWh", "MJ", 3.6), ("energy", 1, "kcal", "J", 4184), ("energy", 1, "ftlbf", "J", 1.3558179483314004),
    ("energy", 1, "BTU", "kJ", 1.05505585262), ("energy", 1, "eV", "J", 1.602176634e-19), ("energy", 1, "Wh", "kJ", 3.6),
]


@static
def check_unit_tables_hold_their_definitions():
    """Every family is there with one base unit (a factor of 1 and no
    offset), no key twice, and each case worked out exactly from the
    tables as written comes to what the definitions say."""
    t = _tables()
    assert list(t) == FAMILIES, list(t)
    for fam, units in t.items():
        bases = [k for k, (f, o) in units.items() if f == 1 and o == 0]
        assert len(bases) == 1, (fam, bases)
        assert len(units) >= 4, fam
    bad = []
    for fam, v, a, b, want in CASES:
        got = _conv(t, fam, v, a, b)
        w = Fraction(want)
        if abs(got - w) > abs(w) * Fraction(1, 10 ** 9) + Fraction(1, 10 ** 12):
            bad.append("%s %s %s = %s, not %s" % (v, a, b, float(got), want))
    assert not bad, "; ".join(bad)
    # mmHg and torr are within a part in seven million of each other
    assert abs(t["pressure"]["mmHg"][0] / t["pressure"]["torr"][0] - 1) < Fraction(1, 7_000_000)


ZONES = "root.make('import QtQuick; import Criticality; QtObject { function c(w, f, t) { return ZoneClock.convert(w, f, t); } }')"


def check_converter_window_units_and_zones(rig):
    """The shell's own conversion agrees with the cases, reads a comma
    decimal and refuses what is not a number or not of one family; the
    window opens from the rack's IPC and Escape leaves it open. Times across zones follow each zone's rules
    on that day."""
    mark = rig.mark()
    conv = lambda v, a, b: rig.ipc("instruments", "unitconvert", v, a, b).strip()
    assert conv("3", "mi", "km") == "4.828032"
    assert conv("100", "C", "F") == "212"
    assert conv("1", "GiB", "MB") == "1073.741824"
    assert conv("1,5", "h", "min") == "90"
    assert conv("1", "atm", "psi") == "14.69594878"
    assert conv("1", "B", "B") == "1"
    assert conv("1e3", "m", "km") == "1"
    assert conv("x", "m", "km").startswith("error:")
    assert conv("1e400", "m", "km").startswith("error:")
    assert conv("1", "kg", "m").startswith("error:")
    for fam, v, a, b, want in CASES:
        got = float(conv(repr(v), a, b))
        assert abs(got - want) <= abs(want) * 1e-9 + 1e-12, (v, a, b, got, want)

    z = rig.probe(ZONES + ".c('2026-07-01 12:00', 'Europe/London', ['America/New_York', 'Asia/Tokyo', 'Asia/Kolkata'])")
    assert [(f["time"], f["dst"], f["offset"]) for f in z] == [("12:00", True, "+01:00"), ("07:00", True, "-04:00"), ("20:00", False, "+09:00"), ("16:30", False, "+05:30")], z
    z = rig.probe(ZONES + ".c('2026-01-15 12:00', 'Europe/London', ['America/New_York'])")
    assert [(f["time"], f["dst"], f["offset"]) for f in z] == [("12:00", False, "+00:00"), ("07:00", False, "-05:00")], z
    # the weeks when America has changed its clocks and Europe not yet
    z = rig.probe(ZONES + ".c('2026-03-10 12:00', 'Europe/London', ['America/New_York'])")
    assert z[1]["time"] == "08:00" and z[1]["dst"] is True, z
    # the hour skipped in London as summer time starts
    z = rig.probe(ZONES + ".c('2026-03-29 01:30', 'Europe/London', ['UTC'])")
    assert z[0]["moved"] is True and z[0]["time"] == "02:30" and z[1]["time"] == "01:30", z
    # a day over, and a day back
    z = rig.probe(ZONES + ".c('2026-12-24 23:30', 'America/New_York', ['Asia/Tokyo', 'Pacific/Honolulu'])")
    assert (z[1]["time"], z[1]["day"], z[1]["date"]) == ("13:30", 1, "2026-12-25"), z
    assert (z[2]["time"], z[2]["day"]) == ("18:30", 0), z
    z = rig.probe(ZONES + ".c('2026-12-25 00:30', 'Asia/Tokyo', ['America/Los_Angeles'])")
    assert z[1]["day"] == -1, z
    assert rig.probe(ZONES + ".c('not a time', 'UTC', ['UTC']).length") == 0
    z = rig.probe(ZONES + ".c('2026-06-01 00:00', 'UTC', ['Not/AZone'])")
    assert z[1]["valid"] is False, z

    rig.ipc("instruments", "converter")
    try:
        rig.wait_probe("Instruments.converterOpen", True)
        rig.wait_for(lambda: any(w["title"] == TITLE for w in rig.windows()), 10, what="the window")
        rect = [w["rect"] for w in rig.windows() if w["title"] == TITLE][0]
        rig.click(rect[0] + rect[2] // 2, rect[1] + 20)
        rig.settle(0.3)
        rig.key("Escape")
        rig.settle(0.3)
        assert rig.probe("Instruments.converterOpen") is True
    finally:
        rig.ipc("instruments", "close")
    rig.wait_probe("Instruments.converterOpen", False)
    assert not rig.log_errors(since=mark)


@on_rig(env={"TZ": "Europe/London"})
def check_zones_do_not_follow_the_machines_own_zone(rig):
    """A typed time is a wall clock in the "from" zone, never in the
    machine's: with the shell in London, 01:30 on the morning London
    skips that hour is still 01:30 in Tokyo, and London itself says the
    time moved."""
    assert rig.probe("root.make('import QtQuick; import Criticality; QtObject { function l() { return ZoneClock.local; } }').l()") == "Europe/London"
    z = rig.probe(ZONES + ".c('2026-03-29 01:30', 'Asia/Tokyo', ['UTC'])")
    assert (z[0]["time"], z[0]["moved"], z[1]["time"], z[1]["date"]) == ("01:30", False, "16:30", "2026-03-28"), z
    z = rig.probe(ZONES + ".c('2026-03-29 01:30', 'Europe/London', ['UTC'])")
    assert (z[0]["time"], z[0]["moved"], z[1]["time"]) == ("02:30", True, "01:30"), z
    # the repeated hour as summer time ends: the first of the two
    z = rig.probe(ZONES + ".c('2026-10-25 01:30', 'Europe/London', ['UTC'])")
    assert (z[0]["time"], z[0]["moved"], z[1]["time"]) == ("01:30", False, "00:30"), z
    # what is not a date and a time is refused, not half read
    for bad in ("2026-03-29", "2026-02-30 10:00", "2026-03-29 25:00", "2026-03-29 01:30 x"):
        assert rig.probe(ZONES + ".c(%r, 'UTC', ['UTC']).length" % bad) == 0, bad
