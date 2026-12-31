# tools/rig/checks/check_changed.py
"""What `tools/rig/run --changed` picks (tools/rig/changed.py): a few
changed paths and the checks each must bring in, the whole suite where a
file is shared or unknown, and the static checks always."""

import json
import os
import subprocess
import sys

# no rig: the choice is worked out in a process of its own, which loads
# the check files afresh
RIG = None

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# (paths changed, checks that must be picked, checks that must not be,
# the whole suite or not). A name ending in "*" is every check of that file.
CASES = [
    # docs: the static checks alone
    (["docs/manual.md"], [], ["check_load.*", "check_windows.*", "check_calendar.*"], False),
    (["CLAUDE.md", "docs/dev/recipes.md", "docs/map.md", "tools/check-map.py"], [], ["check_load.*", "check_windows.*"], False),
    # shared parts, and what no rule knows: everything
    (["components/Txt.qml"], ["check_windows.*", "check_assistant_sure.*"], [], True),
    (["services/ShellState.qml"], [], [], True),
    # the reading and writing of every state file
    (["services/StateFile.qml"], [], [], True),
    (["services/ShellPlates.qml"], [], [], True),
    (["modules/drawers/ContentWindow.qml"], [], [], True),
    (["tools/rig/rig.py"], [], [], True),
    (["nix/local.nix"], [], [], True),
    (["somewhere/new.txt"], [], [], True),
    (["assets/scheme/criticality-dark.txt"], [], [], True),
    # an app process's root and its stand-ins: the check that starts it,
    # not the shell's
    (["apps/grapher/shell.qml", "apps/common/Windows.qml"], ["check_app_process.*"], ["check_load.*", "check_windows.*"], False),
    # the editor's, and a stand-in it asks through: its checks as well
    (["apps/editor/shell.qml"], ["check_app_process.*", "check_editor_process.*", "check_compiled.check_an_app_uses_its_own_units"], ["check_load.*"], False),
    (["apps/common/FilePicker.qml"], ["check_editor_process.*"], ["check_load.*", "check_picker.*"], False),
    # a singleton that only shared files read (the bar's logo, the
    # background's core): the check that names it, not the whole suite
    (["services/Pulse.qml"], ["check_unseen_ticks.check_pulse_stops_unseen"], ["check_assistant_sure.*"], False),
    # the pick mode: the check that names it
    (["services/PickMode.qml", "modules/pick/PickCard.qml"], ["check_pick.*"], [], False),
    # a picture nothing names: "corner" in a check's "hot corner" does not
    # say where it is used
    (["assets/corner.png"], [], [], True),
    # a notification can come from anything (the assistant, a check, a
    # shell that starts again and shows the ones it kept)
    (["modules/notifications/Card.qml"], [], [], True),
    # the launcher: its checks, and on their rigs the checks that read the
    # whole log or start the shell again
    (["modules/launcher/Launcher.qml"],
     ["check_windows.check_panel_launcher", "check_desktop.check_quiet_log", "check_rig.check_restart"],
     ["check_assistant_sure.*"], False),
    # the calendar's window: its own checks, its rows in the sweeps of
    # every window, the shift log's day notes in it, and check_load
    (["modules/planner/PlannerPane.qml"],
     ["check_calendar.*", "check_windows.check_window_calendar", "check_windows.check_escape_leaves_calendar",
      "check_desktop.check_any_window_follows", "check_shiftlog.check_calendar_shows_the_days_notes", "check_load.*",
      "check_apps.check_every_app_window_opens_and_closes", "check_settings.check_state_lands_in_the_scratch_dir"],
     ["check_assistant_sure.*", "check_windows.check_window_hash", "check_bay_edge.*"], False),
    # its singleton, through the parts that read it
    (["services/Agenda.qml"], ["check_calendar.*", "check_windows.check_window_calendar"], [], False),
    # a window of the tool rack
    (["modules/tools/HashWindow.qml"],
     ["check_windows.check_window_hash", "check_windows.check_escape_leaves_hash", "check_windows.check_window_hash_closed_by_you"],
     ["check_terminal.*", "check_assistant_sure.*"], False),
    # a part of the assistant's pane: the checks of the pane, by whatever
    # place it stands in
    (["modules/assistant/KeyBank.qml"],
     ["check_assistant.*", "check_assistant_tabs.*", "check_assistant_menus.*", "check_assistant_workflow.*", "check_assistant_model.*",
      "check_load.*"], ["check_terminal.*"], False),
    # the rig's codex, which only its own checks start
    (["tools/rig/fake_codex.py"], ["check_assistant_engines.*"], ["check_terminal.*", "check_assistant_sure.*"], False),
    # the Markdown reader's pane
    (["modules/reader/ReaderPane.qml"], ["check_reader.*", "check_windows.check_window_reader"], ["check_bay_edge.*"], False),
    # the maps' glass
    (["modules/maps/MapGlass.qml"], ["check_maps.*", "check_windows.check_window_maps"], ["check_bay_edge.*"], False),
    # the spreadsheet's pane
    (["modules/spreadsheet/SpreadsheetPane.qml"], ["check_spreadsheet.*", "check_windows.check_window_spreadsheet"], ["check_bay_edge.*"], False),
    # the shift log's pane
    (["modules/shiftlog/ShiftLogPane.qml"],
     ["check_shiftlog.*", "check_windows.check_window_shiftlog", "check_windows.check_escape_leaves_shiftlog"],
     ["check_bay_edge.*", "check_terminal.*"], False),
    # a check file: all of it, and the checks on its rig
    (["tools/rig/checks/check_shiftlog.py"], ["check_shiftlog.*"], ["check_windows.*", "check_load.*"], False),
    (["tools/rig/checks/check_terminal.py"], ["check_terminal.*"], ["check_load.*"], False),
    # the CPU checks and their budgets: they measure, so they are in no
    # run but `tools/rig/run --cpu`; only the file's static checks are
    # here (its baseline, and its judging on made-up numbers)
    (["tools/rig/checks/check_cpu.py", "tools/rig/checks/cpu_baseline.json"],
     ["check_cpu.check_cpu_baseline_holds_together", "check_cpu.check_cpu_verdicts", "check_cpu.check_cpu_record_takes_only_its_own_runs",
      "check_cpu.check_cpu_run_that_judged_nothing_is_no_pass"],
     ["check_load.*", "check_windows.*", "check_rig.check_keyboard"], False),
    # a file that is gone: no error, and what its folder says
    (["modules/planner/NoLonger.qml"], ["check_calendar.*"], [], False),
    # the terminal's tray: the check that reads a property it declares
    # (panelFaceFixed) and opens it through ShellState's IPC target (the
    # change of commit e44a734)
    (["modules/dashboard/TerminalTray.qml"], ["check_terminal.*", "check_windows.check_panel_terminal"], [], False),
    # the screenshot preview: its retouching desk's check and the
    # preview's row in the sweep of every window
    (["modules/shutter/Preview.qml"], ["check_darkroom.*", "check_windows.check_window_preview"], ["check_bay_edge.*"], False),
    # what the link window's Firefox is told
    (["assets/links/user.js"], ["check_links.*"], ["check_windows.*", "check_terminal.*"], False),
    # what is new: every change adds an entry, so it picks the file's own
    # checks and no more
    (["assets/NEWS.md"], ["check_news.*"], ["check_windows.*", "check_handover.*", "check_checklist.*"], False),
    # a sound: no sound in the rig, the static check of their names
    (["assets/sounds/peaking-boost.wav"], ["check_static.check_sounds_named_exist"], ["check_load.*"], False),
]

SCRIPT = r"""
import json, sys
sys.path.insert(0, sys.argv[1])
import changed
checks = changed.load_checks(changed.REPO)
tree, texts = changed.Tree(changed.REPO), {}
out = {"all": [c.name for c in checks], "static": [c.name for c in checks if c.static], "cases": [], "always": changed.ALWAYS}
for paths in json.loads(sys.argv[2]):
    ch = changed.select(paths, checks, changed.REPO, tree, texts)
    out["cases"].append({"full": bool(ch.full), "picked": sorted(ch.picked)})
# where the tree is must not be in what a check is matched against
out["leaks"] = [c.name for c in checks if changed.REPO in changed.check_text(c).raw]
print(json.dumps(out))
"""


def _expand(names, every):
    out = []
    for n in names:
        if n.endswith("*"):
            found = [c for c in every if c.startswith(n[:-1])]
            assert found, "no check is named %s" % n
            out += found
        else:
            assert n in every, "no check is named %s" % n
            out.append(n)
    return out


def check_changed_picks():
    """Each path brings in the checks it must, the whole suite where a
    file is shared or unknown, and never leaves out a static check."""
    r = subprocess.run([sys.executable, "-I", "-c", SCRIPT, HERE, json.dumps([c[0] for c in CASES])], stdin=subprocess.DEVNULL,
                       stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=120)
    assert r.returncode == 0, r.stderr[-3000:]
    out = json.loads(r.stdout)
    every = out["all"]
    # (each name in ALWAYS is still a check)
    _expand(out["always"], every)
    wrong = []
    # a check that measures (RIG "alone") is never among them: beside
    # another rig, or under -j, its numbers would mean nothing
    measuring = [n for n in every if n.startswith("check_cpu.") and n not in out["static"]]
    if measuring:
        wrong.append("checks that run alone are in the plain run: %s" % measuring[:6])
    if out["leaks"]:
        wrong.append("the tree's own path is in the text of %s" % out["leaks"][:6])
    for (paths, must, must_not, full), got in zip(CASES, out["cases"]):
        picked = set(got["picked"])
        if got["full"] != full:
            wrong.append("%s: the whole suite is %s, not %s" % (paths, got["full"], full))
        if full and picked != set(every):
            wrong.append("%s: the whole suite, but %d checks left out" % (paths, len(set(every) - picked)))
        missing = [n for n in _expand(must, every) + out["static"] if n not in picked]
        if missing:
            wrong.append("%s left out %s" % (paths, missing[:6]))
        extra = [n for n in _expand(must_not, every) if n in picked and n not in out["static"]]
        if extra:
            wrong.append("%s picked %s" % (paths, extra[:6]))
    assert not wrong, "\n".join(wrong)
