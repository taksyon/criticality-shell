// services/AsideTalk.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// A question asked on the side of one of the assistant's conversations
// (/btw), and its answer: Claude knows what has been said, uses no tools,
// and the conversation itself never hears of either. With a claude up for
// the conversation it goes to that one, in the middle of its turn or not (a
// side_question on its stdin); with none it goes to one of its own, which
// resumes the conversation and keeps nothing. Each tab has one (Assistant's
// Channel). None of it is kept over a restart of the shell. An open model is
// asked the same way (its CLI is claude's); Codex has nothing of the kind,
// and the card says so.
Scope {
    id: aside

    // the conversation (Assistant's Channel)
    required property var talk

    // it can be asked at all, with who answers on the tab
    readonly property bool has: talk.engine !== "codex"
    // on its card (AsidePlate) and not put away
    property bool shown: false
    // the question and what was asked on after it, oldest first:
    // [{question, response, error}], both "" while it waits for its answer
    property var asked: []
    readonly property bool waiting: request !== ""
    // another was asked before this one was answered (the card says so)
    property bool early: false
    // the request under way ("" for none), and whether it went to the
    // claude of the conversation, not to one of its own
    property string request: ""
    property bool shared: false

    // One question. With the card up it is asked on after the ones there;
    // with it put away it starts afresh, whatever was under way.
    function ask(words: string): bool {
        const question = words.trim();
        if (question === "")
            return false;
        if (!shown)
            clear();
        shown = true;
        if (!has) {
            asked = [
                {
                    question: question,
                    response: "",
                    error: "Codex has no way to be asked beside its conversation"
                }
            ];
            return true;
        }
        if (waiting) {
            early = true;
            return false;
        }
        asked = asked.concat([
            {
                question: question,
                response: "",
                error: ""
            }
        ]);
        request = "aside-" + Date.now();
        shared = talk.takesAsides;
        giveUp.restart();
        if (shared)
            talk.proc.say(message());
        else
            alone();
        return true;
    }

    // the last one's card again; false with none to show
    function recall(): bool {
        shown = true;
        return asked.length > 0;
    }
    function dismiss(): void {
        shown = false;
    }
    function clear(): void {
        drop();
        shown = false;
        asked = [];
    }

    function drop(): void {
        giveUp.stop();
        request = "";
        early = false;
        own.due = false;
        if (own.running)
            own.running = false;
    }

    function message(): var {
        const q = {
            subtype: "side_question",
            question: asked[asked.length - 1].question
        };
        const before = asked.filter(a => a.response !== "").map(a => ({
                    question: a.question,
                    response: a.response
                }));
        if (before.length > 0)
            q.history = before;
        return {
            type: "control_request",
            request_id: request,
            request: q
        };
    }

    // a claude of its own for it
    function alone(): void {
        shared = false;
        const lost = talk.goneFolder();
        if (lost !== "") {
            settle("", "the folder " + lost + " is not there");
            return;
        }
        // (the one before may still be on its way out)
        own.due = own.running;
        if (!own.running)
            own.begin();
    }

    // A control_response, from either claude: not ours unless it names the
    // request under way (a journal read again after a restart has old ones).
    function answered(r: var): void {
        if (!waiting || String(r?.request_id ?? "") !== request)
            return;
        if (r.subtype === "success") {
            const said = String(r.response?.response ?? "").trim();
            settle(said, said === "" ? "no answer came" : "");
        } else if (shared) {
            // (its turn ended first, and it left with the question)
            alone();
        } else {
            settle("", String(r.error ?? "no answer came"));
        }
    }

    function settle(response: string, error: string): void {
        giveUp.stop();
        request = "";
        early = false;
        asked = asked.slice(0, -1).concat([
            {
                question: asked[asked.length - 1].question,
                response: response,
                error: error
            }
        ]);
    }

    // the conversation's claude went, and said nothing of it
    Connections {
        target: aside.talk.proc

        function onRunningChanged(): void {
            if (aside.waiting && aside.shared && !aside.talk.proc.running)
                aside.alone();
        }
    }

    Timer {
        id: giveUp

        interval: 90000
        onTriggered: {
            aside.drop();
            aside.settle("", "no answer came in a minute and a half");
        }
    }

    Process {
        id: own

        // to be started once the one before it has left
        property bool due: false
        property string errors: ""

        function begin(): void {
            due = false;
            errors = "";
            command = aside.talk.inFolder(aside.talk.cliArgs().concat(["--no-session-persistence"]));
            stdinEnabled = true;
            running = true;
        }

        onStarted: if (aside.waiting)
            write(JSON.stringify(aside.message()) + "\n")
        else
            running = false
        stdout: SplitParser {
            onRead: line => {
                let m;
                try {
                    m = JSON.parse(line);
                } catch (err) {
                    return;
                }
                if (m.type !== "control_response")
                    return;
                aside.answered(m.response);
                // stdin shut: the CLI leaves
                if (!own.due)
                    own.stdinEnabled = false;
            }
        }
        stderr: SplitParser {
            onRead: line => own.errors = (own.errors + "\n" + line).slice(-600)
        }
        onExited: code => {
            if (due) {
                Qt.callLater(own.begin);
                return;
            }
            if (!aside.waiting || aside.shared)
                return;
            const why = errors.trim().split("\n").pop();
            aside.settle("", code === 127 ? `no "${Config.assistant.command || "claude"}" command was found` : why !== "" ? why : "claude left with code " + code);
        }
    }
}
