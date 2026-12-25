# tools/rig/checks/check_rig.py
"""The rig's own hands: keys, the pointer, the stand-in commands, a restart,
and the shell's sandbox. These are checks of the rig more than of the
shell: when one fails, look at tools/rig first."""

import json
import os
import random
import shutil
import subprocess
import sys
import tempfile
import time

import rig as rigmod
from rig import NSCD_DIRS, Image, Rig, RigError, Skip, static
from vptr import VirtualPointer

RIG = {}

# the launcher on the default rig (1800x1125, the bar on the left): a spot
# in its list, and the box around the whole panel
LAUNCHER_SPOT = (900, 900)
LAUNCHER_BOX = (560, 650, 680, 470)


def check_keyboard(rig):
    """Typed text and keys reach a panel once it has been clicked."""
    rig.ipc("launcher", "open")
    rig.wait_probe("ShellState.launcherOpen", True)
    rig.settle(0.8)
    # sway hands an on-demand layer surface the keyboard only on a click
    rig.click(*LAUNCHER_SPOT)
    before = rig.image(LAUNCHER_BOX)
    rig.type("zzzzzz")
    rig.settle(0.5)
    changed = rig.image(LAUNCHER_BOX).diff(before)
    assert changed > 100, "typing changed only %d pixels of the launcher" % changed
    rig.key("Escape")
    rig.wait_probe("ShellState.launcherOpen", False, 5)
    # (the launcher keeps a line put away: the next check starts on none)
    rig.probe("root.panel('launcher', '').forget()")


def check_pointer(rig):
    """A click on a workspace's hexagon is a dispatch to Hyprland."""
    rig.ctl("workspace", 1)
    rig.wait_probe("Hyprland.focusedWorkspace.id", 1)
    n = len(rig.dispatches())
    # the third hexagon of the bar on the left edge
    rig.click(26, 165)
    sent = rig.wait_for(lambda: rig.dispatches(n), 5, what="a dispatch")
    assert sent == ['hl.dsp.focus({ workspace = "3" })'], sent
    rig.wait_probe("Hyprland.focusedWorkspace.id", 3)


def check_pointer_comes_up_every_time(rig):
    """A new virtual pointer finds sway's pointer manager every time. Its
    list of globals could come back before the pointer had asked for the
    end of the list, and was thrown away: one try in some forty failed
    with "the compositor has no zwlr_virtual_pointer_manager_v1"."""
    failed = 0
    for _ in range(150):
        try:
            p = VirtualPointer(os.path.join(rig.run_dir, rig.wayland), rig.size[0], rig.size[1])
            p.sock.close()
        except RuntimeError:
            failed += 1
    assert failed == 0, "%d of 150 pointers found no pointer manager" % failed


def check_stand_ins(rig):
    """Suspend ends at the stand-in systemctl, and claude is the fake one."""
    n = len(rig.stub_calls("systemctl"))
    rig.probe("Session.suspend()")
    calls = rig.wait_for(lambda: [c for c in rig.stub_calls("systemctl")[n:] if not c["passed"]], 10, what="the suspend command")
    assert calls[0]["args"] == ["suspend"], calls
    assert rig.ipc("assistant", "ask", "hello from a check") == "sent"
    asked = rig.wait_for(rig.claude_calls, 20, what="the fake claude to be asked")
    assert asked[-1]["text"] == "hello from a check", asked
    rig.ipc("assistant", "close")


def check_restart(rig):
    """A killed shell comes back from the tree, with its settings."""
    rig.write_config({"bar": {"clock": {"showSeconds": False}}})
    rig.wait_probe("Config.bar.clock.showSeconds", False)
    old = rig.shell_pid()
    new = rig.restart_shell("KILL")
    assert new != old and rig.shell_pid() == new
    assert rig.probe("Config.bar.clock.showSeconds") is False
    mark = rig.mark()
    time.sleep(2)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    rig.write_config({"bar": {"clock": {"showSeconds": True}}})
    rig.wait_probe("Config.bar.clock.showSeconds", True)


# Run inside the namespaces of a process (its pid the first argument): its
# user namespace first, which gives the rights to join the others. Prints
# what names resolve to there, and whether nsncd's socket is in sight.
INSIDE = r"""
import json, os, socket, sys
pid = sys.argv[1]
for ns, flag in (("user", os.CLONE_NEWUSER), ("mnt", os.CLONE_NEWNS), ("net", os.CLONE_NEWNET)):
    fd = os.open("/proc/%s/ns/%s" % (pid, ns), os.O_RDONLY)
    os.setns(fd, flag)
    os.close(fd)
os.chdir("/")
def look(name):
    try:
        return sorted({a[4][0] for a in socket.getaddrinfo(name, 80)})
    except OSError as e:
        return "fails: %s" % e
print(json.dumps({"example.com": look("example.com"), "localhost": look("localhost"),
                  "nscd": [d for d in sys.argv[2:] if os.path.exists(os.path.join(d, "socket"))]}))
"""


def check_sandbox_looks_nothing_up(rig):
    """The shell's sandbox has no network and no name service: a name
    from outside doesn't resolve there (nsncd's socket, a file, reached
    the machine's DNS from any network namespace), localhost does."""
    if not hasattr(os, "setns"):
        raise Skip("this Python has no os.setns")
    pid = rig.shell_pid()
    for ns in ("net", "mnt"):
        assert os.readlink("/proc/%d/ns/%s" % (pid, ns)) != os.readlink("/proc/self/ns/" + ns), "the shell shares the runner's %s namespace" % ns
    r = subprocess.run([sys.executable, "-I", "-c", INSIDE, str(pid)] + list(NSCD_DIRS), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                       stderr=subprocess.STDOUT, text=True, timeout=30)
    assert r.returncode == 0, r.stdout
    seen = json.loads(r.stdout.strip().splitlines()[-1])
    assert seen["nscd"] == [], "nsncd's socket is in sight of the shell: %s" % seen
    assert isinstance(seen["example.com"], str) and seen["example.com"].startswith("fails"), "example.com resolves in the shell's sandbox: %s" % seen
    assert "127.0.0.1" in seen["localhost"] or "::1" in seen["localhost"], "localhost doesn't resolve in the shell's sandbox: %s" % seen


def _diff_by_hand(a, b, tolerance):
    """Image.diff as it was written first, a pixel at a time."""
    n = 0
    for i in range(0, len(a.data), 3):
        pa, pb = a.data[i:i + 3], b.data[i:i + 3]
        if pa != pb and max(abs(pa[0] - pb[0]), abs(pa[1] - pb[1]), abs(pa[2] - pb[2])) > max(0, tolerance):
            n += 1
    return n


@static
def check_image_diff_counts_as_by_hand():
    """Image.diff counts the same pixels as a pixel-by-pixel count, at
    every tolerance the checks use and at the edges (0, 254, 255, more),
    on pictures of odd sizes and with every kind of change."""
    rnd = random.Random(7)
    wrong = []
    for trial in range(120):
        w, h = rnd.randint(1, 70), rnd.randint(1, 50)
        a = bytearray(rnd.randbytes(w * h * 3))
        b = bytearray(a)
        for _ in range(rnd.randint(0, w * h)):
            i = rnd.randrange(len(b))
            b[i] = rnd.choice([rnd.randrange(256), max(0, min(255, b[i] + rnd.randint(-40, 40))), 0, 255])
        ia, ib = Image(w, h, bytes(a)), Image(w, h, bytes(b))
        for t in (0, 1, 23, 24, 25, 60, 254, 255, 300, -1):
            got, want = ia.diff(ib, t), _diff_by_hand(ia, ib, t)
            if got != want:
                wrong.append((w, h, t, got, want))
    # a screen's worth, with a plate's block changed
    w, h = 1750, 300
    a = rnd.randbytes(w * h * 3)
    b = bytearray(a)
    for y in range(40, 260):
        o = (y * w + 300) * 3
        b[o:o + 900 * 3] = rnd.randbytes(900 * 3)
    ia, ib = Image(w, h, a), Image(w, h, bytes(b))
    for t in (0, 24):
        got, want = ia.diff(ib, t), _diff_by_hand(ia, ib, t)
        if got != want:
            wrong.append((w, h, t, got, want))
    assert not wrong, "Image.diff and the count by hand differ (w, h, tolerance, diff, by hand): %s" % wrong[:5]


@static
def check_no_key_to_a_locked_rig():
    """A rig that was locked through its own IPC is sent no key: type,
    key and key_until raise, in the Rig that locked it and in any that
    attaches to it later. The lock screen's passkey goes to the real PAM
    for the real user: it is the one thing in a rig that reaches the
    real account. No rig is started and nothing is typed: a made-up
    scratch dir, and stand-ins for the IPC call and for wtype."""
    tmp = tempfile.mkdtemp(prefix="crit-rig-check-", dir=rigmod.tmp_base())
    real = rigmod.tool
    try:
        with open(os.path.join(tmp, "rig.json"), "w") as f:
            json.dump({"size": [800, 600], "scale": 1, "lua": True, "network": False, "system_bus": False, "probe": True, "wayland": "wayland-none",
                       "swaysock": os.path.join(tmp, "no-sway"), "tools_bin": "", "pkg": None}, f)
        asked = []
        typed = []

        def no_wtype(name):
            typed.append(name)
            return "/nonexistent/" + name

        rigmod.tool = no_wtype
        rig = Rig(attach=tmp)
        rig._ipc_raw = lambda args, **more: asked.append(args) or subprocess.CompletedProcess(args, 0, "true\n", "")
        # (asking whether it is locked does not lock it)
        rig.ipc("lock", "isLocked")
        assert not rig.locked() and not os.path.exists(os.path.join(tmp, rigmod.LOCKED_FLAG))
        rig.ipc("lock", "lock")
        assert asked[-1] == ["call", "lock", "lock"] and rig.locked(), asked
        assert Rig(attach=tmp).locked(), "a Rig attached to a locked rig does not know it is locked"
        for name, press in (("type", lambda r: r.type("passkey", enter=True)), ("key", lambda r: r.key("Return")),
                            ("key_until", lambda r: r.key_until("a", lambda: True))):
            for r in (rig, Rig(attach=tmp)):
                try:
                    press(r)
                except RigError as e:
                    assert "locked rig" in str(e), e
                else:
                    raise AssertionError("Rig.%s sent a key to a locked rig" % name)
        assert typed == [], "wtype was looked for on a locked rig: %s" % typed
    finally:
        rigmod.tool = real
        shutil.rmtree(tmp, ignore_errors=True)
