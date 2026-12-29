// services/Hypr.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.config

// Hyprland state and dispatchers. Hyprland 0.57+ with a Lua config takes Lua
// dispatch expressions (hl.dsp.*); older / hyprlang configs take the classic
// "workspace 3" form. Quickshell tells us which via Hyprland.usingLua.
Singleton {
    id: root

    readonly property bool available: !!Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
    readonly property var workspaces: Hyprland.workspaces
    readonly property var monitors: Hyprland.monitors
    readonly property HyprlandMonitor focusedMonitor: Hyprland.focusedMonitor
    readonly property HyprlandWorkspace focusedWorkspace: Hyprland.focusedWorkspace
    readonly property HyprlandToplevel activeToplevel: {
        const t = Hyprland.activeToplevel;
        // Hyprland keeps reporting the last window after its workspace empties
        if (!t || (focusedWorkspace && t.workspace !== focusedWorkspace && !isSpecial(t.workspace)))
            return null;
        return t;
    }

    // keyboard layout, short form ("US", "DE", ...)
    property string kbLayout: ""
    property string kbLayoutFull: ""

    // the submap in force (a key layer locked on in the compositor); ""
    // for none
    property string submap: ""

    // appearance.blur: Hyprland blurs what shows through the shell's
    // see-through panels (only while appearance.transparency is above 0).
    // The layer rule is made over `hyprctl eval` and kept in a Lua global,
    // so it can be switched off again; a config reload starts Hyprland's Lua
    // afresh and drops it, so it's made again after one. Needs a Lua config
    // (Hyprland 0.57+); with hyprland.conf, add a layerrule yourself.
    readonly property bool blurWanted: Config.appearance.blur && Config.appearance.transparency > 0

    onBlurWantedChanged: applyBlur()
    Component.onCompleted: {
        applyHeld();
        applyLayout();
    }

    // Whether Hyprland reads a Lua config. Hyprland.usingLua is not known
    // yet in Component.onCompleted (Quickshell asks Hyprland, and the
    // answer comes a moment later without a signal), and Reserved asks it
    // by an eval of its own: either one saying yes is enough
    function takesLua(): bool {
        return Hyprland.usingLua || Reserved.compositor;
    }

    // Everything here that waits for takesLua(): sent as the shell starts
    // (which sends nothing yet, see above), again once Hyprland has
    // answered Reserved's question (Quickshell's, asked first, is answered
    // by then), and after every config reload. Without the second a login
    // left Hyprland at its config's own blur, borders, plugin options and
    // pointer speed until a setting changed or the config was read again
    function applyHeld(): void {
        applyBlur();
        applyBorders();
        if (AppColours.on || coloursOwed)
            applyColours();
        applyScram();
        applyFocus();
        applyPalm();
        applyShape();
        applyPointer();
        applyLinks();
    }

    Connections {
        target: Reserved

        function onDecidedChanged(): void {
            root.applyHeld();
        }
    }

    function applyBlur(): void {
        if (!available || !takesLua())
            return;
        Quickshell.execDetached(["hyprctl", "eval", blurWanted
            ? "_G.criticalityBlur = _G.criticalityBlur or hl.layer_rule({ name = \"criticality-blur\", "
              + "match = { namespace = \"^criticality-(shell|cheatsheet)$\" }, blur = true, ignore_alpha = 0.05 }); "
              + "_G.criticalityBlur:set_enabled(true)"
            : "if _G.criticalityBlur then _G.criticalityBlur:set_enabled(false) end"]);
    }

    // appearance.windowBorders: window borders in the frame's line colour,
    // the focused window's a brighter shade (the borders only: shadows are
    // left as the config has them).
    // Set over `hyprctl eval` like the blur, and again after a reload;
    // switched off, a reload puts the config's own colours back.
    readonly property bool bordersWanted: Config.appearance.windowBorders
    function rgba(c: color, a: int): string {
        const h = v => Math.round(Math.max(0, Math.min(1, v)) * 255).toString(16).padStart(2, "0");
        return `rgba(${h(c.r)}${h(c.g)}${h(c.b)}${a.toString(16).padStart(2, "0")})`;
    }
    readonly property string bordersLua: {
        const edge = Colours.edge;
        const bright = Colours.mix(edge, "#ffffff", 0.45);
        const on = rgba(bright, 255);
        const off = rgba(edge, 255);
        return `hl.config({ general = { col = { active_border = "${on}", inactive_border = "${off}" } }, `
            + `group = { col = { border_active = "${on}", border_inactive = "${off}", border_locked_active = "${on}", border_locked_inactive = "${off}" } } })`;
    }
    property bool bordersSet: false

    onBordersLuaChanged: applyBorders()
    onBordersWantedChanged: {
        if (bordersWanted)
            applyBorders();
        else if (bordersSet && available) {
            bordersSet = false;
            Quickshell.execDetached(["hyprctl", "reload", "config-only"]);
        }
    }

    function applyBorders(): void {
        if (!bordersWanted || !available || !takesLua())
            return;
        bordersSet = true;
        Quickshell.execDetached(["hyprctl", "eval", bordersLua]);
    }

    // colours.apps: Hyprland's borders and shadow in the scheme's colours.
    // They are in a Lua file by now (services/app-colours.py), which the
    // config reads by itself where it was made to, at a login or a reload.
    // Hyprland is told of a new one here, and not left to see the file
    // change: it watches what `require` found, and every change of one is
    // the whole config read again there and then, with no pause for more
    // (binds, gestures and rules made anew, a screen's scale put back).
    // A config with a function `criticalityRecolour` sets its own colours
    // from the file; any other gets the four window borders and the
    // shadow. Turned off, the first reads the file that is gone and the
    // other is read again whole, once.
    readonly property string coloursLua: {
        const on = rgba(Colours.primary, 0x80);
        const off = rgba(Colours.m3onSurfaceVariant, 0x66);
        return "if type(_G.criticalityRecolour) == \"function\" then _G.criticalityRecolour() else " + (AppColours.on
            ? `hl.config({ general = { col = { active_border = "${on}", inactive_border = "${off}" } }, `
                + `group = { col = { border_active = "${on}", border_inactive = "${off}", border_locked_active = "${on}", border_locked_inactive = "${off}" } }, `
                + `decoration = { shadow = { color = "${rgba(Colours.shadow, 0x99)}" } } })`
            : `hl.exec_cmd("hyprctl reload config-only")`) + " end"
            // (the frame's line colour goes over the scheme's; in the same
            // eval, since two may arrive in either order)
            + (bordersWanted ? "; " + bordersLua : "");
    }

    // They were turned off, or changed, before Hyprland had said that it
    // takes Lua (as the shell starts): sent once it has, by applyHeld()
    property bool coloursOwed: false

    function applyColours(): void {
        coloursOwed = available && !takesLua();
        if (!available || coloursOwed)
            return;
        Quickshell.execDetached(["hyprctl", "eval", coloursLua]);
    }

    // closeEffect: the SCRAM close, drawn by the shell's Hyprland plugin
    // (hyprland-plugin/). Its settings go over `hyprctl eval`, guarded so
    // they're dropped while the plugin isn't loaded, and again after every
    // reload (which puts the plugin's own defaults back, and is how a
    // newly loaded plugin first shows up). scramLoaded: whether it is.
    property bool scramLoaded: false
    readonly property bool scramOn: scramLoaded && Config.closeEffect.enabled && Config.appearance.animationSpeed > 0
    readonly property string scramLua: {
        const c = Config.closeEffect;
        const speed = Config.appearance.animationSpeed;
        const n = v => Number(v).toFixed(3);
        const opts = [
            `enabled = ${c.enabled && speed > 0 ? 1 : 0}`,
            `duration = ${Math.max(100, Math.min(5000, Math.round(c.duration * Math.max(speed, 0.01))))}`,
            `fade = ${Math.max(0, Math.round(140 * Math.min(speed, 4)))}`,
            `intensity = ${n(Math.max(0, Math.min(3, c.intensity)))}`,
            `collapse = ${c.collapse ? 1 : 0}`,
            `caption = ${lua(c.caption)}`,
            `caption_blink = ${c.flash ? 90 : 0}`,
            `font = ${lua(Config.appearance.font)}`
        ];
        if (c.themed)
            opts.push(`["col.glow"] = "${rgba(Colours.tertiary, 255)}"`, `["col.split_a"] = "${rgba(Colours.red, 255)}"`, `["col.split_b"] = "${rgba(Colours.teal, 255)}"`, `["col.backdrop"] = "${rgba(Colours.background, 255)}"`, `["col.plate"] = "${rgba(Colours.red, 255)}"`, `["col.caption"] = "${rgba(Colours.m3onPrimary, 255)}"`);
        return `if hl.plugin and hl.plugin.scram then hl.config({ plugin = { crit_scram = { ${opts.join(", ")} } } }) end`;
    }

    onScramLuaChanged: applyScram()

    function applyScram(): void {
        if (!available || !takesLua())
            return;
        scramProbe.running = false;
        scramProbe.running = true;
        Quickshell.execDetached(["hyprctl", "eval", scramLua]);
    }

    // `hyprctl eval` answers only ok or the error
    Process {
        id: scramProbe

        command: ["hyprctl", "eval", "if not (hl.plugin and hl.plugin.scram and hl.plugin.scram.close) then error(\"no scram\") end"]
        stdout: StdioCollector {
            onStreamFinished: root.scramLoaded = text.trim() === "ok"
        }
    }

    // windows.unfocusOnLeave: the plugin's crit_focus. Sent on its own, so
    // a plugin from before it (no such option) can't drop the SCRAM's
    // settings with it; same guard, same re-send after each reload
    readonly property string focusLua: `if hl.plugin and hl.plugin.scram then hl.config({ plugin = { crit_focus = { float_leave = ${Config.windows.unfocusOnLeave ? 1 : 0} } } }) end`

    onFocusLuaChanged: applyFocus()

    function applyFocus(): void {
        if (!available || !takesLua())
            return;
        Quickshell.execDetached(["hyprctl", "eval", focusLua]);
    }

    // windows.shapes: hyprshapes, a Hyprland plugin of its own that
    // criticality.lua loads beside the shell's. Guarded by its functions,
    // and re-sent after every reload, which puts its defaults back:
    // pass-through (input) is 0 there until this sends it again. With the
    // darkroom's own shape off, its window has no visible region to clip
    // blur to, so a runtime rule keeps blur from behind it (kept in a Lua
    // global like the blur's)
    readonly property string shapeLua: {
        const s = Config.windows.shapes;
        const opts = [
            `enabled = ${s.enabled ? 1 : 0}`,
            `draw = ${s.border ? 1 : 0}`,
            `shadow = ${s.border ? 1 : 0}`,
            `input = ${s.enabled && s.passThrough ? 1 : 0}`,
            `on_tiled = ${s.enabled && s.tiled ? 1 : 0}`
        ];
        return `if hl.plugin and hl.plugin.hyprshapes and hl.plugin.hyprshapes.set then `
            + `hl.config({ plugin = { hyprshapes = { ${opts.join(", ")} } } }); `
            + `_G.criticalityExposureBlur = _G.criticalityExposureBlur or hl.window_rule({ match = { class = "^(org\\\\.quickshell)$", title = "^(Exposure)$" }, no_blur = true }); `
            + `_G.criticalityExposureBlur:set_enabled(${s.enabled && s.darkroom ? "false" : "true"}) end`;
    }

    onShapeLuaChanged: applyShape()

    function applyShape(): void {
        if (!available || !takesLua())
            return;
        // (one asked while one is out is asked again once it is answered:
        // a probe stopped half way answers nothing, read as no plugin)
        if (shapeProbe.running)
            shapeProbeAgain = true;
        else
            shapeProbe.running = true;
        Quickshell.execDetached(["hyprctl", "eval", shapeLua]);
    }

    // Whether hyprshapes is there, asked with every applyShape (the start,
    // a setting, a reload). shapeRound counts the yeses: a window with a
    // shape (components/WindowShape.qml) sends it again on each, since a
    // plugin loaded anew (as a reload may do) knows no shape
    property bool shapeLoaded: false
    property int shapeRound: 0
    // a newer question waits for the one out: only the newest answer counts.
    // Quickshell (0.3.2, Process::onFinished) gives the collector its
    // streamFinished before exited, so a stale answer is passed over here
    // while shapeProbeAgain is still set, and exited then asks again
    property bool shapeProbeAgain: false

    Process {
        id: shapeProbe

        command: ["hyprctl", "eval", "if not (hl.plugin and hl.plugin.hyprshapes and hl.plugin.hyprshapes.set) then error(\"no shape\") end"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (root.shapeProbeAgain)
                    return;
                root.shapeLoaded = text.trim() === "ok";
                if (root.shapeLoaded)
                    root.shapeRound++;
            }
        }
        onExited: {
            if (!root.shapeProbeAgain)
                return;
            root.shapeProbeAgain = false;
            running = true;
        }
    }

    // A shell window drawn as a cut-corner plate given the plate's outline
    // (`spec`, hyprshapes' shape language) and the tag `criticality-plate`,
    // which a rule criticality.lua makes at config load turns into what
    // shaped_rule gives a window: no border colour, shadow or rounding of
    // Hyprland's own round its box (set() alone leaves them). A tag, not a
    // rule made now: Hyprland re-reads the rules of a window whose tags
    // change (Actions::tag), so it holds for a window already open, the rule
    // is there again after every reload, and without hyprshapes nothing is
    // ever tagged, so nothing looks different.
    readonly property string plateTag: "criticality-plate"

    function plateTagLua(address: string, on: bool): string {
        return `hl.dispatch(hl.dsp.window.tag({ tag = ${lua((on ? "+" : "-") + plateTag)}, window = ${lua("address:" + address)} }))`;
    }
    function plateShapeLua(address: string, spec: string): string {
        return `if hl.plugin and hl.plugin.hyprshapes and hl.plugin.hyprshapes.set then `
            + `hl.plugin.hyprshapes.set(${lua("address:" + address)}, ${lua(spec)}); ${plateTagLua(address, true)} end`;
    }
    // back to a rectangle: the tag off (plugin or not: one unloaded since
    // leaves it on) and the shape cleared
    function plateClearLua(address: string): string {
        return `${plateTagLua(address, false)}; if hl.plugin and hl.plugin.hyprshapes and hl.plugin.hyprshapes.clear then `
            + `hl.plugin.hyprshapes.clear(${lua("address:" + address)}) end`;
    }
    function setPlateShape(address: string, spec: string): void {
        if (available)
            Quickshell.execDetached(["hyprctl", "eval", plateShapeLua(address, spec)]);
    }
    function clearPlateShape(address: string): void {
        if (available)
            Quickshell.execDetached(["hyprctl", "eval", plateClearLua(address)]);
    }

    // touch.*: the plugin's crit_palm, which holds a resting hand's touches
    // back from every app. On its own eval too, guarded and re-sent the same
    readonly property string palmLua: {
        const t = Config.touch;
        const on = t.palmRejection;
        const n = v => Number(v).toFixed(1);
        const opts = [
            `enabled = ${on ? 1 : 0}`,
            `pen = ${on && t.penGuard ? 1 : 0}`,
            `pen_grace = ${Math.max(0, Math.min(5000, Math.round(t.penGrace)))}`,
            `reach = ${n(Math.max(0, Math.min(200, t.palmReach)))}`,
            `cluster = ${n(t.clusterApps ? Math.max(0, Math.min(100, t.clusterDistance)) : 0)}`,
            `cluster_ms = ${Math.max(0, Math.min(2000, Math.round(t.clusterTime)))}`
        ];
        return `if hl.plugin and hl.plugin.scram then hl.config({ plugin = { crit_palm = { ${opts.join(", ")} } } }) end`;
    }

    onPalmLuaChanged: applyPalm()

    function applyPalm(): void {
        if (!available || !takesLua())
            return;
        Quickshell.execDetached(["hyprctl", "eval", palmLua]);
    }

    // windows.tile: the shell's app windows take a tile, or float at the
    // size they ask for. Hyprland's Lua config (hypr/criticality.lua)
    // floats them by a rule it keeps in _G.criticalityFloats, so that
    // they float before the shell has said anything; this turns that rule
    // off or on, and a rule of its own that tiles them on or off. Both
    // made once in Lua globals and switched, as the darkroom's blur rule:
    // a rule made again adds to what it did. The darkroom (title
    // "Exposure", plates on a see-through window the size of the screen)
    // floats either way, by a third rule made after the tiling one so
    // that it wins; so does the file picker, which is a question over
    // what asked it, and the settings window, whose panels slide out into
    // clear room beside its tablet. The coming-back rule (comeBackRule) is made later
    // still, so a window left floating comes back floating and one left
    // tiled comes back tiled whatever this says; and the stand-ins of a
    // restart (hypr/standins/), if any, make theirs again after it. Again
    // after a reload.
    readonly property string layoutLua: {
        const tile = Config.windows.tile;
        const shell = `class = "^(org\\\\.quickshell)$"`;
        return `_G.criticalityTiles = _G.criticalityTiles or hl.window_rule({ match = { ${shell} }, tile = true }); `
            + `_G.criticalityTiles:set_enabled(${tile}); `
            + `if _G.criticalityFloats then _G.criticalityFloats:set_enabled(${!tile}) end; `
            + `_G.criticalityDarkroomFloats = _G.criticalityDarkroomFloats or hl.window_rule({ match = { ${shell}, title = "^(Exposure)$" }, float = true, center = true }); `
            + `_G.criticalityPickerFloats = _G.criticalityPickerFloats or hl.window_rule({ match = { ${shell}, title = "^(File picker( [0-9]+)?)$" }, float = true, center = true }); `
            + `_G.criticalitySettingsFloats = _G.criticalitySettingsFloats or hl.window_rule({ match = { ${shell}, title = "^(Shell settings)$" }, float = true, center = true }); `
            + `if _G.criticalityStandIns then _G.criticalityStandIns.expect() end`;
    }

    onLayoutLuaChanged: {
        applyLayout();
        relayWindows();
    }

    // Not held back until Hyprland is known to take Lua, as the others
    // are (applyHeld): Quickshell learns that only a moment after the
    // shell starts, and the rule should be there before the shell's first
    // windows open, not a moment after. With hyprland.conf the eval fails
    // at once and does nothing.
    function applyLayout(): void {
        if (!available)
            return;
        Quickshell.execDetached(["hyprctl", "eval", layoutLua]);
    }

    // The setting changed: the shell's windows open now are tiled or
    // floated to match, as the rule does for the ones that open from now
    // on (the ones that always float aside). Floated, one comes up at the
    // size it last floated at, which is the size the shell keeps for it.
    readonly property var alwaysFloats: /^(Exposure|Shell settings|File picker( \d+)?)$/
    function relayWindows(): void {
        if (!available)
            return;
        const tile = Config.windows.tile;
        for (const t of Hyprland.toplevels.values) {
            const o = t.lastIpcObject;
            if (!o || o.class !== "org.quickshell" || !ours(o.pid ?? Quickshell.processId) || alwaysFloats.test(t.title) || o.floating === !tile)
                continue;
            dispatch(relayRequest(t.address, tile, Hyprland.usingLua));
        }
    }
    function relayRequest(address: string, tile: bool, luaSyntax: bool): string {
        const a = "address:" + (address.startsWith("0x") ? address : "0x" + address);
        if (!luaSyntax)
            return `${tile ? "settiled" : "setfloating"} ${a}`;
        return `hl.dsp.window.float({ window = ${lua(a)}, action = "${tile ? "disable" : "enable"}" })`;
    }

    // pointer.*: the mouse speed, Hyprland's own input.sensitivity, over
    // `hyprctl eval` and again after each reload (which puts the config's
    // value back). Switched off, a reload puts the config's value back now
    // rather than leaving the last one sent in force
    readonly property bool pointerWanted: Config.pointer.setSpeed
    readonly property string pointerLua: `hl.config({ input = { sensitivity = ${Math.max(-1, Math.min(1, Number.isFinite(Number(Config.pointer.speed)) ? Number(Config.pointer.speed) : 0)).toFixed(3)} } })`
    property bool pointerSet: false

    onPointerLuaChanged: applyPointer()
    onPointerWantedChanged: {
        if (pointerWanted)
            applyPointer();
        else if (pointerSet && available) {
            pointerSet = false;
            Quickshell.execDetached(["hyprctl", "reload", "config-only"]);
        }
    }

    function applyPointer(): void {
        if (!pointerWanted || !available || !takesLua())
            return;
        pointerSet = true;
        Quickshell.execDetached(["hyprctl", "eval", pointerLua]);
    }

    // The link window (services/Links.qml), a Firefox known by the app id
    // the shell starts it with: it floats in the middle, at links.width by
    // links.height, never more than nine tenths of the screen each way. The
    // config's own rule (hypr/criticality.lua) has the first size, for a
    // window that opens before this is sent. Made anew when the size
    // changes, as a rule made again adds to what it did; a video taken out
    // of the page keeps the size Firefox gives it.
    readonly property string linksClass: "criticality-links"
    readonly property string linksLua: {
        const side = (n, least, first) => Math.max(least, Math.round(Number.isFinite(Number(n)) ? Number(n) : first));
        return `if _G.criticalityLinks then _G.criticalityLinks:set_enabled(false) end; `
            + `_G.criticalityLinks = hl.window_rule({ match = { class = "^(${linksClass})$", title = "negative:^(Picture.in.[Pp]icture)$" }, float = true, center = true, `
            + `size = "min(${side(Config.links.width, 360, 480)},monitor_w*0.9) min(${side(Config.links.height, 400, 860)},monitor_h*0.9)" })`;
    }

    // (once for a width and a height written together: of two sent side by
    // side either may be the last to arrive)
    onLinksLuaChanged: Qt.callLater(applyLinks)

    function applyLinks(): void {
        if (!available || !takesLua())
            return;
        Quickshell.execDetached(["hyprctl", "eval", linksLua]);
    }

    // close a window (`selector` as the dispatchers take it, e.g.
    // "address:0x..."): through the SCRAM when the plugin is loaded
    function closeWindow(selector: string): void {
        if (!Hyprland.usingLua) {
            dispatch(`closewindow ${selector}`);
            return;
        }
        const w = lua(selector);
        Quickshell.execDetached(["hyprctl", "eval", `if hl.plugin and hl.plugin.scram and hl.plugin.scram.close then hl.plugin.scram.close(${w}) `
            + `else hl.dispatch(hl.dsp.window.close({ window = ${w} })) end`]);
    }

    function lua(s: string): string {
        return `"${String(s).replace(/\\/g, "\\\\").replace(/"/g, "\\\"")}"`;
    }

    function dispatch(request: string): void {
        Hyprland.dispatch(request);
    }

    // press a key combination in the active window, as Hyprland's own
    // keyboard: `mods` such as "CTRL SHIFT", `key` a keysym name ("v")
    function sendShortcut(mods: string, key: string): void {
        if (Hyprland.usingLua)
            dispatch(`hl.dsp.send_shortcut({ mods = ${lua(mods)}, key = ${lua(key)} })`);
        else
            dispatch(`sendshortcut ${mods}, ${key}, activewindow`);
    }

    // the active window's class ("" with none)
    function activeClass(): string {
        return activeToplevel?.lastIpcObject?.class ?? "";
    }

    // let go of the submap in force
    function leaveSubmap(): void {
        if (Hyprland.usingLua)
            dispatch(`hl.dsp.submap("reset")`);
        else
            dispatch("submap reset");
    }

    // `instant`: there at once, without Hyprland's slide between the two
    // (for a switch the shell animates itself, as the fuel map does). One
    // eval switches the `workspaces` animation off, dispatches, and leaves
    // Hyprland a timer that puts it back as `hyprctl animations` gave it:
    // Hyprland looks at whether a leaf is enabled on every frame of an
    // animation, not as it starts, so it has to stay off over the first
    // (which comes within a millisecond or two). That needs a Lua config
    // and the animation set by name (not inherited), with a bezier; or
    // the switch slides as ever.
    function focusWorkspace(ws: var, instant: bool): void {
        const anim = instant && Hyprland.usingLua ? animations.workspaces : null;
        if (anim?.overridden && anim.enabled && /^\w+$/.test(anim.bezier)) {
            const back = `hl.animation({ leaf = "workspaces", enabled = true, speed = ${Number(anim.speed)}, bezier = ${lua(anim.bezier)}`
                + (anim.style ? `, style = ${lua(anim.style)}` : "") + " })";
            Quickshell.execDetached(["hyprctl", "eval", "hl.animation({ leaf = \"workspaces\", enabled = false }); "
                + `local ok, err = pcall(hl.dispatch, hl.dsp.focus({ workspace = ${lua(ws)} })); `
                + `if not pcall(hl.timer, function() ${back} end, { timeout = 50, type = "oneshot" }) then ${back} end; `
                + "if not ok then error(err) end"]);
        } else if (Hyprland.usingLua)
            dispatch(`hl.dsp.focus({ workspace = ${lua(ws)} })`);
        else
            dispatch(`workspace ${ws}`);
    }

    // Hyprland's animations as configured, by leaf name: {enabled, speed,
    // bezier, style, overridden}; read at start and after a config reload
    property var animations: ({})

    Process {
        id: animationsQuery

        running: root.available
        command: ["hyprctl", "animations", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const all = {};
                    for (const a of JSON.parse(text)[0] ?? [])
                        all[a.name] = a;
                    // read in the moment an instant switch has it off:
                    // keep what was known
                    if (all.workspaces && !all.workspaces.enabled && root.animations.workspaces?.enabled)
                        all.workspaces = root.animations.workspaces;
                    root.animations = all;
                } catch (e) {}
            }
        }
    }

    // go to a window, wherever it is: `address` as hyprctl gives it (0x...)
    function focusWindow(address: string): void {
        const a = address.startsWith("0x") ? address : "0x" + address;
        if (Hyprland.usingLua)
            dispatch(`hl.dsp.focus({ window = ${lua("address:" + a)} })`);
        else
            dispatch(`focuswindow address:${a}`);
    }

    // A window that follows you (the settings window): asked for while it
    // is open on some other workspace, it comes to the one in front of you
    // instead of sending you to it.

    // The workspace in front of you: the special workspace open on the
    // focused monitor (a window left on the one under it would sit behind
    // the scratchpad), else that monitor's own.
    function hereWorkspace(): HyprlandWorkspace {
        const mon = Hyprland.focusedMonitor;
        return specialWorkspaceFor(mon) ?? mon?.activeWorkspace ?? null;
    }

    // A Hyprland config may put the special workspace away on a click beside
    // its windows, and to it a click on a panel of the shell's is one: the
    // workspace is gone before the panel has so much as heard the press, and
    // the window it opens would come up on the one under it. So one put
    // away with the pointer on the shell's frame is still the one in front
    // of you, for as long as a click takes: { name, monitor, at }.
    property var pressedAway: null
    // the monitors whose frame (modules/drawers) has the pointer on it
    property var framesUnder: ({})

    function overFrame(monitor: string, on: bool): void {
        framesUnder[monitor] = on;
    }
    // (what Hyprland says, before the shell has asked it for the rest: the
    // monitor still has the workspace that went)
    function specialGone(monitor: string): void {
        const mon = Hyprland.monitors.values.find(m => m.name === monitor);
        const name = mon?.lastIpcObject?.specialWorkspace?.name;
        if (name && framesUnder[monitor])
            pressedAway = {
                name: name,
                monitor: mon,
                at: Date.now()
            };
    }
    // Where a window asked for now belongs: hereWorkspace(), or the special
    // one such a click has just put away (Hyprland may have dropped it by
    // now, so in its stead what bringWindow reads of a workspace).
    function targetWorkspace(): var {
        const p = pressedAway;
        if (p && Date.now() - p.at < 700 && p.monitor === Hyprland.focusedMonitor)
            return {
                name: p.name,
                id: -1,
                monitor: p.monitor
            };
        const ws = hereWorkspace();
        return ws ? {
            name: ws.name,
            id: ws.id,
            monitor: ws.monitor
        } : null;
    }

    // the processes of the apps that have one of their own
    // (services/AppProcesses.qml says)
    property list<int> appPids: []

    // a window of this process is the shell's, and one of its apps' too
    function ours(pid: var): bool {
        return pid === Quickshell.processId || appPids.includes(pid);
    }

    // One of the shell's own windows as Hyprland lists it, by its title:
    // null off Hyprland, or until it has mapped. Only the shell's (ours),
    // once Hyprland has said whose it is.
    function shellToplevel(title: string): HyprlandToplevel {
        if (!available)
            return null;
        return Hyprland.toplevels.values.find(t => t.title === title && ours(t.lastIpcObject?.pid ?? Quickshell.processId)) ?? null;
    }

    // A stand-in: over a restart it holds the place of one of the shell's
    // windows (hypr/standins/), a window of Quickshell's as that was, with
    // that window's title and a mark after it that has no width. No window
    // of anybody's, so no list has it. `w` is a window as `hyprctl clients`
    // has it, or a HyprlandToplevel. (Any program may put that mark after a
    // title of its own, a web page too: it is a stand-in by its class as
    // well, and one Hyprland has not said the class of yet is not one: the
    // stand-ins are there before the shell is.)
    function standsIn(w: var): bool {
        return standsFor(w) !== "";
    }
    // the title of the window it stands in for, "" where it is no stand-in
    function standsFor(w: var): string {
        const title = String(w?.title ?? "");
        const cls = w?.class ?? w?.lastIpcObject?.class;
        return cls === "org.quickshell" && title.endsWith("\u2060") ? title.replace(/\u2060+$/, "") : "";
    }

    // The windows that came back after a restart and that you have not been
    // to since (WindowKeep says): Hyprland marks each as calling for you,
    // since Qt asks for the keyboard for every window it shows, and this
    // one did not get it. None of them wants anything.
    property list<string> hushed: []

    function hush(address: string, on: bool): void {
        const others = hushed.filter(a => a !== address);
        hushed = on ? [...others, address] : others;
    }
    // a window calls for you, or one on workspace `ws` does
    function calls(t: var): bool {
        return !!t?.urgent && !hushed.includes(t.address);
    }
    function callsFrom(ws: var): bool {
        return !!ws?.urgent && ws.toplevels.values.some(t => calls(t));
    }

    // What asking for such a window comes to: "open" it (it isn't),
    // "bring" it (open on a workspace other than `here`, which is where it
    // goes), "focus" it or, for a toggle, "close" it (open here, or where
    // Hyprland can't say). `at` and `here` are workspaces, or null.
    function summonPlan(open: bool, toggle: bool, at: var, here: var): string {
        if (!open)
            return "open";
        if (at && here && at.name !== here.name)
            return "bring";
        return toggle ? "close" : "focus";
    }

    // The dispatch that brings a window (`address` as Hyprland gives it)
    // to workspace `ws` and puts it in front of you. With a Lua config it
    // is one Lua function, so the steps can't arrive out of order: a
    // silent move (a following one would close a special workspace the
    // window leaves), floated with `lift`, a recentre when it changes
    // monitor (`recentre`; a floating window keeps its offset from the
    // monitor's corner, which on a smaller screen can be off it), then the
    // keyboard and the top of the z order as frontRequest gives them; the
    // focus on the workspace in front of you switches nothing. Without
    // `luaSyntax` (a Hyprland from before the Lua config) it is the same
    // steps in the old syntax, as one `hyprctl --batch` line so they keep
    // their order; `centerwindow` there acts on the focused window, so it
    // comes last.
    function bringRequest(address: string, ws: var, recentre: bool, luaSyntax: bool, lift: bool): string {
        const a = "address:" + (address.startsWith("0x") ? address : "0x" + address);
        const name = String(ws.name);
        const sel = name.startsWith("special:") ? name : ws.id > 0 ? String(ws.id) : "name:" + name;
        if (!luaSyntax)
            return `dispatch movetoworkspacesilent ${sel},${a}; ` + frontSteps(a, lift, false).join("; ") + (recentre ? "; dispatch centerwindow" : "");
        const w = lua(a);
        const steps = frontSteps(a, lift, true);
        if (recentre)
            steps.splice(lift ? 1 : 0, 0, `hl.dispatch(hl.dsp.window.center({ window = ${w} }))`);
        return `function() hl.dispatch(hl.dsp.window.move({ window = ${w}, workspace = ${lua(sel)}, follow = false })); ${steps.join("; ")} end`;
    }

    function bringWindow(t: HyprlandToplevel, ws: var, lift: bool): void {
        if (!t || !ws)
            return;
        const req = bringRequest(t.address, ws, (t.monitor?.name ?? "") !== (ws.monitor?.name ?? ""), Hyprland.usingLua, lift);
        if (Hyprland.usingLua)
            dispatch(req);
        else
            Quickshell.execDetached(["hyprctl", "--batch", req]);
    }

    // The dispatch that puts a window on the workspace in front of you in
    // front of you: the keyboard, and the top of the z order. Hyprland
    // 0.57's focus leaves the z order as it was (Actions::focus): a
    // floating window focused under another (the darkroom's, which opened
    // after it) takes the keys and stays out of sight. With `lift` it is
    // floated first: Hyprland draws every tiled window under every
    // floating one, whatever their z order, and floating a window raises
    // it (one floating already is left as it is). A tile floated so comes
    // up at the size it last floated at, around the middle of the tile it
    // was (Hyprland's own float toggle), not centred; bringRequest's
    // recentre centres it when it changes monitor. One Lua function, or
    // without `luaSyntax` one `hyprctl --batch` line.
    function frontRequest(address: string, lift: bool, luaSyntax: bool): string {
        const a = "address:" + (address.startsWith("0x") ? address : "0x" + address);
        const steps = frontSteps(a, lift, luaSyntax);
        return luaSyntax ? `function() ${steps.join("; ")} end` : steps.join("; ");
    }
    function frontSteps(a: string, lift: bool, luaSyntax: bool): var {
        if (!luaSyntax)
            return (lift ? [`dispatch setfloating ${a}`] : []).concat([`dispatch focuswindow ${a}`, `dispatch alterzorder top,${a}`]);
        const w = lua(a);
        return (lift ? [`hl.dispatch(hl.dsp.window.float({ window = ${w}, action = "enable" }))`] : []).concat([`hl.dispatch(hl.dsp.focus({ window = ${w} }))`, `hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = ${w} }))`]);
    }

    function frontWindow(t: HyprlandToplevel, lift: bool): void {
        if (!t)
            return;
        const req = frontRequest(t.address, lift, Hyprland.usingLua);
        if (Hyprland.usingLua)
            dispatch(req);
        else
            Quickshell.execDetached(["hyprctl", "--batch", req]);
    }

    // The workspace `was` (a place the keeper kept) was on, as a dispatch
    // or a rule names it: as Hypr.bringRequest asks for one, a workspace
    // with a name of its own by that name. "" for none.
    function workspaceSelector(was: var): string {
        const ws = String(was.ws ?? "");
        return ws === "" ? "" : ws.startsWith("special:") ? ws : was.wsId > 0 ? String(was.wsId) : "name:" + ws;
    }

    // The dispatch that puts the window `address` back where `was` says:
    // on its workspace (unless pinned, or `here` already), then at its
    // place if it floated, or back into the tiles if it didn't, then
    // pinned if it was, and out of sight again if another's fullscreen hid
    // it (a floating window that opens there is allowed in front, and only
    // the bottom of the z order takes that back; whether anything is
    // fullscreen still is asked there and then). One Lua function with a
    // Lua config, so the steps keep their order; without `luaSyntax`, the
    // same as one `hyprctl --batch` line. "" for nothing to do. `now`: the
    // window as Hyprland lists it (its lastIpcObject), so a step it has
    // already had (mapped where it was, by Hypr.comeBackRule) is not sent
    // again.
    function restoreRequest(address: string, was: var, here: string, luaSyntax: bool, now: var): string {
        const a = "address:" + (address.startsWith("0x") ? address : "0x" + address);
        const steps = [];
        const ws = String(was.ws ?? "");
        const sel = workspaceSelector(was);
        const moved = sel !== "" && ws !== here && was.pinned !== true;
        const tile = was.floating === false && now?.floating !== false;
        const placed = was.floating !== false && Number.isFinite(was.x) && Number.isFinite(was.y)
            && !(Number(now?.at?.[0]) === Math.round(was.x) && Number(now?.at?.[1]) === Math.round(was.y));
        const pin = was.pinned === true && now?.pinned !== true;
        // (one that floats, or did a moment ago, is allowed in front)
        const under = was.under === true && now?.allowedOverFullscreen === true;
        if (luaSyntax) {
            const w = lua(a);
            if (moved)
                steps.push(`hl.dispatch(hl.dsp.window.move({ window = ${w}, workspace = ${lua(sel)}, follow = false }))`);
            if (tile)
                steps.push(`hl.dispatch(hl.dsp.window.float({ window = ${w}, action = "disable" }))`);
            else if (placed)
                steps.push(`hl.dispatch(hl.dsp.window.move({ window = ${w}, x = ${Math.round(was.x)}, y = ${Math.round(was.y)} }))`);
            if (pin)
                steps.push(`hl.dispatch(hl.dsp.window.pin({ window = ${w}, action = "enable" }))`);
            if (under)
                steps.push(`local w = hl.get_window(${w}); if w and w.workspace and w.workspace.has_fullscreen then hl.dispatch(hl.dsp.window.alter_zorder({ mode = "bottom", window = ${w} })) end`);
            // (not while a stand-in is still seeing it to its place)
            return steps.length > 0 ? `function() if _G.criticalityStandIns and _G.criticalityStandIns.has(${lua(a.slice(8))}) then return end; ${steps.join("; ")} end` : "";
        }
        if (moved)
            steps.push(`dispatch movetoworkspacesilent ${sel},${a}`);
        if (tile)
            steps.push(`dispatch settiled ${a}`);
        else if (placed)
            steps.push(`dispatch movewindowpixel exact ${Math.round(was.x)} ${Math.round(was.y)},${a}`);
        // (a toggle there: only sent while it is not pinned)
        if (pin)
            steps.push(`dispatch pin ${a}`);
        if (under)
            steps.push(`dispatch alterzorder bottom,${a}`);
        return steps.join("; ");
    }

    // A window put back after a restart maps where it was, with a Lua
    // config: a window rule, made over `hyprctl eval` just before the
    // shell puts the window up, gives it its workspace (silent: you stay
    // where you are; Hyprland drops a rule's workspace where it is the
    // one the window maps on anyway, so on the one in front of you it
    // takes the keyboard as a new window does), its tile or its place,
    // and its pin as it maps.
    // Without it the config's rule floats it in the middle of the screen
    // in front of you first, and it is sent back only once Hyprland has
    // listed it. It matches the shell's own windows of that title
    // (`title`), and Hypr.comeBackOff turns it off once the window is
    // listed. One rule for each app (`key`), kept in the Lua global
    // criticalityComeBack: the one before is turned off as a new one is
    // made. One that had not the keyboard (`focus` false) does not take it
    // as it maps. Made anew each time, with no name: a rule made again by name
    // adds to what it did. `move` is from the corner of the window's
    // monitor, and only if the middle of the window is on a screen still
    // (as Hypr.onScreen, in Lua: Hyprland's monitors may not be known
    // here yet as the shell starts). A tile that another's fullscreen
    // window hid (`under`) comes up floating, and is tiled once listed
    // (restoreRequest): a tile that opens there ends that window's
    // fullscreen (misc.on_focus_under_fullscreen, as Hyprland has it). A
    // config reload drops the rule. Where a stand-in holds the window's
    // place (hypr/standins/) its own rule is to be the last made, as the
    // last one wins: it is asked for it again, and told whether it will be
    // said when the window has drawn itself (`tells`: standInSettled).
    function comeBackRule(key: string, title: string, was: var, tells = false): string {
        const sel = workspaceSelector(was);
        const pinned = was.pinned === true;
        const effects = [];
        // (pinned shows on every workspace: it is put on none)
        if (sel !== "" && !pinned)
            effects.push(`workspace = ${lua(sel + " silent")}`);
        let here = "";
        if (was.floating === false)
            effects.push(was.under === true ? "float = true" : "tile = true");
        else {
            effects.push("float = true");
            if (Number.isFinite(Number(was.x)) && Number.isFinite(Number(was.y))) {
                const x = Math.round(Number(was.x));
                const y = Math.round(Number(was.y));
                const cx = x + Math.max(0, Number(was.w) || 0) / 2;
                const cy = y + Math.max(0, Number(was.h) || 0) / 2;
                here = `local m = hl.get_monitor_at(${cx}, ${cy}); local here = nil; `
                    + `if m then local s = m.scale > 0 and m.scale or 1; local turned = m.transform % 2 == 1; `
                    + `local w = (turned and m.height or m.width) / s; local h = (turned and m.width or m.height) / s; `
                    + `if ${cx} >= m.x and ${cx} < m.x + w and ${cy} >= m.y and ${cy} < m.y + h then here = { ${x} - m.x, ${y} - m.y } end end; `;
                effects.push("move = here");
            }
            if (pinned)
                effects.push("pin = true");
        }
        // (Qt asks for the keyboard besides, for every window it shows, and
        // Hyprland gives it where misc.focus_on_activate is on)
        if (was.focus === false)
            effects.push("no_initial_focus = true", `suppress_event = "activate activatefocus"`);
        const t = "^(" + String(title).replace(/[.*+?^${}()|[\]\\]/g, "\\$&") + ")$";
        return `${comeBackOff(key)}; ${here}`
            + `_G.criticalityComeBack[${lua(key)}] = hl.window_rule({ match = { class = "^(org\\\\.quickshell)$", title = ${lua(t)} }, ${effects.join(", ")} })`
            + `; if _G.criticalityStandIns then _G.criticalityStandIns.expect(${lua(title)}, { tells = ${tells} }) end`;
    }

    // To the stand-ins, where there are any: only the windows of these
    // titles are coming (the other places are given up at once); and the
    // window `address` has drawn itself, so its stand-in can go.
    function standInOnly(titles: var): string {
        return `if _G.criticalityStandIns then _G.criticalityStandIns.only({ ${titles.map(t => lua(t)).join(", ")} }) end`;
    }
    function standInSettled(address: string): void {
        if (!available || !takesLua())
            return;
        const a = address.startsWith("0x") ? address : "0x" + address;
        Quickshell.execDetached(["hyprctl", "eval", `if _G.criticalityStandIns then _G.criticalityStandIns.settled(${lua(a)}) end`]);
    }

    // that rule turned off (nothing, where there is none); "": every one
    function comeBackOff(key: string): string {
        if (key === "")
            return "_G.criticalityComeBack = _G.criticalityComeBack or {}; for _, r in pairs(_G.criticalityComeBack) do r:set_enabled(false) end";
        const k = `_G.criticalityComeBack[${lua(key)}]`;
        return `_G.criticalityComeBack = _G.criticalityComeBack or {}; if ${k} then ${k}:set_enabled(false) end`;
    }

    // A place is on a screen still: the middle of a window there would be
    // on one. (A screen unplugged or laid out anew since the place was
    // kept would leave a window sent back there out of sight.)
    function onScreen(place: var): bool {
        const cx = Number(place.x) + Math.max(0, Number(place.w) || 0) / 2;
        const cy = Number(place.y) + Math.max(0, Number(place.h) || 0) / 2;
        return Hyprland.monitors.values.some(m => {
            const turned = Number(m.lastIpcObject?.transform ?? 0) % 2 === 1;
            const scale = m.scale > 0 ? m.scale : 1;
            const w = (turned ? m.height : m.width) / scale;
            const h = (turned ? m.width : m.height) / scale;
            return cx >= m.x && cx < m.x + w && cy >= m.y && cy < m.y + h;
        });
    }

    function toggleSpecial(name: string): void {
        const n = trimSpecial(name);
        if (Hyprland.usingLua)
            dispatch(`hl.dsp.workspace.toggle_special(${lua(n)})`);
        else
            dispatch(`togglespecialworkspace ${n}`);
    }

    function isSpecial(ws: HyprlandWorkspace): bool {
        return !!ws && (ws.id < 0 || ws.name.startsWith("special:"));
    }

    // The special workspace ring, when the compositor config keeps one (see
    // the README): $XDG_RUNTIME_DIR/criticality-special-ring, a name per
    // line in order, the spare as +name. null without the file.
    readonly property var specialRing: {
        const text = ringFile.loaded ? ringFile.text() : "";
        const names = text.split("\n").map(l => l.trim().split(/\s+/)[0]).filter(n => !!n);
        if (names.length === 0)
            return null;
        return names.map(n => n.startsWith("+") ? {
                name: n.slice(1),
                spare: true
            } : {
                name: n,
                spare: false
            });
    }

    FileView {
        id: ringFile

        path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/criticality-special-ring"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        // it may appear after the shell starts
        onLoadFailed: ringRetry.start()
    }
    Timer {
        id: ringRetry

        interval: 3000
        onTriggered: ringFile.reload()
    }

    // The special workspaces with windows, the open one (`openName`, `open`)
    // and a spare: the bar's special cells, in the order a swipe cycles
    // them. Entries: { name, ws (null for the spare), spare }
    function specialsFor(openName: string, open: HyprlandWorkspace): var {
        if (!Config.bar.workspaces.specials)
            return [];
        // the compositor's own ring, when it keeps one: it remembers special
        // workspaces Hyprland has dropped, and its swipe walks the same list
        const ring = root.specialRing;
        if (ring) {
            const list = ring.map(e => ({
                        name: e.name,
                        ws: root.workspaces.values.find(w => w.name === "special:" + e.name) ?? null,
                        // the spare stops being one once it's open
                        spare: e.spare && e.name !== openName
                    }));
            // the ring is written a moment after a switch
            if (openName && !list.some(e => e.name === openName)) {
                const spare = list.findIndex(e => e.spare);
                const entry = {
                    name: openName,
                    ws: open,
                    spare: false
                };
                if (spare >= 0)
                    list[spare] = entry;
                else
                    list.push(entry);
            }
            return list;
        }
        const all = root.workspaces.values.filter(w => root.isSpecial(w));
        const list = all.filter(w => w.toplevels.values.length > 0 || root.trimSpecial(w.name) === openName).map(w => ({
                    name: root.trimSpecial(w.name),
                    ws: w,
                    spare: false
                }));
        // Hyprland can announce the open one before listing it
        if (openName && !list.some(e => e.name === openName))
            list.push({
                name: openName,
                ws: open,
                spare: false
            });
        if (Config.bar.workspaces.spareSpecial && list.every(e => (e.ws?.toplevels?.values.length ?? 0) > 0))
            list.push({
                name: root.spareSpecialName(),
                ws: null,
                spare: true
            });
        return list.sort((a, b) => (root.specialRank(a.name) - root.specialRank(b.name)) || (a.name < b.name ? -1 : a.name > b.name ? 1 : 0));
    }

    // a special workspace's colour, by its place in that list: the bar's
    // cell, its rail and the empty-special sign share it
    readonly property list<color> specialTones: [Colours.yellow, Colours.blue, Colours.green]
    function specialToneFor(openName: string, open: HyprlandWorkspace): color {
        const i = specialsFor(openName, open).findIndex(e => e.name === openName);
        return specialTones[Math.max(0, i) % specialTones.length];
    }

    // where a special workspace sorts (bar.workspaces.specialOrder first,
    // then other names, then s1, s2, ...); ties go by name
    function specialRank(name: string): int {
        const i = Config.bar.workspaces.specialOrder.indexOf(name);
        if (i >= 0)
            return i;
        const m = /^s([0-9]+)$/.exec(name);
        return m ? 1000 + Number(m[1]) : 500;
    }

    // the name a new special workspace gets: the first free s1, s2, ...
    function spareSpecialName(): string {
        const taken = workspaces.values.filter(w => isSpecial(w)).map(w => trimSpecial(w.name));
        let n = 1;
        while (taken.includes("s" + n))
            n++;
        return "s" + n;
    }

    function trimSpecial(name: string): string {
        return String(name).replace(/^special:/, "");
    }

    function monitorFor(screen: ShellScreen): HyprlandMonitor {
        return Hyprland.monitorFor(screen);
    }

    function specialWorkspaceFor(mon: HyprlandMonitor): HyprlandWorkspace {
        const name = mon?.lastIpcObject?.specialWorkspace?.name;
        if (!name)
            return null;
        return workspaces.values.find(w => w.name === name) ?? null;
    }

    function workspaceById(id: int): HyprlandWorkspace {
        return workspaces.values.find(w => w.id === id) ?? null;
    }

    function shortLayout(full: string): string {
        // "English (US)" -> US, "German" -> DE-ish fallback: first two letters
        const m = full.match(/\(([A-Za-z]{2,3})\)/);
        if (m)
            return m[1].toUpperCase();
        return full.slice(0, 2).toUpperCase();
    }

    Connections {
        target: Hyprland

        function onRawEvent(event: HyprlandEvent): void {
            const n = event.name;
            if (n === "activelayout") {
                const layout = event.data.split(",").slice(1).join(",");
                root.kbLayoutFull = layout;
                root.kbLayout = root.shortLayout(layout);
                return;
            }
            if (n === "submap") {
                root.submap = event.data === "default" ? "" : event.data;
                return;
            }
            // the plugin's `scram>>ADDRESS,CLASS`, as an effect starts
            if (n === "scram") {
                if (Config.closeEffect.sound)
                    Sounds.lead(Config.closeEffect.sound);
                return;
            }
            // a reload leaves any submap
            if (n === "configreloaded")
                submapQuery.running = true;
            if (n.endsWith("v2"))
                return;
            // Quickshell tracks most state itself, but special workspaces and
            // some window moves only show up in a fresh query
            if (n === "activespecial") {
                // "NAME,MONITOR", no name for one put away
                if (event.data.startsWith(","))
                    root.specialGone(event.data.slice(1));
                else
                    root.pressedAway = null;
            }
            if (["activespecial", "focusedmon", "moveworkspace"].includes(n)) {
                Hyprland.refreshMonitors();
                Hyprland.refreshWorkspaces();
            } else if (["openwindow", "closewindow", "movewindow", "fullscreen", "changefloatingmode", "togglegroup", "moveintogroup", "moveoutofgroup"].includes(n)) {
                // (fullscreen: to learn which kind, from the window's mode;
                // floated, tiled, grouped or not: a plate's shape follows it)
                Hyprland.refreshToplevels();
                Hyprland.refreshWorkspaces();
            } else if (n === "configreloaded") {
                devices.running = true;
                animationsQuery.running = true;
                root.applyHeld();
                root.applyLayout();
            }
        }
    }

    // initial keyboard layout
    Process {
        id: devices

        running: root.available
        command: ["hyprctl", "devices", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const kbs = JSON.parse(text).keyboards ?? [];
                    const kb = kbs.find(k => k.main) ?? kbs[0];
                    if (kb) {
                        root.kbLayoutFull = kb.active_keymap;
                        root.kbLayout = root.shortLayout(kb.active_keymap);
                    }
                } catch (e) {}
            }
        }
    }

    // the submap at the start (it may be on already)
    Process {
        id: submapQuery

        running: root.available
        command: ["hyprctl", "submap"]
        stdout: StdioCollector {
            onStreamFinished: {
                const name = text.trim();
                root.submap = name === "default" || name.includes(" ") ? "" : name;
            }
        }
    }
}
