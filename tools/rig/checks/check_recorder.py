# tools/rig/checks/check_recorder.py
"""Recording a region: slurp's picker shows, a drag picks the region, and
wf-recorder records it to a file; the screen-share portal's picker (the
shutter in share mode, through hypr/share-picker.sh) and recording through
the portal with gpu-screen-recorder. slurp read boxes from the shell's stdin
pipe, which never ends, so it never showed (it does with stdin from
/dev/null)."""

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


# ---- the screen-share portal's picker, and recording through it ----------
# The rig has no portal: hypr/share-picker.sh is run here as xdph would run
# it, with a made-up XDPH_WINDOW_SHARING_LIST, and gpu-screen-recorder is a
# stand-in that only writes a file.

HERE = os.path.dirname(os.path.abspath(__file__))
PICKER = os.path.join(HERE, "..", "..", "..", "hypr", "share-picker.sh")


def share_list(entries):
    """xdph 1.5.0's form: handle[HC>]class[HT>]title[HE>]address[HA>]"""
    return "".join("%s[HC>]%s[HT>]%s[HE>]%s[HA>]" % e for e in entries)


def picker(rig, entries, *args):
    """The helper, started as xdph starts it, against this rig's shell."""
    shim = os.path.join(rig.dir, "share-shim")
    os.makedirs(shim, exist_ok=True)
    with open(os.path.join(shim, "crit-shell"), "w") as f:
        f.write('#!/bin/sh\nexec "%s" "$@"\n' % rig.wrapper)
    os.chmod(os.path.join(shim, "crit-shell"), 0o755)
    env = dict(rig.env())
    env["PATH"] = shim + ":" + env.get("PATH", "")
    env["XDPH_WINDOW_SHARING_LIST"] = share_list(entries)
    return subprocess.Popen(["sh", PICKER] + list(args), env=env, stdout=subprocess.PIPE, text=True)


def answered(proc):
    out, _ = proc.communicate(timeout=15)
    return proc.returncode, out.strip()


def sheet_up(rig):
    rig.wait_probe("root.shutter.sharing", True, 10)
    rig.wait_probe("root.shutter.sheet !== null && root.shutter.sheet.visible", True, 10)
    rig.settle(0.6)


def check_share_window_from_the_list(rig):
    """A window row of the share list answers with its handle, a window on
    another workspace too; the remember lamp starts lit with --allow-token
    and sets the r flag."""
    proc = picker(rig, [("101", "firefox", "Mozilla Firefox", "93824992235520"),
                        ("202", "kitty", "~/Dev", "93824992239616")], "--allow-token")
    try:
        sheet_up(rig)
        assert rig.probe("root.shutter.shareWindows.length") == 2
        assert rig.probe("root.shutter.shareWindows[0].address") == "0x555555555000"
        at = rig.spot("objectName", "share-window-202", top="root.shutter.sheet")
        assert at, "no row for the second window"
        rig.click(*at)
        code, out = answered(proc)
        assert (code, out) == (0, "[SELECTION]r/window:202"), (code, out)
        rig.wait_probe("root.shutter.armed", False)
    finally:
        proc.kill()
        rig.probe("(root.shutter.disarm(), true)")


def check_share_window_in_the_scene(rig):
    """A click on a window in the frozen scene answers with the handle the
    portal gave that window's Hyprland address."""
    wins = rig.probe("Hyprland.toplevels.values.filter(t => t.workspace === Hyprland.focusedMonitor?.activeWorkspace && t.lastIpcObject?.at).map(t => [t.lastIpcObject.address, t.lastIpcObject.at, t.lastIpcObject.size])")
    assert wins, "the fake Hyprland shows no window"
    entries = [(str(500 + i), "app%d" % i, "window %d" % i, str(int(w[0], 16))) for i, w in enumerate(wins)]
    proc = picker(rig, entries)
    try:
        sheet_up(rig)
        at, size = wins[0][1], wins[0][2]
        # the right half of the window: the share list lies over the left
        rig.click(at[0] + size[0] * 3 // 4, at[1] + size[1] // 2)
        code, out = answered(proc)
        assert code == 0 and out in {"[SELECTION]/window:%s" % e[0] for e in entries}, (code, out)
    finally:
        proc.kill()
        rig.probe("(root.shutter.disarm(), true)")


def check_share_region_and_refusal(rig):
    """A drag answers with the region on that output in logical pixels;
    the shutter put away answers nothing, and the helper fails."""
    proc = picker(rig, [])
    try:
        sheet_up(rig)
        rig.drag((900, 300), (1300, 600))
        code, out = answered(proc)
        name = rig.probe("Quickshell.screens[0].name")
        assert code == 0 and out.startswith("[SELECTION]/region:%s@" % name), (code, out)
        x, y, w, h = map(int, out.split("@")[1].split(","))
        assert abs(x - 900) <= 2 and abs(y - 300) <= 2 and abs(w - 400) <= 4 and abs(h - 300) <= 4, out
    finally:
        proc.kill()
    proc = picker(rig, [])
    try:
        sheet_up(rig)
        rig.ipc("screenshot", "close")
        code, out = answered(proc)
        assert code != 0 and out == "", (code, out)
    finally:
        proc.kill()


def check_record_through_the_portal(rig):
    """With recording.portal, REGION records with gpu-screen-recorder
    through the portal, sound and mic mixed by its | form, and the file
    it writes is the one saved."""
    out = os.path.join(rig.dir, "recordings")
    log = os.path.join(rig.dir, "gsr-args")
    fake = os.path.join(rig.bin_dir, "gpu-screen-recorder")
    # (in Python, which takes SIGINT back: a job of the recorder's script
    # starts with it ignored, as gpu-screen-recorder's own handler does)
    with open(fake, "w") as f:
        f.write("#!%s\n" % sys.executable + "import signal, sys, time\n"
                "open(%r, 'w').write('\\n'.join(sys.argv[1:]))\n" % log +
                "out = sys.argv[sys.argv.index('-o') + 1]\n"
                "signal.signal(signal.SIGINT, lambda *a: sys.exit(0))\n"
                "open(out, 'w').write('data')\n"
                "while True:\n    time.sleep(0.1)\n")
    os.chmod(fake, 0o755)
    rig.write_config({"recording": {"directory": out, "hardware": False, "trimAfter": False, "portal": True}})
    rig.wait_probe("Config.recording.portal", True)
    try:
        rig.probe("(Recorder.region = true, Recorder.sound = true, Recorder.mic = true, Recorder.start(), true)")
        rig.wait_probe("Recorder.recording", True, 15)
        args = open(log).read().split("\n")
        assert args[:2] == ["-w", "portal"] and "default_output|default_input" in args and "cpu" in args, args
        assert "-g" not in args
        rig.probe("Recorder.stop()")
        rig.wait_probe("Recorder.running", False, 15)
        saved = rig.probe("Recorder.lastFile")
        assert saved.startswith(out) and os.path.getsize(saved) > 0, "no recording saved (%r)" % saved
    finally:
        rig.probe("(Recorder.stop(), Recorder.region = false, Recorder.sound = false, Recorder.mic = false, true)")
        os.remove(fake)
        rig.write_config({"recording": {"directory": out, "hardware": False, "trimAfter": False, "portal": False}})
