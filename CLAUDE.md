<!-- CLAUDE.md -->
# criticality-shell: where things are

A Quickshell/QML desktop shell for Hyprland, drawn as a reactor control
room, with a C++ QML plugin (`import Criticality`). About 300 QML files.
This page is the short map: read it, then go to the one page under
`docs/dev/` your task needs. Do not explore the tree to learn its layout.

## Find a file without searching

- `docs/map.md` has one line per source file (a C++ class is one line,
  under its header; nothing from `assets/` or `docs/`), made from the
  file's own header comment, and the file each IPC target is handled in.
  `grep -i <word> docs/map.md` before any wider search. Panels carry plant
  names (FUEL HANDLING is the file manager, SPENT FUEL POOL storage,
  EFFLUENT MONITOR the network monitor): grep for the plant name, then
  for the file or directory name (`netmon`) if the plain one finds nothing.
- `docs/manual.md` is the user manual (about 5,000 lines); a feature is a
  `##` or `###` section: `grep -n '^##' docs/manual.md`, then read it.
- `docs/crit-shell.txt` lists every IPC call; `docs/config.md` every setting.
- Many QML files are over 1,000 lines (`services/Assistant`,
  `ContentWindow`, `EditorPane`, `Config`, `FilePane`,
  `Launcher`, `ShiftLogPane`, `FuelMapWindow`, `Schema` and more): grep for
  the symbol and read round it, not the whole file.

## Layout

| Path | What is there |
|---|---|
| `shell.qml` | The shell's root: the frame per screen, lazy loaders, one loader per app window (not the only root: `apps/`, and `hypr/standins/shell.qml`) |
| `config/` | `Config` (shell.json, live), `Tokens` (sizes, type, motion), `Assets` |
| `services/` | Singletons: state, system access, IPC handlers. Nothing drawn |
| `components/` | Shared drawn parts: `Txt`, plates, keys, `Drive`, `Coast` |
| `modules/<x>/` | What is on screen: a panel, a window or a part of the frame each |
| `modules/drawers/` | The frame window (`ContentWindow`): the bar and every plate live in it |
| `modules/settings/` | The settings window, and the `Set*` form controls every app window uses |
| `modules/rig/` | The test rig's probe |
| `plugin/src/` | C++ types: what QML should not compute |
| `helper/` | `crit-gpu-sampler.c`, a small privileged program the shell runs |
| `hypr/` | The Lua the user's Hyprland config requires; the restart (`restart.sh`) with the stand-ins that hold the windows' places over it (`standins/`, a Quickshell of its own); its tests on a real Hyprland in a VM (`tests/`) |
| `hyprland-plugin/` | The compositor plugin |
| `nix/`, `packaging/` | The package (`nix/local.nix` is what is built), modules, Arch |
| `tools/` | Generators, the three `check-*.py`, the rig (`tools/rig/`) |
| `apps/` | Roots of apps that run as processes of their own (links, and stand-ins for the core's services): the editor's (`editor.ownProcess`), and the grapher's for the rig |

Not where you would guess:

- Most panels' IPC targets and global shortcuts are in
  `services/ShellState.qml`, not in the panel's own file.
- An app window is an entry in `services/ShellApps.qml`; a plate of the
  frame is an entry in `services/ShellPlates.qml` and an item in
  `modules/drawers/ContentWindow.qml`. Plates are not windows.
- All bar popouts share one plate, `modules/popouts/Popouts.qml`.
- `Colours` is in `services/`. `Logger` is C++ (`import Criticality`).
- `crit-shell` is not a file: `nix/package.nix` writes it at install.
- Modules do not call each other: requests go through singletons. One
  imports another only to reuse a type (`qs.modules.settings` for the
  `Set*` controls, `modules/drawers` for every plate, a few parts more).

## Deeper notes: read the one you need

| Working on | Read |
|---|---|
| Adding anything (a setting, IPC call, sound, app, plate, bar entry, launcher command, check, C++ type, shortcut) | `docs/dev/recipes.md` |
| The frame, plates, registries, settings plumbing, bar and popouts | `docs/dev/skeleton.md` |
| Anything drawn: scaling, components, motion, scrolling, colours, sounds | `docs/dev/components.md` |
| C++, Hyprland, the Hyprland plugin, Nix, packaging, `crit-shell` | `docs/dev/native.md` |
| The plain look (`appearance.look`), or a panel that is `dressed` for it | `docs/dev/looks.md` |
| Running or writing checks, the generated pages, the docs | `docs/dev/rig.md` |
| Apps as processes of their own: moving one, the core's keeper of them, what they may load | `docs/dev/app-processes.md` |

The long form is in the manual: the `###` sections "Adding an app", "a
plate", "a setting", "a state file", "an IPC call" under "Previewing
without Hyprland" (`grep -n '^### Adding' docs/manual.md`).

## Rules of the house

- Line 1 of every new file is a comment with its repo-relative path. A QML
  file's `//` comment right over its root object says what it is: its first
  sentence becomes the file's line in `docs/map.md`.
  Give a type a name no other directory has: an imported type wins over
  the file beside it, and only `run static` says so.
- Every px goes through `Tokens.s(n)` (frame, bar, plates, some app
  windows) or `Tokens.t(n)` (form windows such as settings and files,
  which follow the text size): use the one the file you are in uses. Text
  sizes are `Tokens.font.*`. Text is `Txt`, never `Text`. Colours are
  `Colours.*` names, never hex.
- Every scrolling view has a `Coast { target: view }` child.
- Durations come from `Tokens.anim.*` (they carry
  `appearance.animationSpeed`); an effect that loops or flashes also tests
  `Tokens.anim.speed > 0`.
- A new animation gets a sound in the same change: anything that visibly
  travels, opens, closes, folds or swaps. Until it has one made for it, a
  placeholder: the bundled sound that suits what moves and how long it
  takes (a panel on rods: `servo`), as
  `Sounds.pick("<its own name>", "<that one>")`. Most have a file of the
  user's by the same name (`~/.dotfiles/assets/sounds/criticality/`): that
  is the one they hear, so choose by it, from
  `~/.dotfiles/assets/sounds/SOUNDS.md` where that is on the machine: what
  each of them is like (a click, a soft swish, a servo, a chime), how long
  and how loud, by family and keyword. Match the loudness of what the
  feature sits among: the files differ by 40 dB. Never one at random: with
  none that suits, say so. Silent: colour and lamp fades, hover, cursors,
  scrolling, meters, what never stops, and what another sound of the same
  action covers (`docs/dev/recipes.md`, 3).
- QML draws, C++ computes. Nothing ticks while unseen. The frame is one
  window that redraws whole: gate a `Behavior` on `visible`, and put what
  never stops in `Lift` or `AmbientWindow`.
- QML files are `qmlformat`-clean: keep them so (`qmlformat F | diff - F`;
  nothing checks this). A file that is not (one changed on a branch made
  before the one-time format pass) is edited by hand, not reformatted
  whole, until that branch is merged.
- Plain English in comments and docs, British spelling in names
  (`Colours`), no em dashes. Comments say why.
- Escape never closes or hides an app window.
- Every app window is magnified by a touchpad pinch, but never over a part
  that zooms by itself (a map, a graph, a page): that part takes the pinch
  with `OwnPinch`, never a bare `PinchHandler`, and the window leaves it
  alone there. A window that is all about such a part turns its own off
  (`pinchable: false`). `docs/dev/components.md`, "Window zoom".
- Apps are hover-to-focus, never click-to-focus, as Hyprland and tiling
  window managers are: the pointer coming into a part of an app window (a
  pane, a tree, a terminal, a section) gives it the keys, and its edge
  glows cyan. `HoverFocus` in the part, `FocusEdge` last in it
  (`docs/dev/components.md`, "Focus"). A new app window goes in one of
  the lists of `check_static.py` (`KEYS_BY_POINTER`, `ONE_PART`).
- What has text on it and comes out of a key or a panel slides out: the
  text travels with the edge that opens. Never a clip opening over text
  that stands still (`docs/dev/components.md`, "Motion").

## Every change

1. Made files are never edited by hand: `assets/shell.default.json`,
   `assets/ipc.json` and `docs/map.md` whole, the key tables of `docs/config.md` and the
   COMMANDS list of `docs/crit-shell.txt` (the rest of those two pages is
   yours). After the change, run the ones it touches with `--write`:
   - `tools/check-settings.py`: a setting (`config/Config.qml` and its
     field in `modules/settings/Schema.qml`) makes `docs/config.md` and
     `assets/shell.default.json`.
   - `tools/check-ipc.py`: an IPC function or its comment makes
     `docs/crit-shell.txt` and `assets/ipc.json` (the same list as data,
     for the cheatsheet's second page).
   - `tools/check-map.py`: a file added, removed or re-described, or an
     IPC target added, makes `docs/map.md`.
2. A feature updates `docs/manual.md` (its section) and the README's
   feature list in the same change.
3. Every change adds an entry at the top of `assets/NEWS.md`, in the same
   commit: the date, an id of its own, a heading, a sentence on what is
   different, and what the user can go and try, a `- ` line each, in
   plain English (the form is at the head of the file;
   `tools/rig/run check_news` holds it). The shell lists the entries
   since the last build on its handover plate after a rebuild, and they
   go onto the checklist from there. Only a change nobody could see or
   try (docs, checks, a refactor) goes without one.
4. Check, cheapest first:
   - `tools/rig/run static`: about 5 s, no rig. `check_static.py` only:
     the three scripts above, qmllint, type names, sound names.
   - `tools/rig/run --changed`: what the diff can break, plus every
     `@static` check of the other files (path comments, shortcuts,
     plates, schemes); `--changed --list` says what and how long. A
     shared file (`components/`, `config/`, `modules/drawers/`,
     `modules/bar/`, `ShellState`) means the whole suite.
   - `tools/rig/run --smoke`: about 20 s, a quick look at the whole shell.
   - `tools/rig/run <file or check>`: by name.
   - `tools/rig/run`: everything, rigs side by side (as many as the
     machine runs well on the charger, 2 on battery; the first line
     says how many). Before a merge. Rigs are limited machine-wide (rig
     slots): a run waits for one.
   - `tools/rig/run --on vengeance`: the same run on the desktop over ssh
     (16 rigs, about ten minutes), this tree as it stands with its
     uncommitted edits, the log followed and the failed checks' pictures
     brought back; `--attach` finds a run again. Needs `ssh-add` first
     (`docs/dev/rig.md`).
   - `tools/rig/run --cpu`: not in any of the above. What the shell's
     main thread costs in each state, against budgets; about ten
     minutes, with no other rig running. After a change to what ticks,
     animates or redraws (`docs/dev/rig.md`). Exit status 2 and a last
     line "NOT A PASS" mean states were not judged: not a green run.
5. A QML edit needs no build: the rig copies the working tree. A change
   under `plugin/`, `helper/`, `nix/` or `CMakeLists.txt` is rebuilt by the
   rig itself from the files on disk; a flake build (`nix build .`, a
   system rebuild) sees a new file only once it is `git add`ed. Both take
   only what the fileset in `nix/local.nix` names.
6. Add a rig check with a new feature (`docs/dev/rig.md`), and prove it
   fails without the change.

## Never, on a machine where the shell is running

The live shell and a rig's shell are the same program under the same user.

- Never stop, restart or reload anything by name (`pkill quickshell`,
  `pkill sway`). Stop a rig with `tools/rig/rig.py down DIR`.
- Never test with plain `crit-shell ipc` or `hyprctl`: they reach the live
  session. Use `rig.ipc` and `rig.ctl`, or `tools/rig/rig.py ipc DIR`.
- Never start a second Hyprland, load the Hyprland plugin into the live
  one, or set `CRITICALITY_RIG=1` in a real session.
- Never run the real `claude` or `codex` in a check:
  `tools/rig/fake_claude.py`, `tools/rig/fake_codex.py`.
- Never send a key to a locked rig: its passkey field goes to the real
  PAM and the real account. `rig.type` and `rig.key` refuse once a rig
  was locked through `rig.ipc`; do not lock one any other way.
- The rig has no real Hyprland, sound or system bus, and its lock screen
  can be locked but never unlocked. Say what a change leaves untested
  there instead of calling it verified.

## Keeping this page true

This page and `docs/dev/` hold only what is stable: structure, conventions,
traps. No line numbers, no counts. If you find a line here or there wrong,
fix it in the same change. If you had to search for something this page
should have told you, add a line.
