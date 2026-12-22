# tools/rig/fake_claude.py
"""A stand-in for the `claude` CLI in the rig: canned turns, no model, no
network. The rig copies it into its scratch dir and puts a `claude` on PATH
that runs it. Every prompt it is sent is written to claude.log beside the
copy, a JSON line each ({"args": [...], "text": "..."}).

What it answers depends on how the prompt starts:
    slow ...   the reply comes after four seconds
    ask ...    it asks leave to run a tool first (Bash: echo hi)
    fail ...   the turn ends in an error
    anything else: a short Markdown reply at once
`claude auth status` says a subscription is logged in.
"""

import json
import os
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
    content = message["message"]["content"]
    if isinstance(content, str):
        text = content
    else:
        text = "".join(c.get("text", "") for c in content if c.get("type") == "text")
    with open(os.path.join(HERE, "claude.log"), "a") as log:
        log.write(json.dumps({"args": args, "text": text}) + "\n")
    out({"type": "system", "subtype": "init", "session_id": "s-1", "slash_commands": ["compact", "review"]})
    time.sleep(0.2)
    if text.startswith("slow"):
        time.sleep(4)
        say("Slow reply to: " + text)
        result()
    elif text.startswith("ask"):
        out({"type": "control_request", "request_id": "r1", "request": {"subtype": "can_use_tool", "tool_name": "Bash", "input": {"command": "echo hi"}, "tool_use_id": "tu1"}})
        while not lines and not eof.is_set():
            time.sleep(0.05)
        say("Ran it: hi")
        result()
    elif text.startswith("fail"):
        say("This turn fails.")
        result(error=True)
    else:
        say("Reply to **" + text + "**:\n\n- one\n- two\n\n```python\nprint('hello from the rig')\n```")
        result()
    eof.wait(10)
    return 0


if __name__ == "__main__":
    sys.exit(main())
