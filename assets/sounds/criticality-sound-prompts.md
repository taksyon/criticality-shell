<!-- assets/sounds/criticality-sound-prompts.md -->
# Criticality Shell: ElevenLabs sound prompts

Written against `taksyon/criticality-shell` at commit `5ed9537` (23 December 2026). 60 bundled sounds (3 of them unused), 10 optional ones, and 5 you have already recorded. Every prompt fits ElevenLabs' 450-character limit.

## Before you start

- **Duration:** set it by hand to the "generate" length, then cut down to the "trim to" length. The generate length is deliberately longer: at least 1 s, and at least 0.5 s more than you need.
- **Why the extra:** the duration you set is the length of the file, not of the sound in it. ElevenLabs tends to leave a little silence at the start and a lot at the end.
- **Judge a take by ear,** not by the number on the site. If the sound itself is shorter than the "trim to" length, try a longer duration or add "fills the full duration" to the prompt.
- **Prompt influence:** start around 50 to 60%. Raise it if a take ignores the timing, lower it if every take sounds the same.
- **Cut both ends.** Sound should start within about 10 ms, or clicks and drawers feel laggy. At the end, cut where it drops below about 2% of the loudest point for the last time (gaps between beeps do not count), then add a 5 to 10 ms fade-out.
- **Never pad a short take** with silence to reach its length. For most sounds the hit time matters more than the total.
- **"Lands" times** come from your animation code. Slide the clip until its hit falls there. This matters most for section 1.
- **Format:** 16-bit PCM (pulse-code modulation) or 32-bit float `.wav`. 48 kHz is best, since the shell runs at that rate. Choose the 48 kHz WAV download, which is offered for looping sounds too. Stereo is mixed down to mono.
- **Where to put them:** your `sounds.directory` folder, then restart the shell. If you put them in `assets/sounds` instead, running `tools/gen-sounds.py` will overwrite them, because it rewrites every sound in sections 1 to 11.
- **Loudness:** keep keys, ticks and panels well below the toasts, and the toasts below the alarm.

## In loving memory of 2.9 seconds

*Taken from us across just four recordings. They were generated, they were billed, and they said nothing.*

| File | File length | Silence at the start | Near-silence at the end |
|---|---|---|---|
| `charger-in` | 3.00 s | 0.09 s | 0.50 s |
| `charger-out` | 2.00 s | 0.04 s | 0.87 s |
| `peaking-boost` | 3.00 s | 0.09 s | 0.98 s |
| `power-saver` | 3.00 s | 0.03 s | 0.33 s |

*Survived by one (1) very good charger click. In lieu of flowers, please trim your files.*

## Three with special rules

Do not cut the silence out of these automatically. In `alarm`, `timer` and `bell` it is part of the timing.

- **`alarm`** must stay close to 1.04 s and keep a silent gap after the first tone. The lamps read their flash timing from the file, and the shutdown sequence allows 1.3 s for it. If looping takes come back with extra silence, turn Looping off, generate 1.6 s and cut one clean cycle.
- **`timer`** loops, so its end has to run cleanly into its start. The same fallback works: Looping off, generate 1.9 s, then cut to 1.40 s.
- **`bell`** rings once in the terminal but loops as the wake alarm. At 0.26 s it repeats almost four times a second, so make sure it fades fully to silence. Adding silence at the end slows the wake alarm down without changing the terminal ping.

## 1. Panels and drawers

These are heard the most, so start here. They are motion sounds: the hit has to land when the plate stops moving.

### `panel-out.wav`

Control panel, app plate, assistant, calculator, timer, and volume and brightness gauges coming out.  
Generate 1.0 s, trim to **0.35 s**. Lands: soft stop at 0.28 s.

```text
Small steel instrument panel gliding out of a reactor control console: starts instantly at full speed, smooth ball-bearing runners with a faint electric servo hum, slowing into a soft, padded mechanical stop. Futuristic, industrial, precise. Starts immediately. Dry, close, clean, no music, no voice.
```

### `panel-in.wav`

The same panels going back in.  
Generate 1.0 s, trim to **0.31 s**. Lands: latch at 0.21 s.

```text
Small steel instrument panel pulled back into a reactor control console: quick servo glide gathering speed, ending in a crisp magnetic latch. Futuristic, industrial, tight, short. Starts immediately. Dry, close, clean, no music, no voice.
```

### `drawer-in.wav`

Launcher, emoji picker, notification log, toolbox and on-screen keyboard closing.  
Generate 1.0 s, trim to **0.31 s**. Lands: latch at 0.21 s.

```text
Metal equipment drawer snapping shut in a nuclear control room: short accelerating slide on steel runners, then a firm magnetic latch with a tiny electric tick. Industrial, solid, quick. Starts immediately. Dry, close, clean, no music, no voice.
```

### `servo.wav`

The launcher and emoji picker coming out.  
Generate 1.0 s, trim to **0.38 s**. Lands: settling click at 0.32 s.

```text
High-tech servo motor positioning a metal plate: quick electric actuator whir with a faint crackle of current, overshooting slightly and settling with one tiny precise click. Cyberpunk machinery, agile. Starts immediately. Dry, close, clean, no music, no voice.
```

### `drop.wav`

The dashboard dropping from overhead; also files being dropped and archives.  
Generate 1.2 s, trim to **0.62 s**. Lands: starts with a tick, lands at 0.34 s.

```text
Heavy instrument rack released from an overhead latch: small latch tick, fast motorized drop gathering speed, then a dense, damped landing on a rubber-lined steel chock. Nuclear control room, weighty but controlled, no boom, no ringing. Starts immediately. Dry, close, clean, no music, no voice.
```

### `lift.wav`

The dashboard going back up; also the file terminal opening.  
Generate 1.0 s, trim to **0.40 s**. Lands: latch at 0.32 s.

```text
Heavy instrument rack driven up into the ceiling: electric winch pull starting slow and gathering speed, ending in a hard, dry steel latch. Nuclear control room machinery. Starts immediately. Dry, close, clean, no music, no voice.
```

### `tray-out.wav`

Fuel channel tray, terminal tray, markup tray and update panel sliding out.  
Generate 1.0 s, trim to **0.31 s**. Lands: click at 0.26 s.

```text
Compact motorized tray ejecting from a reactor monitoring unit: smooth electric whir with a trace of static, ending in a small, exact click. Futuristic hardware, light, precise. Starts immediately. Dry, close, clean, no music, no voice.
```

### `tray-in.wav`

The same trays drawn back in.  
Generate 1.0 s, trim to **0.31 s**. Lands: click at 0.26 s.

```text
Compact motorized tray retracting into a reactor monitoring unit: smooth electric whir, slightly lower than when ejecting, ending in a small, soft, deep click. Futuristic hardware, light, precise. Starts immediately. Dry, close, clean, no music, no voice.
```

## 2. Popouts and signs

`glitch` is one of the busiest sounds in the shell: bar popouts, toolbox, on-screen keyboard, notification log, and closing windows.

### `glitch.wav`

Bar popouts, and windows closing.  
Generate 1.0 s, trim to **0.13 s**. Lands: sound from the first instant.

```text
Very short burst of digital interference on a cyberpunk hologram: stuttering static cutting in and out, one tiny neon buzz, gone instantly. Crisp, light, not harsh. Starts immediately. Dry, close, clean, no music, no voice.
```

Alternate, more electric:

```text
Quick electrical arc jumping across a circuit board, broken into tiny stutters, cut off cleanly. Bright, thin, very short. Starts immediately. Dry, close, clean, no music, no voice.
```

### `flap.wav`

The special workspace sign flipping over.  
Generate 1.0 s, trim to **0.16 s**. Lands: three clacks at 0, 0.05 and 0.09 s.

```text
Mechanical split-flap sign flipping once: three very fast metal flap clacks, each slightly louder and brighter than the last. Retro control room display, crisp. Starts immediately. Dry, close, clean, no music, no voice.
```

## 3. Keys, levers and holds

### `lever-on.wav`

A switch thrown on.  
Generate 1.0 s, trim to **0.11 s**. Lands: two snaps 14 ms apart.

```text
Single heavy-duty metal toggle switch flipped on, one time: sharp over-center snap with a brief bright steel spring ring. Nuclear control panel switchgear, satisfying, tactile. Starts immediately. Dry, close, clean, no music, no voice.
```

### `lever-off.wav`

A switch thrown off.  
Generate 1.0 s, trim to **0.11 s**. Lands: two snaps 14 ms apart.

```text
Single heavy-duty metal toggle switch flipped off, one time: sharp over-center snap, slightly lower and duller than switching on, with a brief steel ring. Nuclear control panel switchgear, tactile. Starts immediately. Dry, close, clean, no music, no voice.
```

### `hold-charge.wav`

Holding a guarded button. It is cut off if you let go early.  
Generate 1.5 s, trim to **1.00 s**. Lands: keep the full 1.00 s, fullest at the end.

```text
High-voltage circuit arming: electrical crackle and capacitor sizzle that grows steadily thicker and more intense for one second, constant pitch, tension building, stops abruptly with no release. Nuclear control panel. Starts immediately. Dry, close, clean, no music, no voice.
```

### `hold-fire.wav`

The hold completing. Follows straight on from hold-charge.  
Generate 1.0 s, trim to **0.20 s**. Lands: impact at 0 s.

```text
Large electrical contactor slamming closed: one hard steel clack with a burst of high-voltage arc that dies instantly. Nuclear switchgear, decisive, punchy. Starts immediately. Dry, close, clean, no music, no voice.
```

## 4. Alarms (the annunciator)

### `alarm.wav`

The horn, looping until acknowledged; also once at shutdown.  
Generate 1.04 s with Looping on, trim to **1.04 s**. Lands: high tone 0.02 to 0.50 s, gap, low tone 0.54 to 1.02 s, gap.

```text
Nuclear power plant control room alarm horn: two-tone electronic klaxon, one steady high tone, a tiny gap, then one steady lower tone of equal length. Reedy, urgent, industrial, even volume. Starts immediately. Dry, no reverb, no music, no voice.
```

Alternate, more electric:

```text
Futuristic reactor warning horn: two equal pulses of buzzing electric tone, high then low, with a clean gap after each. Heavy, urgent, sci-fi, even volume. Starts immediately. Dry, no reverb, no music, no voice.
```

### `advisory.wav`

An amber warning window, an idle warning or a password request; once.  
Generate 1.2 s, trim to **0.62 s**. Lands: second note at 0.17 s.

```text
Nuclear control room advisory chime: two soft electronic notes, the second lower than the first, warm and rounded with a faint electric glow. Serious but calm. Starts immediately. Dry, close, clean, no music, no voice.
```

### `ack.wav`

Alarms acknowledged.  
Generate 1.0 s, trim to **0.20 s**. Lands: relay at 0.05 s.

```text
Alarm acknowledged on a nuclear control panel: a very short electronic beep cut off by a relay dropping out with a firm, low click. Final, reassuring. Starts immediately. Dry, close, clean, no music, no voice.
```

### `reset.wav`

Alarms reset, board clear.  
Generate 1.0 s, trim to **0.42 s**. Lands: second note at 0.13 s.

```text
Nuclear control panel returning to normal: two gentle descending electronic notes, smooth and settled, with a faint warm hum fading underneath. Relieved, calm. Starts immediately. Dry, close, clean, no music, no voice.
```

### `lamp-test.wav`

The lamp test button.  
Generate 3.2 s, trim to **2.62 s**. Lands: relay at 0 s, buzz throughout, relay at 2.50 s.

```text
Nuclear control panel lamp test: a relay clunks in, dozens of indicator lamps light with a steady electrical transformer buzz held for two and a half seconds at constant pitch, then the relay clunks out and the buzz stops dead. Starts immediately. Dry, close, clean, no music, no voice.
```

### `rad-alert.wav`

Radiation monitor passing its alert level.  
Generate 1.0 s, trim to **0.50 s**. Lands: chirps at 0 and 0.24 s.

```text
Radiation monitor alert: two identical, evenly spaced electronic chirps, mid-high pitch, reedy and slightly buzzing. Nuclear instrument, cautionary, precise. Starts immediately. Dry, close, clean, no music, no voice.
```

## 5. Lock screen and passwords

### `door-close.wav`

Blast doors closing on lock.  
Generate 1.9 s, trim to **1.38 s**. Lands: doors meet at 0.63 s, seal hiss after.

```text
Massive reactor blast doors sealing: heavy steel doors roll together gathering speed, meet with a deep, weighty slam, then a short pressurized hiss as the airtight seal takes. Sci-fi nuclear bunker, huge, controlled. Starts immediately. Dry, no music, no voice.
```

### `door-open.wav`

Blast doors opening on unlock.  
Generate 1.6 s, trim to **1.05 s**. Lands: hiss at 0 s, bolt at 0.07 s, rolling 0.14 to 0.77 s.

```text
Massive reactor blast doors unsealing: sharp release of air pressure, a heavy steel bolt drawing back, then the doors roll apart, fast at first and slowing to a stop. Sci-fi nuclear bunker. Starts immediately. Dry, no slam at the end, no music, no voice.
```

### `door-slam.wav`

Doors slamming as the machine sleeps.  
Generate 1.0 s, trim to **0.45 s**. Lands: slam at 0.15 s.

```text
Emergency blast doors slamming shut almost instantly: a split-second rush of heavy steel, one enormous tight impact, and a tiny puff of pressurized air. Sci-fi nuclear bunker, abrupt. Starts immediately. Dry, short tail, no music, no voice.
```

### `auth-ok.wav`

Password or fingerprint accepted.  
Generate 1.1 s, trim to **0.52 s**. Lands: notes at 0 and 0.10 s, bolt at 0.30 s.

```text
Security access granted: two quick rising electronic notes, clean and glassy, then a solid steel bolt unlocking. Futuristic nuclear facility, confident. Starts immediately. Dry, close, clean, no music, no voice.
```

### `auth-fail.wav`

Password refused.  
Generate 1.0 s, trim to **0.26 s**. Lands: sound from the first instant.

```text
Security access denied: one flat, low electric buzzer, rough and vibrating, constant pitch, stops abruptly. Nuclear facility keypad, blunt. Starts immediately. Dry, close, clean, no music, no voice.
```

### `lockout.wav`

Too many tries; also, at half volume, a swipe-typed word not recognized.  
Generate 1.3 s, trim to **0.72 s**. Lands: buzzes at 0, 0.25 and 0.50 s.

```text
Security lockout: the same low, rough electric buzzer sounded three times, short, evenly spaced and identical, stopping dead each time. Nuclear facility keypad, stern. Starts immediately. Dry, close, clean, no music, no voice.
```

## 6. Toasts and notifications

These can stack up, so shorter and quieter beats impressive. The info, OK, warning and error set is told apart by count: one, two light, two hard, three.

### `toast-info.wav`

Information.  
Generate 1.0 s, trim to **0.07 s**. Lands: one word.

```text
One tiny blip of radio static with a soft neon tone inside it, steady pitch. Cyberpunk console message, neutral, unobtrusive, one single sound only, no echo. Starts immediately. Dry, close, clean, no music, no voice.
```

Alternate, more electric:

```text
One single soft glassy synth tick, steady mid pitch, with a trace of electric buzz. Neutral, tiny, no echo. Starts immediately. Dry, close, clean, no music, no voice.
```

### `toast-ok.wav`

Good news.  
Generate 1.0 s, trim to **0.16 s**. Lands: second at 0.08 s.

```text
Two tiny, quick electric blips, the second lighter and higher than the first, with a trace of static. Cyberpunk console confirmation, positive, understated, no fanfare. Starts immediately. Dry, close, clean, no music, no voice.
```

Alternate, more electric:

```text
Two very fast glassy synth chirps rising in pitch with a tiny spark on the first. Clean, positive, minimal. Starts immediately. Dry, close, clean, no music, no voice.
```

### `toast-warn.wav`

A warning.  
Generate 1.0 s, trim to **0.24 s**. Lands: second at 0.12 s.

```text
Two firm, low electric pulses at the same pitch, gritty and buzzing with a hard click at the start of each. Nuclear console caution, tense but not alarming, no siren. Starts immediately. Dry, close, clean, no music, no voice.
```

Alternate, more electric:

```text
Two short, tense, dissonant neon buzzes, identical, dry and hard-edged. Cyberpunk warning, no siren. Starts immediately. Dry, close, clean, no music, no voice.
```

### `toast-error.wav`

An error, or a tool failing.  
Generate 1.0 s, trim to **0.30 s**. Lands: at 0, 0.09 and 0.18 s.

```text
Three very fast, harsh electric bursts, low and distorted like a shorting circuit, evenly spaced and close together. Cyberpunk system fault, abrupt, no siren. Starts immediately. Dry, close, clean, no music, no voice.
```

Alternate, more electric:

```text
Three rapid low glitch hits with crackling high voltage, identical, aggressive, stopping dead. Starts immediately. Dry, close, clean, no music, no voice.
```

### `notify.wav`

A notification arriving.  
Generate 1.0 s, trim to **0.24 s**. Lands: message tone around 0.12 s.

```text
Incoming message on a nuclear control console: a rapid flutter of tiny printer ticks, then one short, distinctive glassy electric tone. Sleek, memorable, inviting. Starts immediately. Dry, close, clean, no music, no voice.
```

Alternate, more electric:

```text
Cyberpunk incoming message: quick electrical arc, then a tight three-note glassy synth chirp, low, high, mid, with a faint neon shimmer. Not a ringtone. Starts immediately. Dry, close, clean, no music, no voice.
```

### `dismiss.wav`

A notification or toast swiped away.  
Generate 1.0 s, trim to **0.14 s**. Lands: quickest at the end.

```text
Tiny airy swipe: a light, quick whoosh of static that gathers speed and vanishes. Holographic interface, subtle, no impact, no tone. Starts immediately. Dry, close, clean, no music, no voice.
```

## 7. Startup, shutdown and battery

### `power-on.wav`

The shell starting.  
Generate 1.5 s, trim to **1.00 s**. Lands: five relays, 0.04 to 0.34 s, then the hum.

```text
Reactor control room powering up: five heavy relays clack on in rapid sequence, each louder, then electric current crackles alive and a warm transformer hum swells briefly and fades. Nuclear, cyberpunk, powerful. Starts immediately. Dry, no music, no voice.
```

Alternate, more electric:

```text
Cyberpunk power grid coming online: fast run of breaker clacks, a bright electrical surge, then a glowing neon hum that settles and fades. Starts immediately. Dry, no music, no voice.
```

### `scram.wav`

Shutdown, reboot and logout.  
Generate 1.6 s, trim to **1.10 s**. Lands: impact at 0 s, clatter to 0.27 s, then the fade.

```text
Emergency reactor shutdown: one massive steel impact, control rods slamming home in a rapid clatter, then the machinery and electrical crackle quickly die away to silence. Nuclear, dramatic, final. Starts immediately. Dry, no alarm, no music, no voice.
```

Alternate, more electric:

```text
Whole power grid cut at once: a huge breaker thrown, a burst of high-voltage arcing, then everything rushes down into dead silence. Dark sci-fi, final. Starts immediately. Dry, no alarm, no music, no voice.
```

### `battery-low.wav`

Battery passing a warning level.  
Generate 1.2 s, trim to **0.70 s**. Lands: notes at 0 and 0.36 s.

```text
Low power warning on a reactor console: two slow, identical low-mid electronic tones, reedy and slightly weary, evenly spaced. Serious, clear, not alarming. Starts immediately. Dry, close, clean, no music, no voice.
```

### `battery-critical.wav`

Battery critical; repeats every 10 s during the countdown.  
Generate 1.1 s, trim to **0.56 s**. Lands: beeps at 0, 0.18 and 0.36 s.

```text
Critical power warning on a reactor console: three quick, identical high electronic beeps, reedy and urgent, evenly spaced. Nuclear instrument, insistent, precise. Starts immediately. Dry, close, clean, no music, no voice.
```

## 8. Devices and reactor tools

### `usb-in.wav`

A USB (Universal Serial Bus) device connected.  
Generate 1.0 s, trim to **0.36 s**. Lands: notes at 0 and 0.08 s.

```text
Device docking with a cyberpunk console: two quick rising electronic notes followed by a tiny high-speed data chirp. Clean, glassy, high-tech. Starts immediately. Dry, close, clean, no music, no voice.
```

### `usb-out.wav`

A USB device removed.  
Generate 1.0 s, trim to **0.36 s**. Lands: notes at 0 and 0.08 s.

```text
Device disconnecting from a cyberpunk console: a tiny data chirp and two quick falling electronic notes, fading cleanly. Glassy, neutral, high-tech. Starts immediately. Dry, close, clean, no music, no voice.
```

### `rod-in.wav`

Ending a process politely (SIGTERM, terminate signal).  
Generate 1.0 s, trim to **0.42 s**. Lands: home at 0.16 s.

```text
Control rod driven into a reactor channel: short pneumatic hiss, a fast metal slide, then a solid steel thunk as it seats. Nuclear machinery, controlled. Starts immediately. Dry, close, clean, no music, no voice.
```

### `rod-scram.wav`

Force-killing a process (SIGKILL, kill signal).  
Generate 1.0 s, trim to **0.40 s**. Lands: impact at 0.09 s.

```text
Control rod released and dropped into a reactor channel: sharp latch snap, a split-second fall, then a heavy, deep steel slam. Nuclear machinery, violent, final. Starts immediately. Dry, close, clean, no music, no voice.
```

## 9. Tools, clock and media

### `bell.wav`

Terminal bell once; **also loops as your wake alarm**.  
Generate 1.0 s, trim to **0.26 s**. Lands: ping at 0 s.

```text
One single glassy electronic ping, clear and bright with a soft neon shimmer, fading quickly to complete silence. Futuristic terminal, clean, pleasant, one note only. Starts immediately. Dry, close, clean, no music, no voice.
```

### `timer.wav`

The timer going off, looping.  
Generate 1.40 s with Looping on, trim to **1.40 s**. Lands: about 0.9 s of ringing, then 0.5 s of rest.

```text
Small mechanical alarm bell struck rapidly by an electric hammer: a fast, bright, metallic trill, then a short rest. Vintage control room timer, clear, insistent, even volume. Starts immediately. Dry, no music, no voice.
```

### `lap.wav`

A stopwatch lap.  
Generate 1.0 s, trim to **0.09 s**. Lands: press at 0 s, release at 0.055 s.

```text
Stopwatch crown pressed and released once: two tiny, precise metal clicks close together. Fine instrument, crisp. Starts immediately. Dry, close, clean, no music, no voice.
```

### `shutter.wav`

A screenshot taken.  
Generate 1.0 s, trim to **0.16 s**. Lands: open at 0 s, shut at 0.05 s.

```text
Compact mechanical camera leaf shutter firing once: a crisp metal open and shut, very fast. Precision instrument, tight, no film winding. Starts immediately. Dry, close, clean, no music, no voice.
```

### `freeze.wav`

The screen freezing for a screenshot.  
Generate 1.0 s, trim to **0.09 s**. Lands: sound from the first instant.

```text
Camera shutter opening and being held open: one tiny, crisp metal snap with a trace of air. Precision instrument. Starts immediately. Dry, close, clean, no music, no voice.
```

### `copy.wav`

Something copied to the clipboard.  
Generate 1.0 s, trim to **0.07 s**. Lands: second at 0.05 s.

```text
Two tiny, quick key clicks, the second lighter and higher, with a trace of electric tick. Compact console, crisp, subtle. Starts immediately. Dry, close, clean, no music, no voice.
```

### `tape-play.wav`

Media playing.  
Generate 1.0 s, trim to **0.20 s**. Lands: key at 0 s, clack at 0.05 s.

```text
Heavy tape deck play key pressed: a deep key click, then the transport engaging with a solid metal clack. Retro control room recorder, tactile. Starts immediately. Dry, close, no tape hiss, no music, no voice.
```

### `tape-stop.wav`

Media pausing.  
Generate 1.0 s, trim to **0.16 s**. Lands: key at 0 s, clack at 0.03 s.

```text
Heavy tape deck stop key pressed: a deep key click and the transport dropping out with a dull, solid metal clack. Retro control room recorder. Starts immediately. Dry, close, no music, no voice.
```

### `tape-seek.wav`

A track skipped or searched.  
Generate 1.0 s, trim to **0.23 s**. Lands: key at 0 s, then the run of tape.

```text
Tape deck skip: a deep key click, then a very short, fast garble of tape racing past the playback head, like rushing static. Retro control room recorder. Starts immediately. Dry, close, no music, no voice.
```

## 10. Tiny clicks (do these last)

These last 0.01 to 0.03 s, and some play dozens of times a minute. Your synthesized versions may well stay the better choice. If you try them, generate one hit and cut out only the first instant.

### `key-down.wav`

A key or list row pressed.  
Generate 1.0 s, trim to **0.02 s**.

```text
One single mechanical keyboard key pressed down: a tiny switch tick with a soft, low thock. One hit only. Starts immediately. Dry, close, clean, no music, no voice.
```

### `key-up.wav`

The key coming back up.  
Generate 1.0 s, trim to **0.02 s**.

```text
One single mechanical keyboard key released: a faint, light, high tick. One hit only, very quiet. Starts immediately. Dry, close, clean, no music, no voice.
```

### `tick.wav`

One step of volume, brightness or workspace.  
Generate 1.0 s, trim to **0.01 s**.

```text
One single click of a precision rotary dial detent: tiny, crisp, high, metallic. One hit only. Starts immediately. Dry, close, clean, no music, no voice.
```

### `tab.wav`

A page or tab selected.  
Generate 1.0 s, trim to **0.03 s**.

```text
One single deep, soft console button press: a low, padded click. One hit only. Starts immediately. Dry, close, clean, no music, no voice.
```

### `passkey.wav`

A password character typed.  
Generate 1.0 s, trim to **0.02 s**.

```text
One single press of a rubberized security keypad button: short, muted, mid-low click. One hit only. Starts immediately. Dry, close, clean, no music, no voice.
```

### `geiger-1.wav`

Radiation count, take 1 of 3.  
Generate 1.0 s, trim to **0.01 s**.

```text
One single Geiger counter click through a small speaker: extremely short, sharp, dry pop. One click only. Starts immediately. Dry, close, clean, no music, no voice.
```

### `geiger-2.wav`

Radiation count, take 2 of 3.  
Generate 1.0 s, trim to **0.01 s**.

```text
One single Geiger counter click, slightly higher and thinner: extremely short, sharp, dry pop. One click only. Starts immediately. Dry, close, clean, no music, no voice.
```

### `geiger-3.wav`

Radiation count, take 3 of 3.  
Generate 1.0 s, trim to **0.01 s**.

```text
One single Geiger counter click, bright and snappy: extremely short, sharp, dry pop. One click only. Starts immediately. Dry, close, clean, no music, no voice.
```

## 11. Skip for now: nothing plays these

`drawer-out`, `slide` and `ram` are in the bundled set, but every panel at this commit either uses another animation or names a different sound. Only generate them if you plan to wire them up.

### `drawer-out.wav`

A two-stage drawer driven out.  
Generate 1.2 s, trim to **0.70 s**. Lands: light knock at 0.19 s, full stop at 0.46 s.

```text
Motorized steel drawer driven out in two stages: short servo slide, a light detent knock, then a faster second push that hits its stop with a solid metal thunk. Nuclear control room machinery, precise, powerful. Starts immediately. Dry, close, clean, no music, no voice.
```

### `slide.wav`

A drawer running out on its runners.  
Generate 1.0 s, trim to **0.35 s**. Lands: soft stop at 0.28 s.

```text
Heavy steel drawer rolling out on ball-bearing runners: low rumble with small roller ticks, fast at first then slowing to a soft, cushioned stop. Industrial control room equipment. Starts immediately. Dry, close, clean, no music, no voice.
```

### `ram.wav`

A heavy ram slamming home.  
Generate 1.1 s, trim to **0.60 s**. Lands: impact at 0.30 s.

```text
Hydraulic ram accelerating the whole way and slamming into a steel stop: rising rush of pressure and metal, then one huge, tight impact with a short low ring. Reactor machinery, brutal, powerful. Starts immediately. Dry, close, clean, no music, no voice.
```

## 12. Optional: give a panel its own sound

The shell does not bundle these. It uses them if they are in your sounds folder, and otherwise plays the shared panel sounds. Skip them until section 1 is done.

### `osd-out.wav`

Volume and brightness gauges coming out.  
Generate 1.0 s, trim to **0.35 s**. Lands: stop at 0.28 s.

```text
Very small metal gauge plate sliding out of a console: quick, light servo glide with a faint electric hum and a tiny soft stop. Futuristic, subtle, very quiet. Starts immediately. Dry, close, clean, no music, no voice.
```

### `osd-in.wav`

Volume and brightness gauges going in.  
Generate 1.0 s, trim to **0.31 s**. Lands: latch at 0.21 s.

```text
Very small metal gauge plate slipping back into a console: quick, light servo glide ending in a tiny magnetic tick. Futuristic, subtle, very quiet. Starts immediately. Dry, close, clean, no music, no voice.
```

### `launcher-out.wav`

Launcher opening.  
Generate 1.0 s, trim to **0.38 s**. Lands: click at 0.32 s.

```text
Launch console rising into position: agile electric servo with a crackle of current, ending in one bright, precise lock click. Cyberpunk, ready, energetic. Starts immediately. Dry, close, clean, no music, no voice.
```

### `launcher-in.wav`

Launcher closing.  
Generate 1.0 s, trim to **0.31 s**. Lands: latch at 0.21 s.

```text
Launch console dropping away: quick electric servo gathering speed, ending in a soft, low magnetic latch. Cyberpunk, neat. Starts immediately. Dry, close, clean, no music, no voice.
```

### `controls-out.wav`

Control panel and app plate opening.  
Generate 1.0 s, trim to **0.35 s**. Lands: stop at 0.28 s.

```text
Wide steel switchboard sliding out of a reactor console: smooth runners, a faint rattle of switches, and a cushioned stop. Industrial, solid. Starts immediately. Dry, close, clean, no music, no voice.
```

### `controls-in.wav`

Control panel and app plate closing.  
Generate 1.0 s, trim to **0.31 s**. Lands: latch at 0.21 s.

```text
Wide steel switchboard sliding back into a reactor console: fast runners and a firm double latch. Industrial, solid. Starts immediately. Dry, close, clean, no music, no voice.
```

### `calculator-out.wav`

Calculator opening.  
Generate 1.0 s, trim to **0.35 s**. Lands: stop at 0.28 s.

```text
Small desktop computing unit sliding out: light plastic and metal glide, a brief digital flicker, and a soft stop. Retro-futuristic, compact. Starts immediately. Dry, close, clean, no music, no voice.
```

### `calculator-in.wav`

Calculator closing.  
Generate 1.0 s, trim to **0.31 s**. Lands: latch at 0.21 s.

```text
Small desktop computing unit sliding away: light plastic and metal glide ending in a small, neat click. Retro-futuristic, compact. Starts immediately. Dry, close, clean, no music, no voice.
```

### `chrono-out.wav`

Timer and stopwatch opening.  
Generate 1.0 s, trim to **0.35 s**. Lands: stop at 0.28 s.

```text
Precision clock instrument sliding out of a console: smooth glide with a few tiny gear ticks and a soft stop. Fine machinery, exact. Starts immediately. Dry, close, clean, no music, no voice.
```

### `chrono-in.wav`

Timer and stopwatch closing.  
Generate 1.0 s, trim to **0.31 s**. Lands: latch at 0.21 s.

```text
Precision clock instrument sliding back into a console: quick glide with a few tiny gear ticks and a fine metal latch. Fine machinery, exact. Starts immediately. Dry, close, clean, no music, no voice.
```

## 13. Already recorded

These five are in the repo now. The prompts are here only in case you want another take.

- **`power-saver`** is worth a second listen on the laptop's own speakers: about 99.9% of its energy is below 150 Hz, which small speakers barely reproduce. The prompt below asks for a mid-range hum instead.
- **`charger-in`** clicks at about 0.1 s, then stays very quiet until its hum builds at around 0.8 s. The prompt below asks for the surge straight away.
- **No need to regenerate the rest.** Trimming both ends of `charger-in`, `charger-out`, `peaking-boost` and `power-saver` tightens them for free.

### `power-saver.wav`

Battery saver mode.  
Generate 3.0 s, trim to about **2.5 s**.

```text
Reactor throttling down to low power: a soft electric crackle, then a warm mid-range synth hum with buzzing electrical overtones gliding steadily down in pitch and fading, ending in a clean, muted digital blip. Clearly audible on small laptop speakers, not sub-bass. Starts immediately. Dry, close, clean, no music, no voice.
```

### `power-balanced.wav`

Balanced mode.  
Generate 1.4 s, trim to about **0.9 s**.

```text
Reactor settling at normal output: a soft electric tick, then a warm synth hum locking onto one steady, even pitch, ending in a clean mid-pitched digital blip. Cyberpunk interface, stable, constant pitch, no rise or fall. Starts immediately. Dry, close, clean, no music, no voice.
```

### `peaking-boost.wav`

Performance mode.  
Generate 2.5 s, trim to about **2.0 s**.

```text
Reactor surging to peak output: a sharp electrical spark, then a bright synth hum with crackling high voltage rising fast in pitch, ending in a hard, bright digital blip. Cyberpunk interface, energetic, powerful. Starts immediately. Dry, close, clean, no music, no voice.
```

### `charger-in.wav`

Charger connected.  
Generate 2.5 s, trim to about **2.0 s**.

```text
Charger locking onto a futuristic console: a crisp magnetic click, then an immediate electric surge and warm reactor-like hum rising in pitch, ending in a bright digital blip. Cyberpunk, energizing. Starts immediately. Dry, close, clean, no music, no voice.
```

### `charger-out.wav`

Charger removed.  
Generate 1.3 s, trim to about **0.8 s**.

```text
Charger released from a futuristic console: a soft magnetic release click, then a brief electric hum cutting off cleanly and a short, neutral digital blip. Cyberpunk, light, quick. Starts immediately. Dry, close, clean, no music, no voice.
```
