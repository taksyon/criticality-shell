#!/usr/bin/env python3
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


def rub(rng, vel, teeth=0.0, lo=(180, 900), hi=(900, 5200)):
    """Something sliding, as loud and as bright as it is fast. `vel` is its
    speed over time, 0..1. With `teeth`, a rack ticks by under it: that
    many ticks over the whole stroke, closer together as it speeds up."""
    dur = len(vel) / SR
    x = 0.8 * noise(rng, dur, *lo) * vel ** 0.6 + noise(rng, dur, *hi) * vel ** 1.6
    if teeth:
        pos = np.cumsum(vel)
        pos = pos / pos[-1] * teeth
        for k in range(1, int(teeth)):
            i = int(np.searchsorted(pos, k))
            tick = 0.5 * snap(rng, 3200, 1500, 0.012) * (0.4 + 0.6 * vel[min(i, len(vel) - 1)])
            put(x, tick, i / SR)
    return x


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

@sound("key-down", "a key switch going down: KeySwitch, HoldButton, the on-screen keyboard", 0.42)
def _(rng):
    x = canvas(0.06)
    put(x, snap(rng, 4200, 1100))
    put(x, 0.7 * np.exp(-tt(0.05) / 0.012) * np.sin(2 * np.pi * 150 * tt(0.05)))
    return x


@sound("key-up", "the same key coming back up: lighter, a little higher", 0.3)
def _(rng):
    x = canvas(0.05)
    put(x, snap(rng, 5200, 1500, 0.025))
    put(x, 0.35 * np.exp(-tt(0.04) / 0.008) * np.sin(2 * np.pi * 210 * tt(0.04)))
    return x


@sound("lever-on", "a lever switch thrown on (LeverSwitch): over centre, then home", 0.5)
def _(rng):
    x = canvas(0.14)
    put(x, 0.5 * snap(rng, 2600, 700))
    put(x, knock(rng, 0.45, 0.11), 0.028)
    return x


@sound("lever-off", "a lever switch thrown off: the same, duller", 0.45)
def _(rng):
    x = canvas(0.14)
    put(x, 0.45 * snap(rng, 2200, 600))
    put(x, knock(rng, 0.55, 0.11), 0.024, 0.85)
    return x


@sound("tick", "one detent: a step of volume or brightness, a row in a list, a workspace on the rail", 0.3)
def _(rng):
    return snap(rng, 3600, 1900, 0.018)


@sound("tab", "a page or tab selected: a small relay", 0.36)
def _(rng):
    x = canvas(0.07)
    put(x, 0.7 * snap(rng, 3000, 800))
    put(x, 0.8 * snap(rng, 2400, 620), 0.011)
    return x


@sound("hold-charge", "held down on a HoldButton: winds up for as long as the hold takes (1 s; cut it when let go)", 0.36)
def _(rng):
    dur = 1.0
    u = np.linspace(0, 1, n_of(dur))
    x = tone(dur, 140, 520, (1.0, 0.5, 0.3, 0.2, 0.1)) * (0.25 + 0.75 * u)
    x += 0.5 * noise(rng, dur, 800, 4200) * u ** 2
    return fade(x, 0.02, 0.01)


@sound("hold-fire", "the hold completed: the action goes", 0.55)
def _(rng):
    x = canvas(0.3)
    put(x, snap(rng, 3000, 900))
    put(x, knock(rng, 1.1, 0.26), 0.012)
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


@sound("slide", "a plate on good bearings, slowing into place with nothing to hit (strokes.slide): the level gauges", 0.34)
def _(rng):
    return fade(rub(rng, profile(STROKES["slide"], "decel"), lo=(250, 1100), hi=(1100, 6000)), 0.004, 0.03)


@sound("servo", "servo-positioned (strokes.servo): the launcher's plate driven out, settling a hair back", 0.4)
def _(rng):
    T = STROKES["servo"]
    x = canvas(T + 0.08)
    v = profile(T * 0.8, "bell")
    motor = tone(T * 0.8, 170, 560, (1.0, 0.6, 0.35, 0.3, 0.12)) * v ** 0.5
    put(x, 0.55 * motor + 0.6 * rub(rng, v))
    put(x, 0.45 * tone(T * 0.2, 430, 380, (1.0, 0.4)) * np.exp(-tt(T * 0.2) / 0.02), T * 0.8)
    put(x, snap(rng, 3400, 1200, 0.02), T, 0.5)
    return x


@sound("drop", "the dashboard dropped from overhead (strokes.drop): off the latch, falling on its rack, onto the chock", 0.6)
def _(rng):
    T = STROKES["drop"]
    x = canvas(T + 0.3)
    put(x, snap(rng, 2800, 760), 0.0, 0.7)
    put(x, rub(rng, profile(T, "accel"), teeth=9, lo=(120, 700), hi=(700, 4200)), 0.0, 0.85)
    put(x, chock(rng), T)
    return x


def chock(rng):
    """A heavy plate stopped dead on a chock: a thud with almost no ring
    (nothing rebounds), the crack of the contact, and the latch dropping in
    a moment after."""
    dur = 0.28
    t = tt(dur)
    x = 1.3 * np.exp(-t / 0.045) * np.sin(2 * np.pi * (62 + 40 * np.exp(-t / 0.012)) * t)
    x += ring(rng, dur, [(148, 0.03, 0.8), (236, 0.024, 0.55), (395, 0.017, 0.4), (910, 0.008, 0.2)])
    x += 0.9 * noise(rng, dur, 700, 3600) * np.exp(-t / 0.005)
    x += 0.35 * noise(rng, dur, 90, 600) * np.exp(-t / 0.03)
    put(x, snap(rng, 2600, 880, 0.02), 0.034, 0.3)
    return fade(x, 0.0004, 0.03)


@sound("chock", "the chock alone: the dashboard's bottom stop, for a drop that was dragged by hand", 0.6)
def _(rng):
    return chock(rng)


@sound("lift", "the dashboard pushed back up (strokes.lift): against its weight, quicker as it goes, latched", 0.46)
def _(rng):
    T = STROKES["lift"]
    x = canvas(T + 0.12)
    put(x, rub(rng, profile(T, "accel"), teeth=7, lo=(150, 800), hi=(800, 4600)), 0.0, 0.75)
    put(x, snap(rng, 2500, 720), T, 0.9)
    put(x, knock(rng, 0.4, 0.1), T + 0.006, 0.6)
    return x


@sound("ram", "a heavy ram (strokes.ram): gathers speed the whole way and slams the stop", 0.62)
def _(rng):
    T = STROKES["ram"]
    x = canvas(T + 0.3)
    put(x, rub(rng, profile(T, "accel"), lo=(100, 600), hi=(600, 3800)), 0.0, 0.9)
    put(x, knock(rng, 1.8, 0.3), T)
    return x


@sound("tray-out", "the fuel channels tray ejected from the core monitor: a small drive motor and its click", 0.36)
def _(rng):
    T = STROKES["tray"]
    x = canvas(T + 0.06)
    v = profile(T, "bell")
    put(x, 0.5 * tone(T, 310, 420, (1.0, 0.5, 0.4, 0.15)) * v ** 0.5 + 0.5 * rub(rng, v, lo=(400, 1500), hi=(1500, 6000)))
    put(x, snap(rng, 3600, 1300, 0.02), T, 0.7)
    return x


@sound("tray-in", "the tray drawn back in", 0.32)
def _(rng):
    T = STROKES["tray"]
    x = canvas(T + 0.06)
    v = profile(T, "bell")
    put(x, 0.5 * tone(T, 420, 300, (1.0, 0.5, 0.4, 0.15)) * v ** 0.5 + 0.5 * rub(rng, v, lo=(400, 1500), hi=(1500, 6000)))
    put(x, snap(rng, 3000, 1000, 0.02), T, 0.6)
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


@sound("buzz-loop", "the same buzz with no relays, one second, seamless: loop it for as long as lamps are on test", 0.28)
def _(rng):
    return hum(rng, 1.0)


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
    put(x, rub(rng, profile(T, "accel"), teeth=6, lo=(60, 420), hi=(420, 2600)), 0.0, 0.85)
    put(x, 0.45 * noise(rng, T, 40, 160) * profile(T, "accel") ** 0.5, 0.0)
    put(x, knock(rng, 2.0, 0.4), T)
    # the seal pressurising
    hiss = noise(rng, 0.55, 2500, 11000) * np.exp(-tt(0.55) / 0.16)
    put(x, fade(hiss, 0.03, 0.05), T + 0.08, 0.3)
    return x


@sound("door-open", "the doors unsealing: the seal lets go, the bolts draw, they roll back", 0.52)
def _(rng):
    T = STROKES["door"]
    x = canvas(T + 0.42)
    hiss = noise(rng, 0.32, 2500, 11000) * np.exp(-tt(0.32) / 0.09)
    put(x, fade(hiss, 0.004, 0.05), 0.0, 0.4)
    put(x, knock(rng, 0.8, 0.16), 0.07, 0.7)
    put(x, rub(rng, profile(T, "decel"), teeth=5, lo=(60, 420), hi=(420, 2600)), 0.14, 0.8)
    put(x, 0.4 * noise(rng, T, 40, 160) * profile(T, "decel") ** 0.5, 0.14)
    return x


@sound("passkey", "a character entered at the passkey", 0.26)
def _(rng):
    x = canvas(0.05)
    put(x, 0.6 * snap(rng, 3800, 1200, 0.02))
    put(x, 0.6 * blip(0.04, 1180))
    return x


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


@sound("scan", "a finger on the reader: a short sweep", 0.24)
def _(rng):
    dur = 0.22
    x = tone(dur, 900, 1900, (1.0, 0.2)) * profile(dur, "bell")
    return fade(x + 0.15 * noise(rng, dur, 3000, 9000) * profile(dur, "bell"), 0.01, 0.03)


# ---- toasts and notifications -----------------------------------------------

@sound("toast-info", "a toast, for information: one soft note", 0.3)
def _(rng):
    return blip(0.24, 880)


@sound("toast-ok", "a toast, good news (charging, a rod inserted): two notes up", 0.32)
def _(rng):
    x = canvas(0.34)
    put(x, blip(0.14, 660), 0.0)
    put(x, blip(0.22, 880), 0.1)
    return x


@sound("toast-warn", "a toast, a warning: two notes down, firmer", 0.38)
def _(rng):
    x = canvas(0.4)
    put(x, blip(0.16, 740, soft=False), 0.0, 0.7)
    put(x, blip(0.26, 554, soft=False), 0.13, 0.7)
    return x


@sound("toast-error", "a toast, an error: the sounder, twice", 0.44)
def _(rng):
    x = canvas(0.36)
    for at in (0.0, 0.17):
        put(x, fade(sounder(0.11, 880), 0.004, 0.025), at)
    return x


@sound("notify", "a notification arriving: a line printed, then a note", 0.34)
def _(rng):
    x = canvas(0.42)
    for i in range(5):
        put(x, snap(rng, 3400, 1500, 0.012), 0.022 * i + rng.uniform(0, 0.004), 0.45)
    put(x, blip(0.28, 784), 0.12)
    return x


@sound("dismiss", "a notification or toast swiped away", 0.26)
def _(rng):
    dur = 0.14
    return fade(noise(rng, dur, 900, 7000) * profile(dur, "accel"), 0.004, 0.012)


# ---- power ------------------------------------------------------------------

@sound("power-on", "the shell coming up (PowerOn): relays in a row, the bus humming up", 0.42)
def _(rng):
    dur = 1.3
    x = canvas(dur)
    for i in range(5):
        put(x, knock(rng, 0.35, 0.08), 0.05 + 0.085 * i, 0.5 + 0.08 * i)
    up = hum(rng, 0.95, 0.25) * np.linspace(0, 1, n_of(0.95)) ** 1.5
    put(x, fade(up, 0.02, 0.3), 0.3, 0.6)
    put(x, fade(tone(0.9, 240, 720, (1.0, 0.3, 0.15)) * np.linspace(0, 1, n_of(0.9)) ** 2, 0.02, 0.35), 0.35, 0.25)
    return x


@sound("scram", "SCRAM, and the session's other ways out (shutdown, reboot, logout): rods in, the turbine running down", 0.55)
def _(rng):
    dur = 1.7
    x = canvas(dur)
    put(x, knock(rng, 1.6, 0.3), 0.0)
    for i in range(4):
        put(x, knock(rng, 0.7, 0.14), 0.07 + 0.05 * i + rng.uniform(0, 0.01), 0.5)
    down = tone(1.5, 620, 70, (1.0, 0.5, 0.3, 0.18, 0.1)) * np.linspace(1, 0, n_of(1.5)) ** 1.3
    put(x, fade(down, 0.03, 0.2), 0.12, 0.5)
    put(x, fade(noise(rng, 1.5, 300, 3000) * np.linspace(1, 0, n_of(1.5)) ** 2, 0.03, 0.2), 0.12, 0.3)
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


@sound("copy", "something taken to the clipboard (text grabbed, a colour picked, an emoji pasted)", 0.26)
def _(rng):
    x = canvas(0.1)
    put(x, 0.6 * snap(rng, 3600, 1400, 0.015))
    put(x, blip(0.08, 1320), 0.012, 0.7)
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


@sound("tape-play", "the tape deck's transport engaging: the head carriage, and the capstan taking up", 0.42)
def _(rng):
    x = canvas(0.46)
    put(x, knock(rng, 0.6, 0.14), 0.0)
    put(x, snap(rng, 2800, 900), 0.06, 0.6)
    up = tone(0.34, 60, 190, (1.0, 0.5, 0.3)) * np.linspace(0, 1, n_of(0.34)) * np.exp(-tt(0.34) / 0.25)
    put(x, fade(up, 0.01, 0.12), 0.08, 0.5)
    return x


@sound("tape-stop", "the transport dropping out", 0.4)
def _(rng):
    x = canvas(0.3)
    put(x, 0.8 * snap(rng, 2600, 800))
    put(x, knock(rng, 0.65, 0.16), 0.02)
    down = tone(0.2, 180, 60, (1.0, 0.5, 0.3)) * np.linspace(1, 0, n_of(0.2))
    put(x, fade(down, 0.005, 0.05), 0.03, 0.3)
    return x


@sound("tape-seek", "a track skipped: tape run past the head", 0.3)
def _(rng):
    dur = 0.24
    v = profile(dur, "bell")
    x = 0.6 * tone(dur, 500, 2400, (1.0, 0.3)) * v + 0.6 * noise(rng, dur, 2000, 9000) * v
    return fade(x, 0.008, 0.03)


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
