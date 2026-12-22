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
    agents ... an agent is sent to the background and the turn ends; three
               seconds on ("agents 8 ..." eight) the agent is done and its
               report is a turn of the CLI's own (its stdin has to be open
               till then)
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
    where ...  the reply says its umask and its directory
    idle ...   it says nothing for a minute ("idle 5 ..." five seconds) and
               does not look at its stdin, then replies
    deaf ...   the same, and it does not go when asked to (SIGTERM)
    exit N ... it leaves with status N, and no result
    anything else: a short Markdown reply at once
`claude auth status` says a subscription is logged in.
"""

import json
import os
import signal
import subprocess
import sys
import threading
import time

HERE = os.path.dirname(os.path.realpath(__file__))


def out(message):
    print(json.dumps(message), flush=True)


def say(words):
    out({"type": "stream_event", "event": {"type": "content_block_start", "content_block": {"type": "text"}}})
    out({"type": "stream_event", "event": {"type": "content_block_delta", "delta": {"type": "text_delta", "text": words}}})
    out({"type": "stream_event", "event": {"type": "content_block_stop"}})
    out({"type": "assistant", "message": {"content": [{"type": "text", "text": words}]}})


def tool(ref, command):
    out({"type": "assistant", "message": {"content": [{"type": "tool_use", "id": ref, "name": "Bash", "input": {"command": command}}]}})


def tool_done(ref):
    out({"type": "user", "message": {"role": "user", "content": [{"type": "tool_result", "tool_use_id": ref, "content": "ok"}]}})


def words_of(message):
    content = message["message"]["content"]
    if isinstance(content, str):
        return content
    return "".join(c.get("text", "") for c in content if c.get("type") == "text")


def number(text, default):
    """The number that follows a prompt's first word ("steps 12 ..."), or
    the default."""
    words = text.split()
    return int(words[1]) if len(words) > 1 and words[1].isdigit() else default


def result(error=False):
    out({"type": "result", "subtype": "error_during_execution" if error else "success", "is_error": error, "result": "failed" if error else "ok"})


def main():
    args = sys.argv[1:]
    if args[:2] == ["auth", "status"]:
        print(json.dumps({"loggedIn": True, "subscriptionType": "max"}))
        return 0
    first = sys.stdin.readline()
    if not first.strip():
        return 0
    lines = []
    eof = threading.Event()

    def reader():
        for line in sys.stdin:
            lines.append(line)
        eof.set()

    threading.Thread(target=reader, daemon=True).start()
    message = json.loads(first)
    if message.get("type") != "user":
        # a control request with no message (get_settings): answer and leave
        out({"type": "control_response", "response": {"subtype": "success", "request_id": message.get("request_id"), "response": {"applied": {"ultracodeAvailable": True}}}})
        return 0
    text = words_of(message)
    if text.startswith("deaf"):
        signal.signal(signal.SIGTERM, signal.SIG_IGN)
    with open(os.path.join(HERE, "claude.log"), "a") as log:
        log.write(json.dumps({"args": args, "text": text}) + "\n")
    out({"type": "system", "subtype": "init", "session_id": "s-1", "slash_commands": ["compact", "review"]})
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
        out({"type": "system", "subtype": "init", "session_id": "s-1"})
        say("The agent reports: all is well.")
        result()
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
            out({"type": "system", "subtype": "init", "session_id": "s-1"})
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
