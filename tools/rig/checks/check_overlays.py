# tools/rig/checks/check_overlays.py
"""The windows laid over a whole screen (components/OverlayWindow.qml):
what each one asks the compositor for, read from the shell's own Wayland
traffic. All of them share the window's setup, so what is not shared is
held here: the layer's name, whether it takes the keyboard (the password
plate always does, the vigilance plate never), where it takes the pointer,
and the screens it is on."""

import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_sounds as sounds  # noqa: E402
from rig import REPO, on_rig, static  # noqa: E402

RIG = {"group": "overlays", "env": {"WAYLAND_DEBUG": "client"},
       "config": {"appearance": {"animationSpeed": 0}, "recording": {"sharePicker": True}}}

# zwlr_layer_shell_v1's numbers: the overlay layer, all four anchors, and
# keyboard_interactivity
OVERLAY, ALL_EDGES, NO_KEYS, EXCLUSIVE = 3, 15, 0, 1


def _call(target, up, down):
    return lambda rig: rig.ipc(target, up), lambda rig: rig.ipc(target, down)


def _ask_to_share(rig):
    ask = os.path.join(rig.run_dir, "criticality-share-ask.overlays")
    os.makedirs(ask, exist_ok=True)
    for name, text in (("windows", "12[HC>]foot[HT>]a title[HE>]13[HA>]"), ("outputs", "10:HEADLESS-1:0:0:1800:1125;"), ("workspaces", "3:web:7;")):
        with open(os.path.join(ask, name), "w") as f:
            f.write(text)
    assert rig.ipc("sharePicker", "ask", ask) == "up"


# the file under modules/: its layer's name, how it is brought up and put
# away, whether it takes the keys, and whether there is one on each screen
# (where only the focused one's ever takes them) or one alone
OVERLAYS = {
    "idle/Vigilance": ("vigilance", _call("idle", "test", "cancel"), NO_KEYS, True),
    "switcher/Switcher": ("switcher", _call("switcher", "open", "close"), EXCLUSIVE, False),
    "mimic/MimicPanel": ("mimic", _call("mimic", "open", "close"), EXCLUSIVE, True),
    "fuelmap/FuelMapWindow": ("fuelmap", _call("fuelmap", "open", "close"), EXCLUSIVE, False),
    "cheatsheet/Cheatsheet": ("cheatsheet", _call("cheatsheet", "open", "close"), EXCLUSIVE, False),
    "sharepicker/SharePlate": ("share-picker", (_ask_to_share, lambda rig: rig.ipc("sharePicker", "cancel")), EXCLUSIVE, False),
    # (no polkit in a rig: the plate as it stands a moment after a grant,
    # with no request, so nothing typed goes anywhere)
    "polkit/AuthPlate": ("polkit", (lambda rig: rig.probe("(Polkit.closing = true)"), lambda rig: rig.probe("(Polkit.closing = false)")), EXCLUSIVE, False),
}


@static
def check_every_overlay_has_a_row():
    """Each file rooted in OverlayWindow is in the table above, and says
    its own layer's name and what it does with the keyboard."""
    top = os.path.join(REPO, "modules")
    found = {}
    for folder, _dirs, names in os.walk(top):
        for name in names:
            if name.endswith(".qml"):
                with open(os.path.join(folder, name)) as f:
                    text = f.read()
                if re.search(r"^\s*OverlayWindow \{", text, re.M):
                    found[os.path.relpath(os.path.join(folder, name), top)[:-4]] = text
    assert sorted(found) == sorted(OVERLAYS), sorted(set(found) ^ set(OVERLAYS))
    for name, text in found.items():
        assert 'WlrLayershell.namespace: "criticality-%s"' % OVERLAYS[name][0] in text, name
        assert "WlrLayershell.keyboardFocus: " in text, name + " does not say whether it takes the keys"


def _surfaces(text, namespace):
    """The layer surfaces of that name the shell asked for in `text`, each
    {"output", "layer", "sent": [(request, its arguments)]} up to its end."""
    out = []
    ids = {}
    for line in text.splitlines():
        m = re.search(r"-> zwlr_layer_shell_v1[#@]\d+\.get_layer_surface\(new id zwlr_layer_surface_v1[#@](\d+), wl_surface[#@](\d+), (\S+), (\d+), \"([^\"]*)\"", line)
        if m:
            made = {"output": m[3], "layer": int(m[4]), "sent": []}
            ids["zwlr_layer_surface_v1", m[1]] = ids["wl_surface", m[2]] = made
            if m[5] == "criticality-" + namespace:
                out.append(made)
            continue
        m = re.search(r"-> (zwlr_layer_surface_v1|wl_surface)[#@](\d+)\.(\w+)\((.*)\)", line)
        if m and (m[1], m[2]) in ids:
            ids[m[1], m[2]]["sent"].append((m[3], m[4]))
            if m[3] == "destroy":
                del ids[m[1], m[2]]
    return out


def _up(rig, name, screens):
    """The overlay up, drawn, on that many screens, and away again: its
    surfaces, each as {"output", "keys", ...} with what was asked before the
    window was first shown."""
    namespace, (up, down), _keys, _each = OVERLAYS[name]
    mark = rig.mark()

    def drawn():
        got = _surfaces(rig.log(since=mark), namespace)
        return got if len(got) >= screens and all(any(r == "attach" for r, _ in s["sent"]) for s in got) else None

    up(rig)
    try:
        got = rig.wait_for(drawn, 10, what=name + " drawn")
        rig.settle(0.5)
        got = _surfaces(rig.log(since=mark), namespace)
    finally:
        down(rig)
        rig.wait_for(lambda: all(("destroy", "") in s["sent"] for s in _surfaces(rig.log(since=mark), namespace)), 10, what=name + " gone")
    assert len(got) == screens, "%s: %d windows, not %d" % (name, len(got), screens)
    for s in got:
        assert s["layer"] == OVERLAY, (name, s)
        first = [r for r, _ in s["sent"]].index("commit")
        asked = dict(s["sent"][:first])
        assert int(asked["set_anchor"]) == ALL_EDGES and asked["set_exclusive_zone"] == "-1", (name, asked)
        # (set before it is shown, and never another way while it is up)
        s["keys"] = {int(a) for r, a in s["sent"] if r == "set_keyboard_interactivity"}
        assert int(asked["set_keyboard_interactivity"]) in s["keys"] and len(s["keys"]) == 1, (name, s["keys"])
        s["keys"] = s["keys"].pop()
        assert not [a for r, a in s["sent"] if r == "set_input_region" and a != "nil"], name + " lets the pointer through"
    return got


def check_what_each_overlay_asks_for(rig):
    """On one screen: each comes up with its own name on the overlay layer,
    over the whole screen and every clear edge, takes the pointer all over,
    and takes the keyboard (or never does) from before it is shown."""
    mark = rig.mark()
    for name, (_ns, _call_, keys, _each) in OVERLAYS.items():
        (one,) = _up(rig, name, 1)
        assert one["keys"] == keys, "%s: keyboard %d, not %d" % (name, one["keys"], keys)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_the_password_plate_has_the_keys_at_once(rig):
    """No click first: a key pressed as the plate stands is the plate's
    (Escape is heard refusing), and a click beside it leaves it up."""
    sounds._ready(rig)
    rig.probe("(Polkit.closing = true)")
    try:
        rig.settle(0.8)
        rig.key("Escape")
        sounds._expect(rig, ["dismiss"], "Escape on the password plate", 0.3)
        rig.click(300, 300)
        rig.settle(0.3)
        assert rig.probe("Polkit.shown") is True
        sounds._ready(rig)
        rig.key("Escape")
        sounds._expect(rig, ["dismiss"], "Escape after a click beside the plate", 0.3)
    finally:
        rig.probe("(Polkit.closing = false)")


@on_rig(env={"WAYLAND_DEBUG": "client", "FAKE_HYPRLAND_MONITOR": "HEADLESS-2"})
def check_overlays_come_up_on_the_focused_screen(rig):
    """Two screens, the second the focused one: what comes up once is on
    that one and not on the first there is; what is on each has the
    keyboard on that one alone."""
    rig.swaymsg("create_output")
    rig.wait_probe("Quickshell.screens.map(s => s.name)", ["HEADLESS-1", "HEADLESS-2"])
    rig.wait_probe("Hyprland.focusedMonitor?.name ?? ''", "HEADLESS-2")
    rig.settle(1.0)
    both = [s["output"] for s in _up(rig, "idle/Vigilance", 2)]
    assert len(set(both)) == 2, both
    second = {s["output"]: s["keys"] for s in _up(rig, "mimic/MimicPanel", 2)}
    assert sorted(second.values()) == [NO_KEYS, EXCLUSIVE], second
    focused = next(o for o, keys in second.items() if keys == EXCLUSIVE)
    for name, (_ns, _call_, keys, each) in OVERLAYS.items():
        if not each:
            (one,) = _up(rig, name, 1)
            assert (one["output"], one["keys"]) == (focused, keys), "%s came up on the wrong screen, or without its keys" % name
