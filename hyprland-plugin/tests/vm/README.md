<!-- hyprland-plugin/tests/vm/README.md -->
# The shapes suite: crit_shape in a real Hyprland, inside a VM

The unit tests beside this directory (`../*.cpp`) cover what is plain
geometry. This suite covers the rest: the plugin loaded into Hyprland,
windows given shapes, and screenshots measured px by px.
[../README.md](../README.md) has where it stands among the other tests of
the plugin; [Adding a section](#adding-a-section) below, how a new feature
gets its own checks here.

It runs a compositor only inside a QEMU virtual machine, and that machine
only inside a Nix build (a NixOS test, `pkgs.testers.runNixOSTest`): in
the build sandbox, with no network and no access to your session. Nothing
is started on the host but `nix build`; your own Hyprland is never
touched, and the plugin is never loaded outside the VM.

## What it proves

About 430 checks, in sections (`--sections` takes a comma list):

| section | |
|---|---|
| `selftest` | the pixel checks themselves, on synthetic pictures: each passes a right picture and fails the fault it is there to find (`pix_selftest.py`) |
| `load` | the plugin loads through `criticality.lua`'s `setup()`, `status()` reads as documented, no errors, no notifications |
| `outlines` | every kind of shape at scales 1.6, 1 and 2: the border on the outline and `round(border_size * scale)` wide, no rectangle border left, corners and joins whole; focus colours, no fade with animations off, the fade with them on; the shadow switch; nothing left behind after a move, resize or reshape; the debug line; the outline through open and close animations; no SCRAM for a shaped window |
| `redraw` | `set()`, `clear()`, a changed option or a changed input region show in the next frames with nothing else touching the window |
| `frac` | boxes between device px at 1.6, 1.25 and 1.5: a `rect` shape's border against Hyprland's own border on an unshaped window of the same box, the same colour, by exact RGB; every shape's straight edges on whole px |
| `curves` | ellipses and `round:` corners at size against the true curves; the pointer changing hands along the curve |
| `polyround` | `round:` on a triangle, a hexagon and an arrow: inside the window, on circles of the radius asked for that touch both edges, the pointer changing hands along the arcs |
| `shadow` | shadows with offsets (0 0, 30 30, -12 20), ranges 4 and 20, `render_power` 1 and 3, scales 1 and 1.6 (and one at 1.25): a `rect` shape's against Hyprland's own shadow beside it; a cross and an ellipse on see-through windows filled from edge to edge, nothing under the shape; the shadow's colour (translucent, light, opaque, a gradient, on a window that is not opaque) the same RGB as Hyprland's own; with `color` and `color_inactive` apart, every px of the shadow changing with a bare focus change, at once and through the `fadeShadow` animation; `border_size` 0 draws no border; an outline too large to draw is warned about once |
| `pass` | pointer pass-through: hover, click, scroll, a held button, focus leaving, a drag across a corner, the border grab area, `input` 0 and 1 |
| `life` | the kill switches, reload, unload and load with shaped windows open, a killed client, workspaces, fullscreen, tiling, bad specs |
| `darkroom` | a stand-in for the shell's darkroom: an `input nodraw` Quickshell window |
| `show` | a few plain pictures in ordinary colours (`show/`), to look at |
| `scram` | the SCRAM close is seamless (`scram.py`): over a flat background with a solid window behind half of the closing one (a green border, a blue offset shadow, rounding 20), a shot every 0.1 s through the burst, the collapse, the dot, the afterglow and after, each classed by its geometry. With the picture calm (intensity, static, split, shear 0) the burst is exactly the window as it was (its border, shadow, see-through corners and translucency), the collapse a band centred on the window with only the warm glow round it, then a dot, then the screen without the window, with no dark box, backdrop or border ring at any time; `col.backdrop` is magenta throughout (its alpha left at the default) and no px goes toward it, with the default look too, while a control with `backdrop_alpha` 0.92 must see it (`backdrop-on`, `col.backdrop` read back); a window at opacity 0.8 with blur on still bursts as it was, its blur under the copy (`close-blur`; NOT TESTED when Hyprland draws no blur, which so far it has not in this VM); the caption plate only in its rectangle and time. Through `hl.plugin.scram.close`, `hl.dsp.window.close`, `kill -9` and an app that exits (the last two may find the window's content already gone: the burst may then be the screen without it, or its border and shadow round nothing, folding as a frame; `.picture` NOTEs which); an app that does not close looks as before once the hold runs out. First a control (a NOTE): Hyprland's own close with the effect off, and what it leaves |
| `fadelife` | fifteen things done to a shaped window in the middle of its focus fade: closed, its client killed, the plugin unloaded and loaded, `hyprctl reload`, animations off and on, the animations' speeds changed, the slowest fade there is, the focus traded between two shaped windows for ten seconds, moved to another workspace, hidden on a special workspace, fullscreen, maximised and tiled, the monitor's scale changed, the windows' alpha below 1, DPMS off and on, the renderer reloaded. After each: Hyprland alive, no error line of the plugin's, and no frame drawn any more within the time the fade has left. First, that an idle desktop draws no frame at all and a fade does (`fadelife.py`) |
| `hostile` | config values nobody sets on purpose (`hostile.py`). `render:cm_enabled`: a shaped window's shadow the same RGB as Hyprland's own with it on from the start and off from the start; changed at runtime the two differ until a restart, a stated limit and a NOTE. A NaN in `decoration:shadow:offset`: tried first on a Hyprland without the plugin, then with the plugin and no shaped window, then with a shaped window on screen, which has to live, draw its border and no shadow, log no error, and have its shadow back with a number |

At the end: Hyprland still alive, no error line of the plugin's in the log
of any Hyprland the run started other than the ones the bad specs are
meant to give, and no coredump in the VM but the ones a case provoked on
purpose and accounted for.

### A NaN shadow offset: what Hyprland does by itself

Hyprland 0.57.2 takes `offset = { 0/0, 0 }` (`getoption` shows `[-nan,
0]`) and, with shadows on, aborts as soon as an ordinary window's shadow
is drawn: `ASSERTION FAILED! Tried to render shadow with width/height <
0!` (`OpenGL.cpp`, `CHyprOpenGLImpl::renderRoundedShadow`, called from
`CHyprDropShadowDecoration::render`). It does so with the plugin not
loaded, so that is Hyprland's own and no check of the plugin can run past
it: the suite records those two deaths as NOTEs with their stacks, counts
them as `provoked on purpose` and not as crashes, and starts Hyprland
again. What is left to the plugin is a screen with shaped windows only
(their own Hyprland shadow is off, `no_shadow`), and that is where its
checks run. With the plugin's own guard taken out (the plugin as it was
before it had one), that check fails as it should: Hyprland dies in
`IFramebuffer::alloc` called from `CShapeDecoration::draw`, a frame of the
plugin's is on the stack, and it is counted as a crash. On another
Hyprland the same cases decide again from what they find: a death counts
as Hyprland's own only if Hyprland without the plugin died too and no
frame of the plugin's is on the crashing stack; anything else is a crash
and a FAIL.

## Running it

```sh
hyprland-plugin/tests/vm/run.sh --flake <flake> --host <host> [--out DIR]
```

`<flake>` and `<host>` say which Hyprland to test against: the plugin only
loads into the Hyprland it was built for, so the suite takes
`nixosConfigurations.<host>.pkgs` of that flake (its `hyprland`, and every
other package of the VM). Give your own system's flake and host name:
`--flake /etc/nixos --host "$(hostname)"`, or for a flake in a
subdirectory of a repository with submodules
`--flake 'git+file:///path/to/repo?dir=nix&submodules=1'`. There is no
default. That Hyprland has to be 0.57 or later with a Lua config (the one
the plugin builds against).

The plugin, `criticality.lua` and the suite's own scripts are taken from
the checkout this directory is in, as a clean copy made by
`builtins.fetchGit`: its tracked files as they stand in the working tree,
uncommitted changes to them included, and nothing else (no untracked or
ignored file, no build directory). So `git add` a new file before a run.
`--committed` takes the files of the HEAD commit instead. It has to be a
git checkout for that, a clone or a worktree: from a tarball or a copy
without `.git`, `run.sh` stops and says so.

It takes about 25 minutes on two cores, after the first build of the VM's
system (the VM has 2 cores, 4 GB of memory and a disk of up to 8 GB, there
for the core of a Hyprland brought down on purpose; little of it is ever
written). Run one at a time: two VMs at once on one machine starve each
other and the checks that look at frames of an animation or wait for
focus start to fail. A run Nix has
already made (same tree, same Hyprland, same sections) is not made again;
`--again` forces one.

## What it leaves

Everything lands in `--out DIR` (default: a new directory from `mktemp
-d`, named on the first line `run.sh` prints):

- `results-summary.txt`: the counts on its first line, then one line a
  check (`PASS`, `FAIL`, `NOTE` for something recorded but not judged,
  `NOT TESTED`), with what was measured. `results.json` has the same.
  On the first line `Hyprland crashes` counts the deaths nothing meant to
  cause, `provoked on purpose` the ones a case brought about, found to be
  Hyprland's own and wrote down as a NOTE.
- `*.png`: every screenshot, whole screen, named by section and case.
  `crops/`: the windows cut out of them, and corners and edges zoomed x8
  (`*-x8.png`) for looking at single px. `show/`: the plain pictures.
  `selftest/`: the synthetic pictures of the self-test's faults.
- `run.log`: the whole build and test log; `logs.tgz`: from inside the
  VM, the log of every Hyprland started, the clients' logs, and Hyprland's
  crash report for each one that died (`logs/crash/`).

`run.sh` exits 0 when no check failed, 1 when one did or Hyprland crashed
in the VM, 2 when the suite did not run to its end (or could not start).

## The files

| | |
|---|---|
| `shapes-test.nix` | the NixOS test: the VM, the Hyprland configs, the clients, and the test script joined out of its parts. Its arguments are described at its top; `strict = true` makes the build itself fail on a failed check, for use without `run.sh` |
| `shapes-test.py` | the test script's first part: the helpers (drive Hyprland through `hyprctl eval`, take the screenshots, record the checks), then crit_shape's sections |
| `fadelife.py`, `hostile.py` | a section each |
| `main.py` | the script's last part: the order of the sections, the checks at the end, the summary |
| `pix.py` | the pixel checks (borders, joins, shadows, true arcs), plain Python with Pillow and numpy |
| `pix_selftest.py` | those checks on synthetic pictures, also on their own without a VM: `python3 pix_selftest.py` |
| `run.sh` | runs it and gathers the results |

## Adding a section

A new feature of the plugin gets a section of its own, in a file of its
own, and none of the working checks is touched. `fadelife.py` is one to
copy from.

1. `<name>.py` in this directory: first line `# hyprland-plugin/tests/vm/<name>.py`,
   then `def sec_<name>():`. `git add` it: the suite takes the checkout's
   tracked files and nothing else.
2. Its name in `scriptParts` in `shapes-test.nix`, before `main.py`, and
   in the `sections` comment at the top of that file. The parts are
   joined into one Python script, so a section calls every helper below
   by its plain name, and sees `machine`, the NixOS test driver's handle
   on the VM.
3. `run("<name>", sec_<name>)` in `main.py`, where it belongs in the
   order. A section that closes other sections' windows or starts
   Hyprland again goes last.
4. A row in the table above.
5. `run.sh ... --sections <name>` until it holds, then the whole suite
   once.

A section leaves things as the next one expects them: its own windows
closed or on a workspace of their own, every config value it changed put
back (the rig's values are in `rigBase` in `shapes-test.nix`), Hyprland
running with `/etc/rig.lua`.

What a section has to work with, all in `shapes-test.py`, most of it
above the line `boot` (`set_scale` and `zoom` are further down, by the
section that first needed them):

| for | |
|---|---|
| recording | `rec(id, ok, detail)`: one check. `ok` is `True` or `False`, or `"NOTE"` for something measured and written down but not judged, or `"NOT TESTED"` with the reason for a check that could not be made (never leave one out). `id` starts with the section's number and a dot. `detail` says what was measured, with the numbers. `log(msg)` puts a line in the log. `tb()` in an `except` gives the traceback with each line as `file.py:line` |
| driving Hyprland | `lua(code)` runs Lua in it (`hyprctl eval`) and returns `ok` or the error; `cfg("{ ... }")` is `hl.config`, `dsp("hl.dsp...")` a dispatcher, `opt(name)` an option's value as `hyprctl -j getoption` gives it. `alice(cmd)` runs a shell command as the session's user, `machine.succeed(cmd)` and `machine.execute(cmd)` as root. Lua has no way to return a value through `eval`: a helper that needs one writes it to a file under `/tmp/q` and the script reads it (`shapeTestLua` in `shapes-test.nix`, `ST()` and `readq()` here) |
| windows | `spawn(cmd, cls, title=None)` starts a client and returns its window's address once it is mapped. `FOOT` is a terminal that draws nothing more, `wev(name)` a window that logs its input to `/tmp/<name>.log`. `place(addr, x, y, w, h)`, `focus(addr)` (and raise), `nudge(addr)` (a move there and back: the window drawn again), `clients()`, `client(addr)`, `box_of(addr)`, `active()`, `monitor()`, `set_scale(s)`, `close_all()` |
| the pointer | `cursor(x, y)` moves it, with a real motion event; `park()` puts it in the corner before a screenshot; `alice("ydotool click 0xC0")` clicks; `wev_count(name, pattern)` counts what a `wev` window got |
| pictures | `shot(name)` takes the whole screen, saves `<name>.png` and returns it (start `name` with the section's number); `crop(img, name, box, scale)` saves a window cut out of it and a corner zoomed, `zoom()` any spot at x8. The measuring is `pix.py`'s: `check_outline` and `check_joins` (a border on an outline), `compare_borders` and `shadow_vs_hyprland` (against Hyprland's own beside it, by RGB), `exact_count` (px that are not one colour), `count_classes` (px by border colour). The background is grey 128 and the border colours pure green and red so that a px says what it is |
| frames | `frames()`: frames put on the screen so far. `frames_in(sec)`: (frames, CPU ticks) of the next seconds. `wait_idle()`: wait until nothing is drawn any more, and how long that took. An idle desktop draws 0 frames a second, so anything that keeps redrawing shows |
| logs | `hlog_lines()` before and `hlog_since(n, pattern)` after: what Hyprland logged meanwhile. `plugin_errs(since)`: the plugin's own error lines. `coredumps()`: Hyprland's coredumps in the VM's journal. The journal itself: `machine.execute("journalctl -b --no-pager ...")` |
| Hyprland itself | `alive()`. `ensure_up(where)` after anything that might kill it: a death is recorded as a crash and a new one started. `stop_hypr()` and `start_hypr(config, plugin=True)` to start it again with another config (`/etc/rig-stock.lua`: no plugin; `/etc/rig-nocm.lua`: colour management off; another one goes into `shapes-test.nix` next to them) |

The checks of crit_shape itself use four more (`status()`, `get(sel)`,
`setshape(sel, spec)`, `clearshape(sel)`), which are that module's Lua
API. Another module gets its own next to its section.

### A case that may bring Hyprland down

After every step that could kill it, ask `death(where)`: `None` while
Hyprland lives, otherwise what the VM has on the death (the signal, the
crashing thread's stack from systemd-coredump, the frames and the log
tail of Hyprland's own crash report, and whether a frame of the plugin's
is on that stack). Then say which it was:

- `crashed(ev)`: a crash. A FAIL, and counted in the summary's
  `Hyprland crashes`, which makes `run.sh` exit 1.
- `provoked(ev, why)`: the case meant to find out whether Hyprland dies,
  and it is not the plugin's doing. Counted in `provoked on purpose`
  instead; the check at the end expects exactly one coredump for each.
  Record what was learned as a `"NOTE"` with `stack_text(ev)` in it.

Only call it the plugin's or Hyprland's with evidence: section `hostile`
first does the same thing to a Hyprland without the plugin, and takes a
death with the plugin loaded for Hyprland's own only if that one died too
and no frame of the plugin's is on the stack. Start Hyprland again
afterwards (`start_hypr()`); a death nobody asked `death()` about is
found by `run()` after the section and counted as a crash.

None of this is part of the plugin's build or the shell's package.
