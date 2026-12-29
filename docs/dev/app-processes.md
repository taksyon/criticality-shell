<!-- docs/dev/app-processes.md -->
# App processes

A big app of the shell can run as a Quickshell instance of its own beside
the core (the bar, the frame, the servers). The core starts it the first
time its window is opened, hides its window when you close it, and lets
it end after a long idle. This page is for whoever moves an app, or
changes the ground they stand on.

The text editor can run so, with `editor.ownProcess` on (off by default:
its entry of `services/ShellApps.qml` has a `process` only then). See [The
editor](#the-editor). The grapher has a root (`apps/grapher/`) as the rig's test app
(`tools/rig/checks/check_app_process.py`): the package leaves it out and
the shell's own grapher is in the core. Only the big windows are to move
(later the assistant's window); small tools stay in the core.

## The parts

| File | What it is |
|---|---|
| `apps/<name>/` | An app's root: `shell.qml`, links to the tree, and a `services/` folder of its own |
| `apps/common/` | Thin stand-ins for services that are the core's |
| `config/Role.qml` | `Role.app`, `Role.core`, `Role.name`: what this process is |
| `services/CoreLink.qml` | The app's end of its line to the core |
| `plugin/src/appline.h` | `AppLine`: the pipe from the core an app hears its first word by and ends by, and the core's wait for one left from a crash |
| `services/AppProcess.qml` | The core's keeper of one app; `services/AppProcesses.qml` has them all |
| `services/IpcQueue.qml` | Messages one at a time, in order, over Quickshell's IPC (both ends use it) |
| `ShellApp.process`, `ShellApp.hears` | The entry's app root, and what it does with the app's own words |

## Why a folder of links

Quickshell takes the root file's folder as the root of `qs`, and there is
no pragma to change that. So a root in `apps/` needs links either way, and
a root beside `shell.qml` needs none. The links win for one reason: a
service that is not linked does not exist in the app. `import qs.services`
compiles every singleton of that folder, whether it is used or not, and
`AppWindow` names `ShellApps`, whose entries name most of the rest. In
`apps/<name>/services/` are links to the services the app does use, and
for `ShellApps`, `Windows`, `WindowKeep`, `ShellJson`, `Toasts`, `FilePicker`, `Hypr` and
`Wallpapers` links to the small files of the same names in `apps/common/`.
`components/AppWindow.qml` is the same file in both, unchanged: it asks
`ShellApps` and `Windows` as ever, and the app's have one entry, itself.

So most of the core's IPC targets, shortcuts, servers and timers are not
muted in an app: they are not there. What is left in a service both load
is taken out by Quickshell's own preprocessor as the file is read:

    //@ if env("CRITICALITY_ROLE") !== "app"
    IpcHandler { ... }
    //@ endif

Use that for every `GlobalShortcut`, `IpcHandler`, server and watcher
(Hyprland refuses a client that asks for a shortcut already taken), and
`if (Role.core)` for a line of script. The root file sets the role by a
pragma, so it is known before any QML is read, and no child process
inherits it.

Measured on the rig (the grapher; headless sway, software rendering, a
busy laptop, 2026-12-25), from the spawn to the window, and the memory of
the app alone. "Muted" is every service linked and only silenced by role:

| | Window | CPU | RSS | PSS | Private |
|---|---|---|---|---|---|
| Every service, no role (before) | 0.38 to 0.42 s | 510 ms | 300 MB | 190 MB | 152 MB |
| Muted | 0.33 to 0.39 s | 470 ms | 293 MB | 177 MB | 145 MB |
| Lean (as it is) | 0.24 to 0.27 s | 370 ms | 279 MB | 163 MB | 131 MB |

A bare Quickshell root with one window takes 0.21 s and 122 MB PSS, so
little is left to take off. Hidden and shown again a window is up in 0.07
to 0.08 s (up to 0.5 s with other rigs running, when the first start takes
up to 1.2 s); the grapher in the core takes 0.10 to 0.14 s and 70 to 90 MB
PSS. `check_app_memory_and_start` prints these numbers on each run.

## A window opened, closed, and after

- The core's flag (`ShellApp.isOpen`) decides, as for every other app: its
  key, the rack, the launcher, the IPC and the come-back after a restart
  all set or read that flag and know nothing of processes.
  `AppProcess.follow()` makes the process agree with it. The app shows its
  window by `CoreLink.shown` and never decides by itself; a window shut by
  hand is hidden and told (`closed`).
- Each showing has a number (`turn`). A `closed` that crossed a new `show`
  on its way has the old number and is dropped.
- Hidden, the app stays loaded for `windows.keepAlive` minutes (60; 0 ends
  it at once, -1 never does), then ends itself: never while
  `CoreLink.unsaved`, nor while something runs in it (`CoreLink.busy`, a
  function the root may set, asked at the end and every ten seconds from
  then). `CoreLink.ending` is the moment to write what waits. One started
  after another in the same core is told so (`CoreLink.given.again`), and
  one whose window was open under the core before this one, and is put up
  again after a restart, by `CoreLink.given.back`: the editor then takes
  its session and its unsaved edits back unasked.
- `app-host stop NAME` refuses one with unsaved work; `app-host kill NAME`
  does not, and is for one that does not answer. Both are a SIGTERM.
- It dies with its window open: started again after 0.25 s, 0.5 s, 0.75 s.
  A fourth death within a minute leaves it shut, with a toast. Quickshell's
  own relaunch after a crash is off in it (`AppLine.begin` takes its
  handlers off), or there would be two. It dies hidden: nothing, until it is next opened.
- It never outlives the core (the next section). So the
  restart key, `crit-shell-restart` and a rebuild's restart bring the apps
  back on the new build with no code of their own: the core puts its open
  windows up again (`Windows.begin()`) and that starts them. The kill and
  restart keys and `hypr/restart.sh` also look for stray apps (shell IDs
  `criticality-<name>`, paths under `share/criticality-shell/apps/`), and
  wait for them to be gone.

## However the core goes

Two of an app on the same files is text lost, so an app must be gone
before the next core starts one. The plugin's `AppLine`
(`plugin/src/appline.h`) has the system's part of it:

- **The core dies** (stopped, killed, a crash it is not relaunched from):
  the app is its child, and `setpriv --pdeathsig TERM` sends it SIGTERM.
- **The core crashes and Quickshell relaunches it.** That is an exec in the
  same pid: no parent died, no death signal comes, and the app is still its
  child. But the app's stdin is a pipe whose other end the core holds, and
  that end closes on exec. (Quickshell does this only for a shell ten
  seconds old. Two faults that kept it from working now and then are mended
  by `plugin/src/crashinfo.h`; it nearly always works now, but a crash can
  still break what it needs, see native.md. A core that ends instead is the
  case above.)
- **The core quits** (`crit-shell kill`): its `Process` objects would kill
  what they started outright, so as its root object goes it tells its apps
  and waits for them (`AppLine.endAppsWith`).
- **The new core** looks for apps among its own children before it starts
  any (`AppLine.clear`, `AppProcesses.clear`), tells them to end as well (a
  core being dumped holds the pipe a while longer), and waits until they
  have.

SIGTERM and the end of the pipe are the same to an app: `CoreLink.ending`,
where the root writes what waits (the editor's session and its recovery
copies: `Procedures.settle`), then it quits, at which `LastCall` is made as
in the shell (native.md). One still there
after `AppLine.GraceMs` is ended by a thread of its own, whatever its main
thread is at. Only a SIGKILL of the app itself, or a crash, is sudden, and
then the recovery copies are at most two seconds old.

## The line between them

The core's first word to an app is a line of JSON on its stdin: its own
pid, the title, the size. An app is the core's (`CoreLink.supervised`) only
if that pid is its real parent's. It is not in the environment, as
whatever the app starts would have it too: Quickshell gives a program it
starts the environment it was itself started with, and a terminal gives
its shell the lot. So `crit-shell app editor` typed in the editor's own
terminal is as much a stranger as from any other.

After that each finds the other by pid (`crit-shell app <name> ipc --pid
<pid> call app say`, `crit-shell ipc --pid <pid> call app-host say`), not by
path, where a second one of the same path would hear it instead.
`CRITICALITY_COMMAND`, which the wrapper sets to itself, makes that the
`crit-shell` of the same build. The core answers a message of an app that
is not its own with why, and that app ends. The
argument is one word of percent-encoded JSON, as Quickshell reads a word
that starts with a bracket as a list. `ipc call` exits 0 even when the
other end refused, so anything it prints counts as a failure. A message
that can't be sent at all is given up like one that is not answered, so the
ones behind it still go.

| Said by the app | What the core does |
|---|---|
| `up` | Sends what was waiting |
| `closed {turn}` | Sets the flag |
| `sized {w, h}` | Hands it to the window's keeper (`services/WindowKeep.qml`) |
| `unsaved {on}` | Shows it in `app-host status` |
| `set {changes, along}` | `ShellJson.putAll`: only the core writes shell.json |
| `zoom {factor}`, `toast {...}`, `open {app}` | `Zoom.set`, `Toasts.show`, another app opened |
| `link {url, other}` | `Links.open`: only the core has the link window ([links.open](../config.md#links)) |
| `pick {ticket, what}`, `unpick {ticket}` | Its file picker, asked for the app or cancelled ([below](#a-file-picked)) |
| anything else | The entry's `hears(what, data)` |

| Said by the core | What the app does |
|---|---|
| `show {turn, w, h}`, `hide` | Its window, at the size kept for it |
| `picked {ticket, answer}` | The one who asked for a file is answered |
| anything else (`AppProcesses.find(name).tell(what, data)`) | `CoreLink.asked(what, data)`; it waits for the app to be up and does not start it: open its window for that |

A setting reaches the app as it reaches the core: `Config` follows
shell.json, and each process has its own copy of the settings in force
(`shell.in-force.<name>.json`).

The core counts an app's window as its own by process: `Hypr.ours(pid)`.
Ask that, never `Quickshell.processId`, when a window may be an app's.

A message is 131,000 letters at most, with every `/` escaped as three:
`IpcQueue.send` refuses a longer one, and whoever sends a list of paths
looks first (`Procedures.fits`). Past 12,000 it goes in pieces, a call each,
and the other end's queue puts it together (`IpcQueue.joined`): Quickshell
0.3.2 loses a call whose bytes are not all there at its first look at the
socket, which happens to a long one now and then and past some 100,000
letters every time.

### A file picked

`FilePicker.ask()` in an app is the core's in every way its caller can see
(`apps/common/FilePicker.qml`): the core's own picker comes up, so there is
one memory of folders and one look, and the app loads none of the file
manager for it. The app keeps who asked, a ticket each, and
`services/AppProcess.qml` the picker's request for that ticket. Whoever asks
is answered once whatever ends first:

- The app ends or dies: the core cancels its pickers, and their windows go.
- The core ends or dies: the app ends with it, and everyone still asking is
  told it is cancelled as it does (`CoreLink.ending`).
- The core does not take the question (`CoreLink.refused`): cancelled.
- The app does not take the answer (its main thread is held): it is sent
  again until it does or is gone.

An app that asks for files counts an open picker as busy (`CoreLink.busy`),
or it could end by itself, hidden, while you are picking. It links
`FilePicker.qml` from `apps/common/` and `FilePick.qml` from `services/`.

By hand: `crit-shell ipc call app-host status`, `... app-host stop NAME`,
`crit-shell app NAME log`. `crit-shell app NAME` alone runs an app with no
core to tell: its window shut ends it. (Not the editor: it refuses.)

## Moving an app

1. `apps/<name>/shell.qml`, after the grapher's: the pragmas (its `ShellId`
   is `criticality-<name>`; the name is the app's key), `CoreLink.begin()`,
   `AppFonts {}` and the window with `visible: CoreLink.shown`. Bind
   `CoreLink.unsaved` if it can have unsaved work.
2. The links `config components modules assets tools`, and in `services/` a
   link for each service the app names, to `../../../services/X.qml` or to
   `../../common/X.qml`. `check_app_has_every_service_it_names` follows the
   imports from the root and names each one missing, and
   `check_app_has_every_member_it_names` what a stand-in has not got or an
   `//@ if` leaves to the core.
3. Read each service you link for what is the core's: shortcuts, IPC
   targets, state files (one writer to a file), child processes, timers.
   `check_app_reads_no_shortcut_or_server` finds the first kind; the others
   need reading. A service the core still asks (`Procedures` opening a
   file) keeps its targets and shortcuts in the core and passes the request
   on with `tell`; the app takes it in `CoreLink.asked`.
4. `process: "<name>"` in its entry in `services/ShellApps.qml`: the core
   makes no window for it from then on.
5. The package ships `apps/` whole but for the grapher (`CMakeLists.txt`).

What an app does not have: other apps (`ShellApps.all` is itself: send
`CoreLink.tell("open", { app: key })`), a toast's `action` coming back, a
window shape (`Hypr.setPlateShape` does nothing there), and lines in
`shell.log` (it has its own, `crit-shell app NAME log`). A window hidden
keeps all its QML: what ticks must stop by `visible`, as in the core.

## The editor

`editor.ownProcess` is read once, as the core starts (`Procedures.apart`),
and never followed: the editor's files (`procedures.json`, the recovery
copies in `procedures/`, `editortrust.json`) have one writer, and in a
running shell that is either the core or the process, never one after the
other. For the same reason `crit-shell app editor` by hand refuses to run.

`services/Procedures.qml` is loaded by both:

- In the app it is all it ever was but for the ways in: the pane, the
  session, the language servers, the seat (one, the window's).
- In the core with `apart` it makes no pane (`shell.qml`'s depot is not
  loaded) and keeps the ways in: the IPC target, the shortcuts, `show()`,
  `open()`, `reveal()`. `open()` sends the path on. Nobody who opens a file
  knows of any of this.

**One owner of the buffers.** In the core the window, the bench and the
assistant's window share one pane by handing it from seat to seat. A pane
can't cross to another process, and a second one on the same files would be
two texts, two undo histories and two writers of one recovery copy. So
with `apart` there are no other seats: `bench()`, the editor's keys and the
shortcut open the window (as the bench always has with the assistant off).

| Said by the editor | What for |
|---|---|
| `ready` | The core sends what it holds for it: the clipboard |
| `files {files, unsaved}` | `editor unsaved`, and which renames to pass on |
| `git {path}` | A repository shown in the git console, where a held one is trusted |
| `clip {paths, cut}` | The clipboard of files (`Files.clip`) is one: each end tells the other |

| Said by the core | |
|---|---|
| `open {path, line, column}` | A file or a folder to open |
| `moved {from, to}` | A file open there renamed or moved in Fuel handling |
| `clip` | As above |

`GitTrust.qml` is loaded by both, for the git tab, and only the core writes
`gittrust.json`: a held repository is trusted in the git console, and the
editor follows the file. `Files.qml` is loaded by both too, for the tree's jobs; its view file and
its IPC target are cut from the app. Those jobs are the app's own, and
Fuel handling knows nothing of them: a name that is taken is asked about in
the editor's window (`ClashPrompt` in `EditorPane`), and `JobStrip` under
the tree cancels and undoes them. `Plant` samples only while the window
is on show, and `apps/common/Pulse.qml` stands in for the ambient tick (the
core's asks UPower and the idle watch).

Closed, the window is hidden and its seat lets go of the pane, as when the
window goes in the core. After an end by itself or a crash the session comes
back even with `editor.restore` off (`EditorDepot.resumes`), as in the core
it would never have gone; the undo history, Vim's registers and the vty's
shell do not. Text copied from it goes with the process too, but for what
the clipboard history has.

Measured on the rig as the grapher was, on a file of 300 lines
(`check_editor_memory_and_start`):

| | Window, first | Again | Memory |
|---|---|---|---|
| In the core | 0.15 to 0.25 s | 0.12 to 0.36 s | the core grows by 76 to 104 MB PSS |
| Own process | 0.41 to 0.46 s | 0.07 to 0.11 s | 178 to 185 MB PSS (320 MB RSS) of its own |

So it costs about 80 to 100 MB more while it is loaded, and nothing once it has
ended.

## What the rig cannot say

- It has no real Hyprland. Which process has a window is tried with a fake
  window of the app's pid; the float and tile rules go by class
  (`org.quickshell`, the same for an app) and are not tried, nor is that
  the app asks for no shortcut held against a compositor that has them:
  only that its source has none.
- The kill and restart keys and `hypr/restart.sh` run against stand-ins
  for `crit-shell` and `pgrep`.
- Its times are of software rendering on a machine with other work.
