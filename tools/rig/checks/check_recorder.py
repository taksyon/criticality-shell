# tools/rig/checks/check_recorder.py
"""Recording a region: slurp's picker shows, a drag picks the region, and
wf-recorder records it to a file; recording a window: the switcher picks
it, and gpu-screen-recorder is started on the portal with the shell's
share picker answering for that window. slurp read boxes from the shell's
stdin pipe, which never ends, so it never showed (it does with stdin from
/dev/null). The rig has no portal: a stand-in plays gpu-screen-recorder
and xdg-desktop-portal-hyprland, so real capture is untested here."""

import json
import os
import subprocess
import sys

RIG = {"group": "recorder", "renderer": "gles2"}


def slurps():
    return subprocess.run(["pgrep", "-x", "slurp"], stdout=subprocess.PIPE, text=True).stdout.split()


def check_record_region(rig):
    """The region key's recording: the picker over the screen, a drag, then
    the recording, saved to recording.directory when stopped."""
    out = os.path.join(rig.dir, "recordings")
    rig.write_config({"recording": {"directory": out, "hardware": False, "trimAfter": False}})
    rig.wait_probe("Config.recording.directory", out)
    try:
        rig.probe("(Recorder.region = true, Recorder.sound = false, Recorder.mic = false, Recorder.start(), true)")
        rig.wait_for(lambda: slurps(), 10, what="slurp")
        rig.settle(0.5)
        # (a slurp that never showed takes no drag: no recording starts)
        rig.drag((300, 300), (700, 600))
        rig.wait_probe("Recorder.recording", True, 15)
        assert not slurps(), "slurp still up after the region was picked"
        rig.settle(1.5)
        rig.probe("Recorder.stop()")
        rig.wait_probe("Recorder.running", False, 15)
        saved = rig.probe("Recorder.lastFile")
        assert saved.startswith(out) and os.path.getsize(saved) > 0, "no recording saved (%r)" % saved
    finally:
        rig.probe("(Recorder.stop(), Recorder.region = false, true)")


# A stand-in for gpu-screen-recorder and the screen-share portal behind it:
# it writes down how it was started and the window the recorder left for
# the portal's picker, asks the shell's picker (hypr/share-picker.sh, from
# the rig's copy of the tree) as xdg-desktop-portal-hyprland would, with
# the fake Hyprland's windows listed the portal's way, and records (a few
# bytes) only when the picker answers with a window. SIGINT ends it, as it
# does the real one, with the file written.
GSR = r'''#!%(py)s -I
import json, os, signal, subprocess, sys, time
log = %(log)r
pick = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "criticality-share-pick")
try:
    left = open(pick).read().strip()
except OSError:
    left = None
clients = json.loads(subprocess.run(["hyprctl", "clients", "-j"], stdout=subprocess.PIPE, text=True).stdout or "[]")
ids = {}
listed = ""
for i, c in enumerate(clients):
    ids[str(101 + i)] = c["address"]
    listed += "%%d[HC>]%%s[HT>]%%s[HE>]%%d[HA>]" %% (101 + i, c["class"], c["title"], int(c["address"], 16))
env = dict(os.environ, XDPH_WINDOW_SHARING_LIST=listed)
answer = subprocess.run(["bash", %(picker)r, "--allow-token"], env=env, stdout=subprocess.PIPE, text=True).stdout.strip()
picked = ids.get(answer.split("/window:", 1)[1]) if answer.startswith("[SELECTION]") and "/window:" in answer else None
with open(log, "a") as f:
    f.write(json.dumps({"args": sys.argv[1:], "left": left, "answer": answer, "picked": picked,
                        "pickLeft": os.path.exists(pick), "clients": [c["address"] for c in clients]}) + "\n")
if not picked:
    sys.exit(1)
out = sys.argv[sys.argv.index("-o") + 1]
stop = []
signal.signal(signal.SIGINT, lambda *a: stop.append(1))
with open(out, "wb") as f:
    f.write(b"\0\0\0\x18ftypmp42 a window")
while not stop:
    time.sleep(0.05)
'''


def _pick_in_switcher(rig):
    """Pick a window on the switcher brought up as the recorder's picker: a
    click in the middle of the plate (on a tile, it picks that one), and
    Enter if the click only gave the plate the keyboard."""
    rig.wait_probe("ShellState.switcherOpen && ShellState.switcherPurpose", "record", 10)
    rig.settle(1.0)
    rig.click(rig.size[0] // 2, rig.size[1] // 2)
    try:
        rig.wait_probe("Recorder.picking", False, 2)
    except Exception:
        rig.key("Return")
        rig.wait_probe("Recorder.picking", False, 5)


def check_record_window(rig):
    """The window key's recording: the switcher comes up as the picker, the
    window picked goes to gpu-screen-recorder through the portal (`-w
    portal`, the shell's picker answering with that window, taken once),
    with sound and mic mixed by it, and is saved when stopped. With the
    recorder missing a failure says so, and a switcher put away records
    nothing."""
    out = os.path.join(rig.dir, "recordings")
    log = os.path.join(rig.dir, "gsr.log")
    shim = os.path.join(rig.bin_dir, "gpu-screen-recorder")
    picker = os.path.join(rig.shell_dir, "hypr", "share-picker.sh")
    assert os.path.exists(picker), picker
    with open(shim, "w") as f:
        f.write(GSR % {"py": sys.executable, "log": log, "picker": picker})
    os.chmod(shim, 0o755)
    rig.write_config({"recording": {"directory": out, "hardware": False, "trimAfter": False}})
    rig.wait_probe("Config.recording.directory", out)
    mark = rig.mark()
    try:
        rig.probe("(Recorder.region = false, Recorder.window = true, Recorder.sound = true, Recorder.mic = true, Recorder.start(), true)")
        assert rig.probe("Recorder.running && Recorder.picking && !Recorder.recording") is True
        _pick_in_switcher(rig)
        rig.wait_probe("Recorder.recording", True, 15)
        assert rig.probe("ShellState.switcherOpen") is False
        rig.wait_for(lambda: os.path.exists(log), 10, what="gpu-screen-recorder started")
        with open(log) as f:
            run = json.loads(f.readline())
        args = run["args"]
        assert args[args.index("-w") + 1] == "portal", args
        assert args[args.index("-a") + 1] == "default_output|default_input", args
        assert args[args.index("-encoder") + 1] == "cpu", args
        assert args[args.index("-o") + 1].startswith(out + "/Recording_"), args
        # the window picked in the switcher is the one the portal was told
        assert run["left"] in run["clients"], run
        assert run["picked"] == run["left"], run
        assert run["answer"].startswith("[SELECTION]/window:"), run
        assert not run["pickLeft"], "the pick was not taken by the portal's picker"
        rig.settle(0.5)
        rig.probe("Recorder.stop()")
        rig.wait_probe("Recorder.running", False, 15)
        saved = rig.probe("Recorder.lastFile")
        assert saved == args[args.index("-o") + 1] and os.path.getsize(saved) > 0, saved
        assert rig.probe("Recorder.failure") == ""

        # put away instead of picked: nothing is recorded
        rig.probe("(Recorder.start(), true)")
        rig.wait_probe("ShellState.switcherOpen", True, 10)
        rig.ipc("switcher", "close")
        rig.wait_probe("Recorder.running", False, 5)
        assert rig.probe("Recorder.picking || ShellState.switcherPurpose !== ''") is False
        with open(log) as f:
            assert len(f.readlines()) == 1, "a recording started with no window picked"

        # gpu-screen-recorder gone (found, but nothing there to run)
        with open(shim, "w") as f:
            f.write("#!/bin/sh\nexit 127\n")
        rig.ipc("record", "window")
        _pick_in_switcher(rig)
        rig.wait_probe("Recorder.running", False, 15)
        assert "gpu-screen-recorder" in rig.probe("Recorder.failure"), rig.probe("Recorder.failure")
    finally:
        if os.path.exists(shim):
            os.remove(shim)
        rig.probe("(Recorder.stop(), Recorder.window = false, Recorder.sound = false, Recorder.mic = false, true)")
        rig.ipc("switcher", "close")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
