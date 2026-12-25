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
import shutil
import subprocess
import sys
import time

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
# does the real one, with the file written. What it does is set by the file
# gsr.mode beside its log: "ok"; "hwfail" (the portal answers, then the GPU
# encoder won't start: only `-encoder cpu` records); "encfail" (no encoder
# starts at all); "refuse" (the portal never answers); "deaf" (stuck in
# the handshake, deaf to SIGINT).
GSR = r"""#!%(py)s -I
import json, os, signal, subprocess, sys, time
log = %(log)r
try:
    mode = open(log + ".mode").read().strip()
except OSError:
    mode = "ok"
pick = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/run/user/%%d" %% os.getuid(), "criticality-share-pick")
def note(**kw):
    with open(log, "a") as f:
        f.write(json.dumps(dict(kw, args=sys.argv[1:], mode=mode)) + "\n")
if mode == "deaf":
    note(started=True)
    signal.signal(signal.SIGINT, signal.SIG_IGN)
    while True:
        time.sleep(1)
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
note(left=left, answer=answer, picked=picked, pickLeft=os.path.exists(pick), clients=[c["address"] for c in clients])
if not picked or mode == "refuse":
    sys.exit(1)
# what the real one says once the portal has handed the window over
print("gsr info: gsr_capture_portal_setup_dbus: desktop portal setup finished", file=sys.stderr, flush=True)
if mode == "encfail" or mode == "hwfail" and "cpu" not in sys.argv:
    print("gsr error: failed to start video encoder", file=sys.stderr)
    sys.exit(1)
out = sys.argv[sys.argv.index("-o") + 1]
stop = []
signal.signal(signal.SIGINT, lambda *a: stop.append(1))
with open(out, "wb") as f:
    f.write(b"\0\0\0\x18ftypmp42 a window")
while not stop:
    time.sleep(0.05)
"""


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


def _runs(log):
    if not os.path.exists(log):
        return []
    with open(log) as f:
        return [json.loads(line) for line in f]


def check_record_window(rig):
    """The window key's recording: the switcher comes up as the picker, the
    window picked goes to gpu-screen-recorder through the portal (`-w
    portal`, the shell's picker answering with that window, taken once),
    with sound and mic mixed by it, and is saved when stopped. With the
    hardware encoder failing after the portal answered it is asked again
    and encoded on the CPU; a portal that never answers, and an encoder
    that won't start after it did, each say so; the clock
    waits for the portal, and a stop before it answers is a cancel, with
    no failure and the pick file gone. With the recorder missing a failure
    says so, and a switcher put away records nothing."""
    out = os.path.join(rig.dir, "recordings")
    log = os.path.join(rig.dir, "gsr.log")
    mode = log + ".mode"
    pick = os.path.join(rig.run_dir, "criticality-share-pick")
    shim = os.path.join(rig.bin_dir, "gpu-screen-recorder")
    picker = os.path.join(rig.shell_dir, "hypr", "share-picker.sh")
    assert os.path.exists(picker), picker
    with open(shim, "w") as f:
        f.write(GSR % {"py": sys.executable, "log": log, "picker": picker})
    os.chmod(shim, 0o755)

    def set_mode(m):
        with open(mode, "w") as f:
            f.write(m)

    def record(m, hardware):
        set_mode(m)
        rig.write_config({"recording": {"directory": out, "hardware": hardware, "trimAfter": False}})
        rig.wait_probe("Config.recording.hardware", hardware)
        before = len(_runs(log))
        rig.ipc("record", "window")
        _pick_in_switcher(rig)
        return before

    rig.write_config({"recording": {"directory": out, "hardware": False, "trimAfter": False}})
    rig.wait_probe("Config.recording.directory", out)
    mark = rig.mark()
    try:
        rig.probe("(Recorder.region = false, Recorder.window = true, Recorder.sound = true, Recorder.mic = true, Recorder.start(), true)")
        assert rig.probe("Recorder.running && Recorder.picking && !Recorder.recording") is True
        _pick_in_switcher(rig)
        rig.wait_probe("Recorder.recording", True, 15)
        assert rig.probe("ShellState.switcherOpen") is False
        rig.wait_for(lambda: _runs(log), 10, what="gpu-screen-recorder started")
        run = _runs(log)[0]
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
        rig.probe("(Recorder.sound = false, Recorder.mic = false, true)")

        # the GPU encoder won't start once the portal has answered: gsr's
        # own fallback is asked for, then the portal is asked again (the
        # picker answering again) and the window encoded on the CPU
        before = record("hwfail", True)
        rig.wait_probe("Recorder.recording", True, 15)
        runs = _runs(log)[before:]
        assert len(runs) == 2, runs
        first, second = runs[0]["args"], runs[1]["args"]
        assert first[first.index("-fallback-cpu-encoding") + 1] == "yes" and "-encoder" not in first, first
        assert second[second.index("-encoder") + 1] == "cpu", second
        assert runs[1]["picked"] == runs[0]["picked"] and runs[1]["picked"], runs
        rig.probe("Recorder.stop()")
        rig.wait_probe("Recorder.running", False, 15)
        assert rig.probe("Recorder.failure") == "", rig.probe("Recorder.failure")
        assert os.path.getsize(rig.probe("Recorder.lastFile")) > 0

        # the portal never hands the window over: said so, and not asked twice
        before = record("refuse", True)
        rig.wait_probe("Recorder.running", False, 15)
        assert len(_runs(log)) == before + 1, _runs(log)[before:]
        assert "portal didn't" in rig.probe("Recorder.failure"), rig.probe("Recorder.failure")

        # the portal answers but nothing encodes: that, not the portal, is said
        before = record("encfail", False)
        rig.wait_probe("Recorder.running", False, 15)
        assert len(_runs(log)) == before + 1, _runs(log)[before:]
        assert "couldn't encode" in rig.probe("Recorder.failure"), rig.probe("Recorder.failure")

        # stuck in the portal's handshake (its picker up): no clock yet, and
        # a stop is a cancel, with no failure and the pick file gone
        before = record("deaf", False)
        rig.wait_for(lambda: len(_runs(log)) > before, 10, what="gpu-screen-recorder started")
        rig.settle(1.0)
        assert rig.probe("Recorder.running && !Recorder.recording") is True, "the clock started before the portal answered"
        assert os.path.exists(pick)
        rig.probe("Recorder.stop()")
        rig.wait_probe("Recorder.running", False, 10)
        assert rig.probe("Recorder.failure") == "", rig.probe("Recorder.failure")
        assert rig.probe("Recorder.lastFile") == ""
        assert not os.path.exists(pick), "the pick file was left after a cancel"
        set_mode("ok")

        # put away instead of picked: nothing is recorded
        before = len(_runs(log))
        rig.probe("(Recorder.start(), true)")
        rig.wait_probe("ShellState.switcherOpen", True, 10)
        rig.ipc("switcher", "close")
        rig.wait_probe("Recorder.running", False, 5)
        assert rig.probe("Recorder.picking || ShellState.switcherPurpose !== ''") is False
        assert len(_runs(log)) == before, "a recording started with no window picked"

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


# A gpu-screen-recorder for the recorder's script run outside the shell: it
# asks the shell's picker, with one window listed, and records only on its
# answer. A stand-in for Hyprland's own picker says when it was handed on.
LONE_GSR = """#!/bin/sh
answer=$(XDPH_WINDOW_SHARING_LIST='7[HC>]foot[HT>]a window[HE>]%d[HA>]' bash "$PICKER" --allow-token)
echo "$answer" >"$ANSWER"
case $answer in "[SELECTION]/window:7") ;; *) exit 1 ;; esac
echo "gsr info: gsr_capture_portal_setup_dbus: desktop portal setup finished" >&2
while [ "$1" != -o ]; do shift; done
printf 'a window' >"$2"
""" % 0xABC0


def check_record_window_outside(rig):
    """The window recording's script and picker, run here with what the
    shell can't be given: no gpu-screen-recorder on PATH at all (`command
    -v` fails: exit 6, the missing-tool notice); XDG_RUNTIME_DIR unset, the
    recorder and the picker then meeting in /run/user/<uid> (in a mount
    namespace of its own, over a /run/user of its own, so the session's
    runtime dir is never touched); and a pick older than the handshake
    needs (10 s) handed on to Hyprland's picker."""
    script = rig.probe("Recorder.script")
    picker = os.path.join(rig.shell_dir, "hypr", "share-picker.sh")
    work = os.path.join(rig.dir, "outside")
    tools = os.path.join(work, "bin")
    os.makedirs(tools, exist_ok=True)
    answer = os.path.join(work, "answer")
    with open(os.path.join(tools, "hyprland-share-picker"), "w") as f:
        f.write("#!/bin/sh\necho HYPRLAND\n")
    with open(os.path.join(tools, "gpu-screen-recorder"), "w") as f:
        f.write(LONE_GSR)
    for name in os.listdir(tools):
        os.chmod(os.path.join(tools, name), 0o755)
    base = {k: v for k, v in rig.env().items() if k != "XDG_RUNTIME_DIR"}
    base.update(PICKER=picker, ANSWER=answer)

    # not on PATH at all: only what the script needs before it looks
    bare = os.path.join(work, "bare")
    os.makedirs(bare, exist_ok=True)
    for name in ("bash", "date", "mkdir"):
        link = os.path.join(bare, name)
        if not os.path.exists(link):
            os.symlink(shutil.which(name, path=base["PATH"]), link)
    r = subprocess.run(["bash", "-c", script, "recorder", os.path.join(work, "out"), "0", "0", "0", "0", "", "0xabc0"],
                       env=dict(base, PATH=bare), stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=20)
    assert r.returncode == 6, (r.returncode, r.stdout, r.stderr)

    # XDG_RUNTIME_DIR unset: both use /run/user/<uid>, here one of the
    # namespace's own (uid 0 in it)
    unshare = shutil.which("unshare", path=base["PATH"])
    assert unshare, "no unshare (util-linux) on PATH"
    inner = 'mount -t tmpfs none /run/user && mkdir /run/user/$(id -u) && exec bash -c "$@"'
    out = os.path.join(work, "out")
    r = subprocess.run([unshare, "-rm", "bash", "-c", inner, "ns", script, "recorder", out, "0", "0", "0", "0", "", "0xabc0"],
                       env=dict(base, PATH=tools + ":" + base["PATH"]), stdin=subprocess.DEVNULL,
                       capture_output=True, text=True, timeout=30)
    said = open(answer).read().strip() if os.path.exists(answer) else None
    assert r.returncode == 0 and "SAVED " in r.stdout, (r.returncode, r.stdout, r.stderr, said)
    assert said == "[SELECTION]/window:7", "the picker didn't find the recorder's pick: %r" % said

    # a pick left longer than the handshake takes is not used, and goes
    run = os.path.join(work, "run")
    os.makedirs(run, exist_ok=True)
    left = os.path.join(run, "criticality-share-pick")
    with open(left, "w") as f:
        f.write("0xabc0\n")
    old = time.time() - 15
    os.utime(left, (old, old))
    r = subprocess.run(["bash", picker], env=dict(base, XDG_RUNTIME_DIR=run, PATH=tools + ":" + base["PATH"],
                       XDPH_WINDOW_SHARING_LIST="7[HC>]foot[HT>]a window[HE>]%d[HA>]" % 0xABC0),
                       stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=10)
    assert r.stdout.strip() == "HYPRLAND", (r.stdout, r.stderr)
    assert not os.path.exists(left)
