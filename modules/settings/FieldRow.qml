// modules/settings/FieldRow.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components

// One setting: its name at the left, the control that sets it at the right
// (which control is the field's `kind`: see Schema). A diamond marks one
// that is off its default, a lit HOST tag one this machine has a value of
// its own for (its entry of `hosts`), a TRIAL tag one that was merged
// switched off until it has been tried (Schema's `trials`). The HOST tag is
// a key: it shows unlit on the row under the pointer, and a click gives the
// setting a value of this machine's own, or (lit) asks for the shared one
// back. Right-click for the menu that does the same, or puts it back to
// its default.
FocusScope {
    id: root

    required property var fd
    required property var store
    // the window: hint(), menu(), pointKey, focusKey, flashKey
    required property var ui

    readonly property string key: fd.k
    readonly property var value: store.value(key)
    readonly property bool changed: {
        store.rev;
        return !store.isDefault(key);
    }
    // this machine's own value (hosts.<name>.<key>), not the shared one
    readonly property bool hosted: store.hosted(key)
    // it can be given one, or lose it, here: the HOST key is offered
    readonly property bool hostable: !locked && store.host !== "" && key.split(".")[0] !== "hosts"
    // merged switched off until tried: what to try, or ""
    readonly property string trial: fd.trial ?? ""
    // (not on the page that lists them, where the line itself is under it)
    property bool trialTagged: true
    readonly property bool locked: store.readOnly || store.broken !== ""
    // where the window has a panel with a setting's details: a click on the
    // row, beside its control, is `tapped` while it is `tappable`, and the
    // one the panel is kept on is `held`
    property bool tappable: false
    property bool held: false
    signal tapped
    // a tick box carries its own name; the rest get the name column
    readonly property bool selfNamed: fd.kind === "check"
    readonly property bool tall: ["list", "ints", "map", "dial", "records"].includes(fd.kind)
    readonly property real nameWidth: selfNamed ? 0 : Math.min(Tokens.t(190), Math.round(width * 0.4))
    readonly property real gutter: Tokens.t(14)

    function set(v: var): void {
        store.set(key, v);
    }
    function show(v: real): string {
        if (fd.percent)
            return Math.round(v * 100) + " %";
        const places = fd.step >= 1 ? 0 : fd.step >= 0.1 ? 1 : 2;
        return v.toFixed(places);
    }

    implicitHeight: Math.max(Tokens.t(28), control.height + Tokens.t(4))
    onActiveFocusChanged: if (activeFocus)
        ui.focusKey = key

    // found by a search or the outline: a light that fades
    Rectangle {
        id: flash

        anchors.fill: parent
        anchors.margins: -Tokens.t(3)
        color: Colours.secondaryContainer
        opacity: 0

        SequentialAnimation {
            running: root.ui.flashKey === root.key
            onFinished: root.ui.flashKey = ""

            NumberAnimation {
                target: flash
                property: "opacity"
                from: 0
                to: 1
                duration: 120
            }
            PauseAnimation {
                duration: 500
            }
            NumberAnimation {
                target: flash
                property: "opacity"
                to: 0
                duration: 700
            }
        }
    }

    // the details are kept on this one
    Rectangle {
        objectName: "fieldHeld"
        visible: root.held
        anchors.fill: parent
        anchors.margins: -Tokens.t(3)
        color: Colours.alpha(Colours.coolant, 0.12)
        border.width: 1
        border.color: Colours.alpha(Colours.coolant, 0.5)

        Rectangle {
            width: Tokens.t(3)
            height: parent.height
            color: Colours.coolant
        }
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: root.tappable ? Qt.LeftButton | Qt.RightButton : Qt.RightButton
        onClicked: mouse => {
            Sounds.play("tick");
            if (mouse.button === Qt.RightButton)
                root.ui.menu(root.fd, root, mouse.x, mouse.y);
            else
                root.tapped();
        }
    }
    HoverHandler {
        id: rowHover

        onHoveredChanged: {
            if (hovered)
                root.ui.pointKey = root.key;
            else if (root.ui.pointKey === root.key)
                root.ui.pointKey = "";
        }
    }

    // off its default
    Rectangle {
        visible: root.changed
        x: 0
        y: Math.round((root.tall ? Tokens.t(28) : root.height) / 2 - height / 2)
        width: Tokens.t(5)
        height: Tokens.t(5)
        rotation: 45
        color: Colours.hazard
    }

    Txt {
        id: name

        visible: !root.selfNamed
        x: root.gutter
        width: root.nameWidth - Tokens.t(6) - (tags.width > 0 ? tags.width + Tokens.t(6) : 0)
        height: root.tall ? Tokens.t(28) : root.height
        text: root.fd.label
        color: root.held ? Colours.coolant : nameHover.hovered ? Colours.bright : Colours.text
        font.pixelSize: Tokens.font.small
        elide: Text.ElideRight

        HoverHandler {
            id: nameHover

            onHoveredChanged: root.ui.hint(hovered ? name : null, root.fd, nameHover)
        }
    }

    // after the name, or a tick box's text: a value of this machine's own,
    // and a setting that waits to be tried
    Row {
        id: tags

        x: root.selfNamed ? control.x + (control.item?.implicitWidth ?? 0) + Tokens.t(8) : name.x + Math.min(name.implicitWidth, name.width) + Tokens.t(6)
        y: Math.round((root.tall ? Tokens.t(28) : root.height) / 2 - height / 2)
        spacing: Tokens.t(4)

        // this machine only: lit while it has a value of its own, and
        // the key that gives it one or asks for the shared one back
        Tag {
            id: hostKey

            objectName: "hostTag"
            visible: root.hosted || (root.hostable && (rowHover.hovered || root.activeFocus))
            text: "HOST"
            tone: root.hosted ? Colours.coolant : hostPress.containsMouse ? Colours.text : Colours.engraving
            lit: root.hosted

            MouseArea {
                id: hostPress

                anchors.fill: parent
                anchors.margins: -Tokens.t(3)
                enabled: root.hostable
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onPressed: Sounds.play("key-down")
                onClicked: root.ui.hostToggle(root.fd)
            }
            SetTip {
                want: hostPress.containsMouse && !hostPress.pressed
                text: root.hosted ? root.store.host + " has its own value of this. Click for the shared one again." : "This machine only: give " + root.store.host + " a value of its own, starting at this one. The other machines keep theirs."
            }
        }
        Tag {
            objectName: "trialTag"
            visible: root.trial !== "" && root.trialTagged
            text: "TRIAL"
            tone: Colours.uranium
        }
    }

    Loader {
        id: control

        objectName: "fieldControl"
        x: root.gutter + root.nameWidth
        y: Math.round((root.implicitHeight - height) / 2)
        width: root.width - x
        focus: true
        sourceComponent: ({
                switch: aSwitch,
                check: aCheck,
                spin: aSpin,
                slider: aSlider,
                dial: aDial,
                text: aText,
                json: aJson,
                combo: aCombo,
                font: aFont,
                radio: aRadio,
                list: aList,
                ints: aList,
                map: aMap,
                records: aRecords
            })[root.fd.kind]
    }

    Component {
        id: aSwitch

        Item {
            implicitHeight: toggle.implicitHeight

            SetSwitch {
                id: toggle

                focus: true
                enabled: !root.locked
                checked: root.value === true
                onToggled: {
                    root.set(checked);
                    // (the template's own toggle unbinds it)
                    checked = Qt.binding(() => root.value === true);
                }
            }
        }
    }
    Component {
        id: aCheck

        Item {
            implicitWidth: tick.implicitWidth
            implicitHeight: tick.implicitHeight

            SetCheck {
                id: tick

                // (as wide as its words: beside them is the row)
                width: Math.min(Math.ceil(implicitWidth), parent.width)
                text: root.fd.label
                enabled: !root.locked
                checked: root.value === true
                onToggled: {
                    root.set(checked);
                    checked = Qt.binding(() => root.value === true);
                }

                HoverHandler {
                    id: tickHover

                    onHoveredChanged: root.ui.hint(hovered ? tick : null, root.fd, tickHover)
                }
            }
        }
    }
    Component {
        id: aSpin

        Item {
            implicitHeight: spin.implicitHeight

            SetSpin {
                id: spin

                focus: true
                enabled: !root.locked
                min: root.fd.min
                max: root.fd.max
                step: root.fd.step
                decimals: root.fd.decimals
                unit: root.fd.unit
                number: Number(root.value) || 0
                onPicked: n => root.set(n)
            }
        }
    }
    Component {
        id: aSlider

        Item {
            implicitHeight: slider.implicitHeight

            SetSlider {
                id: slider

                focus: true
                width: Math.min(Tokens.t(260), parent.width - readout.width - Tokens.t(10))
                enabled: !root.locked
                from: root.fd.min
                to: root.fd.max
                stepSize: root.fd.step
                settle: root.fd.settle ?? false
                number: Number(root.value) || 0
                onPicked: n => root.set(Number((Math.round(n / root.fd.step) * root.fd.step).toFixed(4)))
            }
            Display {
                id: readout

                x: slider.width + Tokens.t(10)
                anchors.verticalCenter: parent.verticalCenter
                width: Tokens.t(58)
                height: Tokens.t(22)
                padX: Tokens.t(6)
                padY: 0

                Txt {
                    width: parent.width
                    height: parent.height
                    text: root.show(slider.pressed ? slider.value : Number(root.value) || 0)
                    color: Colours.displayText
                    font.pixelSize: Tokens.font.small
                    horizontalAlignment: Text.AlignRight
                }
            }
        }
    }
    Component {
        id: aDial

        Item {
            implicitHeight: knob.implicitHeight

            SetKnob {
                id: knob

                focus: true
                enabled: !root.locked
                from: root.fd.min
                to: root.fd.max
                stepSize: root.fd.step
                number: Number(root.value) || 0
                onPicked: n => root.set(Number((Math.round(n / root.fd.step) * root.fd.step).toFixed(4)))
            }
            Display {
                x: knob.width + Tokens.t(12)
                anchors.verticalCenter: parent.verticalCenter
                width: Tokens.t(58)
                height: Tokens.t(22)
                padX: Tokens.t(6)
                padY: 0

                Txt {
                    width: parent.width
                    height: parent.height
                    text: root.show(knob.pressed ? knob.value : Number(root.value) || 0)
                    color: Colours.displayText
                    font.pixelSize: Tokens.font.small
                    horizontalAlignment: Text.AlignRight
                }
            }
            Txt {
                x: knob.width + Tokens.t(80)
                anchors.verticalCenter: parent.verticalCenter
                visible: !root.fd.percent
                text: root.fd.min + " – " + root.fd.max
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }
        }
    }
    Component {
        id: aText

        Item {
            implicitHeight: field.implicitHeight

            SetField {
                id: field

                focus: true
                width: Math.min(Tokens.t(380), parent.width - (browse.visible ? browse.width + Tokens.t(6) : 0))
                enabled: !root.locked
                hint: root.fd.hint
                value: String(root.value ?? "")
                onPicked: text => root.set(text)
            }
            // a path: the file picker's key, starting from the one held
            BrowseKey {
                id: browse

                objectName: "browse " + root.fd.k
                anchors.left: field.right
                anchors.leftMargin: Tokens.t(6)
                anchors.verticalCenter: field.verticalCenter
                visible: !!root.fd.pick
                enabled: !root.locked
                want: Object.assign({
                    caller: "settings:" + root.fd.k,
                    title: root.fd.label,
                    path: String(root.value ?? "")
                }, root.fd.pick ?? {})
                onGot: answer => root.set(FilePicker.tilde(answer.path))
            }
        }
    }
    // a value kept as JSON (a list of objects): typed as JSON on one line,
    // and set only once it parses
    Component {
        id: aJson

        Item {
            implicitHeight: jfield.implicitHeight

            SetField {
                id: jfield

                focus: true
                width: parent.width
                enabled: !root.locked
                hint: root.fd.hint ?? ""
                value: JSON.stringify(root.value ?? root.fd.d)
                onPicked: text => {
                    try {
                        root.set(JSON.parse(text));
                    } catch (e) {
                        console.warn("settings:", root.fd.k, "isn't valid JSON:", e);
                    }
                }
            }
        }
    }
    Component {
        id: aCombo

        Item {
            implicitHeight: combo.implicitHeight

            SetCombo {
                id: combo

                focus: true
                width: Math.min(Tokens.t(300), parent.width)
                enabled: !root.locked
                options: root.fd.opts
                free: root.fd.free ?? false
                value: root.value
                onPicked: v => root.set(v)
            }
        }
    }
    Component {
        id: aFont

        Item {
            implicitHeight: combo.implicitHeight

            SetCombo {
                id: combo

                focus: true
                width: Math.min(Tokens.t(300), parent.width)
                enabled: !root.locked
                options: root.ui.fonts
                free: true
                faces: true
                value: root.value
                onPicked: v => root.set(v)
            }
        }
    }
    Component {
        id: aRadio

        Flow {
            spacing: Tokens.t(16)

            Repeater {
                model: root.fd.opts

                SetRadio {
                    required property var modelData
                    readonly property var v: modelData !== null && typeof modelData === "object" ? modelData.v : modelData

                    text: modelData !== null && typeof modelData === "object" ? modelData.l : modelData
                    enabled: !root.locked
                    checked: root.value === v
                    // (the group is the setting: a click never unlights one)
                    autoExclusive: false
                    onClicked: {
                        root.set(v);
                        checked = Qt.binding(() => root.value === v);
                    }
                }
            }
        }
    }
    Component {
        id: aList

        Item {
            implicitHeight: lines.implicitHeight

            ListEditor {
                id: lines

                focus: true
                width: Math.min(Tokens.t(460), parent.width)
                items: Array.isArray(root.value) ? root.value : []
                options: root.fd.opts ?? []
                loose: root.fd.loose ?? false
                ordered: root.fd.ordered ?? true
                numeric: root.fd.kind === "ints"
                min: root.fd.min ?? 0
                max: root.fd.max ?? 100
                hint: root.fd.hint ?? ""
                locked: root.locked
                onPicked: items => root.set(items)
            }
        }
    }
    Component {
        id: aMap

        Item {
            implicitHeight: pairs.implicitHeight

            MapEditor {
                id: pairs

                focus: true
                width: Math.min(Tokens.t(460), parent.width)
                map: root.value !== null && typeof root.value === "object" ? root.value : ({})
                keyLabel: root.fd.keyLabel
                valueLabel: root.fd.valueLabel
                names: root.fd.names ?? []
                usual: root.fd.usual ?? null
                without: root.fd.without ?? ""
                json: !!root.fd.json
                locked: root.locked
                onPicked: map => root.set(map)
            }
        }
    }
    // a list of objects, a row of fields to each (calendar.subscriptions)
    Component {
        id: aRecords

        Item {
            implicitHeight: rows.implicitHeight

            RecordsEditor {
                id: rows

                focus: true
                width: Math.min(Tokens.t(620), parent.width)
                records: Array.isArray(root.value) ? root.value : []
                columns: root.fd.columns ?? []
                locked: root.locked
                onPicked: records => root.set(records)
            }
        }
    }

    component Tag: Rectangle {
        property alias text: word.text
        property color tone: Colours.coolant
        property bool lit: false

        width: word.implicitWidth + Tokens.t(8)
        height: word.implicitHeight + Tokens.t(2)
        radius: Tokens.t(2)
        color: lit ? Colours.alpha(tone, 0.14) : "transparent"
        border.width: 1
        border.color: tone

        Txt {
            id: word

            anchors.centerIn: parent
            color: parent.tone
            font.pixelSize: Tokens.font.tiny
            font.weight: Font.Bold
            font.letterSpacing: Tokens.font.tracking
        }
    }
}
