// modules/files/PathBar.qml
pragma ComponentBehavior: Bound

import QtQuick
import Criticality
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The bar along the top of a directory (FilePane.qml): back and forward,
// the path as crumbs to click or a field to type into, and the search
// field. (No key goes up a folder: the crumbs do, and Backspace.) The path
// is crumbs until it is typed into (Ctrl+L, or a click on the bare part of
// the bar); a path typed is looked at first, off the GUI thread, and one
// that is not there stays in the field, marked.
Item {
    id: root

    // the directory it heads (FilePane)
    required property var pane

    implicitHeight: backKey.height

    // to the search field, with what is in it picked; or a letter typed in
    // the rows put after it
    function toSearch(): void {
        searchField.forceActiveFocus();
        searchField.selectAll();
    }
    function typeSearch(letter: string): void {
        root.pane.search += letter;
        searchField.forceActiveFocus();
        searchField.cursorPosition = searchField.text.length;
    }

    // ---- the path typed -----------------------------------------------------
    property bool typing: false
    property string pathFault: ""
    property string probing: ""
    function typePath(): void {
        typing = true;
        pathFault = "";
        pathField.text = root.pane.inTrash ? "" : root.pane.path;
        pathField.forceActiveFocus();
        pathField.selectAll();
    }
    function submit(text: string): void {
        const t = root.pane.tidy(text.trim());
        if (t === "" || t === root.pane.path) {
            typing = false;
            root.pane.focusView();
            return;
        }
        // looked at first, off the GUI thread: a path that is not there
        // stays in the field, marked
        pathFault = "";
        if (root.pane.picker && t === "trash:") {
            pathFault = "Nothing is picked out of the trash";
            return;
        }
        probing = t;
        if (probe.path === t)
            probe.refresh();
        else
            probe.path = t;
    }
    DirModel {
        id: probe

        showHidden: true
        onStatusChanged: {
            if (root.probing === "" || status === "reading" || path !== root.probing)
                return;
            const t = root.probing;
            root.probing = "";
            if (status === "ready") {
                root.pane.go(t, false, "");
                root.pane.focusView();
            } else if (status === "notdir") {
                root.pane.go(Files.dirOf(t), false, t);
                root.pane.focusView();
            } else
                root.pathFault = status === "missing" ? "No such folder" : status === "denied" ? "Not readable: permission denied" : "Cannot be read: " + error;
        }
    }
    // Tab in the typed path: the folders that begin with what is typed,
    // one after another
    property var tabList: []
    property int tabAt: -1
    property string tabDir: ""
    property bool tabWaiting: false
    function complete(): void {
        const t = pathField.text.replace(/^~(?=\/|$)/, Files.home);
        if (tabAt >= 0 && tabList.length > 0 && t === (tabDir === "/" ? "" : tabDir) + "/" + tabList[tabAt]) {
            tabAt = (tabAt + 1) % tabList.length;
            pathField.text = (tabDir === "/" ? "" : tabDir) + "/" + tabList[tabAt];
            return;
        }
        const cut = t.lastIndexOf("/");
        if (cut < 0)
            return;
        tabDir = t.slice(0, cut) || "/";
        tabAt = -1;
        tabWaiting = true;
        completer.prefix = t.slice(cut + 1);
        if (completer.path === tabDir) {
            if (completer.status === "ready" && !completer.working)
                completer.offer();
        } else
            completer.path = tabDir;
    }
    DirModel {
        id: completer

        property string prefix: ""

        showHidden: true
        function offer(): void {
            if (!root.tabWaiting)
                return;
            root.tabWaiting = false;
            root.tabList = completions(prefix, true);
            if (root.tabList.length === 0)
                return;
            root.tabAt = 0;
            pathField.text = (root.tabDir === "/" ? "" : root.tabDir) + "/" + root.tabList[0];
        }
        onRevisionChanged: if (status === "ready")
            offer()
    }

    // ---- the keys -----------------------------------------------------------
    StepKey {
        id: backKey

        objectName: "filesBack"
        glyph: "arrow_back"
        enabled: root.pane.back.length > 0
        tip: "Back (Alt+Left); hold or right-click for where it has been"
        onClicked: root.pane.goBack()
    }
    StepKey {
        id: forwardKey

        objectName: "filesForward"
        ahead: true
        x: backKey.width + Tokens.t(4)
        glyph: "arrow_forward"
        enabled: root.pane.forward.length > 0
        tip: "Forward (Alt+Right); hold or right-click for what is ahead"
        onClicked: root.pane.goForward()
    }
    // back or forward a step, and the whole way as a menu
    component StepKey: SetButton {
        id: step

        property bool ahead: false

        text: ""
        implicitWidth: Tokens.t(30)
        implicitHeight: Tokens.t(28)

        TapHandler {
            acceptedButtons: Qt.RightButton
            onTapped: root.pane.historyMenu(step, step.ahead)
        }
        TapHandler {
            acceptedDevices: PointerDevice.TouchScreen
            onLongPressed: root.pane.historyMenu(step, step.ahead)
        }
    }

    // the crumbs: one key a folder, the end of the path kept in sight
    Rectangle {
        id: crumbBox

        x: forwardKey.x + forwardKey.width + Tokens.t(4)
        width: searchField.x - x - Tokens.t(4)
        height: parent.height
        color: Colours.display
        border.width: 1
        border.color: root.pathFault !== "" ? Colours.accent : Colours.displayEdge
        clip: true
        visible: !root.typing

        readonly property var parts: {
            if (root.pane.inTrash)
                return [
                    {
                        name: "Spent fuel (the trash)",
                        path: "trash:"
                    }
                ];
            const out = [
                {
                    name: "/",
                    path: "/"
                }
            ];
            let at = "";
            for (const s of root.pane.path.split("/").filter(x => x !== "")) {
                at += "/" + s;
                out.push({
                    name: s,
                    path: at
                });
            }
            // home as one crumb
            const h = out.findIndex(p => p.path === Files.home);
            if (h > 0) {
                out.splice(0, h + 1, {
                    name: "~",
                    path: Files.home
                });
            }
            return out;
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            onClicked: {
                Sounds.play("tick");
                root.typePath();
            }
        }
        Row {
            id: crumbs

            x: Math.min(Tokens.t(4), parent.width - width - Tokens.t(4))
            height: parent.height

            Repeater {
                model: crumbBox.parts

                Item {
                    id: crumb

                    required property var modelData
                    required property int index
                    readonly property bool last: index === crumbBox.parts.length - 1

                    width: crumbTxt.implicitWidth + Tokens.t(16)
                    height: crumbs.height

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: Tokens.t(3)
                        color: crumbHit.containsMouse ? Colours.surface1 : "transparent"
                    }
                    Txt {
                        id: crumbTxt

                        x: Tokens.t(4)
                        anchors.verticalCenter: parent.verticalCenter
                        text: crumb.modelData.name
                        font.pixelSize: Tokens.font.small
                        font.family: Tokens.font.mono
                        color: crumb.last ? Colours.displayText : Colours.displayLabel
                    }
                    Txt {
                        visible: !crumb.last && crumb.modelData.name !== "/"
                        x: parent.width - Tokens.t(8)
                        anchors.verticalCenter: parent.verticalCenter
                        text: "/"
                        font.pixelSize: Tokens.font.small
                        color: Colours.displayLabel
                        opacity: 0.6
                    }
                    MouseArea {
                        id: crumbHit

                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onClicked: mouse => {
                            Sounds.play("tick");
                            root.pane.activated();
                            if (mouse.button === Qt.RightButton) {
                                const p = crumb.mapToItem(root.pane.stackItem, 0, crumb.height);
                                root.pane.win.placeMenu(pane, {
                                    name: crumb.modelData.name,
                                    path: crumb.modelData.path,
                                    icon: "folder"
                                }, root.pane.stackItem, p.x, p.y, false);
                            } else if (crumb.last)
                                root.typePath();
                            else {
                                root.pane.go(crumb.modelData.path, false, "");
                                root.pane.focusView();
                            }
                        }
                    }
                }
            }
        }
    }
    SetField {
        id: pathField

        x: crumbBox.x
        width: crumbBox.width
        height: parent.height
        visible: root.typing
        scratch: true
        hint: "A path · Tab completes"
        onActiveFocusChanged: {
            if (activeFocus)
                root.pane.activated();
            else if (root.typing && root.pathFault === "" && root.probing === "")
                root.typing = false;
        }
        onTextEdited: {
            root.pathFault = "";
            root.tabAt = -1;
        }
        Keys.onReturnPressed: root.submit(text)
        Keys.onEnterPressed: root.submit(text)
        Keys.onTabPressed: root.complete()
        Keys.onDownPressed: {
            root.typing = false;
            root.pane.focusView();
        }
        Keys.onEscapePressed: {
            root.typing = false;
            root.pathFault = "";
            root.pane.focusView();
        }

        Rectangle {
            visible: root.pathFault !== ""
            anchors.fill: parent
            color: "transparent"
            border.width: 1
            border.color: Colours.accent
        }
    }
    SetField {
        id: searchField

        x: root.width - width
        width: Math.round(root.width * 0.28)
        height: parent.height
        scratch: true
        hint: root.pane.inside ? "Search inside files" : root.pane.finding ? "Search under here" : "Search here"
        text: root.pane.search
        onTextChanged: if (root.pane.search !== text)
            root.pane.search = text
        onActiveFocusChanged: if (activeFocus)
            root.pane.activated()
        Keys.onDownPressed: root.pane.inside ? root.pane.hits.focusList() : root.pane.focusView()
        Keys.onReturnPressed: root.pane.inside ? root.pane.hits.focusList() : root.pane.focusView()
        Keys.onEnterPressed: root.pane.inside ? root.pane.hits.focusList() : root.pane.focusView()
        Keys.onEscapePressed: {
            root.pane.endSearch();
            root.pane.focusView();
        }

        Rectangle {
            visible: root.pane.finding || root.pane.inside
            anchors.fill: parent
            color: "transparent"
            border.width: 1
            border.color: root.pane.inside ? Colours.uranium : Colours.hazard
        }
    }
    // why the typed path will not do
    Rectangle {
        visible: root.typing && root.pathFault !== ""
        z: 30
        x: crumbBox.x
        y: root.height + Tokens.t(2)
        width: faultTxt.implicitWidth + Tokens.t(16)
        height: faultTxt.implicitHeight + Tokens.t(8)
        color: Colours.crust
        border.width: 1
        border.color: Colours.accent

        Txt {
            id: faultTxt

            anchors.centerIn: parent
            text: root.pathFault
            color: Colours.accent
            font.pixelSize: Tokens.font.tiny
        }
    }
}
