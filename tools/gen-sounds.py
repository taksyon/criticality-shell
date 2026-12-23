#!/usr/bin/env python3
# tools/gen-sounds.py
"""Synthesise the shell's sound set into assets/sounds/.

Every sound is built here from a few parts, the way the panels are drawn
from a few shapes: band-limited noise (a plate sliding, a relay's snap),
damped tones (metal ringing after a knock), a mains hum and its harmonics
(lamp transformers), and plain sounder tones for the annunciator. Nothing
is sampled, so the set can be regenerated, retuned and relicensed with the
rest of the shell.

Motion sounds are timed to the strokes in config/Tokens.qml (anim.strokes):
the detent of a two-stage drawer lands where its plate knocks, the
dashboard's chock at the end of its drop. A change to a stroke's duration
there wants the same change in STROKES below.

    python3 tools/gen-sounds.py            write every sound
    python3 tools/gen-sounds.py --list     name, length and what it is for

Needs numpy (nix shell nixpkgs#python3Packages.numpy). Output: 48 kHz,
16-bit mono WAV, which QtMultimedia's SoundEffect plays without decoding.
"""

import os
import sys
import wave
import zlib

import numpy as np

SR = 48000
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "sounds")

# stroke durations, seconds: config/Tokens.qml anim.strokes (and anim.retract)
STROKES = {"slide": 0.28, "servo": 0.32, "stage": 0.46, "drop": 0.34, "lift": 0.32, "ram": 0.30,
           "retract": 0.21, "tray": 0.26, "door": 0.63}
# the annunciator's lamps flash on this beat (Lamp.qml, 520 ms a half cycle)
FLASH = 0.52
MAINS = 60.0

SOUNDS = {}


def sound(name, use, peak=0.5):
    def register(fn):
        SOUNDS[name] = (fn, use, peak)
        return fn
    return register


# ---- parts ------------------------------------------------------------------

def n_of(dur):
    return int(round(dur * SR))


def tt(dur):
    return np.arange(n_of(dur)) / SR


def noise(rng, dur, lo, hi):
    """Noise between lo and hi Hz, soft-shouldered. Made in the frequency
    domain, so it is periodic over `dur`: a loop of it has no seam."""
    n = n_of(dur)
    spec = np.fft.rfft(rng.standard_normal(n))
    f = np.maximum(np.fft.rfftfreq(n, 1 / SR), 1.0)
    spec *= 1 / (1 + (lo / f) ** 4) / (1 + (f / hi) ** 4)
    x = np.fft.irfft(spec, n)
    return x / (np.max(np.abs(x)) + 1e-12)


def ring(rng, dur, modes):
    """Damped tones: (Hz, decay seconds, level) each, random phase."""
    t = tt(dur)
    x = np.zeros_like(t)
    for f, tau, a in modes:
        x += a * np.exp(-t / tau) * np.sin(2 * np.pi * f * t + rng.uniform(0, 2 * np.pi))
    return x


def tone(dur, f0, f1=None, harmonics=(1.0,)):
    """A tone gliding f0 to f1, with harmonics at the given levels."""
    t = tt(dur)
    f = np.full_like(t, f0) if f1 is None else f0 + (f1 - f0) * t / max(dur, 1e-9)
    phase = 2 * np.pi * np.cumsum(f) / SR
    return sum(a * np.sin((k + 1) * phase) for k, a in enumerate(harmonics))


def fade(x, attack=0.002, release=0.004):
    x = x.copy()
    a, r = min(n_of(attack), len(x) // 2), min(n_of(release), len(x) // 2)
    if a:
        x[:a] *= np.linspace(0, 1, a)
    if r:
        x[-r:] *= np.linspace(1, 0, r)
    return x


def canvas(dur):
    return np.zeros(n_of(dur))


def put(buf, x, at=0.0, level=1.0):
    i = n_of(at)
    j = min(len(buf), i + len(x))
    if j > i:
        buf[i:j] += level * x[: j - i]
    return buf


def snap(rng, bright=4000, body=900, dur=0.03):
    """A small contact closing: a crack of noise and a short ring."""
    x = noise(rng, dur, bright * 0.5, bright * 2.2) * np.exp(-tt(dur) / 0.0025)
    x += 0.6 * ring(rng, dur, [(body, 0.006, 1.0), (body * 2.3, 0.004, 0.5)])
    return fade(x, 0.0003, 0.003)


def knock(rng, weight=1.0, dur=0.22):
    """A plate hitting a stop. `weight` 0.3 (a detent) to 2 (a slam): the
    heavier, the lower and longer it rings."""
    w = weight
    t = tt(dur)
    x = 0.9 * w * np.exp(-t / (0.03 * w ** 0.5)) * np.sin(2 * np.pi * (95 / w ** 0.4) * t)
    x += ring(rng, dur, [(210 / w ** 0.3, 0.035 * w, 0.7), (460 / w ** 0.3, 0.028 * w, 0.5),
                         (830, 0.02 * w, 0.32), (1380, 0.014, 0.22), (2450, 0.009, 0.16)])
    x += 0.8 * noise(rng, dur, 1200, 6500) * np.exp(-t / 0.004)
    return fade(x, 0.0004, 0.02)


def rub(rng, vel, lo=(180, 900), hi=(900, 5200)):
    """Something sliding, as loud as it is fast. `vel` is its speed over
    time, 0..1. Its colour stays put: a slide that brightened as it sped up
    read as a rising tone."""
    dur = len(vel) / SR
    return (0.8 * noise(rng, dur, *lo) + 0.7 * noise(rng, dur, *hi)) * vel


def static(rng, dur, steps=12, lo=1500, hi=9000, floor=0.0):
    """Interference: noise held in steps, as a signal dropping in and out
    is. What the bar's popouts crackle with."""
    n = n_of(dur)
    gate = np.repeat(floor + (1 - floor) * rng.uniform(0, 1, steps) ** 2, n // steps + 1)[:n]
    return noise(rng, dur, lo, hi) * gate


def click(rng, body=420, bright=3200, dur=0.022, thock=0.6):
    """A keyboard key: a tick of the switch and the small thock of the cap
    bottoming out. Short and dry, nothing rings."""
    t = tt(dur)
    x = noise(rng, dur, bright * 0.5, bright * 2.4) * np.exp(-t / 0.0016)
    x += thock * np.exp(-t / 0.0045) * np.sin(2 * np.pi * body * t)
    x += 0.25 * thock * np.exp(-t / 0.003) * np.sin(2 * np.pi * body * 2.7 * t + 1.0)
    return fade(x, 0.0002, 0.004)


def toggle(rng, pitch=1.0, dur=0.11):
    """A switchboard toggle: the bat snaps over centre and lands on its
    stop, and the frame and spring ring for a moment. All metal."""
    x = canvas(dur)
    modes = [(2150, 0.012, 1.0), (3380, 0.016, 0.8), (5230, 0.011, 0.6), (7150, 0.007, 0.4), (9400, 0.004, 0.25)]
    # over centre: the contact's crack
    put(x, noise(rng, 0.012, 2500, 11000) * np.exp(-tt(0.012) / 0.0011))
    put(x, 0.5 * ring(rng, 0.05, [(f * pitch, tau * 0.6, a) for f, tau, a in modes]))
    # the bat on its stop, 14 ms on: the louder half, and what rings
    put(x, 0.9 * noise(rng, 0.012, 1800, 9000) * np.exp(-tt(0.012) / 0.0014), 0.014)
    put(x, 0.9 * ring(rng, 0.09, [(f * pitch * 0.94, tau, a) for f, tau, a in modes]), 0.014)
    put(x, 0.3 * np.exp(-tt(0.03) / 0.006) * np.sin(2 * np.pi * 640 * pitch * tt(0.03)), 0.014)
    # the spring
    put(x, 0.12 * ring(rng, 0.09, [(4120 * pitch, 0.03, 1.0), (6230 * pitch, 0.022, 0.6)]), 0.016)
    return fade(x, 0.0002, 0.01)


def profile(dur, shape):
    """Speed over a stroke. accel: slow off the latch, fastest at the end;
    decel: the reverse; bell: up and down."""
    u = np.linspace(0, 1, n_of(dur))
    if shape == "accel":
        return u ** 1.6
    if shape == "decel":
        return (1 - u) ** 1.8
    return np.sin(np.pi * u) ** 1.2


def hum(rng, dur, level_buzz=0.5):
    """A lamp transformer: the mains' second harmonic and its overtones,
    and the laminations rattling twice a cycle. Periodic over `dur` when
    that is a whole number of mains cycles."""
    t = tt(dur)
    x = 0.25 * np.sin(2 * np.pi * MAINS * t)
    for k, a in ((2, 1.0), (4, 0.55), (6, 0.5), (8, 0.22), (10, 0.25), (12, 0.1), (14, 0.12), (18, 0.07)):
        x += a * np.sin(2 * np.pi * MAINS * k * t + rng.uniform(0, 2 * np.pi))
    gate = np.clip(np.sin(2 * np.pi * MAINS * 2 * t), 0, 1) ** 3
    x += level_buzz * 2.2 * noise(rng, dur, 1800, 5200) * gate
    return x / np.max(np.abs(x))


def sounder(dur, f, warble=0.0):
    """A panel sounder: a reedy tone, as from a small horn."""
    t = tt(dur)
    fm = f * (1 + warble * np.sin(2 * np.pi * 9 * t))
    phase = 2 * np.pi * np.cumsum(fm) / SR
    x = sum(a * np.sin(k * phase) for k, a in ((1, 1.0), (2, 0.42), (3, 0.5), (4, 0.15), (5, 0.2), (7, 0.08)))
    return x / np.max(np.abs(x))


def blip(dur, f, soft=True):
    x = tone(dur, f, harmonics=(1.0, 0.18, 0.08) if soft else (1.0, 0.5, 0.33, 0.2))
    return fade(x * np.exp(-tt(dur) / (dur * 0.45)), 0.003, dur * 0.3)


# ---- controls ---------------------------------------------------------------

@sound("key-down", "a key going down: Key, list rows, the on-screen keyboard. A keyboard's click", 0.26)
def _(rng):
    return click(rng, 380, 3000, 0.024, 0.7)


@sound("key-up", "the same key coming back up: lighter, a little higher", 0.16)
def _(rng):
    return click(rng, 560, 4200, 0.016, 0.35)


@sound("lever-on", "a toggle thrown on (LeverSwitch, KeySwitch): a switchboard's metal snap", 0.42)
def _(rng):
    return toggle(rng, 1.0)


@sound("lever-off", "a toggle thrown off: the same, a shade lower", 0.38)
def _(rng):
    return toggle(rng, 0.9)


@sound("tick", "one detent: a step of volume or brightness, a workspace on the rail", 0.18)
def _(rng):
    return click(rng, 700, 4600, 0.012, 0.3)


@sound("tab", "a page or tab selected: one key, a little deeper", 0.24)
def _(rng):
    return click(rng, 300, 2600, 0.028, 0.8)


@sound("hold-charge", "held down on a HoldButton: a circuit arming for as long as the hold takes (1 s; cut it when let go)", 0.3)
def _(rng):
    dur = 1.0
    u = np.linspace(0, 1, n_of(dur))
    # no rising tone: the same crackle throughout, only fuller
    x = static(rng, dur, 40, 1200, 7000, 0.15) * (0.3 + 0.7 * u)
    x += 0.5 * noise(rng, dur, 200, 900) * (0.4 + 0.6 * u)
    return fade(x, 0.02, 0.01)


@sound("hold-fire", "the hold completed: the contactor closes", 0.5)
def _(rng):
    x = canvas(0.2)
    put(x, clack(rng, 0.9))
    put(x, 0.35 * static(rng, 0.09, 8) * np.exp(-tt(0.09) / 0.04), 0.01)
    return x


# ---- plates and drawers -----------------------------------------------------

@sound("drawer-out", "a two-stage drawer driven out (strokes.stage): catches its detent, drives home, hits the stop", 0.5)
def _(rng):
    T = STROKES["stage"]
    x = canvas(T + 0.24)
    put(x, rub(rng, profile(T * 0.42, "bell")), 0.0, 0.8)
    put(x, knock(rng, 0.35, 0.09), T * 0.42, 0.55)
    put(x, rub(rng, profile(T * 0.44, "accel")), T * 0.56, 0.9)
    put(x, knock(rng, 0.9), T)
    return x


@sound("drawer-in", "any drawer pulled back in (anim.retract): gathers speed, latches", 0.42)
def _(rng):
    T = STROKES["retract"]
    x = canvas(T + 0.1)
    put(x, rub(rng, profile(T, "accel")), 0.0, 0.8)
    put(x, snap(rng, 2400, 700), T, 0.8)
    put(x, knock(rng, 0.3, 0.08), T + 0.004, 0.45)
    return x


@sound("slide", "a drawer run out on its runners, slowing to its stop (strokes.slide): the level gauges, the control panel", 0.36)
def _(rng):
    T = STROKES["slide"]
    x = canvas(T + 0.07)
    # away at once, then slowing the whole way, as the stroke does
    u = np.linspace(0, 1, n_of(T))
    v = np.minimum(1, u / 0.07) * (1 - u) ** 1.3
    # the runners: a low rumble, and the box of the drawer sounding with it
    put(x, (noise(rng, T, 140, 650) + 0.35 * noise(rng, T, 650, 2600)) * v)
    put(x, 0.25 * ring(rng, T, [(185, 0.05, 1.0), (310, 0.04, 0.6)]))
    # the rollers ticking over, further apart as it slows
    pos = np.cumsum(v)
    pos = pos / pos[-1] * 7
    for k in range(1, 7):
        i = int(np.searchsorted(pos, k))
        put(x, click(rng, 260, 1500, 0.014, 0.9), i / SR, 0.22 * (0.3 + v[min(i, len(v) - 1)]))
    # and the soft stop
    put(x, knock(rng, 0.5, 0.07), T - 0.004, 0.3)
    return x



# The control panel and the level gauges: panels more than drawers, so they
# have a pair of their own to retune or replace apart from the rest. Until
# then they sound as the drawers do.
sound("panel-out", "the control panel or the level gauges coming out", 0.36)(SOUNDS["slide"][0])
sound("panel-in", "and going back in", 0.42)(SOUNDS["drawer-in"][0])


@sound("servo", "servo-positioned (strokes.servo): the launcher's plate driven out, settling a hair back", 0.36)
def _(rng):
    T = STROKES["servo"]
    x = canvas(T + 0.06)
    v = profile(T * 0.8, "bell")
    put(x, 0.7 * rub(rng, v, lo=(300, 1200), hi=(1200, 6000)) + 0.5 * static(rng, T * 0.8, 14, 1800, 8000) * v)
    put(x, 0.35 * static(rng, T * 0.2, 4) * np.exp(-tt(T * 0.2) / 0.03), T * 0.8)
    put(x, click(rng, 520, 3400), T, 0.6)
    return x


@sound("drop", "the dashboard dropped from overhead (strokes.drop): off the latch, run out as a disc tray is, onto the chock", 0.5)
def _(rng):
    T = STROKES["drop"]
    x = canvas(T + 0.28)
    put(x, click(rng, 600, 3600), 0.0, 0.4)
    # the run itself is tray-out's (the motor and its whirr), over this
    # stroke, without the tray's click at the end: the chock is what it
    # lands on
    v = profile(T, "bell")
    put(x, 0.6 * rub(rng, v, lo=(400, 1500), hi=(1500, 6000)) + 0.6 * static(rng, T, 12, 2000, 9000) * v, 0.0, 0.55)
    put(x, chock(rng), T)
    return x


def clack(rng, weight=1.0, dur=0.12):
    """Two hard things meeting: a crack and a short, dry knock in the
    middle of the range. No boom under it and almost no ring."""
    t = tt(dur)
    w = weight
    x = 1.1 * noise(rng, dur, 1800, 8000) * np.exp(-t / 0.0022)
    x += ring(rng, dur, [(430 / w ** 0.4, 0.014 * w, 1.0), (690 / w ** 0.4, 0.011 * w, 0.8),
                         (1180 / w ** 0.3, 0.008 * w, 0.55), (1900, 0.005, 0.35), (2900, 0.003, 0.2)])
    x += 0.5 * noise(rng, dur, 500, 1800) * np.exp(-t / 0.006)
    return fade(x, 0.0002, 0.01)


def chock(rng):
    """The dashboard seating on its chock: a hard rush cut off into nothing.
    (It was the level gauges' slide before they got a drawer's; made from
    that sound's own noise, so it is the same one.)"""
    own = np.random.default_rng(zlib.crc32(b"slide"))
    return fade(rub(own, profile(0.28, "decel"), lo=(250, 1100), hi=(1100, 6000)), 0.004, 0.03)


@sound("lift", "the dashboard pushed back up (strokes.lift): quicker as it goes, latched", 0.42)
def _(rng):
    T = STROKES["lift"]
    x = canvas(T + 0.08)
    put(x, rub(rng, profile(T, "accel"), lo=(220, 1000), hi=(1000, 5000)), 0.0, 0.5)
    put(x, 0.3 * static(rng, T, 14, 1600, 7000) * profile(T, "accel"), 0.0)
    put(x, clack(rng, 0.7, 0.07), T, 0.8)
    return x


@sound("ram", "a heavy ram (strokes.ram): gathers speed the whole way and slams the stop", 0.62)
def _(rng):
    T = STROKES["ram"]
    x = canvas(T + 0.3)
    put(x, rub(rng, profile(T, "accel"), lo=(100, 600), hi=(600, 3800)), 0.0, 0.9)
    put(x, knock(rng, 1.8, 0.3), T)
    return x


@sound("tray-out", "the fuel channels tray ejected from the core monitor: driven out, and its click", 0.32)
def _(rng):
    T = STROKES["tray"]
    x = canvas(T + 0.05)
    v = profile(T, "bell")
    put(x, 0.6 * rub(rng, v, lo=(400, 1500), hi=(1500, 6000)) + 0.6 * static(rng, T, 12, 2000, 9000) * v)
    put(x, click(rng, 520, 3600), T, 0.7)
    return x


@sound("tray-in", "the tray drawn back in", 0.28)
def _(rng):
    T = STROKES["tray"]
    x = canvas(T + 0.05)
    v = profile(T, "bell")
    put(x, 0.6 * rub(rng, v, lo=(400, 1500), hi=(1500, 6000)) + 0.5 * static(rng, T, 10, 1600, 7500) * v)
    put(x, click(rng, 420, 3000), T, 0.6)
    return x


@sound("glitch", "a bar popout glitching on its way out (GlitchHit): a burst of interference", 0.3)
def _(rng):
    dur = 0.13
    x = noise(rng, dur, 1500, 9000)
    # held in steps, as a signal dropping out is
    steps = np.repeat(rng.uniform(0, 1, 14) ** 2, n_of(dur) // 14 + 1)[: n_of(dur)]
    x = x * steps + 0.4 * tone(dur, 2200, 900, (1.0, 0.5)) * (steps > 0.5)
    return fade(x * np.exp(-tt(dur) / 0.07), 0.001, 0.01)


@sound("flap", "a sign flipping over: the special workspace sign", 0.36)
def _(rng):
    x = canvas(0.16)
    for i, at in enumerate((0.0, 0.045, 0.085)):
        put(x, snap(rng, 2000 + 300 * i, 520, 0.03), at, 0.6 + 0.2 * i)
    put(x, 0.5 * noise(rng, 0.09, 300, 1800) * profile(0.09, "bell"), 0.0)
    return x


# ---- annunciator ------------------------------------------------------------

@sound("lamp-test", "the lamp test (Alarms.pulseTest, 2.5 s): the test relay pulls in, every lamp's transformer buzzes, it drops out", 0.4)
def _(rng):
    dur = 2.5
    x = canvas(dur + 0.12)
    put(x, knock(rng, 0.5, 0.1), 0.0, 0.9)
    body = hum(rng, dur - 0.04)
    # the lamps' inrush: louder for a moment as they come on
    body *= 0.8 + 0.5 * np.exp(-tt(dur - 0.04) / 0.12)
    put(x, fade(body, 0.012, 0.03), 0.02, 0.7)
    put(x, 0.8 * snap(rng, 2600, 700), dur)
    put(x, knock(rng, 0.4, 0.09), dur + 0.004, 0.6)
    return x


@sound("alarm", "an alarm window coming in (first out): two-tone horn, one flash cycle, seamless; loop until acknowledged", 0.5)
def _(rng):
    half = FLASH
    x = canvas(half * 2)
    for i, f in enumerate((740, 587)):
        note = sounder(half - 0.04, f, 0.004)
        put(x, fade(note, 0.012, 0.03), i * half + 0.02)
    return x


@sound("advisory", "a warning window coming in (the amber ones): a two-note chime, once", 0.4)
def _(rng):
    x = canvas(0.62)
    put(x, blip(0.3, 660), 0.0)
    put(x, blip(0.42, 495), 0.17)
    return x


@sound("ack", "alarms acknowledged: the horn's relay drops out and the lamps go steady", 0.42)
def _(rng):
    x = canvas(0.2)
    put(x, blip(0.07, 440, soft=False), 0.0, 0.5)
    put(x, snap(rng, 2600, 700), 0.05)
    put(x, knock(rng, 0.4, 0.1), 0.056, 0.6)
    return x


@sound("reset", "alarms reset, the board clear: two notes down", 0.36)
def _(rng):
    x = canvas(0.42)
    put(x, blip(0.18, 587), 0.0)
    put(x, blip(0.26, 392), 0.13)
    return x


# ---- the timer ---------------------------------------------------------------

@sound("timer", "the timer going off: a small bell under its striker, a burst and a rest, seamless; loops until stopped", 0.45)
def _(rng):
    x = canvas(1.4)
    bell = 2350
    for i in range(14):
        strike = ring(rng, 0.3, [(bell, 0.2, 1.0), (bell * 2.02, 0.08, 0.45), (bell * 2.76, 0.05, 0.3), (bell * 4.1, 0.025, 0.15)])
        put(x, fade(strike, 0.0005, 0.02), i / 16, 0.55 + 0.15 * rng.random())
        put(x, snap(rng, 5200, 2400, 0.008), i / 16, 0.25)
    return x


@sound("lap", "a lap taken on the stopwatch: the crown pressed and let go", 0.3)
def _(rng):
    x = canvas(0.09)
    put(x, click(rng, 900, 5200, 0.014, 0.3), 0.0)
    put(x, ring(rng, 0.05, [(3100, 0.008, 1.0), (6900, 0.004, 0.4)]), 0.002, 0.25)
    put(x, click(rng, 1100, 5600, 0.012, 0.2), 0.055, 0.6)
    return x


# ---- radiation --------------------------------------------------------------

def geiger(rng, f):
    """One count: the tube's pulse through a small speaker."""
    dur = 0.012
    x = ring(rng, dur, [(f, 0.0012, 1.0), (f * 2.2, 0.0006, 0.6), (700, 0.002, 0.3)])
    x += 0.5 * noise(rng, dur, 3000, 11000) * np.exp(-tt(dur) / 0.0004)
    return fade(x, 0.00005, 0.002)


for _i, _f in enumerate((2700, 2950, 3200)):
    sound(f"geiger-{_i + 1}", "one count from the area radiation monitor (Radiation.counted); three takes, pick at random", 0.4)(
        lambda rng, f=_f: geiger(rng, f))


@sound("rad-alert", "the radiation monitor passing its ALERT setpoint: a slow chirp, twice", 0.42)
def _(rng):
    x = canvas(0.5)
    for at in (0.0, 0.24):
        put(x, fade(sounder(0.14, 1250), 0.004, 0.03), at)
    return x


# ---- lock -------------------------------------------------------------------

@sound("door-close", "the blast doors sealing (Lock, doorMs): they roll shut, meet, and the seal takes", 0.6)
def _(rng):
    T = STROKES["door"]
    x = canvas(T + 0.75)
    put(x, rub(rng, profile(T, "accel"), lo=(60, 420), hi=(420, 2600)), 0.0, 0.85)
    put(x, 0.45 * noise(rng, T, 40, 160) * profile(T, "accel") ** 0.5, 0.0)
    put(x, knock(rng, 2.0, 0.4), T)
    # the seal pressurising
    hiss = noise(rng, 0.55, 2500, 11000) * np.exp(-tt(0.55) / 0.16)
    put(x, fade(hiss, 0.03, 0.05), T + 0.08, 0.3)
    return x


@sound("door-slam", "the doors slammed shut as the machine goes to sleep or hibernates (Lock, sleepDoorMs): over before it stops", 0.62)
def _(rng):
    T = 0.15
    x = canvas(T + 0.3)
    put(x, rub(rng, profile(T, "accel"), lo=(80, 520), hi=(520, 3200)), 0.0, 0.8)
    put(x, knock(rng, 2.2, 0.26), T)
    hiss = noise(rng, 0.2, 2500, 11000) * np.exp(-tt(0.2) / 0.05)
    put(x, fade(hiss, 0.01, 0.03), T + 0.04, 0.25)
    return x


@sound("door-open", "the doors unsealing: the seal lets go, the bolts draw, they roll back", 0.52)
def _(rng):
    T = STROKES["door"]
    x = canvas(T + 0.42)
    hiss = noise(rng, 0.32, 2500, 11000) * np.exp(-tt(0.32) / 0.09)
    put(x, fade(hiss, 0.004, 0.05), 0.0, 0.4)
    put(x, knock(rng, 0.8, 0.16), 0.07, 0.7)
    put(x, rub(rng, profile(T, "decel"), lo=(60, 420), hi=(420, 2600)), 0.14, 0.8)
    put(x, 0.4 * noise(rng, T, 40, 160) * profile(T, "decel") ** 0.5, 0.14)
    return x


@sound("passkey", "a character entered at the passkey: a key", 0.22)
def _(rng):
    return click(rng, 450, 3400, 0.02, 0.6)


@sound("auth-ok", "the passkey or fingerprint accepted: two notes up, and the bolt", 0.46)
def _(rng):
    x = canvas(0.52)
    put(x, blip(0.13, 660), 0.0)
    put(x, blip(0.2, 990), 0.1)
    put(x, knock(rng, 0.7, 0.18), 0.3, 0.8)
    return x


@sound("auth-fail", "refused: a flat buzzer", 0.42)
def _(rng):
    dur = 0.26
    x = tone(dur, 138, harmonics=(1.0, 0.0, 0.6, 0.0, 0.45, 0.0, 0.3, 0.0, 0.2))
    x *= 0.7 + 0.3 * np.sign(np.sin(2 * np.pi * 46 * tt(dur)))
    return fade(x, 0.004, 0.02)


@sound("lockout", "too many tries, locked out: the buzzer three times", 0.42)
def _(rng):
    x = canvas(0.72)
    for at in (0.0, 0.25, 0.5):
        b = tone(0.17, 138, harmonics=(1.0, 0.0, 0.6, 0.0, 0.45, 0.0, 0.3))
        put(x, fade(b, 0.004, 0.02), at)
    return x


# ---- toasts and notifications -----------------------------------------------

def burst(rng, dur, lo, hi, steps=6, floor=0.25):
    """One word of static: what the toasts and notifications say."""
    x = static(rng, dur, steps, lo, hi, floor)
    return fade(x * np.exp(-tt(dur) / (dur * 0.6)), 0.001, dur * 0.25)


@sound("toast-info", "a toast, for information: one short word of static", 0.24)
def _(rng):
    return burst(rng, 0.07, 2000, 6000)


@sound("toast-ok", "a toast, good news (charging, a rod inserted): two words, the second lighter", 0.26)
def _(rng):
    x = canvas(0.16)
    put(x, burst(rng, 0.05, 1500, 4500), 0.0, 0.8)
    put(x, burst(rng, 0.07, 3000, 9000), 0.08)
    return x


@sound("toast-warn", "a toast, a warning: two words, lower and harder", 0.32)
def _(rng):
    x = canvas(0.24)
    for at in (0.0, 0.12):
        put(x, burst(rng, 0.09, 700, 2800, 5, 0.1), at)
        put(x, click(rng, 300, 2400, 0.02, 0.8), at, 0.5)
    return x


@sound("toast-error", "a toast, an error: three, harsh and close together", 0.38)
def _(rng):
    x = canvas(0.3)
    for at in (0.0, 0.09, 0.18):
        b = static(rng, 0.065, 9, 450, 2400, 0.0) + 0.5 * static(rng, 0.065, 9, 2400, 7000, 0.0)
        put(x, fade(b, 0.001, 0.006), at)
        put(x, clack(rng, 0.8, 0.04), at, 0.35)
    return x


@sound("notify", "a notification arriving: a line printed, and a word of static", 0.28)
def _(rng):
    x = canvas(0.24)
    for i in range(5):
        put(x, click(rng, 600, 4000, 0.012, 0.3), 0.02 * i + rng.uniform(0, 0.004), 0.5)
    put(x, burst(rng, 0.1, 1800, 7000, 8), 0.12)
    return x


@sound("dismiss", "a notification or toast swiped away", 0.26)
def _(rng):
    dur = 0.14
    return fade(noise(rng, dur, 900, 7000) * profile(dur, "accel"), 0.004, 0.012)


# ---- power ------------------------------------------------------------------

@sound("power-on", "the shell coming up (PowerOn): relays in a row, the bus coming alive", 0.36)
def _(rng):
    dur = 1.0
    x = canvas(dur)
    for i in range(5):
        put(x, clack(rng, 0.6, 0.06), 0.04 + 0.075 * i, 0.5 + 0.1 * i)
    put(x, fade(static(rng, 0.5, 22, 1400, 8000, 0.1) * np.linspace(1, 0, n_of(0.5)) ** 1.5, 0.01, 0.1), 0.38, 0.5)
    put(x, fade(hum(rng, 0.55, 0.2) * np.exp(-tt(0.55) / 0.2), 0.03, 0.2), 0.4, 0.3)
    return x


@sound("spool-up", "power mode to peaking: a drive spooling up, its whine climbing with a stepped pulse that quickens, then a lock-on at the top", 0.5)
def _(rng):
    dur = 0.62
    x = canvas(dur + 0.22)
    u = tt(dur) / dur
    # an exponential climb, slow off the bottom: 85 Hz to 1.1 kHz
    f = 85 * (1100 / 85) ** (u ** 1.4)
    phase = 2 * np.pi * np.cumsum(f) / SR
    whine = sum(a * np.sin(k * phase) for k, a in ((1, 1.0), (2, 0.3), (3, 0.45), (5, 0.2), (7, 0.08)))
    # the drive's steps: a square pulse from 8 to 48 a second as it speeds up
    pulse = 0.72 + 0.28 * np.sign(np.sin(2 * np.pi * np.cumsum(8 + 40 * u ** 1.5) / SR))
    gather = u ** 1.3
    put(x, fade(whine * pulse * gather, 0.01, 0.012))
    # air rushing in with it
    put(x, fade(noise(rng, dur, 1500, 7000) * gather ** 2, 0.02, 0.012), 0.0, 0.16)
    # locked on: two bright blips a fourth apart
    put(x, blip(0.07, 1320, soft=False), dur - 0.01, 0.5)
    put(x, blip(0.13, 1760, soft=False), dur + 0.06, 0.45)
    return x


@sound("scram", "SCRAM, and the session's other ways out (shutdown, reboot, logout): the rods go in and everything drops out", 0.55)
def _(rng):
    dur = 1.1
    x = canvas(dur)
    put(x, knock(rng, 1.6, 0.3), 0.0)
    for i in range(4):
        put(x, clack(rng, 1.0), 0.07 + 0.05 * i + rng.uniform(0, 0.01), 0.6)
    # no run-down whine: what was running just dies away
    tail = (0.7 * noise(rng, 0.9, 120, 700) + 0.4 * static(rng, 0.9, 30, 900, 6000, 0.2)) * np.exp(-tt(0.9) / 0.22)
    put(x, fade(tail, 0.02, 0.2), 0.12, 0.6)
    return x


@sound("charger-in", "the charger connected (on grid): a contactor, and the hum arriving", 0.38)
def _(rng):
    x = canvas(0.5)
    put(x, knock(rng, 0.7, 0.16), 0.0)
    put(x, fade(hum(rng, 0.4, 0.2) * np.exp(-tt(0.4) / 0.14), 0.01, 0.1), 0.03, 0.5)
    return x


@sound("charger-out", "the charger pulled (on battery): the contactor drops out", 0.36)
def _(rng):
    x = canvas(0.22)
    put(x, 0.8 * snap(rng, 2400, 640))
    put(x, knock(rng, 0.5, 0.14), 0.03, 0.8)
    return x


def chirp(dur, f0, f1):
    """A data chirp: a thin glide, gone almost as it starts."""
    return fade(tone(dur, f0, f1, (1.0, 0.3)) * np.exp(-tt(dur) / (dur * 0.4)), 0.002, dur * 0.3)


@sound("usb-in", "a USB device connected: two notes up and a data chirp", 0.34)
def _(rng):
    x = canvas(0.36)
    put(x, blip(0.09, 740))
    put(x, blip(0.2, 1110), 0.075)
    put(x, chirp(0.06, 2200, 3520), 0.15, 0.22)
    return x


@sound("usb-out", "a USB device gone: the two notes back down", 0.32)
def _(rng):
    x = canvas(0.36)
    put(x, blip(0.09, 1110))
    put(x, blip(0.22, 740), 0.075)
    put(x, chirp(0.06, 2600, 1500), 0.0, 0.18)
    return x


@sound("bell", "the terminal bell: one glassy ping", 0.3)
def _(rng):
    dur = 0.26
    x = canvas(dur)
    env = np.exp(-tt(dur) / 0.07)
    # two partials a hair apart beat once as it dies
    put(x, fade((tone(dur, 1568) + 0.6 * tone(dur, 1579) + 0.25 * tone(dur, 3136)) * env, 0.002, 0.08))
    put(x, chirp(0.02, 4200, 3136), 0.0, 0.3)
    return x


@sound("battery-low", "the battery passing a warning level: two slow notes", 0.4)
def _(rng):
    x = canvas(0.7)
    for at in (0.0, 0.36):
        put(x, fade(sounder(0.2, 523), 0.008, 0.05), at)
    return x


@sound("battery-critical", "the battery critical, the countdown running: three quick ones (repeat each few seconds)", 0.48)
def _(rng):
    x = canvas(0.56)
    for at in (0.0, 0.18, 0.36):
        put(x, fade(sounder(0.11, 988, 0.006), 0.004, 0.025), at)
    return x


# ---- tools ------------------------------------------------------------------

@sound("shutter", "a screenshot taken: a leaf shutter, open and shut", 0.46)
def _(rng):
    x = canvas(0.16)
    put(x, snap(rng, 4200, 1700, 0.02), 0.0, 0.9)
    put(x, 0.5 * noise(rng, 0.045, 1200, 6000) * profile(0.045, "bell"), 0.004)
    put(x, snap(rng, 3400, 1300, 0.025), 0.052)
    put(x, knock(rng, 0.3, 0.08), 0.056, 0.4)
    return x


@sound("freeze", "the screen frozen for a screenshot: the shutter held open", 0.3)
def _(rng):
    x = canvas(0.09)
    put(x, snap(rng, 4200, 1700, 0.02))
    put(x, 0.35 * noise(rng, 0.07, 1200, 6000) * np.exp(-tt(0.07) / 0.02), 0.004)
    return x


@sound("copy", "something taken to the clipboard (text grabbed, a colour picked, an emoji pasted): two keys", 0.22)
def _(rng):
    x = canvas(0.075)
    put(x, click(rng, 520, 3800, 0.016, 0.5), 0.0, 0.8)
    put(x, click(rng, 700, 4400, 0.016, 0.4), 0.05)
    return x


@sound("rod-in", "a rod put into a fuel channel (SIGTERM): pneumatic, and home", 0.5)
def _(rng):
    x = canvas(0.42)
    hiss = noise(rng, 0.16, 1800, 9000) * profile(0.16, "decel")
    put(x, fade(hiss, 0.002, 0.02), 0.0, 0.5)
    put(x, rub(rng, profile(0.14, "accel"), lo=(150, 800), hi=(800, 4000)), 0.02, 0.6)
    put(x, knock(rng, 1.0, 0.24), 0.16)
    return x


@sound("rod-scram", "a channel scrammed (SIGKILL): dropped, not driven", 0.58)
def _(rng):
    x = canvas(0.4)
    put(x, snap(rng, 2600, 800), 0.0, 0.8)
    put(x, rub(rng, profile(0.09, "accel"), lo=(120, 700), hi=(700, 3600)), 0.004, 0.8)
    put(x, knock(rng, 1.7, 0.3), 0.094)
    return x


@sound("tape-play", "the tape deck's transport engaging: the key, and the head carriage going in", 0.36)
def _(rng):
    x = canvas(0.2)
    put(x, click(rng, 340, 2800, 0.026, 0.8))
    put(x, clack(rng, 1.0), 0.05, 0.9)
    put(x, 0.25 * noise(rng, 0.1, 300, 1600) * np.exp(-tt(0.1) / 0.04), 0.06)
    return x


@sound("tape-stop", "the transport dropping out", 0.34)
def _(rng):
    x = canvas(0.16)
    put(x, click(rng, 340, 2800, 0.026, 0.8))
    put(x, clack(rng, 1.15), 0.03, 0.9)
    return x


@sound("tape-seek", "a track skipped: the key, and tape run past the head", 0.28)
def _(rng):
    dur = 0.2
    x = canvas(dur + 0.03)
    put(x, click(rng, 340, 2800, 0.026, 0.8))
    put(x, 0.7 * static(rng, dur, 18, 2200, 9000, 0.25) * profile(dur, "bell"), 0.02)
    return x


# ---- writing them out -------------------------------------------------------

def render(name):
    fn, _use, peak = SOUNDS[name]
    x = np.asarray(fn(np.random.default_rng(zlib.crc32(name.encode()))), dtype=float)
    x = x - np.mean(x)
    # the loops keep their ends as made; everything else is eased in and out
    if not (name.endswith("-loop") or name == "alarm"):
        x = fade(x, 0.0005, 0.006)
    return x / np.max(np.abs(x)) * peak


def main():
    if "--list" in sys.argv:
        for name, (_fn, use, _peak) in SOUNDS.items():
            print(f"{name:17} {len(render(name)) / SR:5.2f} s  {use}")
        return
    os.makedirs(OUT, exist_ok=True)
    for name in SOUNDS:
        x = render(name)
        with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(SR)
            w.writeframes((np.clip(x, -1, 1) * 32767).astype("<i2").tobytes())
    print(f"wrote {len(SOUNDS)} sounds to {os.path.relpath(OUT)}")


if __name__ == "__main__":
    main()
