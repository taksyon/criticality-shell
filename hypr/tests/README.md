<!-- hypr/tests/README.md -->
# The restart, tried on a real Hyprland

`hypr/restart.sh` and its stand-ins (`hypr/standins/`) move windows about
inside the compositor, which the rig's fake Hyprland cannot show. This
suite runs them in a Hyprland inside a QEMU virtual machine, in the Nix
build sandbox. Nothing is started on your machine but `nix build`, and
nothing here talks to the Hyprland you are sitting in. It needs `/dev/kvm`.
What needs no Hyprland (when the script takes stand-ins, in what order, the
setting, two restarts at once) is in the rig:
`tools/rig/run 'restart_script*'`. A build there takes as many jobs and cores
as Nix is set to: `NIX_CONFIG` narrows it for a run.

```bash
hypr/tests/run.sh --flake ~/nixos --host myhost --sections tiled,several
```

`--flake` and `--host` name a NixOS configuration: the suite tests with its
Hyprland and Quickshell. It tests the working tree (files git tracks; `git
add` a new one), or HEAD with `--committed`. A section takes 15
seconds to three minutes, so give two or three to a run and start two runs side by side
rather than all of them in one (over 20 minutes). The results go to a new
directory that is printed at the end: `results-summary.txt` with a line a
check, the pictures that differed, and Hyprland's log. Exit status 1 is a
failed check, 2 a run that did not get to its end.

In the shell's place a small one is restarted (`shell.qml`): a bar, and app
windows as the section wants them. Terminals beside them are the neighbours
that must not move. While the script runs, `watch.py` takes every change of
every window's box, and a picture of the screen over and over. A check
fails if a window had more than one place, if a neighbour was ever told
another size, or if any picture is neither the first nor the last one (a
handful of px of blur aside).

| Section | What stands |
| --- | --- |
| `tiled` | one window among tiles, and that it is never away |
| `scram` | the same with the shell's Hyprland plugin loaded: no SCRAM close over a restart, and one on any other close |
| `several` | three that come back out of order, one by one |
| `float` | floating ones between other programs', one pinned: the order too |
| `full` | fullscreen, maximised, a floating one fullscreen |
| `under` | under another program's fullscreen or maximised window, with floating ones hidden there and over it; on another workspace; the shell's own fullscreen with a terminal over it |
| `many` | eight floating ones among twelve others, in sight and hidden: the order, and how long an event takes |
| `spaces` | other and special workspaces, a named one, a second monitor |
| `group` | in a group: in front, behind, in a locked one, in one that floats |
| `pseudo` | a pseudotiled window |
| `keys` | typing all through it reaches nobody else, or whom it was for |
| `close` | the same with `input.focus_on_close = 1`, the pointer over the window itself and over a terminal; and the stand-ins killed as the new window draws itself |
| `again` | a second restart while the first one's stand-ins are up |
| `reload` | a config reload at each stage |
| `fail` | no new shell, a window that does not come, the script or the stand-ins killed |
| `plain` | nothing to stand in for, turned off, animations off, two at once |
| `lock` | under a lock screen, and unlocked in the middle of it |
| `rule` | the shell has a rule of its own for the window (`Hypr.comeBackRule`) |
| `layouts` | master and scrolling, and scales 1 and 1.25 (all else is at 1.6) |
| `time` | how long it takes with and without (notes, no check) |
| `real` | by name only, as the ones below: the shell itself, built from the tree, with the assistant's window |
| `real_key` | the shell with five windows among terminals (tiles, a floating one between two others, one on another workspace), restarted by its key |
| `real_under` | the same windows, with a terminal fullscreen over them |
| `real_hook` | the same, as the Home Manager hook does it: a config reload, then the restart |
| `real_kill` | the same shell killed outright and started again: no stand-ins, and the windows are back |
| `real_kill_under` | killed with a terminal fullscreen over them: what that hid is hidden again |
| `real_close` | restarted with `input.focus_on_close = 1` while it is typed into, the pointer over a terminal and over the window itself |
| `real_again` | restarted twice, the second time as soon as the script is done |
| `real_unlock` | restarted under a lock screen that is unlocked while the stand-ins are up, and typed into from then on |
| `real_draft` | the assistant's window with half a message, typed up to the restart and on through it: it is all there, not sent, and typing goes on after it |
| `real_editor` | the same with an unsaved edit in the editor |
| `real_editor_apart` | and with the editor in a process of its own |

The `real` sections read a config with `criticality.lua`'s `setup()` in it.
Give each a run to itself: with two VMs side by side the new shell may need
more than the 10 seconds the old one's picture can be held, and the wallpaper
is then gone for a moment. They leave the pictures that differ, `NAME.film`
(how much of each window looked otherwise, by time) and `NAME.boxes`.

What it cannot say: how long it takes on a real GPU (the VM draws in
software, and is several times slower), what the plugin's window shapes
look like on a stand-in, what happens with `hyprland.conf` (a Hyprland that
still reads one has no `hyprctl eval`: the rig's check has that answer) and
anything about a screen's real vblank.
