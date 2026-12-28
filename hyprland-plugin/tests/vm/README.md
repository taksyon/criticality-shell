<!-- hyprland-plugin/tests/vm/README.md -->
# The plugins' suite: both in a real Hyprland, inside a VM

The unit tests beside this directory (`../*.cpp`) cover what needs no
Hyprland. This suite covers the rest: the shell's plugin and
[hyprshapes](https://github.com/taksyon/hyprshapes) loaded into one
Hyprland by `criticality.lua`, sent the Lua the shell sends, and
screenshots measured px by px. How hyprshapes draws every kind of shape is
its own suite's to prove; here is what the two and the shell do together.
[../README.md](../README.md) has where it stands among the other tests of
the plugin; [Adding a section](#adding-a-section) below, how a new feature
gets its own checks here.

It runs a compositor only inside a QEMU virtual machine, and that machine
only inside a Nix build (a NixOS test, `pkgs.testers.runNixOSTest`): in
the build sandbox, with no network and no access to your session. Nothing
is started on the host but `nix build`; your own Hyprland is never
touched, and no plugin is loaded outside the VM.

## What it proves

In sections (`--sections` takes a comma list):

| section | |
|---|---|
| `selftest` | the pixel checks themselves, on synthetic pictures: each passes a right picture and fails the fault it is there to find (`pix_selftest.py`) |
| `load` | `criticality.lua`'s `setup()` loads both plugins from the Home Manager note's two paths, each once; the config comes to rest; no config errors, no notifications; one `hyprctl reload` reads it once more and unloads nothing (`both.py`) |
| `shapes` | hyprshapes through the shell's own words (`both.py`): the rule of `shaped_rule`, and the very strings `services/Hypr.qml` sends (taken out of it by `shell_lua.py`): the options, a plate window's outline and tag set and taken back, the darkroom's rule with the pointer going through. What the shell's plugin makes of a shaped window: no SCRAM while it is drawn in its shape and one when it is a rectangle, no focus lost over an empty corner, and no blur over the empty part of one that fades out (`2.blur.closing-is-clear`; its control, with hyprshapes alone, is NOT TESTED where Hyprland draws no blur). Then either plugin unloaded and loaded without the other |
| `scram` | the SCRAM close is seamless (`scram.py`): over a flat background with a solid window behind half of the closing one (a green border, a blue offset shadow, rounding 20), a shot every 0.1 s through the burst, the collapse, the dot, the afterglow and after, each classed by its geometry. With the picture calm (intensity, static, split, shear 0) the burst is exactly the window as it was (its border, shadow, see-through corners and translucency), the collapse a band centred on the window with only the warm glow round it, then a dot, then the screen without the window, with no dark box, backdrop or border ring at any time; `col.backdrop` is magenta throughout (its alpha left at the default) and no px goes toward it, with the default look too, while a control with `backdrop_alpha` 0.92 must see it (`backdrop-on`, `col.backdrop` read back); a window at opacity 0.8 with blur on still bursts as it was, its blur under the copy (`close-blur`; NOT TESTED when Hyprland draws no blur, which so far it has not in this VM); the caption plate only in its rectangle and time. Through `hl.plugin.scram.close`, `hl.dsp.window.close`, `kill -9` and an app that exits (the last two may find the window's content already gone: the burst may then be the screen without it, or its border and shadow round nothing, folding as a frame; `.picture` NOTEs which); an app that does not close looks as before once the hold runs out. First a control (a NOTE): Hyprland's own close with the effect off, and what it leaves |
| `swap` | a session with the plugin from before hyprshapes, which had the shapes itself, while the files change under it (`swap.py`): the new shell's evals do nothing and say nothing, `criticality.lua` new before the note and the note before `criticality.lua`, then both new plugins in the old one's place. After every read of the config: at rest, no errors, no notifications, the plugins that should be in. `swapFrom` in `plugin-test.nix` is the commit the old files come from |

At the end: Hyprland still alive, no error line of the plugins' in the log
of any Hyprland the run started, and no coredump in the VM but the ones a
case provoked on purpose and accounted for.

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

The shell's plugin, `criticality.lua`, `services/Hypr.qml` and the suite's
own scripts are taken from the checkout this directory is in, as a clean copy made by
`builtins.fetchGit`: its tracked files as they stand in the working tree,
uncommitted changes to them included, and nothing else (no untracked or
ignored file, no build directory). So `git add` a new file before a run.
`--committed` takes the files of the HEAD commit instead. It has to be a
git checkout for that, a clone or a worktree: from a tarball or a copy
without `.git`, `run.sh` stops and says so. hyprshapes is the commit
`nix/hyprshapes.nix` pins. Section `swap` builds the old plugin out of the
checkout's history: in a shallow clone give `plugin-test.nix` `swapFrom =
""`, which leaves the section out.

It takes about 11 minutes on two cores, after the first build of the VM's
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
  `crops/`: the windows cut out of them, and a corner of each zoomed
  (`*-tl-x6.png`) for looking at single px.
  `selftest/`: the synthetic pictures of the self-test's faults.
- `run.log`: the whole build and test log; `logs.tgz`: from inside the
  VM, the log of every Hyprland started, the clients' logs, and Hyprland's
  crash report for each one that died (`logs/crash/`).

`run.sh` exits 0 when no check failed, 1 when one did or Hyprland crashed
in the VM, 2 when the suite did not run to its end (or could not start).

## The files

| | |
|---|---|
| `plugin-test.nix` | the NixOS test: the VM, the Hyprland configs, the clients, and the test script joined out of its parts. Its arguments are described at its top; `strict = true` makes the build itself fail on a failed check, for use without `run.sh` |
| `helpers.py` | the test script's first part: the helpers (drive Hyprland through `hyprctl eval`, take the screenshots, record the checks), the boot and section `selftest` |
| `both.py` | sections `load` and `shapes` |
| `scram.py`, `swap.py` | a section each |
| `shell_lua.py` | takes the Lua the shell sends for shaped windows out of `services/Hypr.qml`, so that the suite sends the same |
| `main.py` | the script's last part: the order of the sections, the checks at the end, the summary |
| `pix.py` | the pixel checks (a border on an outline and its joins, the SCRAM's frames), plain Python with Pillow and numpy |
| `pix_selftest.py` | those checks on synthetic pictures, also on their own without a VM: `python3 pix_selftest.py` |
| `run.sh` | runs it and gathers the results |

## Adding a section

A new feature of the plugin gets a section of its own, in a file of its
own, and none of the working checks is touched. `both.py` is one to copy
from.

1. `<name>.py` in this directory: first line `# hyprland-plugin/tests/vm/<name>.py`,
   then `def sec_<name>():`. `git add` it: the suite takes the checkout's
   tracked files and nothing else.
2. Its name in `scriptParts` in `plugin-test.nix`, before `main.py`, and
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
back (the rig's values are in `rigBase` in `plugin-test.nix`), Hyprland
running with `/etc/rig.lua`.

What a section has to work with, all in `helpers.py`:

| for | |
|---|---|
| recording | `rec(id, ok, detail)`: one check. `ok` is `True` or `False`, or `"NOTE"` for something measured and written down but not judged, or `"NOT TESTED"` with the reason for a check that could not be made (never leave one out). `id` starts with the section's number and a dot. `detail` says what was measured, with the numbers. `log(msg)` puts a line in the log. `tb()` in an `except` gives the traceback with each line as `file.py:line` |
| driving Hyprland | `lua(code)` runs Lua in it (`hyprctl eval`) and returns `ok` or the error; `cfg("{ ... }")` is `hl.config`, `dsp("hl.dsp...")` a dispatcher, `opt(name)` an option's value as `hyprctl -j getoption` gives it. `alice(cmd)` runs a shell command as the session's user, `machine.succeed(cmd)` and `machine.execute(cmd)` as root. Lua has no way to return a value through `eval`: a helper that needs one writes it to a file under `/tmp/q` and the script reads it (`shapeTestLua` in `plugin-test.nix`, `ST()` and `readq()` here) |
| windows | `spawn(cmd, cls, title=None)` starts a client and returns its window's address once it is mapped. `FOOT` is a terminal that draws nothing more, `wev(name)` a window that logs its input to `/tmp/<name>.log`. `place(addr, x, y, w, h)`, `focus(addr)` (and raise), `nudge(addr)` (a move there and back: the window drawn again), `clients()`, `client(addr)`, `box_of(addr)`, `active()`, `monitor()`, `set_scale(s)`, `close_all()` |
| the pointer | `cursor(x, y)` moves it, with a real motion event; `park()` puts it in the corner before a screenshot; `alice("ydotool click 0xC0")` clicks; `wev_count(name, pattern)` counts what a `wev` window got |
| pictures | `shot(name)` takes the whole screen, saves `<name>.png` and returns it (start `name` with the section's number); `crop(img, name, box, scale)` saves a window cut out of it and a corner zoomed. The measuring is `pix.py`'s: `check_outline` (a border on an outline), `count_classes` (px by border colour) and the SCRAM's own. The background is grey 128 and the border colours pure green and red so that a px says what it is |
| frames | `frames()`: frames put on the screen so far. `frames_in(sec)`: (frames, CPU ticks) of the next seconds. `wait_idle()`: wait until nothing is drawn any more, and how long that took. An idle desktop draws 0 frames a second, so anything that keeps redrawing shows |
| logs | `hlog_lines()` before and `hlog_since(n, pattern)` after: what Hyprland logged meanwhile. `plugin_errs(since)`: the plugins' own error lines. `coredumps()`: Hyprland's coredumps in the VM's journal. The journal itself: `machine.execute("journalctl -b --no-pager ...")` |
| Hyprland itself | `alive()`. `ensure_up(where)` after anything that might kill it: a death is recorded as a crash and a new one started. `stop_hypr()` and `start_hypr(config, loads)` to start it again with another config (`/etc/rig-swap.lua`: a `criticality.lua` that can be changed under it; another one goes into `plugin-test.nix` next to it) |
| the plugins and the config | `note(path, ...)` writes the Home Manager note; `plugins()`: what is loaded, and every load and unload in the log. `reload()` reads the config again and gives (at rest, its errors); `settled()` waits until it is no longer read. `config_errors()` has to come before any `lua()` after a read: an eval empties the list |

For hyprshapes there are `status()`, `get(sel)`, `setshape(sel, spec)` and
`clearshape(sel)`, its Lua API, and in `both.py` `send(key, addr, spec)`,
an eval of the shell's.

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

Only call it the plugin's or Hyprland's with evidence: do the same thing
to a Hyprland without the plugin first, and take a death with the plugin
loaded for Hyprland's own only if that one died too and no frame of the
plugin's is on the stack. Start Hyprland again
afterwards (`start_hypr()`); a death nobody asked `death()` about is
found by `run()` after the section and counted as a crash.

None of this is part of the plugin's build or the shell's package.
