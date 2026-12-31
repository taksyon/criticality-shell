#!/usr/bin/env python3
# services/assistant-remote.py
"""The assistant of a shell on another machine, had in a terminal here:
`crit-remote` (the manual's "From another machine").

    crit-remote [--host HOST] [TAB]     follow a tab, write to it, answer
                                        the leave it asks
    crit-remote [--host HOST] --tabs    its tabs, and leave
    crit-remote --serve                 the far end (started over ssh)

HOST is as ssh knows it; without one it is `assistant.remoteHost` of this
machine's shell.json. This machine's own name goes to the shell here, with
no ssh between. TAB is a tab's key (chat, code, codeb ...); without one, the
tab that wants you, else the one shown last there.

It is in two parts, one program. This end runs `ssh HOST crit-remote
--serve` and draws; the far end asks the shell there over its IPC
(Assistant.follow, once a second while someone is on) and passes on what is
new. Between them, a line of JSON each way at a time:

  to the far end    {"do": "tab", "key"}  {"do": "say", "text", "re"}
                    {"do": "answer", "id", "how", "re"}
  from it           {"is": "hello", "proto", "host"}
                    {"is": "state", ...}   Assistant.follow's, without rows
                    {"is": "fresh"}        rows from here on are of another
                                           conversation (or tab)
                    {"is": "row", ...}     a row of it
                    {"is": "outcome", "tag", "body", "outcome"}
                                           a call shown before went wrong
                    {"is": "done", "re", "said", "ok"}  what came of a thing
                                           asked, by the `re` it was sent with
                    {"is": "away", "why"}  the shell there does not answer

The far end leaves when its stdin closes, so nothing stays behind there
when the connection goes; Claude was never its child and carries on.

This end wants prompt_toolkit (a line to type on that stays whole while
rows come in over it); the far end, Python's standard library only.
"""

import argparse
import json
import os
import re
import select
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time

PROTO = 1
# how often the shell is asked for news, seconds
EVERY = 1.0
# how many rows of what was said before are shown on coming to a tab
BEFORE = 12
# how long the shell has to answer a call, seconds
CALL = 20
# the lines of each part of what leave is asked for that are shown without /ask
ASKED = 24
# what Quickshell says, leaving with 0, of a call it could not make
OLD_SHELL = "Function not found."
NO_CALL = re.compile(r"(Target not found\.|Function not found\.|Too (few|many) arguments provided|Unable to parse argument \d+ as)")


# ---- the far end -----------------------------------------------------


class Away(Exception):
    """The shell did not answer, or not as one that knows these calls."""


class Shell:
    """The shell running here, by its IPC."""

    def __init__(self):
        self.command = os.environ.get("CRITICALITY_COMMAND") or "crit-shell"
        # (a login over ssh is on no display, and Quickshell else looks only
        # for a shell on the caller's)
        self.which = ["--any-display"]

    def run(self, args):
        try:
            r = subprocess.run([self.command] + args, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                               stderr=subprocess.STDOUT, timeout=CALL)
        except FileNotFoundError:
            raise Away("there is no crit-shell command there")
        except (OSError, subprocess.TimeoutExpired):
            raise Away("the shell there does not answer")
        return r.returncode, r.stdout.decode("utf-8", "replace")

    def find(self):
        """The shell by its process: one started before a rebuild has other
        files than the command now goes by, and is not found by them."""
        code, out = self.run(["list", "--all", "--json"])
        try:
            found = [i for i in json.loads(out) if str(i["config_path"]).endswith("/share/criticality-shell/shell.qml")]
        except (ValueError, KeyError, TypeError):
            found = []
        if not found:
            raise Away("no shell is running there")
        newest = max(found, key=lambda i: str(i.get("launch_time", "")))
        self.which = ["--pid", str(newest["pid"])]

    def call(self, fn, *args):
        for again in (False, True):
            code, out = self.run(["ipc"] + self.which + ["call", "assistant", fn] + [str(a) for a in args])
            if code == 0:
                break
            if again:
                raise Away("the shell there does not answer")
            self.which = ["--any-display"]
            self.find()
        if out.startswith(OLD_SHELL):
            raise Away("the shell running there is older than this command: restart it (crit-shell-restart)")
        if NO_CALL.match(out):
            raise Away(out.strip())
        return out[:-1] if out.endswith("\n") else out


class FarEnd:
    def __init__(self, shell, tell):
        self.shell = shell
        self.tell = tell
        self.key = ""
        self.began = None
        self.next = 0
        # calls shown while they ran: {row number: (tag, body)}
        self.open = {}
        self.told = None
        self.away = ""

    def tab(self, key):
        if key != self.key:
            self.key = key
            self.began = None

    def look(self):
        """What is new on the tab, told; whether there is more at once."""
        try:
            return self._look()
        except Away as e:
            if str(e) != self.away:
                self.away = str(e)
                self.told = None
                self.tell({"is": "away", "why": self.away})
            return False

    def follow(self, start):
        raw = self.shell.call("follow", self.key or "-", start, ",".join(map(str, self.open)))
        try:
            return json.loads(raw)
        except ValueError:
            raise Away("the shell there answered with something else: " + raw[:200])

    def _look(self):
        now = self.follow(self.next if self.began is not None else 1 << 30)
        if not self.key:
            # none named: the one that wants you, or the one shown last
            self.key = now["wanted"] or now["last"]
            now = self.follow(1 << 30)
        self.away = ""
        more = False
        if now["key"] and not now["replaying"]:
            if now["began"] != self.began:
                self.began = now["began"]
                self.next = max(0, now["end"] - BEFORE)
                self.open = {}
                self.tell({"is": "fresh", "key": now["key"]})
                return True
            for n, outcome in now["outcomes"].items():
                if outcome != "run":
                    tag, body = self.open.pop(int(n))
                    if outcome != "ok":
                        self.tell({"is": "outcome", "tag": tag, "body": body, "outcome": outcome})
            for row in now["rows"]:
                self.next = row["n"] + 1
                if row["role"] == "tool" and row["outcome"] == "run":
                    self.open[row["n"]] = (row["tag"], row["body"][:200])
                self.tell(dict(row, **{"is": "row"}))
            more = bool(now["rows"]) and self.next < now["end"]
        state = {k: v for k, v in now.items() if k not in ("rows", "outcomes", "end", "began")}
        if state != self.told:
            self.told = state
            self.tell(dict(state, **{"is": "state"}))
        return more

    def say(self, text):
        # (a file only this user can read, gone once the shell has read it)
        fd, path = tempfile.mkstemp(prefix="crit-remote-", suffix=".txt", dir=os.environ.get("XDG_RUNTIME_DIR") or None)
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as f:
                f.write(text)
            return self.shell.call("askFile", self.key, path)
        finally:
            os.remove(path)

    def do(self, ask):
        what = ask.get("do")
        if what == "tab":
            self.tab(str(ask.get("key", "")))
            return
        try:
            if what == "say":
                said = self.say(str(ask["text"]))
            elif what == "answer":
                said = self.shell.call("answer", self.key, ask["id"], ask["how"])
            else:
                said = "not known here: %s" % what
        except Away as e:
            said = str(e)
        self.tell({"is": "done", "re": ask.get("re"), "said": said, "ok": said in ("sent", "allowed", "refused")})


def serve():
    def tell(m):
        sys.stdout.write(json.dumps(m) + "\n")
        sys.stdout.flush()

    far = FarEnd(Shell(), tell)
    tell({"is": "hello", "proto": PROTO, "host": socket.gethostname()})
    got = b""
    due = None      # (not before the first word on which tab)
    while True:
        wait = None if due is None else max(0.0, due - time.monotonic())
        if select.select([0], [], [], wait)[0]:
            part = os.read(0, 65536)
            if not part:
                return 0
            got += part
            *lines, got = got.split(b"\n")
            for line in lines:
                if line.strip():
                    far.do(json.loads(line))
            if not lines:
                continue
        due = time.monotonic() + (0 if far.look() else EVERY)


# ---- this end --------------------------------------------------------

DIM, BOLD, RED, GREEN, YELLOW, CYAN = "\x1b[2m", "\x1b[1m", "\x1b[31m", "\x1b[32m", "\x1b[33m", "\x1b[36m"
OFF = "\x1b[0m"
# what steers a terminal, or turns the order of what is shown about
CONTROL = re.compile("[\x00-\x08\x0b-\x1f\x7f-\x9f\u200e\u200f\u202a-\u202e\u2066-\u2069]")

HELP = """\
  what you type goes to the tab as a message; mid-turn, Claude takes it up
  at its next step
  /yes  /no      give or refuse the leave asked; /always: this tool from
                 now on, in this conversation
  /ask           all of what leave is asked for
  /tabs          the tabs open there
  /tab KEY       go to that tab
  /quit          leave (Ctrl+D too, or Ctrl+C twice); what runs there
                 carries on
  Alt+Enter makes a new line. Any other / word goes to Claude; //word sends
  one of these."""


def plain(text):
    """Words from the far end with nothing in them that steers this
    terminal: a control character is shown as what it is."""
    def seen(m):
        c = ord(m.group())
        return chr(0x2400 + c) if c < 32 else "<%x>" % c
    return CONTROL.sub(seen, str(text).replace("\r\n", "\n"))


def first_line(text, room):
    lines = plain(text).strip().split("\n")
    line = lines[0].replace("\t", " ")
    if len(line) > room:
        return line[:max(1, room - 1)] + "…"
    return line + (" …" if len(lines) > 1 else "")


def row_text(row, width):
    """A row of the conversation as it is printed."""
    body = plain(row.get("body", ""))
    if row.get("cut"):
        body += "\n%s(%d characters more, on the panel there)%s" % (DIM, row["cut"] - len(row["body"]), OFF)
    role = row.get("role")
    if role == "you":
        return "\n%s%s> %s%s" % (BOLD, CYAN, body.replace("\n", "\n  "), OFF)
    if role == "claude":
        return "\n" + body if body.strip() else ""
    if role == "tool":
        tag = plain(row.get("tag", ""))
        text = "%s· %s  %s%s" % (DIM, tag, first_line(row.get("body", ""), width - len(tag) - 5), OFF)
        return text + (outcome_text(row, width) if row.get("outcome") in ("err", "denied") else "")
    return "%s%s%s" % (DIM, body, OFF)


def outcome_text(row, width, alone=False):
    word = "refused" if row["outcome"] == "denied" else "failed"
    what = "%s  %s: " % (plain(row.get("tag", "")), first_line(row.get("body", ""), max(10, width - 24))) if alone else ""
    return "%s%s  %s%s%s" % ("" if alone else "\n", RED, what, word, OFF)


def ask_text(ask, whole=False):
    """The leave asked: every part of it, so that nothing is said yes to
    unseen; a long part cut with a word on how much, unless `whole`."""
    out = ["", "%s%sLEAVE ASKED: %s%s" % (BOLD, YELLOW, plain(ask["tool"]), OFF)]
    if ask.get("why"):
        out.append("  " + plain(ask["why"]))
    for name, value in (ask.get("input") or {}).items():
        text = plain(value if isinstance(value, str) else json.dumps(value, ensure_ascii=False, indent=2))
        lines = text.split("\n")
        over = 0 if whole else max(0, len(lines) - ASKED)
        shown = lines[:ASKED] if over else lines
        if len(lines) == 1:
            out.append("  %s%s:%s %s" % (BOLD, plain(name), OFF, text))
        else:
            out.append("  %s%s:%s" % (BOLD, plain(name), OFF))
            out += ["    " + line for line in shown]
        if over:
            out.append("    %s%d lines more are not shown: /ask shows them%s" % (RED, over, OFF))
    out.append("  %s/yes  /no  /always%s" % (YELLOW, OFF))
    return "\n".join(out)


def tabs_text(state):
    out = []
    for t in state["tabs"]:
        here = "*" if t["key"] == state.get("key") else " "
        line = "%s %-6s %s  %s%s%s" % (here, t["key"], plain(t["title"]), DIM, plain(t["doing"]), OFF)
        extra = "  ".join(plain(x) for x in (t["dir"], "" if t["engine"] == "claude" else t["engine"]) if x)
        out.append(line + ("\n         %s%s%s" % (DIM, extra, OFF) if extra else ""))
    return "\n".join(out)


def setting():
    """`assistant.remoteHost` of this machine's shell.json, its own entry of
    `hosts` first, as the shell reads it."""
    path = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "criticality", "shell.json")
    try:
        with open(path, encoding="utf-8") as f:
            doc = json.load(f)
    except (OSError, ValueError):
        return ""
    def part(d, *names):
        for n in names:
            d = d.get(n) if isinstance(d, dict) else None
        return d
    own = part(doc, "hosts", socket.gethostname(), "assistant", "remoteHost")
    host = own if own is not None else part(doc, "assistant", "remoteHost")
    return host.strip() if isinstance(host, str) else ""


class Link:
    """The far end, and what it says."""

    def __init__(self, host):
        self.host = host
        if host in (socket.gethostname(), "localhost"):
            argv = [sys.executable, os.path.abspath(__file__), "--serve"]
        else:
            # (a passphrase or a host's key is asked for on the terminal
            # itself, before anything is drawn on it)
            argv = ["ssh", "-T", "-o", "ServerAliveInterval=15", "-o", "ServerAliveCountMax=3", "--", host, "crit-remote --serve"]
        try:
            self.proc = subprocess.Popen(argv, stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        except FileNotFoundError:
            sys.exit("crit-remote: there is no ssh command here")
        self.lock = threading.Lock()

    def hello(self):
        """Wait for the far end; what a login shell there prints first is
        passed over."""
        while True:
            m = self.read()
            if m is None:
                code = self.proc.wait()
                if code == 127:
                    sys.exit("crit-remote: %s has no crit-remote: its shell is older than this one" % self.host)
                sys.exit("crit-remote: no connection to %s" % self.host)
            if m.get("is") == "hello":
                if m.get("proto") != PROTO:
                    sys.exit("crit-remote: %s has another version of crit-remote: rebuild the older of the two" % self.host)
                return m

    def read(self):
        """The next thing said; None once it is gone."""
        for line in self.proc.stdout:
            try:
                m = json.loads(line)
            except ValueError:
                continue
            if isinstance(m, dict):
                return m
        return None

    def send(self, m):
        try:
            with self.lock:
                self.proc.stdin.write(json.dumps(m).encode() + b"\n")
                self.proc.stdin.flush()
            return True
        except OSError:
            return False

    def close(self):
        try:
            self.proc.stdin.close()
        except OSError:
            pass
        try:
            self.proc.wait(3)
        except subprocess.TimeoutExpired:
            self.proc.terminate()


class Client:
    def __init__(self, link, session, show):
        self.link = link
        self.session = session
        self.show = show
        self.state = None
        self.asked = None       # the leave last shown
        self.mine = None        # the id of the last one answered here
        self.gone = False
        self.away = ""
        self.count = 0
        self.answers = {}
        self.news = threading.Condition()

    def width(self):
        return max(20, shutil.get_terminal_size().columns)

    def bar(self):
        """The line under the one to type on."""
        if self.gone:
            return "%s: gone" % self.link.host
        if self.away:
            return "%s: %s" % (self.link.host, self.away)
        s = self.state
        tab = next((t for t in s["tabs"] if t["key"] == s["key"]), None) if s else None
        if not tab:
            return self.link.host
        parts = [self.link.host, plain(tab["title"]), plain(tab["doing"])]
        if s.get("queued"):
            parts.append("%d queued" % s["queued"])
        if s.get("ask"):
            parts.append("/yes /no /always")
        others = [t["key"] for t in s["tabs"] if t["key"] != s["key"] and t["doing"] in ("asking leave", "new message")]
        if others:
            parts.append("also: " + " ".join(others))
        return " · ".join(parts)

    def heard(self, m):
        kind = m.get("is")
        if kind == "row":
            text = row_text(m, self.width())
            if text:
                self.show(text)
        elif kind == "outcome":
            self.show(outcome_text(m, self.width(), alone=True))
        elif kind == "fresh":
            self.asked = None
            self.show("\n%s--- %s ---%s" % (DIM, plain(m.get("key")), OFF))
        elif kind == "away":
            self.away = plain(m.get("why"))
            self.show("%s%s: %s%s" % (RED, self.link.host, self.away, OFF))
        elif kind == "state":
            self.away = ""
            before, self.state = self.state, m
            if not m["key"] and (before is None or before["key"]):
                self.show("%sno such tab%s\n%s" % (RED, OFF, tabs_text(m)))
            ask = m.get("ask")
            if ask and (not self.asked or self.asked["id"] != ask["id"]):
                self.show(ask_text(ask))
            elif self.asked and not ask and self.asked["id"] != self.mine:
                self.show("%s(answered over there)%s" % (DIM, OFF))
            self.asked = ask
        elif kind == "done":
            with self.news:
                self.answers[m.get("re")] = m
                self.news.notify_all()

    def listen(self):
        while (m := self.link.read()) is not None:
            self.heard(m)
            self.session.app.invalidate()
        with self.news:
            self.gone = True
            self.news.notify_all()
        app = self.session.app
        if app.is_running and app.loop:
            app.loop.call_soon_threadsafe(lambda: app.is_running and not app.is_done and app.exit(exception=EOFError))

    def ask(self, m):
        """Ask the far end for something, and wait for what came of it:
        whether it was done (what went wrong is shown)."""
        with self.news:
            self.count += 1
            m = dict(m, re=self.count)
            if self.link.send(m):
                self.news.wait_for(lambda: self.gone or m["re"] in self.answers, CALL * 3)
            got = self.answers.pop(m["re"], None)
        if got and got["ok"]:
            return True
        self.show("%s%s%s" % (RED, plain(got["said"]) if got else "no answer: it may have arrived all the same", OFF))
        return False

    def answer(self, how):
        # (what was shown is what is answered, by its id)
        if not self.asked:
            self.show("%snothing is asked%s" % (DIM, OFF))
            return
        self.mine = self.asked["id"]
        if not self.ask({"do": "answer", "id": self.mine, "how": how}):
            self.mine = None

    def line(self, text):
        """What was typed; words to be put back on the line, or ""."""
        word, _, rest = text.strip().partition(" ")
        if not word:
            return ""
        if word in ("/yes", "/no", "/always"):
            self.answer({"/yes": "allow", "/no": "refuse", "/always": "always"}[word])
        elif word == "/ask":
            self.show(ask_text(self.asked, whole=True) if self.asked else "%snothing is asked%s" % (DIM, OFF))
        elif word == "/tabs":
            self.show(tabs_text(self.state) if self.state else "%snot known yet%s" % (DIM, OFF))
        elif word == "/tab" and rest.strip():
            self.link.send({"do": "tab", "key": rest.strip()})
        elif word in ("/help", "/tab"):
            self.show(HELP)
        elif not self.state or not self.state["key"]:
            self.show("%son no tab: /tab KEY%s" % (RED, OFF))
            return text
        elif not self.ask({"do": "say", "text": text.strip()[1:] if word.startswith("//") else text}):
            return text
        return ""


def talk(link, tab):
    try:
        from prompt_toolkit import PromptSession
        from prompt_toolkit.key_binding import KeyBindings
        from prompt_toolkit.patch_stdout import patch_stdout
    except ImportError:
        link.close()
        sys.exit("crit-remote: prompt_toolkit is not installed for " + sys.executable)
    keys = KeyBindings()

    @keys.add("escape", "enter")
    def _(event):
        event.current_buffer.insert_text("\n")

    # Ctrl+C clears what is typed; on a bare line it says how to leave, and
    # a second one within a few seconds leaves (as a shell's or Claude
    # Code's own prompt does: one alone, hit by habit, must not drop it)
    armed = [0.0]

    @keys.add("c-c")
    def _(event):
        if event.current_buffer.text:
            event.current_buffer.reset()
            armed[0] = 0.0
        elif time.monotonic() - armed[0] < 3:
            event.app.exit(exception=EOFError)
        else:
            armed[0] = time.monotonic()
            print("%sCtrl+C again to leave (what runs there carries on)%s" % (DIM, OFF), flush=True)

    session = PromptSession(erase_when_done=True, key_bindings=keys)
    # (by way of patch_stdout: over the line being typed, from any thread)
    client = Client(link, session, lambda text: print(text, flush=True))
    text = ""
    with patch_stdout(raw=True):
        link.send({"do": "tab", "key": tab})
        threading.Thread(target=client.listen, daemon=True).start()
        while not client.gone:
            try:
                text = session.prompt("> ", default=text, bottom_toolbar=client.bar)
            except KeyboardInterrupt:
                text = ""
                continue
            except EOFError:
                break
            if text.strip() == "/quit":
                break
            text = client.line(text)
    # (before it is closed from here, which ends it too)
    lost = client.gone
    link.close()
    if lost:
        sys.exit("crit-remote: the connection to %s is gone" % link.host + ("; not sent: " + plain(text) if text else ""))


def show_tabs(link):
    link.send({"do": "tab", "key": ""})
    while (m := link.read()) is not None:
        if m.get("is") == "away":
            link.close()
            sys.exit("crit-remote: %s: %s" % (link.host, plain(m.get("why"))))
        if m.get("is") == "state":
            text = tabs_text(dict(m, key=""))
            print(text if sys.stdout.isatty() else re.sub("\x1b\\[[0-9]*m", "", text))
            break
    link.close()


def main():
    ap = argparse.ArgumentParser(prog="crit-remote", description="The assistant of a shell on another machine, in this terminal.")
    ap.add_argument("tab", nargs="?", default="", help="the tab's key: chat, code, codeb ... (default: the one that wants you, or was shown last)")
    ap.add_argument("-H", "--host", help="the machine, as ssh knows it (default: assistant.remoteHost in shell.json)")
    ap.add_argument("--tabs", action="store_true", help="list the tabs there, and leave")
    ap.add_argument("--serve", action="store_true", help=argparse.SUPPRESS)
    args = ap.parse_args()
    if args.serve:
        return serve()
    host = args.host if args.host is not None else setting()
    if not host or host.startswith("-"):
        ap.error("no machine to go to: --host NAME, or assistant.remoteHost in shell.json")
    if not args.tabs and not (sys.stdin.isatty() and sys.stdout.isatty()):
        ap.error("this wants a terminal (--tabs does not)")
    link = Link(host)
    try:
        link.hello()
        return show_tabs(link) if args.tabs else talk(link, args.tab)
    except KeyboardInterrupt:
        link.close()
        return 130


if __name__ == "__main__":
    sys.exit(main())
