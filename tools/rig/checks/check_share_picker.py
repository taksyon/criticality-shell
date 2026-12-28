# tools/rig/checks/check_share_picker.py
"""The screen-share picker (hypr/share-picker.sh, services/SharePicker.qml,
modules/sharepicker/SharePlate): run as xdg-desktop-portal-hyprland runs
it, with the lists in its environment, the script brings the shell's plate
up and prints what is picked there in the portal's words: a screen, a
window, a workspace, a region, with the restore token or without; a
refusal prints nothing; and Hyprland's own picker comes instead with
recording.sharePicker off, a request up already, no shell to ask or one
that has forgotten. The portal itself is not run."""

import glob
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_sounds as sounds  # noqa: E402

RIG = {"group": "share-picker", "renderer": "gles2", "config": {"recording": {"sharePicker": True}}}

SCREEN = "HEADLESS-1"
WINDOWS = [(4294967001, "firefox", "A page [1] <b>bold</b>, that is long enough to be cut off", 0x5A5A00000001),
           (12, "foot", "~/Dev: zsh", 0x5A5A00000002), (13, "no.such.app", "", 0)]
NAMED = "dév:1;"
STOCK = "THE STOCK PICKER"


def _env(rig, shell=True):
    """The environment the portal gives its picker, with a stand-in for
    Hyprland's own and the rig's crit-shell on PATH."""
    tools = os.path.join(rig.dir, "share-bin")
    os.makedirs(tools, exist_ok=True)
    stock = os.path.join(tools, "hyprland-share-picker")
    with open(stock, "w") as f:
        f.write("#!/bin/sh\necho '%s' \"$@\"\n" % STOCK)
    os.chmod(stock, 0o755)
    lone = os.path.join(tools, "crit-shell")
    if os.path.lexists(lone):
        os.remove(lone)
    if shell:
        os.symlink(rig.wrapper, lone)
    else:
        with open(lone, "w") as f:
            f.write("#!/bin/sh\nexit 255\n")
        os.chmod(lone, 0o755)
    env = dict(rig.env())
    size = _size(rig)
    env.update({
        "PATH": tools + ":" + env["PATH"],
        "XDPH_WINDOW_SHARING_LIST": "".join("%d[HC>]%s[HT>]%s[HE>]%d[HA>]" % w for w in WINDOWS),
        "XDPH_OUTPUT_SHARING_LIST": "%d:%s:0:0:%d:%d;" % (len(SCREEN), SCREEN, *size),
        "XDPH_WORKSPACE_SHARING_LIST_V2": "3:web:7;%d:%s:18446744073709551615;" % (len(NAMED.encode()), NAMED),
    })
    return env


def _run(rig, *args, shell=True):
    return subprocess.Popen(["bash", os.path.join(rig.shell_dir, "hypr", "share-picker.sh"), *args], env=_env(rig, shell),
                            stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)


def _ask(rig, *args):
    """The script started, and the plate up and drawn."""
    p = _run(rig, *args)
    rig.wait_probe("SharePicker.up", True)
    rig.settle(0.8)
    return p


def _click(rig, name):
    rig.settle(0.3)
    rig.click(*rig.wait_for(lambda: rig.spot("objectName", name, top="SharePicker.card"), what=name))
    rig.settle(0.2)


def _said(p, code=0):
    out, err = p.communicate(timeout=15)
    assert p.returncode == code, (p.returncode, out, err)
    return out


def _none_left(rig):
    rig.wait_probe("SharePicker.up", False)
    left = glob.glob(os.path.join(rig.run_dir, "criticality-share-ask.*"))
    assert not left, left


def _size(rig):
    return rig.probe("[Quickshell.screens[0].width, Quickshell.screens[0].height]")


def check_a_request_is_heard(rig):
    """The plate coming up is announced, once."""
    sounds._ready(rig)
    p = _ask(rig)
    try:
        sounds._expect(rig, ["advisory"], "a program asks to see the screen", 0.2)
    finally:
        rig.key_until("Escape", lambda: not rig.probe("SharePicker.up"), what="the request refused")
        p.communicate(timeout=15)
    _none_left(rig)


def check_share_a_screen_a_window_and_a_workspace(rig):
    mark = rig.mark()
    p = _ask(rig)
    rig.shot("share-screen")
    # a stray Enter, meant for the program under it, shares nothing
    rig.key("Return")
    rig.settle(0.3)
    assert p.poll() is None and rig.probe("SharePicker.up") is True, "an Enter with nothing picked shared something"
    rig.key("Right")
    rig.wait_probe("SharePicker.picked", "screen:" + SCREEN)
    rig.key("Return")
    assert _said(p) == "[SELECTION]/screen:%s\n" % SCREEN
    _none_left(rig)

    # a window, by the pointer, allowed a token
    p = _ask(rig)
    _click(rig, "shareKind-window")
    # the titles are only words, whatever is in them; one without has its class
    assert rig.probe("SharePicker.windows.map(w => w.title).sort()") == sorted([WINDOWS[0][2], WINDOWS[1][2], "no.such.app"])
    _click(rig, "shareTile-window:%d" % WINDOWS[0][0])
    rig.wait_probe("SharePicker.picked", "window:%d" % WINDOWS[0][0])
    _click(rig, "shareToken")
    rig.wait_probe("SharePicker.token", True)
    rig.shot("share-window")
    _click(rig, "shareGo")
    assert _said(p) == "[SELECTION]r/window:%d\n" % WINDOWS[0][0]

    # the token by default (screencopy:allow_token_by_default), taken off;
    # a workspace, its name as it is and its id whole
    p = _ask(rig, "--allow-token")
    assert rig.probe("SharePicker.token") is True
    rig.key("t")
    assert rig.probe("SharePicker.workspaces.map(w => w.title)") == ["web", NAMED]
    rig.key("3")
    rig.key("Right")
    rig.wait_probe("SharePicker.picked", "workspace-id:7")
    rig.key("Right")
    rig.wait_probe("SharePicker.picked", "workspace-id:18446744073709551615")
    rig.key("Return")
    assert _said(p) == "[SELECTION]/workspace-id:18446744073709551615\n"
    _none_left(rig)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_share_a_region(rig):
    """DRAW A REGION: the plate out of the way, slurp over the screen; the
    box drawn is picked, and shared only then."""
    mark = rig.mark()
    p = _ask(rig)
    rig.key("4")
    rig.settle(0.3)
    rig.shot("share-region")
    rig.key("space")
    rig.wait_probe("SharePicker.drawing", True)
    rig.settle(0.8)
    rig.drag((300, 300), (700, 600))
    rig.wait_probe("SharePicker.drawing", False)
    picked = rig.probe("SharePicker.picked")
    m = re.match(r"^region:%s@(\d+),(\d+),(\d+),(\d+)$" % SCREEN, picked)
    assert m and all(abs(int(g) - w) <= 2 for g, w in zip(m.groups(), (300, 300, 400, 300))), picked
    assert p.poll() is None, "shared before it was asked to"
    # Escape in slurp leaves the box there was
    rig.key("space")
    rig.wait_probe("SharePicker.drawing", True)
    rig.settle(0.8)
    rig.key("Escape")
    rig.wait_probe("SharePicker.drawing", False)
    assert rig.probe("[SharePicker.up, SharePicker.picked]") == [True, picked]
    rig.settle(0.5)
    rig.key("Return")
    assert _said(p) == "[SELECTION]/%s\n" % picked
    _none_left(rig)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_share_refused(rig):
    """Escape and a click off the plate: nothing printed, and a failure."""
    p = _ask(rig)
    rig.key("Escape")
    assert _said(p, 1) == ""
    # (the same answer twice running, too: it has to be told each time)
    p = _ask(rig)
    rig.click(20, _size(rig)[1] - 20)
    assert _said(p, 1) == ""
    _none_left(rig)


def check_share_falls_back_to_the_stock_picker(rig):
    """Whatever keeps the shell from answering, Hyprland's own picker asks,
    with the arguments the portal gave, and nothing is left behind."""
    stock = STOCK + " --allow-token\n"
    # no shell
    assert _said(_run(rig, "--allow-token", shell=False)) == stock
    # a request up already: it stays up
    p = _ask(rig)
    assert _said(_run(rig, "--allow-token")) == stock
    assert rig.probe("SharePicker.up") is True
    # the shell has forgotten it (restarted): the stock one within a few seconds
    rig.probe("SharePicker.put()")
    assert _said(p) == STOCK + "\n"
    # the portal stops the script: the plate goes
    p = _ask(rig)
    p.terminate()
    p.communicate(timeout=15)
    _none_left(rig)
    # turned off
    rig.write_config({"recording": {"sharePicker": False}})
    rig.wait_probe("Config.recording.sharePicker", False)
    try:
        assert _said(_run(rig, "--allow-token")) == stock
        assert rig.probe("SharePicker.up") is False
    finally:
        rig.write_config({"recording": {"sharePicker": True}})
        rig.wait_probe("Config.recording.sharePicker", True)
    _none_left(rig)
    # nor does it read a directory that is not the script's
    assert rig.ipc("sharePicker", "ask", "/tmp") == "no such request"
