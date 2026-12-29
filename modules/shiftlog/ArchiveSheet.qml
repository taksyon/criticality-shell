// modules/shiftlog/ArchiveSheet.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Quickshell
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// THE ARCHIVE, over the shift log: the work orders scrapped from it as a
// page to read (services/ShiftArchive), newest first, each day under a
// heading: what was asked for, what was done, and the times in one line.
// The words are laid out as Markdown. The search line keeps the orders
// that hold every word typed, in the title, the description, the summary
// or the ID. Up, Down and the page keys scroll; Escape empties the search,
// then puts the page away, as BACK does. An order's copy key takes it as
// Markdown.
//
// Made when it comes up and gone when it is put away; only the orders near
// the view are laid out, so a long archive opens as fast as a short one.
Item {
    id: root

    readonly property var rows: ShiftArchive.rows(finder.text)
    readonly property int found: rows.filter(r => r.order).length
    // the page's words are no wider than reads well
    readonly property real column: Math.min(page.width - Tokens.t(36), Tokens.t(820))

    signal closed

    function scroll(by: real): void {
        page.contentY = Math.max(page.originY, Math.min(page.contentY + by, page.originY + page.contentHeight - page.height));
    }
    // (another search is another page: from its top)
    onRowsChanged: page.positionViewAtBeginning()
    Component.onCompleted: finder.forceActiveFocus()

    // the log under it, dimmed, and out of the pointer's reach
    Rectangle {
        anchors.fill: parent
        color: Colours.alpha(Colours.crust, 0.72)
    }
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        onWheel: event => event.accepted = true
        onClicked: root.closed()
    }

    Item {
        id: sheet

        objectName: "archiveSheet"
        anchors.fill: parent
        anchors.margins: Tokens.t(12)

        // up into place as it opens
        transform: Translate {
            id: rise
        }
        NumberAnimation {
            target: rise
            property: "y"
            from: Tokens.t(18)
            to: 0
            duration: Tokens.anim.normal
            easing.type: Easing.OutCubic
            running: Tokens.anim.speed > 0
        }

        CutBox {
            anchors.fill: parent
            tl: Tokens.t(14)
            br: Tokens.t(14)
            color: Colours.mantle
            borderColor: Colours.coolant
        }
        // (a press on the sheet is not one beside it)
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
        }

        // ---- header ------------------------------------------------------
        WindowHeader {
            id: header

            x: Tokens.t(18)
            y: Tokens.t(14)
            width: parent.width - Tokens.t(36)
            height: implicitHeight
            title: "TAG ARCHIVE"
            line: finder.text.trim() !== "" ? root.found + " FOUND" : root.found + (root.found === 1 ? " WORK ORDER SCRAPPED" : " WORK ORDERS SCRAPPED")
            tone: Colours.coolant
            ink: Colours.engraving
            status.objectName: "archiveTally"

            SetButton {
                objectName: "archiveBack"
                glyph: "arrow_back"
                text: "BACK"
                tip: "Back to the shift log (Escape)"
                onClicked: root.closed()
            }
        }
        SetField {
            id: finder

            objectName: "archiveFind"
            x: header.x
            y: header.y + header.height + Tokens.t(10)
            width: header.width
            scratch: true
            hint: "Search the archive: words, or an ID"
            Keys.onPressed: event => {
                const step = {
                    [Qt.Key_Up]: -Tokens.t(60),
                    [Qt.Key_Down]: Tokens.t(60),
                    [Qt.Key_PageUp]: -page.height * 0.9,
                    [Qt.Key_PageDown]: page.height * 0.9
                }[event.key];
                if (step !== undefined)
                    root.scroll(step);
                else if (event.key !== Qt.Key_Escape)
                    return;
                else if (text !== "")
                    text = "";
                else
                    root.closed();
                event.accepted = true;
            }
        }
        Divider {
            id: rule

            x: header.x
            y: finder.y + finder.height + Tokens.t(10)
            width: header.width
        }

        // ---- the page ----------------------------------------------------
        ListView {
            id: page

            Coast {
                target: page
            }

            objectName: "archivePage"
            x: 1
            y: rule.y + 1
            width: parent.width - 2
            height: parent.height - y - Tokens.t(14)
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            T.ScrollBar.vertical: SetScrollBar {}
            keyNavigationEnabled: false
            currentIndex: -1
            cacheBuffer: Math.max(0, Math.round(height))
            model: root.rows
            footer: Item {
                width: 1
                height: Tokens.t(24)
            }

            delegate: Item {
                id: row

                required property var modelData
                // (nothing over the first day but the header's rule)
                required property int index
                readonly property Item part: part.item

                width: page.width
                height: part.height

                // (in the middle of a wide page; a list places its rows
                // itself, so not by the row's own x)
                Loader {
                    id: part

                    x: Math.round((page.width - root.column) / 2)
                    width: root.column
                    sourceComponent: row.modelData.order ? orderPart : dayPart
                }

                Component {
                    id: dayPart

                    // SATURDAY 26 DECEMBER 2026 ----------------- 12
                    Item {
                        height: day.implicitHeight + Tokens.t(row.index > 0 ? 34 : 18)

                        Txt {
                            id: day

                            objectName: "archiveDay"
                            anchors.bottom: parent.bottom
                            width: Math.min(implicitWidth, parent.width - tally.width - Tokens.t(24))
                            elide: Text.ElideRight
                            text: Qt.formatDate(ShiftLog.day(row.modelData.day), "dddd d MMMM yyyy").toUpperCase()
                            label: true
                            color: Colours.hazard
                            font.pixelSize: Tokens.font.small
                            font.weight: Font.Bold
                            font.letterSpacing: Tokens.font.tracking
                        }
                        Divider {
                            anchors.verticalCenter: day.verticalCenter
                            anchors.left: day.right
                            anchors.leftMargin: Tokens.t(12)
                            anchors.right: tally.left
                            anchors.rightMargin: Tokens.t(12)
                        }
                        Txt {
                            id: tally

                            anchors.right: parent.right
                            anchors.verticalCenter: day.verticalCenter
                            text: row.modelData.count
                            label: true
                            color: Colours.label
                            font.pixelSize: Tokens.font.tiny
                        }
                    }
                }
                Component {
                    id: orderPart

                    Column {
                        id: entry

                        readonly property var order: row.modelData.order

                        topPadding: Tokens.t(18)
                        spacing: Tokens.t(8)

                        Item {
                            width: parent.width
                            height: Math.max(name.height, copy.height)

                            Column {
                                id: name

                                width: copy.x - Tokens.t(10)
                                spacing: Tokens.t(4)

                                Txt {
                                    objectName: "archiveTitle"
                                    width: parent.width
                                    wrapMode: Text.Wrap
                                    text: entry.order.title
                                    color: Colours.bright
                                    font.pixelSize: Tokens.font.body
                                    font.weight: Font.Bold
                                }
                                // (not a label, which is all capitals: the
                                // ID is as it is typed)
                                Txt {
                                    objectName: "archiveFacts"
                                    width: parent.width
                                    wrapMode: Text.Wrap
                                    text: root.facts(entry.order)
                                    color: Colours.label
                                    font.pixelSize: Tokens.font.tiny
                                    font.letterSpacing: Tokens.font.tracking
                                }
                            }
                            SetButton {
                                id: copy

                                objectName: "archiveCopy"
                                anchors.right: parent.right
                                width: Tokens.t(30)
                                glyph: copied.running ? "check" : "content_copy"
                                tone: hovered ? Colours.coolant : Colours.engraving
                                tip: "Copy it as Markdown"
                                onClicked: {
                                    Quickshell.execDetached(["wl-copy", "--", ShiftArchive.markdown(entry.order)]);
                                    Sounds.over("copy");
                                    copied.restart();
                                }

                                Timer {
                                    id: copied

                                    interval: 1200
                                }
                            }
                        }
                        Markdown {
                            visible: text !== ""
                            width: parent.width
                            form: true
                            text: ShiftArchive.lines(entry.order.description)
                        }
                        Flow {
                            objectName: "archiveShots"
                            visible: shots.count > 0
                            width: parent.width
                            spacing: Tokens.t(6)

                            Repeater {
                                id: shots

                                // (as one text, so that only a picture come
                                // or gone makes the row again)
                                readonly property string names: root.picturesOf(entry.order).join("/")

                                model: names === "" ? [] : names.split("/")

                                OrderShot {
                                    required property string modelData

                                    name: modelData
                                }
                            }
                        }
                        // what was done, set in from the edge
                        Item {
                            visible: done.text !== ""
                            width: parent.width
                            height: done.height

                            Rectangle {
                                width: Tokens.t(2)
                                height: parent.height
                                color: Colours.coolant
                            }
                            Markdown {
                                id: done

                                objectName: "archiveDone"
                                x: Tokens.t(14)
                                width: parent.width - x
                                form: true
                                text: ShiftArchive.lines(entry.order.summary)
                            }
                        }
                    }
                }
            }
        }
        Txt {
            anchors.centerIn: page
            width: page.width - Tokens.t(40)
            visible: root.found === 0 && (ShiftArchive.read || ShiftArchive.broken !== "")
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: ShiftArchive.broken !== "" ? "NOT READ\nshiftlog-archive.json: " + ShiftArchive.broken : finder.text.trim() !== "" ? "NONE FOUND" : "NOTHING ARCHIVED YET\nA work order's words come here when it is scrapped"
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.small
        }
    }

    // the pictures of an order that are here
    function picturesOf(o: var): var {
        return o.shots.filter(n => ShiftLog.pictures.path(n) !== "");
    }
    // the line under a title: when, how long, which one
    function facts(o: var): string {
        const at = ms => Qt.formatDateTime(new Date(ms), "d MMM hh:mm").toUpperCase();
        const said = [];
        if (o.open)
            said.push("SCRAPPED WHILE IT HUNG " + at(o.gone));
        else
            said.push("CLEARED " + Qt.formatDateTime(new Date(o.closed), "hh:mm"));
        if (o.created > 0)
            said.push("HUNG " + at(o.created));
        if (o.spent)
            said.push("TOOK " + o.spent.toUpperCase());
        if (o.priority !== "normal")
            said.push(ShiftLog.priorities.find(p => p.key === o.priority)?.name ?? "");
        // (from before they were kept, or put on elsewhere and not carried
        // here, or not yet)
        const none = o.shots.length - picturesOf(o).length;
        if (none > 0 && ShiftLog.pictures.listed)
            said.push(none + (none === 1 ? " PICTURE, NOT HERE" : " PICTURES, NOT HERE"));
        if (o.files?.length > 0)
            said.push(o.files.length + (o.files.length === 1 ? " FILE, NOT KEPT" : " FILES, NOT KEPT"));
        said.push("ID " + o.id);
        // (a line breaks between two of them, never inside one)
        return said.map(w => w.replace(/ /g, "\u00a0")).join(" · ");
    }
}
