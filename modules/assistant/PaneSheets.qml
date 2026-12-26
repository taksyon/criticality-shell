// modules/assistant/PaneSheets.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// The lists that stand in for the assistant's conversation (`sheet`): the
// past conversations, the Claude Code tabs, the folder a tab works in,
// the tab a reply is passed on to, and the files to attach.
Item {
    id: sheets

    required property PaneState pane

    Sheet {
        pane: sheets.pane
        visible: sheets.pane.sheet === "history"
        // (the code tabs' is one: each row names the tab it was on)
        title: (sheets.pane.talk.tools ? "CLAUDE CODE" : "CLAUDE") + " · PAST CONVERSATIONS"
        empty: "NONE PUT AWAY YET"
        removable: true
        // (one Claude Code keeps, not put away here, says where it was
        // had; its bin only leaves it out of the list from then on)
        items: sheets.pane.talk.history.map(a => ({
                    label: a.title,
                    detail: Qt.formatDateTime(new Date(a.at), "d MMM hh:mm"),
                    note: a.outside ? sheets.pane.whereHad(a.where) + (sheets.pane.talk.tools && a.dir ? " · " + Assistant.tilde(a.dir) : "") : sheets.pane.talk.tools ? Assistant.channel(a.tab || "code").title + (a.dir ? " · " + Assistant.tilde(a.dir) : "") : "",
                    icon: a.outside ? "terminal" : "chat_bubble"
                }))
        onPicked: index => {
            sheets.pane.talk.resume(index);
            sheets.pane.sheet = "";
            sheets.pane.view.stick = true;
        }
        onRemoved: index => sheets.pane.talk.forget(index)
    }
    // the Claude Code tabs open, and a key for another
    Sheet {
        pane: sheets.pane
        visible: sheets.pane.sheet === "tabs"
        title: sheets.pane.nameSaid !== "" ? "NOT NAMED · " + sheets.pane.nameSaid.toUpperCase() : "CLAUDE CODE TABS · " + sheets.pane.codeTabs.length + " OF " + Assistant.pool.length
        removable: true
        items: sheets.pane.tabRows
        onNamed: (index, name) => sheets.pane.nameTab(sheets.pane.tabRows[index].key, name)
        onPicked: index => {
            const it = sheets.pane.tabRows[index];
            if (it.add) {
                const key = Assistant.openTab();
                if (key !== "")
                    sheets.pane.tab = key;
            } else {
                sheets.pane.tab = it.key;
            }
            sheets.pane.sheet = "";
            sheets.pane.view.stick = true;
        }
        onRemoved: index => sheets.pane.dropTab(sheets.pane.tabRows[index].key)
        onActed: index => sheets.pane.pickFolder(sheets.pane.tabRows[index].key)
    }
    // the folder a code tab works in, from the tabs list
    Sheet {
        id: folderSheet
        pane: sheets.pane

        readonly property var its: Assistant.channel(sheets.pane.folderTab)
        readonly property var choices: [
            {
                label: "WORK IN THIS FOLDER",
                detail: folderSheet.its.title,
                icon: "check",
                note: sheets.pane.folderSaid,
                warn: sheets.pane.folderSaid !== "",
                lit: sheets.pane.folderDir === folderSheet.its.directory,
                here: true
            },
            {
                label: "FILE PICKER…",
                icon: "folder_open",
                picker: true
            }
        ].concat(folderSheet.its.folder !== "" ? [
            {
                label: "THE SETTINGS' FOLDER",
                // (a path, spelt as it is: not the detail's capitals)
                note: Assistant.tilde(Assistant.expand(String(Config.assistant.directory || "~"))),
                icon: "settings_backup_restore",
                reset: true
            }
        ] : [], sheets.pane.folderDir === "/" ? [] : [
            {
                label: "..",
                icon: "arrow_upward",
                up: true
            }
        ], sheets.pane.folderList.map(n => ({
                    label: n,
                    icon: "folder",
                    dir: true
                })))

        visible: sheets.pane.sheet === "folder"
        // (the tab's name on WORK IN THIS FOLDER: a long path, cut
        // from the left, keeps its end)
        title: "FOLDER · " + Assistant.tilde(sheets.pane.folderDir)
        items: folderSheet.choices
        onPicked: index => {
            const it = folderSheet.choices[index];
            if (it.here)
                sheets.pane.useFolder(sheets.pane.folderDir);
            else if (it.picker)
                sheets.pane.askFolder();
            else if (it.reset)
                sheets.pane.useFolder("");
            else if (it.up)
                sheets.pane.browseFolders(sheets.pane.folderDir.replace(/\/[^\/]*$/, "") || "/");
            else
                sheets.pane.browseFolders((sheets.pane.folderDir === "/" ? "" : sheets.pane.folderDir) + "/" + it.label);
        }
    }
    // a reply passed on to another code tab
    Sheet {
        pane: sheets.pane
        visible: sheets.pane.sheet === "pass"
        title: "PASS " + (sheets.pane.passing?.part ? "WHAT IS SELECTED" : "THE REPLY") + " ON TO" + (sheets.pane.passSaid !== "" ? " · " + sheets.pane.passSaid : "")
        items: sheets.pane.passRows
        onPicked: index => sheets.pane.passTo(index)
    }
    Sheet {
        id: fileSheet
        pane: sheets.pane

        readonly property var choices: [
            {
                label: "FILE PICKER…",
                icon: "folder_open",
                picker: true
            }
        ].concat(sheets.pane.browseDir === "/" ? [] : [
            {
                label: "..",
                icon: "arrow_upward",
                up: true
            }
        ], sheets.pane.browseList.map(n => ({
                    label: n.replace(/\/$/, ""),
                    icon: n.endsWith("/") ? "folder" : "draft",
                    dir: n.endsWith("/")
                })))

        visible: sheets.pane.sheet === "files"
        title: "ATTACH · " + sheets.pane.browseDir.replace(Assistant.home, "~")
        items: fileSheet.choices
        onPicked: index => {
            const it = fileSheet.choices[index];
            if (it.picker) {
                sheets.pane.askFiles();
            } else if (it.up) {
                sheets.pane.browse(sheets.pane.browseDir.replace(/\/[^\/]*$/, "") || "/");
            } else if (it.dir) {
                sheets.pane.browse((sheets.pane.browseDir === "/" ? "" : sheets.pane.browseDir) + "/" + it.label);
            } else {
                sheets.pane.talk.attach((sheets.pane.browseDir === "/" ? "" : sheets.pane.browseDir) + "/" + it.label);
                sheets.pane.sheet = "";
            }
        }
    }
}
