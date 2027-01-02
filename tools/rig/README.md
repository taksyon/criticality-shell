<!-- tools/rig/README.md -->
# The test rig

The shell from this working tree, on a private desktop, driven by scripts.
A rig is a scratch directory with a headless sway, a private D-Bus, the
fake Hyprland (`tools/fake-hyprland.py`) and the shell. Checks open
panels over IPC, type and click, and assert on the shell's real state
through a probe, on the fake Hyprland's dispatch log, on sway's windows
and on screenshots.

## Running

```bash
tools/rig/run                 # every check
tools/rig/run load            # the checks of checks/check_load.py
tools/rig/run 'rig.key*'      # by name, with globs
tools/rig/run --list          # name them and do nothing
tools/rig/run --keep load     # leave a failed check's scratch dir
tools/rig/run -j 3            # three rigs side by side (default: half the processors on the charger, 8 at most; 2 on battery)
tools/rig/run --smoke         # a quick look at the whole shell, about 20 s
tools/rig/run --changed       # only the checks the change can break
tools/rig/run --changed --list  # what that would run, and why
tools/rig/run --cpu           # the CPU checks, alone (see "CPU per state")
tools/rig/run --on vengeance  # on another machine over ssh: this tree as it stands (see below)
```

One line a check, with its name and its time:

| | |
| --- | --- |
| `PASS` | it passed |
| `FAIL` | it failed |
| `SKIP` | it could not run here (a program is missing) |
| `XFAIL` | it met a known bug of the shell, exactly as written down in the check |
| `XPASS` | it is marked as meeting a known bug, and passed: the bug is gone, take the mark out |

A failed check leaves a screenshot and a log (the error, the shell's error
lines since the check began, the end of its output, the last dispatches)
in a results directory that is printed at the end. The screenshot is taken
as the check fails (when a wait times out or an `assert` in the check
file fails), before the check's own cleanup puts the desktop back; when
there is no such moment it is taken after the check. The exit status is 0
when no check failed (`XFAIL` and `XPASS` do not fail a run), 1 when one
did, 2 when no check matched, the tools could not be had, or a `--cpu`
run could not judge every state it had (another rig was up, the machine
was busy, nothing is recorded for it), and 130 when the run was
interrupted.

`--on HOST` runs it on another machine (`tools/rig/remote.py`): the tree
as it stands, uncommitted edits and new files included, is pushed over ssh
into a repository in the host's rig cache (nothing goes to GitHub, and no
branch, index or file here changes), and the run is started there as a
user unit under a sleep inhibitor, in a directory of its own, with the
host's number of rigs (`--rigs N`; 16 on vengeance). Its log is followed
as it is written; at the end the summary, the exit status, and the failed
checks' pictures and logs in a directory here that is named. Ctrl-C, or a
laptop that sleeps, leaves the run going: `--on HOST --attach` follows it
again, `--stop` stops it, `--runs` lists the runs kept there. It needs a
key in the ssh agent (`ssh-add`), and git and nix on the host.

Environment variables: `RIG_PKG`, `RIG_NIXPKGS` and `RIG_CACHE` (below)
choose the package; `RIG_KEEP_SHOTS=1` keeps the pictures the layout
checks take of every variant (about 30, in `shots/` of the results
directory); `RIG_NETWORK=1` runs the shell with the network open (see the
safety model).

With `-j N` the runner starts a child runner for each rig (each group of
checks that share one) and runs N of them at a time, the groups that took
longest last time first, so that a long group does not start last and
run on alone at the end. The lines of different groups then come mixed.
Without `-j` the runner picks it: on the charger half the processors,
a rig for every 2 GB of memory, 12 at the most (past that, timing
checks begin to fail for the load); on battery 2 (some chargers drop
out under a heavy run). Each runner that brings rigs up holds a rig slot
while it runs (a lock file in `~/.cache/criticality-rig/slots`,
`$RIG_SLOTS_DIR`), `$RIG_SLOTS` of them on the machine (default: the
same number), so runs in several trees at once can't bring up more rigs
than the machine runs well: with none free a run says so and waits (a
`-j` above the slots runs only as many side by side). A
file whose checks start runners of their own (`STARTS_RIGS = True`,
check_runner.py) holds one too, and gives those runners a slot dir of
their own. How long each check took is kept in
`~/.cache/criticality-rig/times.json` (a check not in it counts as 5
seconds), and when it last ran in `seen.json`: a check not run in any
tree for 30 days is forgotten. `--cpu` refuses `-j` above 1, waits for
every other run on the machine to end (it holds the slot dir's
`machine.lock` alone; every other runner holds it shared), and does not
start while another rig is up: its checks measure, and a second rig at
work makes their numbers meaningless.

### Only what a change can break

`--changed [BASE]` runs the checks that the files changed against BASE
can break: the files that differ between the merge-base of HEAD and BASE
(`origin/main` by default) and the work tree, staged or not, and the
untracked ones. Use it while you work; run the whole suite before a
merge. Before it runs anything it prints each file, what kind of file it
is and which check files it pulled in, and about how long the choice
takes; `--changed --list` stops there and names each check with the
reason it was picked.

`tools/rig/changed.py` makes the choice. Its table, `RULES`, says what
each path is:

| kind | what | it runs |
| --- | --- | --- |
| full | something shared: `shell.qml`, `components/`, `config/`, the frame (`modules/drawers`), the bar, the background, the probe, the singletons most parts read (`ShellState`, `ShellApps`, `Windows`, `Colours`, ...; and any singleton ten module folders use), what anything can feed (the notifications, the shell's log), the default scheme, `shell.default.json`, the plugin, `nix/`, the flake, the fake Hyprland, the rig itself; and a file no rule knows | the whole suite, and it says which file made it so |
| own | a check file | all its checks, and the checks that share a rig with them |
| named | docs, packaging, the Hyprland plugin and config, the generators, the sounds, a check's helper | the checks whose text names the file |
| area | a file of the shell in `modules/`, `services/`, `assets/` or `hypr/` | see below |

For a file of the shell it takes the file, then every QML file that uses
it, as far up as the uses go: a type used where it can be seen, a
singleton, a file named in a string (`"Maths.js"`,
`"qs.modules.files.FilesWindow"`, a picture's name). The climb stops at a
shared file, which holds the part but adds nothing of its own; a picture
or a script that a shared file uses gives the whole suite, and so does a
file that meets a shared file on the way up when no rig check has any of
its words (a singleton read only by the bar and the background, until a
check names it). A picture or a script nothing in the shell names gives the
whole suite unless a check names the file itself. Each file
reached gives the words that part is known by: its type, its folder
(`modules/planner` gives `planner`), its IPC targets, and the key, IPC
target, command and title of its app in `services/ShellApps.qml` (with
`ShellApps`, for the checks that go through every app). The changed file
itself also gives its titles and objectNames (as whole strings), the
properties, functions and signals it declares whose names have two
parts or more (`panelFaceFixed`, not `shown`) and the singletons of its
own it reads. A check is picked when its text has one
of those words: its source, the helpers and constants of its file it
uses, the values a generated check was made with and its rig's options.
Words are compared by their lower-case parts, so `plant-room`,
`plantRoom` and `Plant room` are the same.

Never picked: the CPU checks of `check_cpu.py`. They are in no run but
`tools/rig/run --cpu`; a change to that file or to its baseline picks
only its static check.

Always run: the static checks, and for any change to the shell the
checks in `ALWAYS` (`check_load.py`, and that the shell writes nothing
outside the scratch dir). With any check picked come the checks of its
rig that read the rig's whole log or start its shell again
(`check_desktop.check_quiet_log`, `check_rig.check_restart`, ...): they
meet what every check before them on that rig did.

What it cannot see: checks share a rig, so a change that makes one check
leave something behind can fail a later one that the choice does not
hold; and an error line from a timer of the changed part lands on
whatever check runs then. The whole suite before a merge catches both.

A check is found by what it names. Name the part you drive as the shell
does (its IPC target, its singleton, its window's title), and a change
to that part picks the check. `checks/check_changed.py` holds a few paths
to the checks they must pick; add one when a new part should.

What it needs:

- `nix`, for the shell's package: the wrapper and the C++ plugin come from
  `nix/local.nix` of this tree, built once and kept in
  `~/.cache/criticality-rig` (`$RIG_CACHE`) until something under
  `plugin/`, `helper/`, `nix/` or `CMakeLists.txt` changes. The QML is
  always the working tree's, so a QML edit needs no build. Only the
  checks of the compiled QML (`own_qml` below) run the package's own, and
  have one built whose QML is the tree's when it is not (under a minute).
  `RIG_PKG=/nix/store/...-criticality-shell-...` uses a package you built.
- sway, grim, wtype, dbus-daemon and dbus-send, and for some checks
  qmllint and wl-copy. When one of the first five is not on PATH
  the runner builds `nix/rig.nix` and starts itself again with those in
  front. A run of static checks alone (`tools/rig/run static`) asks for
  none of them.
- The runner's two builds (the package and `nix/rig.nix`) take their
  packages from the `nixpkgs` of the flake registry, which NixOS pins to
  the system's own, so nothing big is downloaded. That means the rig
  tests against your system's nixpkgs, not the one `flake.lock` pins, and
  the Quickshell and Qt it runs can differ from machine to machine. On a
  machine whose registry does not pin `nixpkgs` (not NixOS) the default
  follows the global registry: it is not pinned and is fetched. Set
  `RIG_NIXPKGS` there, or to test against the pinned set. It is a Nix
  expression:
  `RIG_NIXPKGS='(builtins.getFlake "path:/abs/path/to/checkout").inputs.nixpkgs.legacyPackages.${builtins.currentSystem}'`.
- `nix develop .#rig` gives a shell that has the tools, from the nixpkgs
  in `flake.lock`. Where that is not the system's, add
  `--override-input nixpkgs flake:nixpkgs --no-write-lock-file` to save
  the download.

By hand, without the runner: `tools/rig/rig.py up` starts a rig and
prints its scratch dir; `rig.py ipc DIR bar open clock`, `rig.py probe DIR
Config.bar.side`, `rig.py shot DIR name`, `rig.py ctl DIR workspace 3`,
`rig.py errors DIR` and `rig.py restart DIR` drive it; Ctrl-C stops it.
`rig.py down DIR` stops a rig and removes its scratch dir, and `rig.py
reap` does that for every rig whose runner is gone.

## CPU per state

```bash
tools/rig/run --cpu                   # every state: about ten minutes
tools/rig/run --cpu 'cpu.window_*'    # some of them, by name
tools/rig/run --cpu --list
python3 tools/rig/checks/check_cpu.py history [--work|--wake|--avg] [STATE...]
python3 tools/rig/checks/check_cpu.py record
python3 tools/rig/checks/check_cpu.py forget RUN
```

`checks/check_cpu.py` measures what the shell costs while it sits in one
state, a check a state (`check_cpu.check_<state>`): the desktop idle, the
bar hidden, the dashboard down on each page, a bar panel that is still
(the clock) and one that moves (the core), the launcher, the fuel map,
the apparatus rack, each app window open and idle, a window resized ten
times a second, the assistant writing a long reply (the fake claude's
`stream`), the screens off (and off with the dashboard left down), the
desktop idle again after all of that, the session locked, and locked with
the screens off. It makes repeatable what was once measured by hand.

The first state, `idle`, is the desktop of a shell just started. Before
any other, every plate, panel and window is opened and closed once: what
the shell loads the first time something opens stays loaded and goes on
costing (the idle desktop does about a third more work after than
before; `idle` against `idle_after` shows it), and a state's numbers
must not depend on which states a run names or which came before.

**Alone.** A second rig, or a suite under `-j`, makes the numbers
meaningless, so these checks are in no run but `--cpu`: the file's `RIG`
says `"alone": True`, which keeps them out of the plain run, `--changed`,
every `-j` worker and `tools/rig/changed.py`. `--cpu` holds nothing else,
refuses `-j` above 1 and `--changed`, and starts one rig at a time. It
does not start at all while any other rig is up on the machine (another
tree's run, a `rig.py up`): one line, exit status 2. A rig that comes up
later is looked for before and after every state, and a state measured
beside one is skipped and not kept. Only the file's static checks (the
baseline holds together, and the judging itself on made-up numbers) run
with the others.

**What is measured.** Each thread's time on a CPU is read from
`/proc/PID/task/TID/schedstat` (nanoseconds; `stat`'s clock ticks where
there is no schedstat) at both ends of a window of two seconds. A state
gets five windows after a pause to settle, and the median of each number
counts: with five, one burst that falls across the edge of two windows
does not move it. Nothing is asked of the shell inside a window: one
probe costs its main thread over a millisecond. Windows are two seconds
because much of the shell's idle work has a period of one or two: with
one-second windows the medians of the same state were two to three times
further apart.

| | |
| --- | --- |
| GUI % | the shell's main thread (the task whose id is the process's), in per cent of one CPU. QML, JavaScript, timers and bindings run here, as on a real machine. The number with a budget |
| work | what that thread did, in millions of instructions a second, user space only (`perf_event_open`, which the kernel allows of one's own processes while `kernel.perf_event_paranoid` is 2 or less). The number that says a state got worse |
| avg | the same work averaged over all the windows of the state, with the heaviest window beside it. What a median hides |
| wake/s | how often that thread woke (its voluntary context switches): a timer or an animation left running shows here first |
| shell | every thread of the shell, in per cent of one CPU. In a rig this is mostly drawing in software (llvmpipe, a thread a CPU), which a real machine gives to its GPU: it says that something draws, not what it costs |
| sway | the rig's compositor, which composites in software too |
| rest | what the rest of the machine took meanwhile, in per cent of one CPU |

A median is the typical two seconds, and it leaves out whatever comes
less often than every other window, however heavy: a main thread that
stalls for a third of a second every ten read as idle. So the average
over all the windows is judged as well, with a wide tolerance of its own
(`tolerance.avg`), since one burst is in it whole. Today's shell has
such bursts too (the processes window reads the machine again every few
seconds and does more than twice its usual work in that window; the idle
desktop has a heavier window about once a minute), and the record holds
them. What stays hidden is a burst that adds less than that tolerance to
the average.

Why instructions as well as time: the governor decides how long the same
work takes. On one laptop the idle desktop did 3.8 million instructions
a second in every run, on battery and on mains, and took between 1.2%
and 1.6% of a CPU on battery (powersave) and 0.6% on mains
(performance); with other programs busy the clock speeds up and the time
drops by a third. The count is the same at any clock frequency and on
either kind of core, and from run to run on one power source it stayed
within about a tenth for all but the states whose work comes in bursts
(the performance page, the assistant writing). Where the counter cannot
be had the checks go by time alone, with its wide tolerance. A state
that animates by the frame (a dashboard page) does somewhat more work
where the rig draws faster, so on mains: one more reason each power
source has its own record.

**States that are driven.** Two states are not the shell at rest.
`window_resized` has a thread that resizes the settings window ten times
a second over sway's socket, from before the pause to the last window;
it counts the resizes sway took, and the state fails if the thread
stopped or fell behind, since what was measured would then be an idle
window. `assistant_streaming` is not a steady state at all: each piece
of a reply costs more the longer the reply already is, so its cost
depends on where in the reply it is read. It is read at fixed points:
one window four seconds into the reply, then the judged windows from
twenty seconds in, by when the fake claude has sent 500 pieces (some
15,000 characters). The budget is for those late windows. How many
times the work of the early window they are is the state's `growth`,
with a budget of its own in the baseline; 1 would be a reply whose
pieces all cost the same. The scene also checks that the reply was
still coming when the windows ended. `window_processes` lists the real
machine's processes, so its work follows how many there are: the count
is kept with each run and in the record, and a run on a machine with a
quarter more of them than when recorded is not failed on its work but
skipped.

**What fails.**

- A state that does more work than was recorded for it, in its typical
  window (`tolerance.work`) or on average over all of them
  (`tolerance.avg`), within its budget or not.
- A state over its GUI budget with no overrun recorded for it. A run may
  read a little over a budget the state sits right at
  (`tolerance.budget`, a fifth): that is a `PASS` that says "at its
  budget". Past that it fails.
- A state with an overrun recorded that is further over than
  `tolerance.gui` allows, counted from the worst of the runs it was
  recorded from ("most"), so that any run the record was made from
  would pass it.
- A state that should be still (idle, the bar hidden, the screens off,
  locked) or at rest (a still panel, the launcher, the fuel map, an app
  window open) whose GUI thread wakes more often than recorded
  (`tolerance.wake`). The dashboard pages, the core panel and the
  processes window animate or follow the machine's load, and are held by
  their work alone.
- The screens off and something draws: any render thread of the shell, or
  sway, above a twentieth of a per cent.
- A reply whose late windows cost more times the early one than recorded
  (`tolerance.growth`).
- A driven state whose driver did not keep going.
- In the second rig (below): a surface that commits more often than the
  state allows.

A state that fails is measured a second time, and fails only if it
fails again: the shell answers what happens on the machine (a drive, a
unit, a notification), and one such moment is not a state got worse.
Where all that failed is uneven work (the average over the windows, or
the typical window while the quietest one is as recorded) it has to
fail three times running: today's shell has a burst of its own every
few minutes, in whatever state it is in, about one state in a run meets
one, and now and then two fall in one measurement; a burst that belongs
to the state, every ten seconds or oftener, is in all three
measurements. The table
marks a state that was measured again with `*`, the run's last lines
count them, and the history keeps the mark: a state that leans on the
second measurement will flake one day, and this is where it shows
first.

**What is not judged, and exit status 2.** A state measured while the
rest of the machine took more than three CPUs in eight is never failed,
only skipped. So is one measured while another rig was up, after the
power source changed, or over its budget where nothing is recorded for
this machine and power source. A skip is not a pass: a `--cpu` run with
any state not judged ends with a line that says how many and why, and
with exit status 2 (1 if a check also failed), so `tools/rig/run --cpu
&& ...` does not go on after a run that measured nothing.

**The report.** Each state prints one short line as it is measured
(`GUI 0.62/1  work 3.8  wake 45`: the GUI thread's per cent over its
budget, its work, its wakeups); a failure prints the whole story. The
table at the end fits the terminal: in 80 columns it has the state, GUI
%, the budget, work, wakeups and the verdict, and a wider terminal (or
`RIG_CPU_WIDE=1`) adds the range of the windows, what was recorded, the
runs before, the average, and the shell, sway and the rest of the
machine. The lines under it list the known overruns, what came in
better than recorded, and what was measured twice.

**The baseline**, `checks/cpu_baseline.json`:

- `budgets`: per state, the most its GUI thread should take, in per cent
  of one CPU. The starting ones: 1 idle, 2 with a plate or a window open
  and at rest, 0 with the screens off or the session locked.
- `growth`: for the reply, how many times the work of its early window
  the late ones may be.
- `tolerance`: for `gui`, `work`, `avg`, `wake` and `growth`, how far
  over a recorded number a run may be: so many `points`, or `ratio` of
  the number, whichever is more. `budget` is the one that is not against
  a record: how far over its budget a state with no overrun recorded may
  read. `states` gives one state a ratio of its own, or `{"points",
  "ratio"}`.
- `recorded`: what one machine measured on one power source and governor
  (the key says all three), with the runs and commits it was made from
  (and `dirty`, `trees`, `accepted`, `without` where `record` was told
  to take what it otherwise refuses), and per state `gui` (the median of
  those runs), `most` (the highest of them), `work`, `work_avg`,
  `work_max`, `wake`, `shell`, `sway`, and `"overrun": true` where
  `most` is over the budget. A state recorded by itself (`--only`) has a
  `from` with its own runs.
- `commits`: per state of the second rig, the commits a second each
  surface is allowed (`allow`) and what a surface over that is known to
  make today (`known`).

Where today's shell does not meet a budget, the state is not left out and
its budget is not raised: `recorded` holds what it measured, marked
`"overrun"`, and the check says `XFAIL` as long as it is no worse than
that and `FAIL` when it is. So the `XFAIL` lines are exactly the
recorded overruns, and the list of what is still to do. A state that was
over its budget in any one of the runs it was recorded from is marked,
even with its median under: otherwise the next run like that one would
fail.

When an overrun gets better the run says so, since a mark nobody
tightens is worth little. A marked state that comes in under its budget
is a `PASS` that says "under its budget"; one quiet run does not make
that the truth, so it is `XPASS` only once the state has been under in
three runs of this tree in a row, made since it was recorded (the
history says; the runs a record was made from do not count, and a run
on a busy machine neither). Less work or fewer
wakeups than recorded, past the tolerance, and a state still over its
budget but a quarter under its record three runs in a row, are listed
under the table as "better than recorded". Either way the cure is to
record again.

**Changing a budget or a record.**

- Lowering a budget: edit `budgets`. The static check then names every
  recorded state whose `"overrun"` no longer fits, in every power source
  recorded (`record` rewrites only the one the machine is on): set or
  remove the mark by hand there, or record again.
- Never raise a budget to make an overrun go away.
- A fix that brought a state under, or made it cheaper: commit the fix,
  make three `--cpu` runs, then `check_cpu.py record`, on each power
  source you can (or `--profile` for one already in the history), and
  commit the baseline.
- A number that rose on purpose (a feature that costs something): the
  same, and `record` will refuse the states that got worse past their
  tolerance or are newly over a budget until they are named, `--accept
  STATE,STATE`. Say why in the commit. A state over its budget is then a
  marked overrun, not a new budget.

**Like with like.** Time depends on the machine and on mains or battery,
so `recorded` is kept per machine, power source and governor, and a run's
time is compared only with the entry for its own. Work, its average,
wakeups and growth are the same on any power source, so each is held to
what the machine recorded for its own power source where that record
has the number, and to another power source's where it has not (a
record made before a number was kept does not switch its rule off). On
a machine or power source with nothing recorded the budgets still hold,
but a state over its budget is not judged (a skip, and exit status 2),
whatever is recorded for another power source.

To record: commit what is to be measured, run `tools/rig/run --cpu`
three times on a machine doing nothing else, then `check_cpu.py record`.
It writes the median of the last three measurements of each state and
marks the overruns, and it is strict about where those come from, since
the history is shared by every worktree:

- only runs of this tree, made with no changes on top of its commit (the
  baseline itself does not count as a change), and all at one commit,
  that of the latest run; `--any-tree`, `--dirty` and `--mixed` lift
  each of those, and the entry then says so;
- no measurement whose verdict was `FAIL` (`--failed` takes them), and
  only those taken while the rest of the machine took under one CPU;
- it prints the runs it used and left out, and each state that moved
  against the record there was, old to new.

`--only STATE,STATE` records those states again and leaves the rest of
the record as it is: for a new state, or a fix to one, so that the other
states' numbers are not all taken afresh (each rise within the tolerance
would be baked in unseen). Such a state carries a `from` that says which
runs it is from. `--without STATE` leaves a state out, where what the
history holds of it was measured another way; it is then not judged on
that power source until it is recorded.

With fewer than three measurements of a state it refuses, unless
`--at-least 2` allows it. On a machine that is never that quiet (a live
session beside the rig), `--rest 150` takes what was measured with up to
a CPU and a half busy elsewhere, and the entry says so (`rest_under`).
`record` and `history` take `--profile "MACHINE, on POWER, GOVERNOR"`
for a power source other than the one the machine is on now. A state
measured after the machine was plugged in or unplugged mid-run is
skipped: the run is filed under what it began with.

**History.** Every state of every run is appended to
`cpu-history.jsonl` in the rig's cache (`~/.cache/criticality-rig`, or
`$RIG_CACHE`) as it is measured, with the machine, power source,
governor, platform profile, load, tree, commit and whether the tree had
changes. The wide table has a "before" column, the median of this
tree's runs before on the same machine and power source, and
`check_cpu.py history` prints the last runs of this tree a column each,
as many as the terminal is wide, so a slow creep shows though no run
fails (`--work`, `--wake`, `--avg` for the other numbers; `--any-tree`
for every tree's runs; `--list` names the runs). A run made to try
something, a timer put in by hand to see the check fail, is taken out
with `check_cpu.py forget RUN`.

**Commits by surface.** After the measuring rig a second one runs with
`WAYLAND_DEBUG=client`, which makes libwayland write every request to the
shell's output. `get_layer_surface` names each layer surface by its
namespace (`criticality-shell` is the frame, `criticality-ambient` the
small windows of what never stops, `criticality-core` the dashboard's
core), `set_title` each window, `get_lock_surface` the lock; the
`wl_surface.commit` lines are counted per surface over three seconds in
the states marked `commits=True`, once the shell's start is over: the
wallpaper and the edges' own surfaces, which draw once and then stay as
they are, have been quiet for three seconds (waited for no longer than
twenty). A state that fails is counted again, for ten seconds, and has to
fail twice: what happened once is let go, what comes back is not. The usual
reason for one commit of every surface at once is an animation that
started somewhere: Qt then draws every window of the process again. The
log costs the shell about a tenth more time with the dashboard down,
which is why it is a rig of its own and its CPU numbers are not used. Which surface commits, and none
against some in a still state, are the same on any machine; the rate of
a surface that animates is capped by the rig's 60 Hz and its software
drawing, so those are allowed loosely. Sway's IPC has no frame counters,
and a `frameSwapped` counter made through the probe reads nothing (it
reaches Quickshell's window proxy, not the QQuickWindow).

**What the rig changes.** `appearance.ambientFps` is held at 5, the rate
the default of 20 gives on a quiet machine. Left alone the ambient tick
follows the machine's load (`services/Pulse.qml`), which in a rig is the
rig's own software drawing and whatever else runs: the idle desktop then
woke 45 to 85 times a second from one run to the next. `plant.tempWarn` is
set out of reach: a busy laptop goes over its real limit for a moment now
and then, and the bar's core fading to its scram look and back is a burst
in whatever state is being measured. The lock is given
no fingerprint reader and no camera.

**What it cannot measure.**

- The GPU. The shell draws with llvmpipe in a rig and sway with pixman,
  so the render threads' and sway's numbers say only that something
  draws and how often. What a frame costs on real hardware is not here.
- A real Hyprland, and real DPMS: "screens off" is the shell's own flag
  (`Idle.screensOff`) and the rig's output switched off, which stops
  frame callbacks as DPMS does.
- Unlocking, and what follows it: a rig can be locked but not unlocked,
  so the locked states come last and the rig is thrown away.
- Mains against battery on a machine where only one was recorded.
- A reply of another length, or from the real `claude`: the reply is the
  fake one's, read at the two points named above.
- What a wide tolerance lets through: time alone is judged within three
  quarters of a recorded overrun (it is noise on battery), so a state
  that takes longer for the same instructions and wakeups, say blocked
  in a system call, passes.
- Sound, the network and the real system bus, as everywhere in the rig.

A new state is a `State(...)` in `STATES` with a context manager that
brings it about and puts the desktop back, and a budget in the baseline.
A new app window needs its key in `WINDOWS` and a budget
`window_<key>`. The static check `check_cpu_baseline_holds_together`
fails without either.

## Writing a check

A check file is `checks/check_<name>.py`. Every function in it named
`check_*` is a check; it takes the rig and fails by raising (an `assert`
is the usual way). They run in the order they are written.

```python
# tools/rig/checks/check_settings_window.py
"""The settings window opens on a section and closes."""

from rig import Skip

# options for Rig(); checks with the same options share one rig
RIG = {"size": (1600, 900), "config": {"bar": {"side": "top"}}}


def check_opens_on_a_section(rig):
    """`settings section bar` opens the window on that tab."""
    mark = rig.mark()
    rig.ipc("settings", "section", "bar")
    rig.wait_probe("ShellState.settingsOpen", True)
    win = rig.wait_for(lambda: [w for w in rig.windows() if w["title"] == "Shell settings"], 10, what="the window")[0]
    assert win["rect"][2] > 400, win
    rig.ipc("settings", "close")
    rig.wait_probe("ShellState.settingsOpen", False)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
```

`RIG` at the top of the file:

| key | default | meaning |
| --- | --- | --- |
| `size` | `(1800, 1125)` | the screen in logical pixels |
| `scale` | `1` | the output's scale; 2 is a HiDPI screen of the same logical size |
| `lua` | `True` | the fake Hyprland is a Lua-config one; `False` is the classic syntax |
| `config` | `{}` | `shell.json` overrides, laid over `assets/shell.default.json` |
| `probe` | `True` | `False` runs the shell without `CRITICALITY_RIG=1` |
| `renderer` | `"pixman"` | `"gles2"` when the shell's own screen capture must work |
| `alarms` | `False` | `True` leaves the annunciator's board reading the real machine (see below) |
| `files` | `{}` | files written under the scratch dir before the shell first starts: `{"data/applications/x.desktop": "..."}` |
| `env`, `sway_config` | | more environment for the shell, more lines for sway (see the safety model for what is refused) |
| `own_qml` | `False` | the rig's package holds the tree's QML as it is now, built again where it does not: for a check that runs the package's files, not the tree's |
| `group` | `""` | a name: the file gets a rig of its own, where its options alone would share one with other files |
| `fresh` | `False` | every check of the file gets a rig of its own |
| `timeout` | `120` | seconds a check may take |
| `split` | `1` | in a `-j` run, N rigs for the file's checks, each a run of them in order of about equal time: for a long file whose checks don't lean on the ones before them (check_windows 4, check_shiftlog 2) |
| `alone` | `False` | the file's checks measure: they are in no run but `tools/rig/run --cpu`, which starts one rig at a time (`check_cpu.py`) |

`RIG = None` is a file of static checks: no rig is started and its
functions take no argument (`checks/check_static.py`). No `RIG` at all is
the default rig. `raise Skip("why")` skips a check.

Checks with the same options (and the same `group`) share a rig and run
one after another on the same shell, so leave it as you found it: close
what you opened, put settings back. After a failed check the rest of the
group gets a new rig.

One check can differ from its file:

```python
from rig import on_rig, static, known_bug, KnownBug

@on_rig(lua=False)          # these options laid over the file's RIG:
def check_classic(rig):     # the runner starts a second rig for it
    ...

@static                     # no rig, in a file that has one
def check_the_docs():
    ...
```

### Known bugs of the shell

A check that runs into a bug of the shell stays in the suite as an
expected failure. Mark it, and raise `KnownBug` only where the bug shows
exactly as you know it, so that any other wrong outcome still fails:

```python
@known_bug("services/ShellJson.qml writes from a stale text")
def check_put_keeps_outside_edits(rig):
    ...
    if after == what_the_bug_writes:
        raise KnownBug("put wrote the file without the outside edit")
    assert after == expected
```

The runner says `XFAIL` with the reason. Once the bug is mended the check
passes and the runner says `XPASS`: take the mark out. For a bug that
shows only on some runs give `racy=True`; a pass is then a plain `PASS`.
Put the asserts that do not depend on the bug before the `raise`.

The CPU checks use the same words for a state that is over its budget
and no worse than was recorded (`XFAIL`), or under it in three runs in a
row (`XPASS`); their marks are not in the check but in
`checks/cpu_baseline.json` (see "CPU per state"). A check that decides
from more than its own run that its bug is gone, as those do, raises
`Gone("what to do about the mark")` and the runner says `XPASS`.

A check may return a line of text: the runner prints it after `PASS`
(`check_cpu.py` says what it measured). A check file may also have two
functions the runner calls once a run, when the file has checks in it:
`before_run(names)`, before anything is started, with the names of its
checks in the run (a line of text back refuses the run with exit status
2: `check_cpu.py` when another rig is up), and `after_run()` when the
run is over (`check_cpu.py` prints its table there; a number back is the
run's exit status where no check failed).

### What a check has

State and IPC:

- `rig.ipc(target, fn, *args)`: `crit-shell ipc call`; returns what it
  printed. Raises `RigError` for a missing target or function or wrong
  arguments. `rig.ipc_show()` is the shell's own listing, `{target:
  ["function open(name: string): void", ...]}`; `rig.ipc_functions()`
  gives the names alone.
- `rig.probe(expr)`: a JavaScript expression evaluated inside the shell,
  with `qs.services`, `qs.config`, `qs.modules.tools` (for `Instruments`),
  `Quickshell` and `Quickshell.Hyprland` imported; the value comes back
  through JSON. `rig.probe("Assistant.windowOpen")`,
  `rig.probe("[Config.bar.side, Config.bar.width]")`. It can also set a
  property or call a function. `ProbeError` when it throws.
- `rig.plates()`: which plates of the frame window are out, and which of
  the bar's panels: `{"dashboard": False, "launcher": True, ...,
  "popouts": True, "current": "clock"}`. `rig.wait_plate("clock")`,
  `rig.wait_plate("dashboard", False)` wait for one. In a probe
  expression `root.frame()` is the frame window itself and
  `root.panel("launcher")` one of its plates. `root.shutter.preview` is
  the screenshot preview (`modules/shutter/Preview.qml`), and
  `root.shutter.preview.desk` its retouching desk while its window is up
  (`checks/check_darkroom.py`).
- `rig.spot(key, value)`: where on the screen the first item on show
  whose property `key` is `value` has its middle,
  `rig.spot("text", "CLAUDE CODE")`, to click it. `top=` is a probe
  expression for the item to look under (default: the frame window).
  It looks through what a Flickable or a list holds too (their
  `contentItem`).
- `rig.wait_probe(expr, want=True, timeout=10)`: until the value equals
  `want` (or `want(value)` is true). `rig.wait_for(predicate, timeout=10,
  what="...")`: until `predicate()` is true; returns its value.
- `rig.log()`, `rig.mark()`, `rig.log_errors(since=0, allow=())`: the
  shell's output, a position in it, and its error lines (QML load errors,
  "is not a type", "Property value set multiple times", TypeError,
  ReferenceError and the like; `ERROR_PATTERNS` and `ERROR_ALLOW` in
  rig.py). `rig.log_file()` is the shell's own log file.
- `rig.read_config()`, `rig.write_config(overrides, replace=False)`: the
  scratch `shell.json`. `rig.read_state(name)`, `rig.write_state(name,
  data)`, `rig.state_path(name)`: the shell's state files.
- `root.stateFile(name, options)` in a probe: a `services/StateFile.qml`
  of the check's own on `name` in the state dir, made the first time it
  is asked for, with `options` (`delay`, `follow`, `json`, `shape`,
  `indent`, `newline`) set as it is made; what it hands over is kept in
  its `seen` (`[{value, outside, at}]`). Its `canChange()`, `refusal` and
  `broken` show the refuse rule: while the file can't be read changes
  are refused and nothing is written. `root.dropStateFile(name)` destroys it, as a
  window's would go. `root.make(qml)` makes any QML object that outlives
  the probe (what an expression makes itself goes with it, handlers and
  all).
- `rig.restart_shell(sig="TERM")`, `rig.stop_shell(sig)`,
  `rig.start_shell()`, `rig.shell_pid()`. They work on a rig that was
  attached to as well (`Rig(attach=DIR)`, what `rig.py ipc DIR` does).

The fake Hyprland and the stand-ins:

- `rig.ctl("workspace", 3)`: `fake-hyprland.py ctl ...`; `rig.hyprctl(...)`.
  The fake Hyprland does not see sway's windows: a check that needs the
  shell's window in Hyprland's list adds it with `rig.ctl("client", ws,
  class, title, pid)` (it floats; `"tiled"` after the pid tiles it, and
  `"new"` gives it the keyboard as a new window gets it),
  on top of the z order; `rig.ctl("shut", address)` closes one. `rig.ctl("focus",
  address)` is a click on a window: the keyboard, and raised. `rig.ctl(
  "stack")` is the windows on view as Hyprland draws them, the one in
  front last: the tiles under the floating windows, these in z order,
  a scratchpad open over the workspace after it. With a Lua config it
  takes the window rules the shell makes over `hyprctl eval` (to put
  its windows back as they map after a restart) and applies them to a window
  added so; `rig.ctl("rule")` prints them as JSON (`rule` the last made,
  `rules` all by app), and
  `rig.ctl("evaldelay", 0.5)` makes the eval that makes them that slow;
  `rig.ctl("evalhold")` holds it after that too, until `rig.ctl("evalgo")`
  (a minute at most). Every other eval is refused, and kept: `rig.ctl(
  "evals")` prints each one the shell sent as JSON, for a check of what
  Hyprland was told where the fake does not act on it; `rig.ctl("asked")`
  is how often each of its lists was asked for (`{"clients": 12}`); but `rig.ctl(
  "shapes", "on", 0.5)` answers the shell's question whether the plugin
  has window shapes "ok" (that late), until `rig.ctl("shapes", "off")`.
  `rig.ctl("group", address, "on")` groups a window (`off`, or `into` and
  `outof` for the move events) and sends Hyprland's event for it.
- `rig.dispatches(since=0)`: every dispatch the shell sent, a line each.
- `rig.claude_calls()`: what the fake `claude` was asked
  (`fake_claude.py`: a prompt that starts with `slow`, `ask` or `fail`
  gets a slow reply, a tool request or an error; `steps`, `agents`,
  `chain`, `big`, `spawn`, `asks`, `flood`, `stream`, `where`, `idle`,
  `deaf` and `exit` are other turns, listed at the top of that file).
- `rig.codex_calls()`: what the fake `codex` was sent by the shell's own
  bridge, services/assistant-codex.py (`fake_codex.py`: its turns, listed
  at the top of that file, go by the prompt's first word too).
- A media player on the rig's bus: `fake_player.py NAME [IDENTITY]`,
  started by the check with `rig.env()` and told what to be on its stdin
  (a track and its metadata, lyrics in `xesam:asText`, the position, the
  state, the rate: the top of that file). `checks/check_lyrics.py` has a
  `with` for it.
- `rig.stub_calls(cmd=None)`: the calls of the stand-in commands.
  A user unit named on a line of `active-units` in the rig's dir is one
  `systemctl is-active` says runs (the rig's shell has no user manager);
  `check_idle.py` uses it for wluma.
- `rig.notify(summary, body, urgency=None)`: a desktop notification on
  the rig's own bus; returns its id.

Input and pictures:

- `rig.type(text, enter=False)`, `rig.key("Escape")`,
  `rig.key("ctrl+a", "Return")`: the keyboard, through wtype. They raise
  on a rig that was locked (`rig.locked()`).
  `rig.key_until("ctrl+Tab", predicate)` presses, waits for the effect
  and presses again when there was none: once in some hundred runs on a
  busy machine a key did not arrive.
- `rig.move(x, y)`, `rig.click(x, y, button="left")`, `rig.drag(start,
  end)`, `rig.wheel(notches)`, and `rig.pointer` for the rest (`press`,
  `release`, `glide`, `scroll`): the mouse, in logical pixels.
- `rig.shot(name)`: a PNG, its path returned. `rig.image(region=None)`:
  the screen as an `Image` with `pixel(x, y)`, `count(colour)`,
  `has(colour)`, `colours()`, `mean()`, `diff(other)`, `bbox(colour)`,
  `count_if(test)`, `crop(...)`. `rig.pixel(x, y)`: one pixel.
- `rig.at_rest(where)`: what `where()` gives (a spot, a window's rect)
  once it has stopped moving, for a click on something that slides into its
  place.
- `rig.wait_still(region)`: wait until the picture has stopped changing,
  and return it. `rig.view()`: the screen without the bar's strip, as a
  region (the bar's clock and gauges change every second, so compare
  pictures of the view, not of the whole screen).
- `rig.windows()`: sway's toplevel windows (title, app_id, pid, rect,
  focused, floating, visible). `rig.usable_area()`: what the shell's bar
  and frame leave to windows. `rig.spawn(argv)`: a client of your own.

### Things to know

- Prefer the probe to pixels. Act through IPC, keys or the pointer, then
  read the state back with `probe`.
- A change takes a moment (a file watch, an animation, a process): wait
  with `wait_probe` or `wait_for`, not a sleep.
- Some properties only mirror a window (`ShellState.launcherOpen` is set
  by the drawers): setting one through the probe changes nothing. Open
  and close through IPC.
- Keys go to what has the keyboard. sway gives a panel the keyboard only
  after a click on it (Hyprland does that by itself), so click a quiet
  spot of the panel before `type` or `key`.
- Between two runs of wtype the shell's window has no keyboard, so
  `activeFocus` and `activeFocusItem` read false and null there: prove
  where the focus is by what the next typing reaches.
- State files go through `services/StateFile.qml`: an outside write is
  taken about 200 ms after it lands. Name a check's own files
  `rig-statefile-*` (or anything no service uses), and give a check that
  makes an unreadable one on purpose `allow=` for the component's
  warning when it reads the log. A change through a service looks at its
  file first, so a check need not wait for the reread before a change;
  a refused one answers "NAME can't be read: fix it first".
- The bar, the drawers and popups are layer surfaces: `windows()` does not
  list them, and sway has no listing of them. Use `rig.plates()` for the
  frame's plates, the state a panel's loader is bound to for the others,
  and pictures.
- An item's place inside a window of sway's (the settings window, the
  assistant's) is relative to that window: add its `rect` from
  `windows()`. sway tiles a new window over the whole screen; a
  `sway_config` line such as `for_window [title="^Assistant$"] floating
  enable, border none` keeps the size the window asks for.
- A window of an app opens at the size you last gave it
  (`services/Windows.qml`), and a rig keeps its state between checks. A
  check that reads a window's size starts with
  `rig.probe("Windows.forget('')")`, which drops every kept size, and one
  that resizes a window forgets it at the end. `Windows.keeper('storage')`
  is what the shell keeps of that window (`openW`, `openH`, `place`,
  `toplevel`).
- The fake Hyprland lists only the windows a check adds (`rig.ctl("client",
  workspace, class, title, pid)`), so with none added a window does not
  follow you: `open` on an open one does nothing and `toggle` closes it.
  It cannot remove one either; give a stand-in another title when the
  check is done (`rig.ctl("focus", address)`, then `rig.ctl("title",
  "gone")`).
- The annunciator would read the real machine (its load, disks, failed
  units and journal), and its alarms and toasts would come and go under
  a check. So a rig starts with those windows off (`alarms.disabled`,
  the list `ALARM_BOARD` in rig.py). A window a script raises still
  works. The same goes for `battery.followPlatformProfile`: the shell
  would follow the machine's firmware power profile and ask the rig's
  missing power-profiles daemon to change, which logs an error.
  `"alarms": True` in `RIG` leaves the board and that key as the
  defaults have them.
- `ipc call` exits with 0 whatever happened; the rig tells a failed call
  by its words.
- `rig.stop_shell("TERM")` returns -15: the shell dies of the signal and
  does not run its own exit code.
- An IPC argument written like a list, `"[a, b]"`, is split in two by
  Quickshell's command line. The probe is not affected.
- With scale 2, `rig.image()` has twice the pixels; `rig.pixel`,
  `rig.image(region)`, the pointer and `windows()` take logical pixels.

## The probe

`modules/rig/RigProbe.qml` is the one piece of the shell that exists for
the rig: an IPC target `rig` with `probe(expr)` and `probeEncoded(expr)`
(the same, percent-encoded; a long one goes as several `probePart(id, part)`
and one `probeParts(id)`, as Quickshell now and then loses a call of some
15 KB). It evaluates any expression with the shell's
rights, and it is in the installed package, so `shell.qml` loads it only
when all three of these hold:

- `CRITICALITY_RIG` is exactly `1`,
- `HYPRLAND_INSTANCE_SIGNATURE` is `fake` (a real Hyprland's never is),
- `XDG_RUNTIME_DIR` has `/crit-rig-` in it (a rig's scratch dir).

In a normal session the target is not there, and the variable alone does
not bring it (`checks/check_variants.py` checks both). The shell writes
one WARN line to its log when the probe is made. Still, never set the
variable in a real session.

Besides `shell.qml`, two lines of the shell are there for the probe:
`modules/drawers/Drawers.qml` names its frame window (`frame`), which is
how `root.frame()` and `rig.plates()` reach the plates, and
`modules/shutter/Shutter.qml` hands out its preview (`preview`), which
is how `root.shutter.preview` reaches the darkroom. (`shell.qml` also
hands the probe the wallpaper's loader, for `root.liveCore()`; the
object names `liveCore` and `coolant` in `modules/background/Core.qml`
are there for it.)

## The safety model

The rig runs beside a real session, on the same machine and as the same
user, and must not reach it.

- Every rig has a fresh scratch directory (`crit-rig-XXXX` under
  `$TMPDIR`) that holds what it writes: the copy of the tree the shell
  runs from, `XDG_RUNTIME_DIR`, `XDG_CONFIG_HOME`, `XDG_STATE_HOME`,
  `XDG_CACHE_HOME`, `XDG_DATA_HOME` and `HOME`.
- Its processes start from a clean environment (`ENV_KEEP` in rig.py):
  no `WAYLAND_DISPLAY`, `DISPLAY`, `SWAYSOCK` or Hyprland variables of the
  real session. They get the rig's own sway, `HYPRLAND_INSTANCE_SIGNATURE=fake`
  and a private `dbus-daemon` for the session bus. The system bus is that
  private bus too, so UPower, NetworkManager, BlueZ, logind and polkit are
  out of reach (`system_bus=True` opens it; do not, without a reason: it
  was never run, and nmcli, bluetoothctl and udisksctl have no stand-in).
- A check cannot undo that: `Rig()` refuses an `env` that sets one of
  those variables (`ENV_PROTECTED`; `CRITICALITY_ASSISTANT_DIR`, which
  says where the assistant's jobs are kept, is one of them), and
  `sway_config` lines with `exec`, `include`, `output` or `xwayland`.
- No network, and no name lookups. The shell (and what it starts) runs
  in a sandbox of its own (`rig.py _sandbox`: a user, mount and network
  namespace, as the same user, no root needed). The network namespace
  has no interface, so what it fetches by itself, the weather and its
  place by IP address and the launcher's exchange rates (QML's
  XMLHttpRequest, which no stand-in command could catch), has nowhere to
  go. nsncd's socket (`/run/nscd`, NixOS's name service) is hidden under
  an empty tmpfs: it is a file, reached from any network namespace, and
  until 2026-12-22 every name the shell looked up went out through it as
  a DNS query (ip-api.com on every start, which the machine's Suricata
  reported). Names then come from `/etc/hosts` alone (`localhost`
  resolves). `check_rig.check_sandbox_looks_nothing_up` looks names up
  inside the shell's own namespaces. `curl` and `wget` are stand-ins as
  well. Where the kernel does not allow the sandbox the rig does not
  start; `Rig(network=True)` or `RIG_NETWORK=1` runs it with the network
  open.
- No X11: the rig's sway runs with `xwayland disable`, so it puts no
  socket in the machine's `/tmp/.X11-unix`.
- No sound: there is no PipeWire in the scratch runtime dir.
- `shell.json` always has `idle.enabled` false with no `idle.hosts`,
  `battery.criticalAction` empty, `polkit.enabled` false and
  `osd.brightness` false, whatever a check writes.
- Commands that would sleep, lock or switch off the machine, change the
  backlight or the radios, open a browser or rebuild the system (`sudo`,
  `nixos-rebuild`, `home-manager`: the update panel's REBUILD and the plant
  room's keys) are stand-ins on the rig's PATH (the names in `RULES` of
  `stub.py`). A call that only reads is passed on to the real command;
  the rest are logged and end there. `dconf` answers from a store of its
  own, `dconf.json` beside it, never your desktop's settings. `claude` is `fake_claude.py`,
  `codex` is `fake_codex.py`.
  Anything else on PATH is the real program.
- No key to a locked rig. The lock screen's passkey is the one thing in
  a rig that reaches the real account: it goes to PAM (`pam_unix`),
  which checks it against the real user's password whatever `HOME` is,
  and wrong ones count as failed logins. A rig is locked only on purpose
  (`check_cpu.py`, last of all, with `lock.fingerprint` and `lock.face`
  off). `Rig.ipc("lock", "lock")` and `rig.py ipc DIR lock lock` write a
  file `locked` into the scratch dir first, and from then on `type`,
  `key` and `key_until` raise for that rig, from any process that
  attaches to it (`check_rig.check_no_key_to_a_locked_rig`). A lock
  brought about some other way (a probe expression) is not seen by that
  guard: do not.
- No unit of your user manager. The assistant keeps its `claude` running
  apart from the shell (`services/assistant-host.py`), in a systemd scope
  where it finds the user manager's socket in `XDG_RUNTIME_DIR`. A rig's
  runtime dir is its own and has none, and `systemd-run` is a stand-in
  that fails, so the host is always started by its own double fork. It
  keeps the rig's environment, which is how teardown finds it. The
  script's own checks (`check_assistant_host.check_host_*`, static) run it
  in a scratch dir kept as a rig's is (`crit-rig-host-XXXX`, with
  `owner.json` and a watchdog), with a `claude` that only fails first on
  PATH: the real one cannot be named by mistake.
- The pointer and the screenshots are given the rig's own Wayland socket
  by path; they never read the environment.
- Teardown stops the processes the rig started, then whatever still
  carries its scratch `XDG_RUNTIME_DIR` in its environment (TERM, then
  KILL), and removes the scratch dir. Nothing is ever stopped by name.
  It runs on an exception, on Ctrl-C, on SIGTERM and on SIGHUP, and a
  second signal waits until it is done.
- When the runner is killed outright (SIGKILL, the out-of-memory killer,
  a closed terminal that takes it along), the rig's watchdog does the
  same teardown: a small process that waits on a pipe from the runner.
  The scratch dirs of the assistant host's static checks have one too.
  Should that be gone too, the next `tools/rig/run` (or `rig.py reap`)
  stops every rig whose runner no longer lives. `rig.py down DIR` does it
  for one rig. A scratch dir kept with `--keep` is left alone.

What rigs share with each other: `HYPRLAND_INSTANCE_SIGNATURE` is `fake`
in every rig (each has its own socket, in its own runtime dir), and the
night light finds the hyprsunset to stop by that signature, so one rig's
shell could stop another rig's hyprsunset. Never the real session's.

What still reaches the machine:

- The shell reads `/proc`, `/sys`, the journal and input devices as it
  always does (it follows the real lid and tablet-mode switch through
  `libinput debug-events`, and `udevadm monitor`). Read only.
- `nix build` runs when the package or the tools are not in the cache,
  and the cache (`~/.cache/criticality-rig`, with its GC roots) is in
  your real home. So are the times of the last runs (`times.json`) and
  what every `--cpu` run measured (`cpu-history.jsonl`).
- Results of failed runs stay under `$TMPDIR/crit-rig-results` until you
  remove them.

## What it cannot test

- A real Hyprland. The fake one answers the IPC the shell uses and
  carries out the dispatches that move, float, pin, focus and raise a
  window; its z order is Hyprland 0.57's (a focus does not raise), but
  it has one monitor, no layout, no animations, no real windows (it does not see
  sway's), no `closewindow`, and it follows `submap` only in the Lua
  form. Global shortcuts and Hyprland's own protocols are not there.
- Touchpad and touchscreen gestures: the rig has a mouse and a keyboard.
- GPU effects and the shell's own screen capture: sway draws in software
  (pixman), so the magnifier, `screenshot freeze`, window previews and
  shaders show nothing or are skipped.
- Unlocking. A rig can be locked (`lock lock`: the rig's sway takes the
  session lock, and IPC, the probe and swaymsg still answer), which is
  how `check_cpu.py` measures the lock screen, but not unlocked: that
  takes the real password through PAM, or logind's Unlock, and a rig has
  no logind session. So lock last, on a rig used for nothing after, with
  `lock.fingerprint` and `lock.face` off, and never send a key to a
  locked rig: a passkey typed there would go to the real PAM for the
  real user. `rig.type` and `rig.key` refuse on a rig that was locked
  through `rig.ipc` or `rig.py ipc` (see the safety model). The passkey
  field, the doors and what follows an unlock are untested.
- The polkit plate (polkit is off), `instruments qrread` (it needs a
  selection made with slurp).
- Sound, the real system bus (battery, network, Bluetooth, drives) and
  anything that needs the network.
- The assistant's host in a systemd scope: a rig has no user manager, so
  the checks run the double fork. The script's own checks
  (`check_assistant_host.check_host_*`) are static and take the same
  path.
