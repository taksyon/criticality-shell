# tools/rig/checks/check_look.py
"""The two looks (appearance.look, services/Look.qml; docs/dev/looks.md).
The control panel is the one surface that follows the setting: written to
shell.json with the panel out, it changes there and then, and back again to
the same picture; the rest of the shell does not change at all.
In the plain look nothing in it is cut off or too small to press, at every
text size and in both corners; its words are legible in every bundled
scheme; and it is worked by pointer and by keyboard: a key held down counts
once, the control it is on is in sight, and none is left with the keyboard
once the panel is shut."""

import json

RIG = {"group": "look", "timeout": 240, "size": (1280, 800)}

PANEL = "root.frame('').panels.controls"
# every item on show under the panel, as `i`
WALK = ("(() => { const out = []; const walk = i => { if (!i || i.visible === false || i.opacity === 0) return; %s;"
        " for (const k of (i.children || [])) walk(k);"
        " if (i.contentItem && !Array.prototype.includes.call(i.children || [], i.contentItem)) walk(i.contentItem); };"
        " walk(" + PANEL + "); return out; })()")


def _look(rig, look):
    rig.write_config({"appearance": {"look": look}})
    rig.wait_probe("[Config.appearance.look, %s.look.plain]" % PANEL, [look, look == "plain"], 15)


def _open(rig):
    # (the pointer off it, or what is under it is lit)
    rig.move(rig.size[0] // 3, rig.size[1] // 2)
    rig.ipc("controls", "open")
    rig.wait_plate("controls")


def _shut(rig):
    rig.ipc("controls", "close")
    rig.wait_plate("controls", False)


def _region(rig):
    """The panel's plate on the screen, whole pixels, a little over."""
    x, y, w, h = rig.probe("(c => [c.x + c.hitbox.x, c.y + c.hitbox.y, c.hitbox.width, c.hitbox.height])(%s)" % PANEL)
    left, top = max(0, int(x) - 2), max(0, int(y) - 2)
    return (left, top, min(rig.size[0], int(x + w) + 3) - left, min(rig.size[1], int(y + h) + 3) - top)


def _picture(rig):
    rig.settle(0.6)
    return rig.wait_still(_region(rig), 15)


def _texts(rig):
    return rig.probe(WALK % "if (typeof i.text === 'string' && i.look !== undefined && i.label !== undefined && i.text !== '') out.push(i.text)")


def check_look_switches_live_and_back(rig):
    """Plain and back with the panel out: no restart, no error line, the
    reactor's picture as it was, and its words in capitals only there. (The
    smooth edge of a curve may come out one step in 255 lighter when it is
    drawn again.)"""
    mark = rig.mark()
    assert rig.probe("Config.appearance.look") == "reactor", "the reactor look is the default"
    _open(rig)
    try:
        before, where = _picture(rig), _region(rig)
        assert rig.spot("objectName", "plainSheet") is None, "a plain sheet in the reactor look"
        assert rig.spot("text", "Aux bus") is not None
        for turn in range(2):
            _look(rig, "plain")
            rig.wait_for(lambda: rig.spot("objectName", "plainSheet"), 5, what="the plain sheet")
            _picture(rig)
            assert rig.probe(PANEL + ".isOpen") is True, "the panel went away at the change"
            words = _texts(rig)
            assert "Controls" in words and "Aux bus" not in words, words
            loud = rig.probe(WALK % "if (i.look !== undefined && i.font !== undefined && i.font.capitalization === Font.AllUppercase) out.push(i.text)")
            assert not loud, "in capitals in the plain look: %r" % loud
            shouted = [w for w in words if len(w) > 3 and w.isupper()]
            assert not shouted, "typed in capitals: %r" % shouted
            _look(rig, "reactor")
            rig.wait_for(lambda: rig.spot("objectName", "plainSheet") is None, 5, what="the plain sheet gone")
            _picture(rig)
            assert _region(rig) == where, "the plate came back at %r, not %r" % (_region(rig), where)
            rig.wait_for(lambda: rig.image(where).diff(before, 2) == 0, 5, what="the reactor's picture as it was")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _look(rig, "reactor")
        _shut(rig)


def check_only_a_dressed_surface_changes(rig):
    """The rest of the shell is the same picture in both looks: a bar panel
    with keys, switches and rods, and the calculator."""
    _shut(rig)
    pictures = {}
    try:
        for look in ("reactor", "plain"):
            _look(rig, look)
            rig.move(rig.size[0] // 2, rig.size[1] // 2)
            rig.ipc("bar", "open", "audio")
            rig.wait_plate("audio")
            rig.settle(1.0)
            w, h = rig.size
            audio = rig.wait_still((60, 60, w // 2 - 60, h - 120), 15)
            rig.ipc("panels", "dismiss")
            rig.wait_plate("audio", False)
            rig.ipc("calc", "open")
            rig.wait_plate("calc")
            rig.settle(1.0)
            calc = rig.wait_still((w // 2, 100, w // 2 - 20, h - 200), 15)
            rig.ipc("panels", "dismiss")
            rig.wait_plate("calc", False)
            pictures[look] = (audio, calc)
        for i, name in enumerate(("audio panel", "calculator")):
            off = pictures["plain"][i].diff(pictures["reactor"][i], 2)
            assert off == 0, "the %s is not done in the plain look, and changed in %d pixels" % (name, off)
    finally:
        rig.ipc("panels", "dismiss")
        _look(rig, "reactor")


# what is wrong with the panel as it is laid out: words that do not fit, a
# name under its state, a target under 36 px at the shell's scale
FAULTS = """(() => {
    const p = %s, out = [], texts = [];
    const box = i => { const a = i.mapToItem(null, 0, 0); return [a.x, a.y, a.x + i.width, a.y + i.height]; };
    let sheet = null;
    const walk = i => {
        if (!i || i.visible === false) return;
        if (i.objectName === 'plainSheet') sheet = box(i);
        if (typeof i.text === 'string' && i.look !== undefined && i.text !== '' && i.font !== undefined) {
            texts.push(i);
            if (i.truncated) out.push('cut off: ' + i.text);
        }
        if (i.activeFocusOnTab && Math.min(i.width, i.dormant === undefined ? i.height : 99) < Tokens.s(36))
            out.push('small: ' + (i.label || i.text || i.icon) + ' ' + i.width + 'x' + i.height);
        for (const k of (i.children || [])) walk(k);
        if (i.contentItem && !Array.prototype.includes.call(i.children || [], i.contentItem)) walk(i.contentItem);
    };
    walk(p);
    if (!sheet) return ['no sheet'];
    const boxes = texts.map(box);
    boxes.forEach((b, n) => {
        if (b[0] < sheet[0] + 8 || b[2] > sheet[2] - 8) out.push('past the sheet: ' + texts[n].text);
        for (let m = 0; m < n; m++) {
            const c = boxes[m];
            if (Math.min(b[2], c[2]) - Math.max(b[0], c[0]) > 1 && Math.min(b[3], c[3]) - Math.max(b[1], c[1]) > 3)
                out.push(texts[n].text + ' lies over ' + texts[m].text);
        }
    });
    const s = [p.width, p.height];
    if (sheet[0] < 0 || sheet[1] < 0 || sheet[2] > s[0] + p.x || sheet[3] > s[1] + p.y) out.push('off the screen: ' + sheet);
    return out;
})()""" % PANEL


def check_plain_panel_fits(rig):
    """At four text sizes, in the top and the bottom corner, at rest and
    with everything lit and opened: no words cut off or over each other,
    nothing past the sheet, no target too small."""
    faults = []
    mark = rig.mark()
    try:
        for side in ("left", "top"):
            # (the longer hours in one of them; the rows for turning the
            # screen: with a sensor in one, by hand in the other)
            rig.write_config({"bar": {"side": side, "clock": {"twentyFourHour": side == "left"}}, "tablet": {"output": "HEADLESS-1", "autoRotate": "never"}, "appearance": {"look": "plain"}})
            rig.wait_probe("Config.bar.side", side, 15)
            for scale in (0.85, 1, 1.35, 1.8):
                rig.write_config({"appearance": {"fontScale": scale}})
                rig.wait_probe("Config.appearance.fontScale", scale, 15)
                rig.settle(0.5)
                _open(rig)
                rig.settle(0.6)
                label = "%s bar, text %s: " % (side, scale)
                faults += [label + f for f in rig.probe(FAULTS)]
                rig.probe("(() => { Tablet.hasAccel = %s; Tablet.tabletMode = Tablet.locked = true; KeepAwake.set(-1); NightLight.setMode('on'); Network.vpnError = 'refused'; Notifs.setSilenced(true); return true; })()" % ("true" if side == "left" else "false"))
                for name in ("Keep awake", "Night light"):
                    rig.probe("(() => { root.find(%s, 'label', %s).expanded = true; return true; })()" % (PANEL, json.dumps(name)))
                rig.settle(0.6)
                faults += [label + "all lit: " + f for f in rig.probe(FAULTS)]
                rig.probe("(() => { Tablet.hasAccel = Tablet.tabletMode = Tablet.locked = false; KeepAwake.set(0); NightLight.setMode('auto'); Network.vpnError = ''; Notifs.setSilenced(false); return true; })()")
                _shut(rig)
        assert not faults, "\n".join(faults)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.write_config({"bar": {"side": "left", "clock": {"twentyFourHour": True}}, "tablet": {"output": "", "autoRotate": "tablet"}, "appearance": {"look": "reactor", "fontScale": 1}})
        rig.wait_probe("[Config.bar.side, Config.appearance.look, Config.appearance.fontScale]", ["left", "reactor", 1], 15)


def check_plain_colours_are_legible_in_every_scheme(rig):
    """Words 4.5:1 on what they are set on, marks and fills 3:1, in all of
    the bundled schemes."""
    faults = []
    try:
        for name in rig.probe("Object.keys(Colours.builtins)"):
            rig.probe("Colours.setScheme(%r)" % name)
            rig.wait_probe("Colours.current", name)
            rig.settle(0.1)
            got = rig.probe("(() => { const L = Look, c = (a, b) => Colours.contrast(a, b); return {"
                            "'text on a tile that is on': [c(L.text, L.tileOn), 4.5], 'text on a key': [c(L.text, L.key), 4.5],"
                            "'a state': [c(L.dim, L.tile), 4.5], 'a state that is on': [c(L.dim, L.tileOn), 4.5],"
                            "'an alarm': [c(L.alarm, L.tileAlarm), 4.5], 'ink on the active colour': [c(L.ink, L.active), 4.5],"
                            "'the active colour on a tile': [c(L.active, L.tile), 3], 'the warning on a tile': [c(L.warn, L.tile), 3] }; })()")
            faults += ["%s: %s is %.2f:1, not %s" % (name, what, have, want) for what, (have, want) in got.items() if have < want]
        assert not faults, "\n".join(faults)
    finally:
        rig.probe("Colours.setScheme(Colours.configured)")
        rig.wait_probe("Colours.picked", "")


# What has the keyboard, by its name. (By `focus`: `activeFocus` is false
# between two wtype runs, when sway's seat has no keyboard.)
FOCUS = ("(() => { let hit = null; const walk = i => { if (!i || i.visible === false) return; if (i.activeFocusOnTab && i.focus) hit = i;"
         " for (const k of (i.children || [])) walk(k);"
         " if (i.contentItem && !Array.prototype.includes.call(i.children || [], i.contentItem)) walk(i.contentItem); };"
         " walk(" + PANEL + "); return hit ? (hit.label || hit.text || hit.icon || hit.objectName || hit.widest || 'a slider') : ''; })()")


def _tab_to(rig, name):
    for _ in range(26):
        if rig.probe(FOCUS) == name:
            return
        rig.key("Tab")
    raise AssertionError("Tab never came to " + name)


def check_plain_panel_works(rig):
    """The tile is the switch, a row opens at a click, and the keyboard
    goes round: Tab to each control, Space to press it, Escape to go."""
    _look(rig, "plain")
    _open(rig)
    try:
        rig.settle(0.5)
        rig.click(*rig.spot("text", "Notifications"))
        rig.wait_probe("Notifs.silenced", True, 5)
        assert rig.spot("text", "Critical only") is not None
        rig.click(*rig.spot("text", "Notifications"))
        rig.wait_probe("Notifs.silenced", False, 5)
        rig.click(*rig.spot("text", "Keep awake"))
        at = rig.wait_for(lambda: rig.spot("text", "30m"), 5, what="keep awake's choices")
        rig.settle(0.5)
        rig.click(*at)
        rig.wait_probe("KeepAwake.minutes", 30, 5)
        rig.probe("(() => { KeepAwake.set(0); return true; })()")
        # (off them, with a click on nothing for the keyboard)
        rig.click(*rig.spot("text", "Controls"))
        seen = []
        for _ in range(20):
            rig.key("Tab")
            now = rig.probe(FOCUS)
            if now in seen:
                break
            seen.append(now)
        assert "" not in seen, "Tab left the panel: %r" % seen
        for name in ("settings", "Wi-Fi", "VPN", "Microphone", "Notifications", "recordKey", "Keep awake", "Night light"):
            assert name in seen, "Tab never came to %s: %r" % (name, seen)
        assert "Bluetooth" not in seen, "Tab stopped at a switch that is off for good"
        _tab_to(rig, "Notifications")
        rig.key("space")
        rig.wait_probe("Notifs.silenced", True, 5)
        rig.key("Return")
        rig.wait_probe("Notifs.silenced", False, 5)
        rig.key("Escape")
        rig.wait_plate("controls", False, 5)
    finally:
        rig.probe("(() => { KeepAwake.set(0); Notifs.setSilenced(false); return true; })()")
        _shut(rig)
        _look(rig, "reactor")


def check_plain_keyboard_leaves_nothing_behind(rig):
    """A key held down throws a switch once and not at every repeat; a
    choice made in a row that shuts gives the keyboard back to the row; and
    the panel, once shut, keeps no control that a key could still press."""
    _look(rig, "plain")
    rig.probe("(() => { root.make(%s); return true; })()" % json.dumps(
        "import QtQml\nimport qs.services\nConnections { objectName: 'lookFlips'; target: Notifs; property int n: 0\n"
        "function onSilencedChanged() { n++ } }"))
    _open(rig)
    try:
        rig.settle(0.5)
        rig.click(*rig.spot("text", "Controls"))
        _tab_to(rig, "Notifications")
        rig._wtype(["-P", "space", "-s", "1500", "-p", "space"])
        rig.settle(0.3)
        flips = rig.probe("root.made.find(o => o.objectName === 'lookFlips').n")
        assert flips == 1, "Space held down threw the switch %d times" % flips
        rig.probe("(() => { Notifs.setSilenced(false); return true; })()")
        _tab_to(rig, "Keep awake")
        rig.key("Return")
        rig.settle(0.5)
        _tab_to(rig, "30m")
        rig.key("space")
        rig.wait_probe("KeepAwake.minutes", 30, 5)
        rig.settle(0.5)
        assert rig.probe(FOCUS) == "Keep awake", "after a choice the keyboard is on %r" % rig.probe(FOCUS)
        _tab_to(rig, "Notifications")
        rig.key("Escape")
        rig.wait_plate("controls", False, 5)
        # (a panel that has the keyboard and takes no key of its own)
        rig.ipc("bar", "open", "audio")
        rig.wait_plate("audio")
        rig.key("space")
        rig.settle(0.3)
        assert rig.probe("Notifs.silenced") is False, "Space on the audio panel threw a switch of the panel that is shut"
    finally:
        rig.ipc("panels", "dismiss")
        rig.probe("(() => { KeepAwake.set(0); Notifs.setSilenced(false); return true; })()")
        _shut(rig)
        _look(rig, "reactor")


# where the control the keyboard is on lies, and the sheet's two ends
IN_SIGHT = """(() => {
    let hit = null, sheet = null;
    const walk = i => {
        if (!i || i.visible === false) return;
        if (i.activeFocusOnTab && i.focus) hit = i;
        if (i.objectName === 'plainSheet') sheet = i;
        for (const k of (i.children || [])) walk(k);
        if (i.contentItem && !Array.prototype.includes.call(i.children || [], i.contentItem)) walk(i.contentItem);
    };
    walk(%s);
    const y = i => i.mapToItem(null, 0, 0).y;
    return [y(hit), y(hit) + Math.min(hit.height, Tokens.s(60)), y(sheet), y(sheet) + sheet.height];
})()""" % PANEL


def check_plain_keyboard_scrolls_the_panel(rig):
    """Where the rows are taller than the screen, the control Tab comes to
    is brought into sight, both on the way down and back at the top."""
    rig.write_config({"appearance": {"look": "plain", "fontScale": 1.8}})
    rig.wait_probe("[Config.appearance.look, Config.appearance.fontScale]", ["plain", 1.8], 15)
    _open(rig)
    try:
        for name in ("Keep awake", "Night light"):
            rig.probe("(() => { root.find(%s, 'label', %s).expanded = true; return true; })()" % (PANEL, json.dumps(name)))
        rig.settle(0.6)
        assert rig.probe(PANEL + ".bodyHeight") < 760, "the panel fits: this shows nothing"
        rig.click(*rig.spot("text", "Controls"))
        for n in range(26):
            rig.key("Tab")
            top, bottom, start, end = rig.probe(IN_SIGHT)
            assert start <= top and bottom <= end, "%s (Tab %d) is at %d to %d, the sheet at %d to %d" % (rig.probe(FOCUS), n + 1, top, bottom, start, end)
    finally:
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.wait_probe("Config.appearance.fontScale", 1, 15)
        _shut(rig)
        _look(rig, "reactor")
