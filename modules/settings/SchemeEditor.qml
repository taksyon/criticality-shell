// modules/settings/SchemeEditor.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Quickshell
import qs.config
import qs.services
import qs.components
import qs.modules.launcher

// The scheme editor: the settings window's Appearance › Colours page. Every
// colour the shell reads from a scheme, in groups down the left, each with
// its swatch, its hex and its contrast against what it is drawn on (WCAG 2:
// 4.5 is AA for text, 7 AAA, 3 for large text and a control's parts).
// Pick one to set it on the wheel or by hex. A change shows on the whole
// shell at once (Colours.overrides) and stays a preview until it is saved:
// as a scheme of your own (in $XDG_CONFIG_HOME/criticality/schemes, then
// switched to), or over one of those. Switching scheme, or DROP, gives the
// changes up.
Item {
    id: root

    // the colour picked to set: a row of `roles`
    property var current: roles[0]
    readonly property var changed: Colours.overrides
    readonly property int changes: Object.keys(changed).length
    // what saving last came to, until the next change
    property string status: ""
    onChangesChanged: if (changes > 0)
        status = ""

    // what each colour is for (made by inkRole, plateRole, glassRole):
    // `k` its name in a scheme, `p` the Colours property it comes out as,
    // `fg` and `bg` the pair its contrast is read from (ink on a plate,
    // or text on it), `alias` the shell's short name for it
    readonly property var groups: [
        {
            title: "Plates",
            roles: [plateRole("background", "Behind everything; light or dark is read from it", "", ""), plateRole("base", "Panels and plates", "plate", ""), plateRole("mantle", "Sunk panels, window sides", "", ""), plateRole("crust", "The frame and the bar; legends on lit windows", "frame", ""), plateRole("surfaceContainerLow", "Rows under the pointer", "", ""), plateRole("surfaceContainer", "Raised plates", "plateRaised", ""), plateRole("surfaceContainerHigh", "Higher plates", "", ""), plateRole("surfaceContainerHighest", "The highest plates", "", ""), plateRole("surface0", "Pressed keys, picked rows", "", ""), inkRole("surface1", "1 px edges", "edge"), inkRole("surface2", "Strong edges, unlit marks", "edgeStrong")]
        },
        {
            title: "Ink",
            roles: [inkRole("onPrimaryContainer", "The brightest text", "bright"), inkRole("text", "Body text", ""), inkRole("subtext1", "Secondary text", ""), inkRole("subtext0", "Labels", "label"), inkRole("overlay2", "Faint text", ""), inkRole("overlay1", "Fainter text", ""), inkRole("overlay0", "Engraving: dim legends, unlit lamps", "engraving"), inkRole("onSurface", "Text on a surface (Material)", ""), inkRole("onSurfaceVariant", "Quieter text on a surface", ""), inkRole("outline", "Outlines", ""), inkRole("outlineVariant", "Quieter outlines", "")]
        },
        {
            title: "Lamps",
            roles: [inkRole("primary", "Criticality red: alarms, the accent", "accent"), inkRole("inversePrimary", "The accent, dimmed", "accentDim"), inkRole("secondary", "Cherenkov teal", "coolant"), inkRole("tertiary", "Amber: warnings", "hazard"), inkRole("success", "Uranium-glass green", "uranium"), inkRole("mauve", "Violet", "ion"), inkRole("error", "Errors", ""), inkRole("red", "Red", ""), inkRole("maroon", "Maroon", ""), inkRole("pink", "Pink", ""), inkRole("peach", "Peach", ""), inkRole("yellow", "Yellow", ""), inkRole("green", "Green", ""), inkRole("teal", "Teal", ""), inkRole("sky", "Sky", ""), inkRole("blue", "Blue", ""), inkRole("sapphire", "Sapphire", ""), inkRole("lavender", "Lavender", ""), inkRole("rosewater", "Rosewater", ""), inkRole("flamingo", "Flamingo", "")]
        },
        {
            title: "Containers",
            roles: [plateRole("primaryContainer", "A red container", "", "onPrimaryContainer"), inkRole("onPrimary", "Ink on red", "", "primary"), plateRole("secondaryContainer", "A teal container", "", "onSecondaryContainer"), inkRole("onSecondaryContainer", "Ink on a teal container", "", "secondaryContainer"), plateRole("tertiaryContainer", "An amber container", "", "onTertiaryContainer"), inkRole("onTertiaryContainer", "Ink on an amber container", "", "tertiaryContainer"), plateRole("errorContainer", "An error's container", "", "")]
        },
        {
            title: "Display glass",
            roles: [plateRole("display", "The smoked glass in front of readouts", "", "displayText"), glassRole("displayEdge", "displayEdge", "Its bezel"), glassRole("displayGrid", "displayGrid", "A chart's grid"), glassRole("displayText", "displayText", "A readout"), glassRole("displayLabel", "displayLabel", "A label on the glass"), glassRole("displayRed", "displayAccent", "Red, lit on the glass"), glassRole("displayYellow", "displayHazard", "Amber, lit"), glassRole("displayTeal", "displayCoolant", "Teal, lit"), glassRole("displayGreen", "displayUranium", "Green, lit"), glassRole("displayMauve", "displayIon", "Violet, lit"), glassRole("displaySky", "displaySky", "Sky, lit"), glassRole("displayPeach", "displayPeach", "Peach, lit"), glassRole("displayBlue", "displayBlue", "Blue, lit")]
        }
    ]
    readonly property var roles: groups.reduce((all, g) => all.concat(g.roles), [])

    // a Colours property for a scheme name: the on* roles are m3on*
    function prop(k: string): string {
        return /^on[A-Z]/.test(k) ? "m3" + k : k;
    }
    // ink on a plate (by default the plate); `bg` the other way
    function inkRole(k: string, use: string, alias: string, bg): var {
        return {
            k: k,
            p: prop(k),
            use: use,
            alias: alias,
            fg: k,
            bg: bg || "base"
        };
    }
    // a plate, read with `fg` (body text) on it
    function plateRole(k: string, use: string, alias: string, fg: string): var {
        return {
            k: k,
            p: prop(k),
            use: use,
            alias: alias,
            fg: fg || "text",
            bg: k
        };
    }
    function glassRole(k: string, p: string, use: string): var {
        return {
            k: k,
            p: p,
            use: use,
            alias: "",
            fg: k,
            bg: "display"
        };
    }

    function roleOf(k: string): var {
        return roles.find(r => r.k === k) ?? null;
    }
    // what a colour is now: the editor's, the scheme's, or the built-in
    // the shell falls back on
    function now(k: string): color {
        const r = roleOf(k);
        return Colours[r ? r.p : prop(k)];
    }
    function hexOf(c: color): string {
        const h = v => Math.round(v * 255).toString(16).padStart(2, "0");
        return "#" + h(c.r) + h(c.g) + h(c.b);
    }
    function ratio(r: var): real {
        return Colours.contrast(now(r.fg), now(r.bg));
    }
    function grade(x: real): string {
        return x >= 7 ? "AAA" : x >= 4.5 ? "AA" : x >= 3 ? "LARGE" : "LOW";
    }
    function gradeTone(x: real): color {
        return x >= 4.5 ? Colours.uranium : x >= 3 ? Colours.hazard : Colours.accent;
    }

    // the editor's changes come in at most every 40 ms, so a drag round
    // the wheel doesn't repaint the whole shell at every step
    property var pending: ({})
    function set(k: string, hex: string): void {
        const p = Object.assign({}, pending);
        p[k] = hex;
        pending = p;
        if (!apply.running)
            apply.start();
    }
    Timer {
        id: apply

        interval: 40
        onTriggered: {
            const o = Object.assign({}, Colours.overrides);
            for (const k in root.pending) {
                // the scheme's own again: nothing to keep
                if (root.pending[k] === "" || (Colours.fileScheme[k] ?? "").toLowerCase() === root.pending[k].toLowerCase())
                    delete o[k];
                else
                    o[k] = root.pending[k];
            }
            root.pending = ({});
            Colours.overrides = o;
        }
    }

    // pick a colour to set
    function choose(r: var): void {
        current = r;
        const c = hexOf(now(r.k));
        wheel.base = Colours.fileScheme[r.k] ?? c;
        wheel.load(c);
        wheel.dirty = false;
    }
    Component.onCompleted: choose(roles[0])

    // the whole scheme as it stands: the file's own names (terminal
    // colours and all), and every colour above as it is now
    function everything(): var {
        const out = Object.assign({}, Colours.fileScheme);
        for (const r of roles)
            out[r.k] = hexOf(now(r.k));
        return Object.assign(out, Colours.overrides);
    }
    function save(path: string): void {
        status = "WRITING…";
        Colours.writeScheme(path, everything(), ok => {
            root.status = ok ? "SAVED " + Qt.formatTime(new Date(), "hh:mm:ss") + "  ·  " + path : "COULDN'T WRITE " + path;
            if (ok) {
                newName.text = "";
                root.choose(root.current);
            }
        });
    }
    function saveAs(name: string): void {
        const clean = name.trim().replace(/\s+/g, "-").replace(/[^A-Za-z0-9._-]/g, "");
        if (!clean) {
            status = "NAME IT FIRST: LETTERS, DIGITS, - AND _";
            return;
        }
        save(Colours.userDir + "/" + clean.replace(/\.txt$/, "") + ".txt");
    }

    // ---- the top: what is being edited, and saving it ---------------------
    Item {
        id: top

        x: Tokens.t(18)
        y: Tokens.t(14)
        width: parent.width - Tokens.t(36)
        height: Tokens.t(56)

        Column {
            spacing: Tokens.t(4)

            Txt {
                text: "EDITING  " + Colours.schemeLabel(Colours.current).toUpperCase()
                color: Colours.bright
                font.pixelSize: Tokens.font.small
                font.weight: Font.Bold
                font.letterSpacing: Tokens.font.tracking
            }
            Txt {
                text: root.status || (root.changes > 0 ? root.changes + (root.changes === 1 ? " COLOUR" : " COLOURS") + " CHANGED: SHOWN ON THE WHOLE SHELL, NOT YET SAVED" : Colours.currentIsSaved ? "ONE OF YOURS: SAVE WRITES OVER IT" : "A CHANGE SHOWS AT ONCE; SAVE IT AS A SCHEME OF YOUR OWN")
                label: true
                color: root.changes > 0 ? Colours.hazard : Colours.label
                font.pixelSize: Tokens.font.tiny
                width: Math.max(Tokens.t(120), top.width - actions.width - Tokens.t(16))
                elide: Text.ElideMiddle
            }
        }
        Row {
            id: actions

            anchors.right: parent.right
            anchors.top: parent.top
            spacing: Tokens.t(8)

            SetButton {
                text: "Drop changes"
                glyph: "undo"
                tone: Colours.hazard
                enabled: root.changes > 0
                tip: "Give every change back to the scheme"
                onClicked: {
                    Colours.overrides = ({});
                    root.status = "";
                    root.choose(root.current);
                }
            }
            SetButton {
                visible: Colours.currentIsSaved
                text: "Save"
                glyph: "save"
                enabled: root.changes > 0
                tip: Colours.schemePath
                onClicked: root.save(Colours.schemePath)
            }
            SetField {
                id: newName

                width: Tokens.t(170)
                scratch: true
                hint: "name for a new one"
                onAccepted: root.saveAs(text)
            }
            SetButton {
                text: "Save as"
                glyph: "save_as"
                tone: Colours.uranium
                enabled: newName.text.trim() !== ""
                tip: "Write it to " + Colours.userDir + " and switch to it"
                onClicked: root.saveAs(newName.text)
            }
        }
    }

    // ---- the colours ------------------------------------------------------
    Flickable {
        id: list

        x: top.x
        y: top.y + top.height + Tokens.t(6)
        width: Math.round((parent.width - Tokens.t(36) - Tokens.t(18)) * 0.5)
        height: parent.height - y - Tokens.t(14)
        contentHeight: rolesCol.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        T.ScrollBar.vertical: SetScrollBar {}

        Column {
            id: rolesCol

            width: list.width - Tokens.t(12)
            spacing: Tokens.t(2)

            Repeater {
                model: root.groups

                Column {
                    id: group

                    required property var modelData

                    width: rolesCol.width
                    spacing: Tokens.t(2)

                    Txt {
                        topPadding: Tokens.t(10)
                        bottomPadding: Tokens.t(4)
                        text: group.modelData.title
                        label: true
                        color: Colours.label
                        font.pixelSize: Tokens.font.tiny
                        font.weight: Font.Bold
                    }
                    Repeater {
                        model: group.modelData.roles

                        Item {
                            id: row

                            required property var modelData
                            readonly property color c: root.now(modelData.k)
                            readonly property bool chosen: root.current?.k === modelData.k
                            readonly property bool edited: root.changed[modelData.k] !== undefined
                            readonly property real x2: root.ratio(modelData)

                            width: rolesCol.width
                            height: Tokens.t(34)

                            Rectangle {
                                anchors.fill: parent
                                color: row.chosen ? Colours.surface0 : rowMouse.containsMouse ? Colours.surfaceContainerLow : "transparent"
                            }
                            Rectangle {
                                visible: row.chosen
                                width: Tokens.t(3)
                                height: parent.height
                                color: Colours.coolant
                            }
                            // the swatch: the colour, and its pair's ink or
                            // plate across it
                            Rectangle {
                                id: swatch

                                x: Tokens.t(10)
                                anchors.verticalCenter: parent.verticalCenter
                                width: Tokens.t(40)
                                height: Tokens.t(24)
                                color: root.now(row.modelData.bg)
                                border.width: 1
                                border.color: Colours.edgeStrong

                                Txt {
                                    anchors.centerIn: parent
                                    text: "Aa"
                                    color: root.now(row.modelData.fg)
                                    font.pixelSize: Tokens.font.small
                                    font.weight: Font.Bold
                                }
                            }
                            Column {
                                anchors.left: swatch.right
                                anchors.leftMargin: Tokens.t(10)
                                anchors.right: reading.left
                                anchors.rightMargin: Tokens.t(8)
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 1

                                Txt {
                                    width: parent.width
                                    text: row.modelData.k + (row.modelData.alias ? "  ·  " + row.modelData.alias : "") + (row.edited ? "  ◆" : "")
                                    color: row.edited ? Colours.hazard : row.chosen ? Colours.bright : Colours.text
                                    font.pixelSize: Tokens.font.tiny
                                    font.weight: Font.Bold
                                    elide: Text.ElideRight
                                }
                                Txt {
                                    width: parent.width
                                    text: row.modelData.use
                                    color: Colours.label
                                    font.pixelSize: Tokens.font.tiny
                                    elide: Text.ElideRight
                                }
                            }
                            // the hex, and the contrast with its pair
                            Column {
                                id: reading

                                anchors.right: parent.right
                                anchors.rightMargin: Tokens.t(8)
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 1

                                Txt {
                                    anchors.right: parent.right
                                    text: root.hexOf(row.c).toUpperCase()
                                    color: Colours.text
                                    font.pixelSize: Tokens.font.tiny
                                }
                                Txt {
                                    anchors.right: parent.right
                                    text: row.x2.toFixed(1) + " " + root.grade(row.x2)
                                    color: root.gradeTone(row.x2)
                                    font.pixelSize: Tokens.font.tiny
                                    font.weight: Font.Bold
                                }
                            }
                            MouseArea {
                                id: rowMouse

                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    Sounds.play("tick");
                                    root.choose(row.modelData);
                                }
                            }
                        }
                    }
                }
            }
        }

        Coast {
            target: list
        }
    }

    // ---- the colour picked, the pairs, and a specimen ---------------------
    Flickable {
        id: side

        anchors.left: list.right
        anchors.leftMargin: Tokens.t(18)
        anchors.right: top.right
        y: list.y
        height: list.height
        contentHeight: sideCol.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        T.ScrollBar.vertical: SetScrollBar {}

        Column {
            id: sideCol

            width: side.width - Tokens.t(12)
            spacing: Tokens.t(10)

            Txt {
                topPadding: Tokens.t(10)
                text: (root.current?.k ?? "") + (root.current?.alias ? "  ·  " + root.current.alias : "")
                color: Colours.bright
                font.pixelSize: Tokens.font.body
                font.weight: Font.Bold
            }
            Txt {
                width: parent.width
                text: root.current?.use ?? ""
                color: Colours.label
                font.pixelSize: Tokens.font.tiny
                wrapMode: Text.Wrap
            }

            // the wheel: what the scheme had on the left of the swatch
            ColourChooser {
                id: wheel

                width: parent.width
                height: Math.min(Tokens.t(200), Math.round(width * 0.5))
                onTouched: root.set(root.current.k, hex)
            }

            Row {
                spacing: Tokens.t(8)

                SetField {
                    id: hexField

                    width: Tokens.t(120)
                    value: root.hexOf(root.now(root.current?.k ?? "base"))
                    hint: "#rrggbb"
                    onPicked: t => {
                        const v = t.trim().replace(/^#?/, "#");
                        if (!/^#[0-9a-fA-F]{6}$/.test(v)) {
                            text = value;
                            return;
                        }
                        root.set(root.current.k, v.toLowerCase());
                        wheel.load(v.toLowerCase());
                    }
                }
                SetButton {
                    text: "The scheme's own"
                    glyph: "restart_alt"
                    tone: Colours.hazard
                    enabled: root.changed[root.current?.k] !== undefined
                    tip: "Give this colour back to the scheme"
                    onClicked: {
                        Colours.override(root.current.k, "");
                        root.choose(root.current);
                    }
                }
            }

            // ---- the pairs that matter, and how they read
            Txt {
                topPadding: Tokens.t(6)
                text: "CONTRAST"
                label: true
                color: Colours.label
                font.pixelSize: Tokens.font.tiny
                font.weight: Font.Bold
            }
            Repeater {
                model: [["text", "base", "Body text on a plate"], ["subtext0", "base", "Labels on a plate"], ["overlay0", "base", "Engraving on a plate"], ["onPrimaryContainer", "base", "Bright text on a plate"], ["text", "surfaceContainer", "Text on a raised plate"], ["primary", "base", "Red lamp on a plate"], ["tertiary", "base", "Amber lamp on a plate"], ["secondary", "base", "Teal lamp on a plate"], ["success", "base", "Green lamp on a plate"], ["crust", "primary", "Legend on a lit red window"], ["crust", "tertiary", "Legend on a lit amber window"], ["surface1", "base", "An edge on a plate"], ["displayText", "display", "A readout on the glass"], ["displayLabel", "display", "A label on the glass"], ["displayRed", "display", "Red on the glass"], ["displayYellow", "display", "Amber on the glass"], ["displayTeal", "display", "Teal on the glass"], ["displayGreen", "display", "Green on the glass"]]

                Item {
                    id: pair

                    required property var modelData
                    readonly property real x2: Colours.contrast(root.now(modelData[0]), root.now(modelData[1]))

                    width: sideCol.width
                    height: Tokens.t(22)

                    Rectangle {
                        id: chip

                        anchors.verticalCenter: parent.verticalCenter
                        width: Tokens.t(34)
                        height: Tokens.t(18)
                        color: root.now(pair.modelData[1])
                        border.width: 1
                        border.color: Colours.edge

                        Txt {
                            anchors.centerIn: parent
                            text: "Aa"
                            color: root.now(pair.modelData[0])
                            font.pixelSize: Tokens.font.tiny
                            font.weight: Font.Bold
                        }
                    }
                    Txt {
                        anchors.left: chip.right
                        anchors.leftMargin: Tokens.t(10)
                        anchors.right: figure.left
                        anchors.rightMargin: Tokens.t(8)
                        anchors.verticalCenter: parent.verticalCenter
                        text: pair.modelData[2] + "  ·  " + pair.modelData[0] + " / " + pair.modelData[1]
                        color: Colours.text
                        font.pixelSize: Tokens.font.tiny
                        elide: Text.ElideRight
                    }
                    Txt {
                        id: figure

                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: pair.x2.toFixed(2) + "  " + root.grade(pair.x2).padStart(5, " ")
                        color: root.gradeTone(pair.x2)
                        font.pixelSize: Tokens.font.tiny
                        font.weight: Font.Bold
                    }
                }
            }

            // ---- a specimen: a plate with a little of everything on it
            Txt {
                topPadding: Tokens.t(6)
                text: "SPECIMEN"
                label: true
                color: Colours.label
                font.pixelSize: Tokens.font.tiny
                font.weight: Font.Bold
            }
            Rectangle {
                width: parent.width
                height: specimen.height + Tokens.t(28)
                color: Colours.crust

                CutBox {
                    x: Tokens.t(14)
                    y: Tokens.t(14)
                    width: parent.width - Tokens.t(28)
                    height: specimen.height
                    tl: Tokens.t(8)
                    br: Tokens.t(8)
                    color: Colours.base
                    borderColor: Colours.edge
                }
                Column {
                    id: specimen

                    x: Tokens.t(28)
                    y: Tokens.t(14)
                    width: parent.width - Tokens.t(56)
                    spacing: Tokens.t(8)
                    topPadding: Tokens.t(12)
                    bottomPadding: Tokens.t(14)

                    Row {
                        spacing: Tokens.t(8)

                        Rectangle {
                            width: Tokens.t(3)
                            height: Tokens.t(16)
                            color: Colours.accent
                        }
                        Txt {
                            text: "REACTOR CONTROL"
                            color: Colours.bright
                            font.pixelSize: Tokens.font.small
                            font.weight: Font.Bold
                            font.letterSpacing: Tokens.font.tracking
                        }
                    }
                    Txt {
                        width: parent.width
                        text: "Body text reads like this; labels, and engraving, below it."
                        color: Colours.text
                        font.pixelSize: Tokens.font.small
                        wrapMode: Text.Wrap
                    }
                    Row {
                        spacing: Tokens.t(14)

                        Txt {
                            text: "LABEL"
                            label: true
                            color: Colours.label
                            font.pixelSize: Tokens.font.tiny
                        }
                        Txt {
                            text: "ENGRAVING"
                            label: true
                            color: Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                        }
                    }
                    // annunciator windows, lit and dark
                    Row {
                        spacing: Tokens.t(6)

                        Repeater {
                            model: [["CORE\nTEMP HI", "accent", true], ["LOAD\nHI", "hazard", true], ["PUMP\nRUN", "coolant", true], ["GRID\nSYNC", "uranium", true], ["SPARE", "accent", false]]

                            Item {
                                id: lamp

                                required property var modelData
                                readonly property color tone: Colours[modelData[1]]

                                width: Tokens.t(64)
                                height: Tokens.t(36)

                                CutBox {
                                    anchors.fill: parent
                                    tl: Tokens.t(3)
                                    br: Tokens.t(3)
                                    color: lamp.modelData[2] ? lamp.tone : Colours.crust
                                    borderColor: lamp.modelData[2] ? lamp.tone : Colours.edge
                                }
                                Txt {
                                    anchors.centerIn: parent
                                    text: lamp.modelData[0]
                                    horizontalAlignment: Text.AlignHCenter
                                    color: lamp.modelData[2] ? Colours.crust : Colours.engraving
                                    font.pixelSize: Tokens.font.tiny
                                    font.weight: Font.Bold
                                    lineHeight: 1.05
                                }
                            }
                        }
                    }
                    // a readout behind glass
                    Display {
                        width: parent.width
                        padX: Tokens.t(10)
                        padY: Tokens.t(6)

                        Row {
                            spacing: Tokens.t(14)

                            Txt {
                                text: "412 °C"
                                color: Colours.displayAccent
                                font.pixelSize: Tokens.font.large
                                font.weight: Font.Bold
                            }
                            Txt {
                                anchors.baseline: parent.children[0].baseline
                                text: "78%"
                                color: Colours.displayHazard
                                font.pixelSize: Tokens.font.body
                            }
                            Txt {
                                anchors.baseline: parent.children[0].baseline
                                text: "1.02"
                                color: Colours.displayCoolant
                                font.pixelSize: Tokens.font.body
                            }
                            Txt {
                                anchors.baseline: parent.children[0].baseline
                                text: "OK"
                                color: Colours.displayUranium
                                font.pixelSize: Tokens.font.body
                            }
                            Txt {
                                anchors.baseline: parent.children[0].baseline
                                text: "FLOW"
                                color: Colours.displayLabel
                                font.pixelSize: Tokens.font.tiny
                            }
                        }
                    }
                    Row {
                        spacing: Tokens.t(8)

                        Key {
                            width: Tokens.t(64)
                            height: Tokens.t(30)
                            text: "ACK"
                            led: true
                            lit: true
                            lamp: Colours.accent
                        }
                        Key {
                            width: Tokens.t(64)
                            height: Tokens.t(30)
                            text: "RESET"
                            led: true
                            lamp: Colours.coolant
                        }
                        SetButton {
                            text: "Button"
                        }
                        SetSwitch {
                            text: "SWITCH"
                            checked: true
                        }
                    }
                }
            }
        }

        Coast {
            target: side
        }
    }
}
