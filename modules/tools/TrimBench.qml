// modules/tools/TrimBench.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings
import "Spans.js" as Spans

// The bench under TRIM VIDEO's strip (TrimDeck.qml): the readings, the keys
// that work on the clip in front, the chips for its speed and its crop's
// shape, those for how the whole is saved, and two lines that say how
// things stand and what the keys are. All it does is the deck's and the
// edit's (TrimEdit.qml).
Column {
    id: root

    property Item deck: null
    readonly property TrimEdit edit: deck.edit
    readonly property var clip: deck.clip
    readonly property bool live: deck.live
    readonly property var plan: edit.plan
    readonly property string firstName: VideoTrim.nameOf(edit.clips[0]?.path ?? "")

    spacing: Tokens.s(10)

    // chips to pick one of, under a word
    component Pick: Row {
        id: pick

        property string word: ""
        // [value, legend]
        property var choices: []
        property var value: null
        property bool can: true

        signal chosen(var value)

        spacing: Tokens.s(4)
        opacity: can ? 1 : 0.45

        Txt {
            anchors.verticalCenter: parent.verticalCenter
            rightPadding: Tokens.s(4)
            label: true
            text: pick.word
        }
        Repeater {
            model: pick.choices

            ChipKey {
                required property var modelData

                enabled: pick.can
                on: pick.value === modelData[0]
                text: modelData[1]
                onClicked: pick.chosen(modelData[0])
            }
        }
    }

    // ---- the readings ----------------------------------------------------
    Flow {
        width: parent.width
        spacing: Tokens.s(4)

        Repeater {
            model: {
                const c = root.clip;
                if (!c)
                    return [];
                const clock = Instruments.clock, cut = Spans.lengthOf(c.taken), marked = Spans.lengthOf(root.edit.spansOf(c));
                const list = [["AT", clock(root.deck.head), Colours.bright], ["IN", clock(c.inAt), Colours.uranium], ["OUT", clock(c.outAt), Colours.uranium]];
                if (marked > 0)
                    list.push(["MARKED", clock(marked), Colours.hazard]);
                if (cut > 0)
                    list.push(["CUT OUT", clock(cut), Colours.hazard]);
                list.push(["KEPT", clock(root.edit.keptOf(c)), Colours.text]);
                if (c.crop)
                    list.push(["CROP", root.deck.cropText(c), Colours.coolant]);
                if (root.deck.heard)
                    list.push(["LEVEL", c.mute ? "MUTED" : root.deck.levelText(c), c.mute || c.level < 0 ? Colours.coolant : Colours.text]);
                if (root.edit.clips.length > 1 || c.speed !== 1)
                    list.push(["ALL OF IT", clock(root.edit.total), Colours.bright]);
                return list;
            }

            Row {
                id: reading

                required property var modelData

                spacing: Tokens.s(6)
                rightPadding: Tokens.s(12)

                Txt {
                    label: true
                    anchors.baseline: value.baseline
                    text: reading.modelData[0]
                }
                Txt {
                    id: value

                    fades: false
                    text: reading.modelData[1]
                    color: reading.modelData[2]
                    font.family: Tokens.font.mono
                }
            }
        }
    }

    // ---- the keys --------------------------------------------------------
    Flow {
        width: parent.width
        spacing: Tokens.s(8)

        Key {
            enabled: root.deck.canPlay
            icon: root.deck.playing ? "pause" : "play_arrow"
            text: root.deck.playing ? "PAUSE" : "PLAY"
            onClicked: root.deck.toggle()
        }
        Key {
            enabled: root.live
            text: "SET IN"
            onClicked: root.edit.setIn(root.deck.index, root.deck.head)
        }
        Key {
            enabled: root.live
            text: "SET OUT"
            onClicked: root.edit.setEnd(root.deck.index, root.deck.head)
        }
        Key {
            enabled: root.live
            latch: true
            led: true
            lit: root.deck.markFrom >= 0
            text: root.deck.markFrom >= 0 ? "MARK TO HERE" : "MARK"
            tip: "Mark a span from the playhead, and again where it ends (M). A drag on the strip marks one too"
            onClicked: root.deck.mark()
        }
        Key {
            enabled: root.live && root.edit.canCut(root.deck.index)
            text: "CUT"
            onClicked: root.deck.cut()
        }
        Key {
            enabled: root.live && (root.clip?.cuts.length ?? 0) > 0
            text: "UNMARK"
            onClicked: root.deck.unmark()
        }
        Key {
            enabled: root.live && root.edit.canUndo
            text: "UNDO"
            onClicked: root.edit.undo()
        }
        Key {
            enabled: root.live && root.edit.canRedo
            text: "REDO"
            onClicked: root.edit.redo()
        }
        Key {
            enabled: root.live && !!root.clip && root.edit.touched(root.clip)
            text: "RESET"
            tip: "This clip whole again, as it is"
            onClicked: root.edit.reset(root.deck.index)
        }
        Key {
            enabled: root.live && root.deck.heard
            latch: true
            led: true
            lit: root.clip?.mute ?? false
            icon: root.clip?.mute ? "volume_off" : "volume_up"
            tip: root.clip?.mute ? "This clip is silent: give it its sound back (V)" : "No sound from this clip (V)"
            onClicked: root.deck.mute()
        }
        Key {
            enabled: root.live
            latch: true
            led: true
            lit: root.deck.cropping
            ledLit: !!root.clip?.crop
            lamp: Colours.uranium
            icon: "crop"
            text: "CROP"
            onClicked: root.deck.crop()
        }
        SlideOut {
            height: Math.max(shapes.implicitHeight, Tokens.s(40))
            out: root.deck.cropping
            full: shapes.implicitWidth
            onOutChanged: Sounds.move(out ? Sounds.pick("clip-chips-out", "tray-out") : Sounds.pick("clip-chips-in", "tray-in"))

            Pick {
                id: shapes

                anchors.verticalCenter: parent.verticalCenter
                word: "SHAPE"
                can: root.live
                choices: root.deck.shapes.map(s => [s[0], s[1]])
                value: root.clip?.shape ?? "free"
                onChosen: value => root.deck.shape(value)
            }
        }
        // (with two there are the rail's keys)
        Key {
            visible: root.edit.clips.length === 1
            enabled: root.live
            icon: "add"
            text: "ADD CLIP"
            onClicked: root.deck.adding()
        }
    }

    // ---- how it plays, and how it is saved -------------------------------
    Flow {
        width: parent.width
        spacing: Tokens.s(10)

        Pick {
            word: "SPEED"
            can: root.live
            choices: root.edit.speeds.map(s => [s, "×" + s])
            value: root.clip?.speed ?? 1
            onChosen: value => root.edit.change(root.deck.index, {
                    speed: value
                })
        }
        Item {
            width: Tokens.s(6)
            height: 1
        }
        Pick {
            word: "SIZE"
            can: root.live
            choices: [[0, "ORIGINAL"], [1080, "1080p"], [720, "720p"], [480, "480p"]]
            value: root.edit.out.shorter
            onChosen: value => root.edit.setOut({
                    shorter: value
                })
        }
        Item {
            width: Tokens.s(6)
            height: 1
        }
        Row {
            spacing: Tokens.s(4)

            Pick {
                word: "QUALITY"
                can: root.live
                choices: [["high", "HIGH"], ["medium", "MEDIUM"], ["low", "LOW"], ["fit", "FIT IN"]]
                value: root.edit.out.fit ? "fit" : root.edit.out.quality
                onChosen: value => {
                    if (value === "fit")
                        root.edit.setOut({
                            fit: true
                        });
                    else
                        root.edit.setOut({
                            fit: false,
                            quality: value
                        });
                }
            }
            SlideOut {
                height: parent.height
                out: root.edit.out.fit
                full: room.implicitWidth
                onOutChanged: Sounds.move(out ? Sounds.pick("clip-chips-out", "tray-out") : Sounds.pick("clip-chips-in", "tray-in"))

                Row {
                    id: room

                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Tokens.s(6)

                    SetField {
                        id: megabytes

                        // (the rig's check types in it)
                        objectName: "trimMegabytes"
                        width: Tokens.t(64)
                        enabled: root.live
                        value: String(root.edit.out.megabytes)
                        validator: DoubleValidator {
                            bottom: 0.1
                            top: 100000
                            decimals: 1
                            notation: DoubleValidator.StandardNotation
                            locale: "C"
                        }
                        onPicked: text => root.edit.setOut({
                                megabytes: Number(text)
                            })
                        Keys.onReturnPressed: root.deck.takeKeys()
                    }
                    Txt {
                        anchors.verticalCenter: parent.verticalCenter
                        label: true
                        text: "MB"
                    }
                }
            }
        }
        ChipKey {
            visible: root.deck.couldCopy
            enabled: root.live
            on: root.edit.out.exact
            text: "EXACT"
            onClicked: root.edit.setOut({
                exact: !root.edit.out.exact
            })

            SetTip {
                source: parent
                want: parent.hovered
                text: "Encoded again, to begin on the very frame. Without it the video is copied as it is, and begins at the keyframe before"
            }
        }
    }

    // ---- the save, and how things stand beside it (under it, where that
    // would leave it a narrow column) ---------------------------------------
    Flow {
        id: foot

        width: parent.width
        spacing: Tokens.s(10)

        Row {
            id: saves

            spacing: Tokens.s(8)

            Key {
                visible: !VideoTrim.busy
                enabled: root.live && root.edit.canSave
                lamp: Colours.uranium
                text: root.edit.changed && !root.deck.couldCopy ? "EXPORT" : "SAVE COPY"
                onClicked: root.deck.save(false)
            }
            Key {
                visible: !VideoTrim.busy && root.edit.clips.length === 1
                enabled: root.live && root.edit.canSave
                lit: root.deck.confirming
                lamp: Colours.hazard
                text: root.deck.confirming ? "CONFIRM" : "SAVE OVER"
                onClicked: root.deck.save(true)
            }
            RodBar {
                visible: VideoTrim.busy
                width: Tokens.s(220)
                height: Tokens.s(40)
                colour: Colours.uranium
                value: VideoTrim.progress
            }
            Item {
                visible: VideoTrim.busy
                width: percent.implicitWidth
                height: Tokens.s(40)

                Txt {
                    id: percent

                    anchors.verticalCenter: parent.verticalCenter
                    fades: false
                    font.family: Tokens.font.mono
                    text: Math.floor(VideoTrim.progress * 100) + "%"
                }
            }
            Key {
                visible: VideoTrim.busy
                lamp: Colours.hazard
                text: "CANCEL"
                onClicked: VideoTrim.cancel()
            }
            Key {
                text: "OTHER VIDEO"
                onClicked: root.deck.picking()
            }
        }
        Txt {
            readonly property bool beside: parent.width - saves.width > Tokens.t(330)
            readonly property var last: VideoTrim.last
            // [what it says, its colour]
            readonly property var says: {
                const e = root.edit, p = root.plan;
                const up = s => s.toUpperCase();
                if (root.deck.confirming)
                    return ["REPLACE " + up(root.firstName) + "? THE ORIGINAL GOES TO THE TRASH · PRESS AGAIN", Colours.hazard];
                if (VideoTrim.busy && VideoTrim.source !== e.clips[0]?.path)
                    return ["STILL SAVING " + up(VideoTrim.nameOf(VideoTrim.source)), Colours.engraving];
                if (e.trouble)
                    return [up(e.trouble), Colours.hazard];
                if (root.deck.fault)
                    return ["CAN'T PLAY: " + up(root.deck.fault), Colours.hazard];
                if (e.changed && p && p.why)
                    return [up(p.why), Colours.hazard];
                if (last && last.path)
                    return ["SAVED: " + up(VideoTrim.nameOf(last.path)) + (last.why ? " · " + up(last.why) : ""), Colours.uranium];
                if (last)
                    return [last.why ? "NOT SAVED: " + up(last.why) : "CANCELLED · NOTHING WAS WRITTEN", Colours.hazard];
                if (!e.changed || !p)
                    return ["NOTHING TO SAVE YET: IT IS THE VIDEO AS IT IS", Colours.engraving];
                if (p.copied)
                    return ["COPIED AS IT IS" + (e.clips[0].inAt > 0 ? ": THE START FALLS BACK TO THE KEYFRAME BEFORE" : ""), Colours.engraving];
                const notes = [p.width + "×" + p.height + " AT " + Number(p.rate.toFixed(2)) + " A SECOND"];
                if (p.videoKbit > 0)
                    notes.push("UNDER " + e.out.megabytes + " MB, IN TWO PASSES" + (p.videoKbit * 1000 < p.width * p.height * p.rate * 0.03 ? ": THAT IS LITTLE, TRY A SMALLER SIZE" : ""));
                if (p.videoKbit > 0 || e.out.quality !== "high")
                    notes.push("THE PICTURE HERE DOES NOT SHOW WHAT THE QUALITY COSTS");
                return ["ENCODED AGAIN: " + notes.concat(p.notes).map(up).join(" · "), p.notes.length ? Colours.label : Colours.engraving];
            }

            // (the rig's check reads it)
            objectName: "trimSays"
            width: beside ? parent.width - saves.width - foot.spacing : parent.width
            height: Math.max(implicitHeight, beside ? saves.height : 0)
            verticalAlignment: Text.AlignVCenter
            wrapMode: Text.WordWrap
            label: true
            color: says[1]
            text: says[0]
        }
    }

    // ---- the keys -----------------------------------------------------------
    Txt {
        width: parent.width
        wrapMode: Text.WordWrap
        label: true
        color: Colours.engraving
        text: root.deck.cropping ? "DRAG THE SIDES, THE CORNERS OR THE MIDDLE · ← → ↑ ↓ MOVE IT (SHIFT: FURTHER) · B OR ESCAPE: DONE" : "SPACE PLAYS · ← → A SECOND (SHIFT: A TENTH) · I O THE ENDS · A DRAG ON THE STRIP MARKS, DELETE CUTS · CTRL+Z UNDOES · ↑ ↓ THE LEVEL · [ ] THE SPEED · PGUP PGDN THE NEXT CLIP · CTRL+S SAVES"
    }
}
