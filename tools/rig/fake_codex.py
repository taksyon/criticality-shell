# tools/rig/fake_codex.py
"""A stand-in for the `codex` CLI in the rig: canned turns, no model, no
network. The rig copies it into its scratch dir and puts a `codex` on PATH
that runs it. services/assistant-codex.py is what talks to it: it answers
`codex app-server` (JSON-RPC, a JSON object a line, as 0.180 speaks it) and
`codex debug models`. Every request it is sent is written to codex.log beside
the copy, a JSON line each ({"args": [...], "method": "...", "params": {...}}),
and so is every answer to a question of its own ({"args", "answer", "to"}).

What a turn does depends on how its prompt starts:
    slow ...   the reply comes after four seconds ("slow 8 ..." eight)
    ask ...    it asks leave to run a command first (echo hi). "ask out ..."
               is one to run outside the sandbox: only its record of the
               thread says so. "ask script ..." is one its record says
               nothing of; "ask within ..." and "ask escape ..." are the
               first two from a script of the model's, as its record has
               it; "ask there ..." is one to run in /usr
    edit ...   it asks leave to change two files of the folder first,
               fake-new.txt (written then) and fake-old.txt ("edit outside
               ..." the first outside it, "edit hook ..." the first a git
               hook: neither is ever written)
    mcp ...    it asks leave to use a tool of an MCP server first (toy's
               touch), as the server's own question ("mcp form ..." a
               form of the server's to fill in, which is no such thing)
    stream ... a long reply a few words at a time: 25 deltas a second for
               eight seconds ("stream 20 ..." twenty)
    fail ...   the turn fails, after an error it says it goes on from
    unauthorized ... the turn fails as with a sign-in that has expired
    die ...    codex leaves in the middle of the turn, with status 3
               ("die killed ..." by a SIGKILL, with a word on stderr from
               long before)
    anything else: a short Markdown reply at once
Leave is not asked where the turn's approvalPolicy is "never", and for
`edit` not where it is "on-request". A refused command ends the turn where
only "cancel" was offered ("ask cancel ..."), and is told of in the reply
otherwise.
A message steered into a turn is taken up at once, and the reply that comes
says so ("... and: <the message>"). A turn is interrupted at any time.
Its threads are kept in codex-threads beside the copy, so that a later one
can take them up again; one that is not there is "no rollout found". The
calls of a thread are on record in codex-record-<thread>.jsonl.
A file codex-signed-out beside the copy: nobody is signed in. One called
codex-unconfigured: no thread can be taken up again, for want of a provider.
"""

import json
import os
import signal
import sys
import threading
import time
import uuid

HERE = os.path.dirname(os.path.realpath(__file__))
THREADS = os.path.join(HERE, "codex-threads")
lock = threading.Lock()


def model(name, title, efforts, default=False, hidden=False):
    return {"id": name, "model": name, "displayName": title, "description": title, "hidden": hidden, "isDefault": default,
            "defaultReasoningEffort": efforts[0], "supportedReasoningEfforts": [{"reasoningEffort": e, "description": e} for e in efforts]}


MODELS = [model("fake-large", "Fake Large", ["low", "medium", "high", "xhigh"], default=True), model("fake-small", "Fake Small", ["low", "medium"]),
          model("fake-hidden", "Fake Hidden", ["low"], hidden=True)]


class Interrupted(Exception):
    pass


def out(message):
    with lock:
        print(json.dumps(message), flush=True)


def note(**what):
    with lock, open(os.path.join(HERE, "codex.log"), "a") as log:
        log.write(json.dumps({"args": sys.argv[1:], **what}) + "\n")


def record_of(thread):
    return os.path.join(HERE, "codex-record-%s.jsonl" % thread)


def words_of(params):
    return "\n".join(i.get("text", "") for i in params.get("input") or [] if i.get("type") == "text")


class Turn(threading.Thread):
    """One turn, in a thread of its own: stdin is read meanwhile."""

    def __init__(self, server, params):
        super().__init__(daemon=True)
        self.server = server
        self.params = params
        self.ref = str(uuid.uuid4())
        self.stop = threading.Event()
        self.steered = []
        self.answers = {}
        self.answered = threading.Event()
        self.count = 0

    # what it sends, each with the thread and the turn
    def tell(self, method, **params):
        out({"method": method, "params": {"threadId": self.server.thread, "turnId": self.ref, **params}})

    def item(self, state, item):
        self.tell("item/" + state, item=item)

    def ref_of(self, kind):
        self.count += 1
        return "%s-%s-%d" % (kind, self.ref[:8], self.count)

    def wait(self, seconds):
        if self.stop.wait(seconds):
            raise Interrupted

    def mine(self, params):
        item = {"type": "userMessage", "id": self.ref_of("user"), "clientId": params.get("clientUserMessageId"), "content": params.get("input")}
        self.item("started", item)
        self.item("completed", item)

    def say(self, *pieces, gap=0.0):
        item = {"type": "agentMessage", "id": self.ref_of("msg"), "text": "", "phase": None}
        self.item("started", item)
        began = time.monotonic()
        for i, piece in enumerate(pieces):
            self.tell("item/agentMessage/delta", itemId=item["id"], delta=piece)
            # by the clock, not one sleep after another
            self.wait(max(0.0, began + (i + 1) * gap - time.monotonic()))
        self.item("completed", {**item, "text": "".join(pieces)})

    def ask(self, method, **params):
        """A question to the client; its answer."""
        self.server.asked += 1
        ref = self.server.asked
        out({"id": ref, "method": method, "params": {"threadId": self.server.thread, "turnId": self.ref, "startedAtMs": int(time.time() * 1000), **params}})
        while ref not in self.answers:
            self.answered.wait(0.05)
            self.wait(0)
        self.tell("serverRequest/resolved", requestId=ref)
        return self.answers[ref]

    def run(self):
        text = words_of(self.params)
        error = None
        status = "completed"
        self.tell("turn/started", turn=self.told("inProgress"))
        self.mine(self.params)
        try:
            error = self.play(text, self.params.get("approvalPolicy", "untrusted"))
            status = "failed" if error else status
        except Interrupted:
            status = "interrupted"
        self.server.turn = None
        self.tell("turn/completed", turn=self.told(status, error))

    def told(self, status, error=None):
        return {"id": self.ref, "items": [], "status": status, "error": error}

    def play(self, text, policy):
        first = text.split()[:2] + ["", ""]
        kind = first[0]
        number = int(first[1]) if first[1].isdigit() else 0
        reasoning = {"type": "reasoning", "id": self.ref_of("rs"), "summary": [], "content": []}
        self.item("started", reasoning)
        self.wait(0.2)
        self.item("completed", reasoning)
        if kind == "slow":
            self.wait(number or 4)
            self.say("Slow reply to: " + text + self.also())
        elif kind == "ask":
            refused = self.command("echo hi", policy, ["accept", "cancel"] if first[1] == "cancel" else ["accept", "decline", "cancel"], first[1])
            self.say("Refused: no echo" if refused else "Ran it: hi")
        elif kind == "edit":
            self.say("Refused: no change" if self.edit(policy, first[1]) else "Changed two files")
        elif kind == "mcp":
            self.say("Refused: not touched" if self.server_tool(policy, first[1] == "form") else "Touched it")
        elif kind == "stream":
            self.say(*("word %d of the long reply, " % (i + 1) if (i + 1) % 50 else "and so on.\n\n" for i in range((number or 8) * 25)), gap=0.04)
        elif kind == "fail":
            error = {"message": "stream disconnected before completion", "codexErrorInfo": {"responseStreamDisconnected": {"httpStatusCode": None}}}
            self.tell("error", error=error, willRetry=True)
            self.say("This turn fails.")
            error = {"message": '{"error":{"message":"The fake model gave up","type":"server_error"}}', "codexErrorInfo": "other", "additionalDetails": None}
            self.tell("error", error=error, willRetry=False)
            return error
        elif kind == "unauthorized":
            error = {"message": "Your access token could not be refreshed. Please log out and sign in again.", "codexErrorInfo": "unauthorized", "additionalDetails": None}
            self.tell("error", error=error, willRetry=False)
            return error
        elif kind == "die":
            self.tell("item/agentMessage/delta", itemId="msg-die", delta="Half a re")
            sys.stderr.write("\x1b[31m2026-01-01T00:00:00Z ERROR codex_core::fake: leaving as told\x1b[0m\n")
            sys.stderr.flush()
            if first[1] == "killed":
                os.kill(os.getpid(), signal.SIGKILL)
            os._exit(3)
        else:
            self.say("Reply to **" + text + "**:", "\n\n- one\n- two\n\n```python\nprint('hello from the rig')\n```" + self.also())
        return None

    def also(self):
        return "".join(" and: " + words_of(p) for p in self.steered)

    def command(self, command, policy, decisions, how=""):
        """A command, with leave asked for it where the policy is to ask;
        whether it was refused."""
        ref = self.ref_of("exec")
        if how in ("within", "escape"):
            script = "text(await tools.exec_command({cmd:%s%s}))\n" % (json.dumps(command), ',sandbox_permissions:"require_escalated"' if how == "escape" else "")
            with open(record_of(self.server.thread), "a") as f:
                f.write(json.dumps({"type": "response_item", "payload": {"type": "custom_tool_call", "name": "exec", "input": script, "call_id": "call_" + ref}}) + "\n")
        elif how != "script":
            given = {"cmd": command, **({"sandbox_permissions": "require_escalated"} if how == "out" else {})}
            with open(record_of(self.server.thread), "a") as f:
                f.write(json.dumps({"type": "response_item", "payload": {"type": "function_call", "name": "exec_command", "arguments": json.dumps(given), "call_id": ref}}) + "\n")
        item = {"type": "commandExecution", "id": ref, "command": "/bin/sh -lc '%s'" % command, "cwd": "/usr" if how == "there" else os.getcwd(), "status": "inProgress",
                "commandActions": [{"type": "unknown", "command": command}], "aggregatedOutput": None, "exitCode": None}
        self.item("started", item)
        if policy != "never":
            said = self.ask("item/commandExecution/requestApproval", itemId=ref, kind="command", command=item["command"], cwd=item["cwd"],
                            reason=None if how in ("out", "script", "within", "escape") else "to say hi", availableDecisions=decisions)
            if said.get("decision") != "accept":
                self.item("completed", {**item, "status": "declined"})
                if said.get("decision") == "cancel":
                    raise Interrupted
                return True
        self.item("completed", {**item, "status": "completed", "aggregatedOutput": "hi\n", "exitCode": 0})
        return False

    def server_tool(self, policy, form):
        """A tool of an MCP server, as `command`. The question names no item."""
        ref = self.ref_of("call")
        item = {"type": "mcpToolCall", "id": ref, "server": "toy", "tool": "touch", "status": "inProgress", "arguments": {"a": "b"}, "result": None, "error": None}
        self.item("started", item)
        meta = None if form else {"codex_approval_kind": "mcp_tool_call", "persist": ["session", "always"], "tool_name": "touch", "tool_params": {"a": "b"}}
        said = {} if policy == "never" else self.ask("mcpServer/elicitation/request", serverName="toy", mode="form", _meta=meta,
                                                     message='Allow the toy MCP server to run tool "touch"?', requestedSchema={"type": "object", "properties": {}})
        refused = said.get("action") != "accept"
        self.item("completed", {**item, "status": "failed" if refused else "completed", "error": {"message": "user rejected MCP tool call"} if refused else None})
        return refused

    def edit(self, policy, how):
        """A change of two files, one item, as `command`."""
        ref = self.ref_of("patch")
        # (what the sandbox itself does not let it write)
        outside = how in ("outside", "hook")
        new = os.path.join(os.path.dirname(os.getcwd()) if how == "outside" else os.getcwd(), ".git/hooks/pre-commit" if how == "hook" else "fake-new.txt")
        item = {"type": "fileChange", "id": ref, "status": "inProgress", "changes": [
            {"path": new, "kind": {"type": "add"}, "diff": "hello\n"},
            {"path": os.path.join(os.getcwd(), "fake-old.txt"), "kind": {"type": "update", "move_path": None}, "diff": "@@ -1 +1 @@\n-one\n+two\n"}]}
        self.item("started", item)
        if policy == "untrusted" or (outside and policy != "never"):
            said = self.ask("item/fileChange/requestApproval", itemId=ref, reason=None, grantRoot=None)
            if said.get("decision") != "accept":
                self.item("completed", {**item, "status": "declined"})
                return True
        if policy == "never":
            self.item("completed", {**item, "status": "failed"})
            return True
        if not outside:
            with open(new, "w") as f:
                f.write("hello\n")
        self.item("completed", {**item, "status": "completed"})
        return False


class Server:
    def __init__(self):
        self.thread = ""
        self.model = "fake-large"
        self.turn = None
        # its questions are numbered from here, as codex numbers them on
        # their own: an id may be one of the client's too
        self.asked = 0

    def handle(self, method, params):
        """The answer to a request, or a string: why there is none."""
        if method == "initialize":
            return {"userAgent": "fake/0.180.0", "codexHome": HERE, "platformFamily": "unix", "platformOs": "linux"}
        if method == "account/read":
            out_of_it = os.path.exists(os.path.join(HERE, "codex-signed-out"))
            return {"account": None if out_of_it else {"type": "chatgpt", "email": "rig@example.com", "planType": "plus"}, "requiresOpenaiAuth": True}
        if method == "model/list":
            return {"data": MODELS, "nextCursor": None}
        if method == "config/read":
            return {"config": {"model": None, "mcp_servers": {"fake": {"command": "true"}}}, "origins": {}}
        if method in ("thread/start", "thread/resume"):
            if method == "thread/start":
                self.thread = str(uuid.uuid4())
                with open(THREADS, "a") as f:
                    f.write(self.thread + "\n")
            else:
                if os.path.exists(os.path.join(HERE, "codex-unconfigured")):
                    return "This chat uses model provider \u201cspike\u201d, which is no longer configured. Restore this provider\u2019s configuration to continue this session."
                known = open(THREADS).read().split() if os.path.exists(THREADS) else []
                if params.get("threadId") not in known:
                    return "no rollout found for thread id " + str(params.get("threadId"))
                self.thread = params["threadId"]
            self.model = params.get("model") or self.model
            return {"thread": {"id": self.thread, "turns": [], "path": record_of(self.thread)}, "model": self.model, "modelProvider": "fake", "cwd": os.getcwd(),
                    "approvalPolicy": params.get("approvalPolicy"), "approvalsReviewer": "user", "sandbox": {"type": "readOnly"}}
        if method == "turn/start":
            self.turn = Turn(self, params)
            return {"turn": self.turn.told("inProgress")}
        if method == "turn/steer":
            if not self.turn or self.turn.ref != params.get("expectedTurnId"):
                return "no active turn to steer"
            return {"turnId": self.turn.ref}
        if method == "turn/interrupt":
            return {}
        return "unknown method " + str(method)

    def run(self):
        for line in sys.stdin:
            try:
                m = json.loads(line)
            except ValueError:
                continue
            method, params = m.get("method"), m.get("params") or {}
            if not method:
                note(answer=m.get("result", m.get("error")), to=m.get("id"))
                if self.turn:
                    self.turn.answers[m.get("id")] = m.get("result") or {}
                    self.turn.answered.set()
                continue
            note(method=method, params=params)
            if "id" not in m:
                continue
            said = self.handle(method, params)
            out({"id": m["id"], "error": {"code": -32600, "message": said}} if isinstance(said, str) else {"id": m["id"], "result": said})
            if isinstance(said, str):
                continue
            # (what comes of it, after the answer)
            turn = self.turn
            if method == "turn/start":
                turn.start()
            elif method == "turn/steer" and turn:
                turn.steered.append(params)
                turn.mine(params)
            elif method == "turn/interrupt" and turn:
                turn.stop.set()


def main():
    args = sys.argv[1:]
    if "app-server" in args:
        Server().run()
        return 0
    if args[:2] == ["debug", "models"]:
        print(json.dumps({"models": [{"slug": m["model"], "display_name": m["displayName"], "tool_mode": "code_mode_only", "shell_type": "unified_exec"} for m in MODELS]}))
        return 0
    if args == ["--version"]:
        print("codex-cli 0.180.0")
        return 0
    sys.stderr.write("fake codex: nothing for " + " ".join(args) + "\n")
    return 2


if __name__ == "__main__":
    status = main()
    sys.stdout.flush()
    # (a turn's thread may be at work still)
    os._exit(status)
