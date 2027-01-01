# tools/rig/fake_claude.py
"""A stand-in for the `claude` CLI in the rig: canned turns, no model, no
network. The rig copies it into its scratch dir and puts a `claude` on PATH
that runs it. Every prompt it is sent is written to claude.log beside the
copy, a JSON line each ({"args": [...], "text": "..."}).

What it answers depends on how the prompt starts:
    slow ...   the reply comes after four seconds
    ask ...    it asks leave to run a tool first (Bash: echo hi); "ask
               slow ..." then takes four seconds over it
    asks ...   it asks leave for Bash twice (r1: echo 1, r2: echo 2), three
               seconds apart ("asks 6 ..." six), with a tool row for each
    fail ...   the turn ends in an error
    steps ...  a turn of six steps, half a second each: a tool, its
               result, a line of the reply; "steps 12 ..." makes twelve
    quota {...} the rest of the prompt is said as the plan's use (a
               rate_limit_event's unifiedWindows, as JSON, or its whole
               rate_limit_info where it has that key), then a reply
    meanwhile ... two tools with word on how it goes between them and
               after them (the same words), sent as the CLI sends it (a
               thinking block that carries the words, in a message that
               marks it), thinking with no words before, and thinking
               with words and no mark after
    agents ... an agent is sent to the background and the turn ends; three
               seconds on ("agents 8 ..." eight) the agent is done and its
               report is a turn of the CLI's own (its stdin has to be open
               till then)
    workflow ... a workflow is set going in the background (the Workflow
               tool, a local_workflow task) and the turn ends: three phases,
               two agents in the first two and one in the last, its progress
               said as the CLI 2.1.347 says it (task_progress with the whole
               workflow_progress list each time, an agent's phase only once
               the script reaches it, one message with no more than
               workflow_agent_tool_calls) over twelve seconds ("workflow 20
               ..." twenty), then task_updated, task_notification and its
               report as a turn of the CLI's own. "workflow 12 bare ..."
               declares no phases; "... fail ..." ends it failed after the
               second phase; "... quit ..." leaves half way, with no word
               on the workflow (its stdin shut under it does the same)
    chain ...  a two-second reply ("chain 8 ..." eight); then every message that was written to
               its stdin meanwhile is taken up as the real CLI does (said
               back with isReplay, then answered), until stdin is shut
    big ...    a reply of two megabytes, in one line, and 600 small lines
               after it
    spawn ...  it starts a child of its own, in another process group and
               deaf to SIGTERM
               (its pid in claude-child.pid beside the copy), and one in a
               session of its own, as the real CLI starts a tool's shell,
               deaf too (claude-child-own.pid), then is slow
               ("spawn 30 ..." thirty seconds)
    flood ...  600 tool rows five milliseconds apart ("flood 900 ..." 900),
               then a reply
    stream ... a long reply that comes a few words at a time, as the real
               CLI writes one: 25 text deltas a second for eight seconds
               ("stream 20 ..." twenty), a paragraph every two seconds,
               then the whole of it as one message. The rate is fixed, so
               that what the shell spends on it can be measured
               (checks/check_cpu.py)
    where ...  the reply says its umask and its directory
    idle ...   it says nothing for a minute ("idle 5 ..." five seconds) and
               does not look at its stdin, then replies
    deaf ...   the same, and it does not go when asked to (SIGTERM)
    exit N ... it leaves with status N, and no result
    anything else: a short Markdown reply at once
A word "sess NAME" anywhere in the prompt makes its session "s-NAME"
(what system/init says, and so what the next turn resumes), or NAME itself
if it is an id as the real CLI's are; without it the session is "s-1".
`claude auth status` says a subscription is logged in.
A side question (a control_request side_question on its stdin, as /btw
sends it) is answered at any time but while it is deaf or its stdin is
shut, "Aside: " and the question, "(after N)" with N asked before it, and
written to claude.log ({"args", "aside", "history"}). With "slowly" in it
the answer takes three seconds, and stdin shut meanwhile cancels it as the
real CLI does; with "broken" in it, it is an error.
A change of the model, the permission mode or ultracode asked of it on its
stdin (set_model, set_permission_mode, apply_flag_settings) is answered at
once, whatever the turn does: done, or an error with "refuses" in the
prompt.
Asked how much of the plan is used (get_usage) it says what the file
claude-usage.json in $XDG_RUNTIME_DIR holds, or an error without one.
With `--output-format text` (a one-off turn, as a conversation's naming
is) it reads the prompt from stdin and prints one line: "Fake name: "
and the prompt's first user line ("fail" in it: no name, status 1;
"slowname" in it: after four seconds).
"""

import json
import os
import signal
import subprocess
import sys
import threading
import time

HERE = os.path.dirname(os.path.realpath(__file__))
# the session system/init names: "s-1", or the prompt's "sess NAME"
SESSION = "s-1"
# the model it says it runs on (--model, as the real CLI resolves it)
MODEL = "claude-opus-5-5"


def out(message):
    print(json.dumps(message), flush=True)


def say(words):
    out({"type": "stream_event", "event": {"type": "content_block_start", "content_block": {"type": "text"}}})
    out({"type": "stream_event", "event": {"type": "content_block_delta", "delta": {"type": "text_delta", "text": words}}})
    out({"type": "stream_event", "event": {"type": "content_block_stop"}})
    out({"type": "assistant", "message": {"content": [{"type": "text", "text": words}]}})


def update(words):
    """What the CLI sends when Claude tells you how a turn is going: a
    thinking block that carries the words (streamed as thinking), in a
    message that says which of its blocks is one."""
    out({"type": "stream_event", "event": {"type": "content_block_start", "content_block": {"type": "thinking", "thinking": ""}}})
    out({"type": "stream_event", "event": {"type": "content_block_delta", "delta": {"type": "thinking_delta", "thinking": words}}})
    out({"type": "assistant", "message": {"content": [{"type": "thinking", "thinking": words + "\n\n", "signature": "x"}]}, "narration_block_indexes": [0]})
    out({"type": "stream_event", "event": {"type": "content_block_stop"}})


def thought(words=""):
    """The CLI's thinking proper: a thinking block with no words, or (a
    CLI set to show what it thought) with them, and not marked."""
    out({"type": "stream_event", "event": {"type": "content_block_start", "content_block": {"type": "thinking", "thinking": ""}}})
    out({"type": "assistant", "message": {"content": [{"type": "thinking", "thinking": words, "signature": "x"}]}})
    out({"type": "stream_event", "event": {"type": "content_block_stop"}})


def tool(ref, command, why=None, name="Bash", said=None):
    """A tool's call: Bash on `command` (with what it is for, `why`), or
    the tool `name` with the input `said`."""
    if said is None:
        said = {"command": command}
        if why:
            said["description"] = why
    out({"type": "assistant", "message": {"content": [{"type": "tool_use", "id": ref, "name": name, "input": said}]}})


def tool_done(ref):
    out({"type": "user", "message": {"role": "user", "content": [{"type": "tool_result", "tool_use_id": ref, "content": "ok"}]}})


def words_of(message):
    content = message["message"]["content"]
    if isinstance(content, str):
        return content
    return "".join(c.get("text", "") for c in content if c.get("type") == "text")


# a command of several lines, and long ones
LONG_COMMAND = "for name in one two three; do\n    printf '%s\\n' \"$name\"\ndone\n" + "\n".join(
    "wc -l docs/page-%02d.md | sort -n | tail -n 1 # the longest page of part %d" % (i, i) for i in range(1, 9))
# a tool with a long name, as an MCP server's are, and what it is called with
LONG_TOOL = "mcp__plant_gauges__read_every_gauge_on_the_panel"
LONG_INPUT = {"panel": "primary loop", "gauges": ["coolant temperature at the outlet of pump %d" % i for i in range(1, 9)]}


def number(text, default):
    """The number that follows a prompt's first word ("steps 12 ..."), or
    the default."""
    words = text.split()
    return int(words[1]) if len(words) > 1 and words[1].isdigit() else default


def workflow(text, eof):
    """The `workflow` turn: a workflow in the background, its progress as
    the real CLI sends it (captured from 2.1.347), then its report. False
    when the CLI would have left before the end."""
    words = text.split()
    total = number(text, 12)
    bare = "bare" in words
    fails = "fail" in words
    quits = "quit" in words
    began = time.time()
    ms = lambda: int(time.time() * 1000)
    task = {"task_id": "w1", "run_id": "w1-run", "tool_use_id": "workflow-1"}
    titles = [] if bare else ["look", "build", "check"]
    # the script's agents, in the order it calls them: (phase, label)
    plan = [(1, "look:a"), (1, "look:b"), (2, "build:a"), (2, "build:b"), (3, "check")]
    called = []

    def snapshot():
        items = [{"type": "workflow_phase", "index": i + 1, "title": t} for i, t in enumerate(titles)]
        return items + [dict(a) for a in called]

    def usage():
        return {"total_tokens": sum(a.get("tokens", 0) for a in called), "tool_uses": sum(a.get("toolCalls", 0) for a in called),
                "duration_ms": ms() - int(began * 1000)}

    def progress(about, **extra):
        message = {"type": "system", "subtype": "task_progress", **task, "description": "%s: %s" % (about.get("phaseTitle", "workflow"), about["label"]),
                   "usage": usage(), "last_tool_name": about["label"], "summary": "Look, build, check"}
        message.update(extra or {"workflow_progress": snapshot()})
        out(message)

    def call(n, started=True):
        phase, label = plan[n]
        a = {"type": "workflow_agent", "index": n + 1, "label": label, "model": "claude-haiku-5-5", "state": "start",
             "queuedAt": ms(), "promptPreview": "Do the part called " + label, "lastProgressAt": ms()}
        if not bare:
            a.update({"phaseIndex": phase, "phaseTitle": titles[phase - 1]})
        called.append(a)
        if started:
            start(n)
        return a

    def start(n):
        called[n].update({"agentId": "a%d" % (n + 1), "startedAt": ms(), "attempt": 1, "promptFramed": True, "lastProgressAt": ms()})

    def finish(n, state="done"):
        a = called[n]
        a.update({"state": state, "tokens": 10000 + n, "toolCalls": 2, "durationMs": ms() - a["startedAt"], "resultPreview": "ok", "lastProgressAt": ms()})
        progress(a)

    def at(units):
        """Sleep until that tenth of the run; False if stdin was shut."""
        time.sleep(max(0, began + total * units / 10 - time.time()))
        return not eof.is_set()

    out({"type": "assistant", "message": {"content": [{"type": "tool_use", "id": "workflow-1", "name": "Workflow",
                                                       "input": {"script": "export const meta = {name: 'look-build-check', phases: [...]}"}}]}})
    out({"type": "system", "subtype": "background_tasks_changed", "tasks": [{"task_id": "w1", "run_id": "w1-run", "task_type": "local_workflow",
                                                                             "description": "Look, build, check", "start_time": ms()}]})
    out({"type": "system", "subtype": "task_started", **task, "description": "Look, build, check", "task_type": "local_workflow",
         "workflow_name": "look-build-check", "prompt": "export const meta = ..."})
    out({"type": "user", "message": {"role": "user", "content": [{"type": "tool_result", "tool_use_id": "workflow-1",
                                                                  "content": "Workflow launched in background. Task ID: w1"}]}})
    say("A workflow is on it.")
    result()
    # (the second agent waits its turn a moment: listed, not started)
    if not at(0.1):
        return False
    call(0)
    progress(call(1, started=False))
    if not at(0.5):
        return False
    start(1)
    progress(called[1])
    if not at(1):
        return False
    progress(called[0], workflow_agent_tool_calls=[{"index": 1, "toolCalls": 2}])
    for units, step in ((2, lambda: finish(0)), (3, lambda: finish(1)), (3.1, lambda: (call(2), progress(call(3)))), (5, lambda: finish(2))):
        if not at(units):
            return False
        step()
    if quits:
        sys.stderr.write("leaving half way through the workflow\n")
        return False
    if not at(6):
        return False
    finish(3, "error" if fails else "done")
    end = "failed" if fails else "completed"
    if not fails:
        for units, step in ((6.1, lambda: progress(call(4))), (9, lambda: finish(4))):
            if not at(units):
                return False
            step()
    out({"type": "system", "subtype": "task_updated", "task_id": "w1", "run_id": "w1-run", "patch": {"status": end, "end_time": ms()}})
    out({"type": "system", "subtype": "task_notification", **task, "status": end, "summary": 'Dynamic workflow "Look, build, check" ' + end,
         "usage": usage(), "workflow_progress": snapshot(), "workflow_progress_omitted": 0})
    out({"type": "system", "subtype": "background_tasks_changed", "tasks": []})
    out({"type": "system", "subtype": "init", "session_id": SESSION})
    say("The workflow reports: " + ("one part failed." if fails else "all five parts done."))
    result()
    return True


# what --prompt-suggestions brings after a reply (none for a message with
# "mum" in it, as the CLI has none after a conversation's first turn)
SUGGESTS = "--prompt-suggestions" in sys.argv
MUM = False


def result(error=False):
    out({"type": "result", "subtype": "error_during_execution" if error else "success", "is_error": error, "result": "failed" if error else "ok"})
    if SUGGESTS and not error and not MUM:
        out({"type": "prompt_suggestion", "suggestion": "run the checks again"})


def side_question(message, args, eof):
    """Answer what /btw asks: a thread of its own, whatever the turn does."""
    asked = message["request"]
    question, history = asked.get("question", ""), asked.get("history") or []
    with open(os.path.join(HERE, "claude.log"), "a") as log:
        log.write(json.dumps({"args": args, "aside": question, "history": history}) + "\n")
    reply = {"subtype": "success", "request_id": message["request_id"],
             "response": {"response": "Aside: **%s**%s" % (question, " (after %d)" % len(history) if history else ""), "synthetic": False}}
    if "broken" in question:
        reply = {"subtype": "error", "request_id": message["request_id"], "error": "the side is broken"}
    elif eof.wait(3 if "slowly" in question else 0.2) and "slowly" in question:
        reply = {"subtype": "error", "request_id": message["request_id"], "error": "Side question cancelled",
                 "error_code": "side_question_cancelled"}
    out({"type": "control_response", "response": reply})


def asks_for(line, *what):
    try:
        m = json.loads(line)
    except ValueError:
        return False
    return m.get("type") == "control_request" and (m.get("request") or {}).get("subtype") in what


def is_side_question(line):
    return asks_for(line, "side_question")


def switch(message, refused):
    """Answer a change of the model, the mode or a setting."""
    said = {"request_id": message["request_id"]}
    said.update({"subtype": "error", "error": "not to be had here"} if refused else {"subtype": "success", "response": {}})
    out({"type": "control_response", "response": said})


def main():
    args = sys.argv[1:]
    if args[:2] == ["auth", "status"]:
        print(json.dumps({"loggedIn": True, "subscriptionType": "max"}))
        return 0
    if "--output-format" in args and args[args.index("--output-format") + 1:][:1] == ["text"]:
        prompt = sys.stdin.read()
        with open(os.path.join(HERE, "claude.log"), "a") as log:
            log.write(json.dumps({"args": args, "text": prompt}) + "\n")
        first = next((l[len("User: "):] for l in prompt.splitlines() if l.startswith("User: ")), "")
        if "fail" in first:
            return 1
        if "slowname" in first:
            time.sleep(4)
        print("Fake name: " + first[:40] + ".")
        return 0
    first = sys.stdin.readline()
    if not first.strip():
        return 0
    lines = []
    eof = threading.Event()

    def reader():
        for line in sys.stdin:
            if is_side_question(line):
                threading.Thread(target=side_question, args=(json.loads(line), args, eof), daemon=True).start()
            elif asks_for(line, "set_model", "set_permission_mode", "apply_flag_settings"):
                switch(json.loads(line), "refuses" in first)
            else:
                lines.append(line)
        eof.set()

    threading.Thread(target=reader, daemon=True).start()
    message = json.loads(first)
    if is_side_question(first):
        # one with no turn: answer it and leave as stdin is shut
        side_question(message, args, eof)
        eof.wait(10)
        return 0
    if message.get("type") != "user":
        # a control request with no message: answer and leave. How much of
        # the plan is used (get_usage) is what claude-usage.json in the
        # runtime directory says; without one it is not known, as to a CLI
        # that has no such request
        if (message.get("request") or {}).get("subtype") == "get_usage":
            try:
                with open(os.path.join(os.environ.get("XDG_RUNTIME_DIR", ""), "claude-usage.json")) as f:
                    told = {"subtype": "success", "response": json.load(f)}
            except OSError:
                told = {"subtype": "error", "error": "Unsupported control request subtype: get_usage"}
            out({"type": "control_response", "response": dict(told, request_id=message.get("request_id"))})
            return 0
        out({"type": "control_response", "response": {"subtype": "success", "request_id": message.get("request_id"), "response": {"applied": {"ultracodeAvailable": True}}}})
        return 0
    text = words_of(message)
    global SESSION, MODEL
    # (the model the shell asked for, as the real CLI names it once it is
    # resolved)
    if "--model" in args and args[args.index("--model") + 1:]:
        asked = args[args.index("--model") + 1]
        MODEL = asked if asked.startswith("claude-") else "claude-%s-5-5" % asked
    words = text.split()
    globals()["MUM"] = "mum" in words
    if "sess" in words[:-1]:
        name = words[words.index("sess") + 1]
        SESSION = name if len(name) == 36 and name.count("-") == 4 else "s-" + name
    if text.startswith("deaf"):
        signal.signal(signal.SIGTERM, signal.SIG_IGN)
    with open(os.path.join(HERE, "claude.log"), "a") as log:
        log.write(json.dumps({"args": args, "text": text}) + "\n")
    out({"type": "system", "subtype": "init", "session_id": SESSION, "slash_commands": ["compact", "review"], "model": MODEL})
    time.sleep(0.2)
    if text.startswith("slow"):
        time.sleep(4)
        say("Slow reply to: " + text)
        result()
    elif text.startswith("asks"):
        for i in (1, 2):
            had = len(lines)
            out({"type": "control_request", "request_id": "r%d" % i, "request": {"subtype": "can_use_tool", "tool_name": "Bash", "input": {"command": "echo %d" % i}, "tool_use_id": "tu%d" % i}})
            while len(lines) == had and not eof.is_set():
                time.sleep(0.05)
            tool("tu%d" % i, "echo %d" % i)
            tool_done("tu%d" % i)
            say("Ran %d" % i)
            if i == 1:
                time.sleep(number(text, 3))
        result()
    elif text.startswith("ask"):
        out({"type": "control_request", "request_id": "r1", "request": {"subtype": "can_use_tool", "tool_name": "Bash", "input": {"command": "echo hi"}, "tool_use_id": "tu1"}})
        while not lines and not eof.is_set():
            time.sleep(0.05)
        if text.startswith("ask slow"):
            time.sleep(4)
        say("Ran it: hi")
        result()
    elif text.startswith("fail"):
        say("This turn fails.")
        result(error=True)
    elif text.startswith("steps"):
        for i in range(1, number(text, 6) + 1):
            tool("step-%d" % i, "step %d" % i)
            time.sleep(0.5)
            tool_done("step-%d" % i)
            say("Step %d done." % i)
        say("All steps done: " + text)
        result()
    elif text.startswith("explain"):
        # a long word first, so that the rows after it are at the foot
        # of a conversation taller than its plate; then a command with
        # what it is for, as the CLI's Bash tool sends it, longer than two
        # lines of any plate; one with nothing said; and a tool with a
        # long name
        say("\n\n".join("Paragraph %d of what is about to be done." % i for i in range(1, 41)))
        tool("why-1", LONG_COMMAND, "Print three names, then count the lines of every page")
        time.sleep(0.3)
        tool_done("why-1")
        tool("why-2", "true")
        time.sleep(0.3)
        tool_done("why-2")
        tool("why-3", "", name=LONG_TOOL, said=LONG_INPUT)
        time.sleep(0.3)
        tool_done("why-3")
        say("Explained: " + text)
        result()
    elif text.startswith("quota"):
        # how much of the plan is used, as the CLI says it: the rest of
        # the prompt is the windows, as JSON
        told = json.loads(text[len("quota"):])
        out({"type": "rate_limit_event", "rate_limit_info": told if "unifiedWindows" in told else {"status": "allowed", "unifiedWindows": told}})
        say("Counted.")
        result()
    elif text.startswith("meanwhile"):
        # word along the way, as the CLI sends it: between two tools, a
        # thinking block that carries words, marked; its thinking proper
        # has none, or has them and no mark
        thought()
        tool("mean-1", "first")
        time.sleep(0.3)
        tool_done("mean-1")
        update("Half way: the first is done and the second is going.")
        tool("mean-2", "second")
        time.sleep(0.3)
        tool_done("mean-2")
        thought("Weighing what to say of the two.")
        update("Half way: the first is done and the second is going.")
        say("Both done: " + text)
        result()
    elif text.startswith("agents"):
        tool("agent-1", "look into it")
        out({"type": "system", "subtype": "task_started", "task_id": "t1", "task_type": "local_agent", "tool_use_id": "agent-1",
             "subagent_type": "general-purpose", "description": "look into it", "is_backgrounded": True})
        out({"type": "system", "subtype": "background_tasks_changed", "tasks": [{"task_id": "t1", "task_type": "local_agent"}]})
        tool_done("agent-1")
        say("An agent is on it.")
        result()
        time.sleep(number(text, 3))
        if eof.is_set():
            # stdin shut under the agent: the real CLI would leave too
            return 3
        out({"type": "system", "subtype": "task_notification", "task_id": "t1", "status": "completed", "summary": "looked into it"})
        out({"type": "system", "subtype": "background_tasks_changed", "tasks": []})
        out({"type": "system", "subtype": "init", "session_id": SESSION})
        say("The agent reports: all is well.")
        result()
    elif text.startswith("workflow"):
        if not workflow(text, eof):
            # (as the real CLI would: gone, with no word on the workflow)
            return 3
    elif text.startswith("chain"):
        time.sleep(number(text, 2))
        say("Chain reply to: " + text)
        result()
        done = 0
        while not eof.is_set() or done < len(lines):
            if done == len(lines):
                time.sleep(0.05)
                continue
            line = lines[done]
            done += 1
            try:
                more = json.loads(line)
            except ValueError:
                continue
            if more.get("type") != "user":
                continue
            with open(os.path.join(HERE, "claude.log"), "a") as log:
                log.write(json.dumps({"args": args, "text": words_of(more)}) + "\n")
            out({"type": "user", "isReplay": True, "uuid": more.get("uuid"), "message": more["message"]})
            out({"type": "system", "subtype": "init", "session_id": SESSION})
            time.sleep(1)
            say("Chain reply to: " + words_of(more))
            result()
        return 0
    elif text.startswith("big"):
        say("big " + "x" * (2 * 1024 * 1024))
        # (and many small ones after it, each a write of its own)
        for i in range(600):
            out({"type": "system", "subtype": "noise", "n": i})
            time.sleep(0.002)
        result()
    elif text.startswith("spawn"):
        child = subprocess.Popen([sys.executable, "-I", "-c", "import signal, time\nsignal.signal(signal.SIGTERM, signal.SIG_IGN)\ntime.sleep(300)", "claude-child"],
                                 stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, process_group=0)
        with open(os.path.join(HERE, "claude-child.pid"), "w") as f:
            f.write(str(child.pid))
        own = subprocess.Popen([sys.executable, "-I", "-c", "import signal, time\nsignal.signal(signal.SIGTERM, signal.SIG_IGN)\ntime.sleep(300)", "claude-child-own"],
                               stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        with open(os.path.join(HERE, "claude-child-own.pid"), "w") as f:
            f.write(str(own.pid))
        time.sleep(number(text, 4))
        say("Slow reply to: " + text)
        result()
    elif text.startswith("flood"):
        for i in range(1, number(text, 600) + 1):
            tool("flood-%d" % i, "flood %d" % i)
            time.sleep(0.005)
        say("Flood done: " + text)
        result()
    elif text.startswith("stream"):
        out({"type": "stream_event", "event": {"type": "content_block_start", "content_block": {"type": "text"}}})
        said = []
        began = time.monotonic()
        for i in range(number(text, 8) * 25):
            piece = "word %d of the long reply, " % (i + 1) if (i + 1) % 50 else "and so on.\n\n"
            said.append(piece)
            out({"type": "stream_event", "event": {"type": "content_block_delta", "delta": {"type": "text_delta", "text": piece}}})
            # by the clock, not one sleep after another: the rate holds
            # however long a write takes
            time.sleep(max(0.0, began + (i + 1) / 25 - time.monotonic()))
        out({"type": "stream_event", "event": {"type": "content_block_stop"}})
        out({"type": "assistant", "message": {"content": [{"type": "text", "text": "".join(said)}]}})
        result()
    elif text.startswith("where"):
        mask = os.umask(0)
        os.umask(mask)
        say("umask %04o in %s" % (mask, os.getcwd()))
        result()
    elif text.startswith("idle") or text.startswith("deaf"):
        time.sleep(number(text, 60))
        say("Idle reply to: " + text)
        result()
    elif text.startswith("exit"):
        sys.stderr.write("leaving as told\n")
        return int(text.split()[1])
    else:
        say("Reply to **" + text + "**:\n\n- one\n- two\n\n```python\nprint('hello from the rig')\n```")
        result()
    eof.wait(10)
    return 0


if __name__ == "__main__":
    sys.exit(main())
