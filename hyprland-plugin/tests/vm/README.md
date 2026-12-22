<!-- hyprland-plugin/tests/vm/README.md -->
# The shapes suite: crit_shape in a real Hyprland, inside a VM

The unit tests beside this directory (`../*.cpp`) cover what is plain
geometry. This suite covers the rest: the plugin loaded into Hyprland,
windows given shapes, and screenshots measured px by px.

It runs a compositor only inside a QEMU virtual machine, and that machine
only inside a Nix build (a NixOS test, `pkgs.testers.runNixOSTest`): in
the build sandbox, with no network and no access to your session. Nothing
is started on the host but `nix build`; your own Hyprland is never
touched, and the plugin is never loaded outside the VM.

## What it proves

About 395 checks, in sections (`--sections` takes a comma list):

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

At the end: Hyprland still alive, no coredump in the VM, and no error line
of the plugin's in Hyprland's log other than the ones the bad specs are
meant to give.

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

It takes about a quarter of an hour on two cores (the VM has 2 cores and
4 GB), after the first build of the VM's system. Run one at a time: two
VMs at once on one machine starve each other and the checks that look at
frames of an animation or wait for focus start to fail. A run Nix has
already made (same tree, same Hyprland, same sections) is not made again;
`--again` forces one.

## What it leaves

Everything lands in `--out DIR` (default: a new directory from `mktemp
-d`, named on the first line `run.sh` prints):

- `results-summary.txt`: the counts on its first line, then one line a
  check (`PASS`, `FAIL`, `NOTE` for something recorded but not judged,
  `NOT TESTED`), with what was measured. `results.json` has the same.
- `*.png`: every screenshot, whole screen, named by section and case.
  `crops/`: the windows cut out of them, and corners and edges zoomed x8
  (`*-x8.png`) for looking at single px. `show/`: the plain pictures.
  `selftest/`: the synthetic pictures of the self-test's faults.
- `run.log`: the whole build and test log; `logs.tgz`: Hyprland's own log
  and the clients' from inside the VM.

`run.sh` exits 0 when no check failed, 1 when one did or Hyprland crashed
in the VM, 2 when the suite did not run to its end (or could not start).

## The files

| | |
|---|---|
| `shapes-test.nix` | the NixOS test: the VM, the Hyprland config, the clients. Its arguments are described at its top; `strict = true` makes the build itself fail on a failed check, for use without `run.sh` |
| `shapes-test.py` | the test script: drives Hyprland through `hyprctl eval`, takes the screenshots, records the checks |
| `pix.py` | the pixel checks (borders, joins, shadows, true arcs), plain Python with Pillow and numpy |
| `pix_selftest.py` | those checks on synthetic pictures, also on their own without a VM: `python3 pix_selftest.py` |
| `run.sh` | runs it and gathers the results |

None of this is part of the plugin's build or the shell's package.
