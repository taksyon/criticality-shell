#!/usr/bin/env python3
# services/assistant-codex.py
"""OpenAI's Codex behind the assistant panel, speaking Claude's protocol.

services/Assistant.qml reads and writes one thing: the `claude` CLI's
stream-json, a JSON object a line. This script takes claude's place on a tab
whose engine is codex. It runs `codex app-server` (JSON-RPC, a JSON object a
line), and puts what each side says into the other's words:

  the panel writes                    codex is asked
    a user message                      turn/start; turn/steer in a turn
    control_request interrupt           turn/interrupt
    control_request set_model,          (the next turn/start carries it)
      set_permission_mode
    control_response (leave)            the answer to its approval request
  codex says                          the panel reads
    thread started or resumed           system/init (session_id: the thread)
    a message of yours taken up         user, isReplay
    agentMessage and its deltas         stream_event, then assistant
    commandExecution, fileChange, ...   assistant tool_use, user tool_result
    an approval request                 control_request can_use_tool
    turn/completed                      result

  assistant-codex.py [--command codex] [--resume THREAD] [--model M]
                     [--effort E] [--permission-mode MODE]
                     [--instructions TEXT] [--chat] [-c key=value ...]
        a conversation, until stdin is shut and the turn is over. MODE is
        the panel's (Assistant.modes): manual, auto, acceptEdits or plan.
        --instructions is said beside Codex's own system prompt, and in its
        place with --chat. Each -c goes on to codex.
  assistant-codex.py --list [--command codex] [-c key=value ...]
        one JSON line: {"installed", "signedIn", "why", "models": [{"id",
        "name", "default", "efforts"}]}. It asks for no turn.

The permission modes, as codex has them (no network in any of them, and the
sandbox lets a command write in the folder and the temporary ones only):

  manual       codex asks before all but a few harmless commands
  acceptEdits  the same, but a change of files inside the folder is agreed
               to here, unasked (not one to a guarded place: GUARDED)
  auto         codex asks when something needs more than the sandbox gives
  plan         read only, and nothing is asked

A tool of an MCP server that the user's codex config approves of beforehand
(default_tools_approval_mode = "approve") is run unasked in each of them.

--chat is for the talking tab: no tools at all. Codex has no one switch for
that. Which tools a model gets hangs on features, on the config and, for
OpenAI's newer models, on what Codex's catalogue says of the model (a "code
mode" tool that no feature turns off). So all three are set, for this thread
or this process alone: `quiet_config`, `bare_catalogue`. If the catalogue can't be had there is no
chat, rather than one with tools. The user's own config is never written to.

It leaves with 0 when all is said; 127 with no codex; 1 when codex is gone,
won't start or can't carry on the thread, with why as its last line on
stderr; 143 when asked to go (SIGTERM). Codex goes with it each time.

Python's standard library only.
"""

import argparse
import collections
import glob
import hashlib
import json
import os
import queue
import re
import shlex
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
import uuid

# how long codex has to start and open the thread, seconds (its MCP servers
# and a refresh of its models are in that)
START = 60.0
# how long it has to leave once its stdin is shut, and once asked to go
LEAVE = 4.0
GRACE = 1.5
# how long codex has to write down the call it asks leave for, and how much of
# the end of its record is looked through for it, bytes
WRITTEN = 0.5
RECORD = 8 * 1024 * 1024
# what codex said on stderr this long before it went may be why, seconds
RECENT = 10.0
# the output of a command that is passed on, characters
OUTPUT = 4000
# a PDF or a catalogue kept in the cache goes after this long, seconds
STALE = 30 * 24 * 3600

SIGNED_OUT = "the Codex sign-in has expired: run `codex login` in a terminal"
REFUSED = "The user refused this on the desktop panel."
# What of the folder is asked about with edits accepted too, at any depth and
# in any case: a change there runs something later, or lets somebody in (a git
# hook, a hook of Claude's, a shell's startup file, an SSH key). The first
# four codex's own sandbox keeps from being written.
GUARDED = {
    ".git", ".agents", ".codex", ".aws",
    ".claude", ".claude.json", ".mcp.json", ".cursor", ".gemini", ".vscode", ".idea", ".devcontainer", ".husky", ".githooks", ".pre-commit-config.yaml",
    ".config", ".local", ".ssh", ".gnupg", ".kube", ".docker", ".netrc", ".npmrc", ".pypirc", ".gitconfig", ".gitmodules", ".envrc", ".direnv",
    ".profile", ".login", ".bashrc", ".bash_profile", ".bash_login", ".bash_logout", ".bash_aliases", ".zshrc", ".zshenv", ".zprofile", ".zlogin", ".zlogout",
    ".cshrc", ".tcshrc", ".kshrc", ".inputrc", ".xprofile", ".xinitrc", ".xsession", ".xsessionrc", ".xserverrc", ".pam_environment",
}
SHELLS = {"sh", "bash", "zsh", "dash", "ksh", "fish"}

# what the panel makes nothing of, so codex need not send it
UNHEARD = [
    "account/rateLimits/updated", "item/commandExecution/outputDelta", "item/fileChange/outputDelta",
    "item/reasoning/summaryPartAdded", "item/reasoning/summaryTextDelta", "item/reasoning/textDelta",
    "thread/tokenUsage/updated", "turn/diff/updated",
]

# --chat: the features that give a model tools, or run something of the
# user's. One that a version of codex does not know is no more than a
# warning in a thread's config; with --disable, or -c, it would not start.
TOOL_FEATURES = [
    "agent_message_board", "agent_message_board_mcp", "apps", "artifact", "browser_use", "browser_use_external",
    "browser_use_full_cdp_access", "code_mode", "code_mode_only", "computer_use", "config_tools", "context_management",
    "default_mode_request_user_input", "defer_async_user_messaging", "enable_fanout", "exec_permission_approvals",
    "goals", "hooks", "image_generation", "in_app_browser", "js_repl", "memories", "model_catalog_in_context",
    "model_catalog_lookup", "multi_agent", "multi_agent_v2", "plugins", "recommended_plugins", "remote_plugin",
    "request_permissions_tool", "send_message_to_user_async", "shell_snapshot", "shell_tool", "skill_mcp_dependency_install",
    "sleep_tool", "standalone_web_search", "token_budget", "tool_suggest", "unified_exec", "view_image",
    "workspace_dependencies",
]


class Gone(Exception):
    """Nothing more to be done: the words are for stderr."""


def tidy(text):
    """Codex's words, fit for one line of the panel: no colours, no token,
    the message out of an error that is JSON."""
    text = re.sub(r"\x1b\[[0-9;?]*[ -/]*[@-~]", "", str(text or ""))
    found = re.search(r"\{.*\}", text, re.S)
    if found:
        try:
            said = json.loads(found.group(0))
            inner = said.get("error") if isinstance(said.get("error"), dict) else said
            if isinstance(inner.get("message"), str) and inner["message"]:
                text = text[:found.start()] + inner["message"] + text[found.end():]
        except (ValueError, AttributeError):
            pass
    text = re.sub(r"(?i)\b(bearer\s+)\S+", r"\1...", text)
    text = re.sub(r"\b(sk-|sess-|eyJ|rt[_.])[\w.\-]{8,}", "...", text)
    return " ".join(text.split())[:500]


def expired(message, info=None):
    """Whether an error of codex's is about the sign-in."""
    if info == "unauthorized":
        return True
    if isinstance(info, dict) and any(isinstance(v, dict) and v.get("httpStatusCode") == 401 for v in info.values()):
        return True
    return bool(re.search(r"\b401\b|unauthori[sz]ed|refresh token|token (has )?expired|log ?in again|sign in again|not logged in", message or "", re.I))


def inner_command(command):
    """`echo hi` of "/bin/zsh -lc 'echo hi'"."""
    try:
        words = shlex.split(command)
    except ValueError:
        return command
    if len(words) == 3 and os.path.basename(words[0]) in SHELLS and re.fullmatch(r"-[a-z]*c", words[1]):
        return words[2]
    return command


def cache_dir():
    d = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "criticality", "assistant", "codex")
    os.makedirs(d, mode=0o700, exist_ok=True)
    for old in glob.glob(os.path.join(glob.escape(d), "*")):
        try:
            if time.time() - os.path.getmtime(old) > STALE:
                os.unlink(old)
        except OSError:
            pass
    return d


def quiet_config(servers):
    """What --chat sets over the user's config, for its thread: no tools, and
    none of what is there for work on code."""
    return {
        "features": {name: False for name in TOOL_FEATURES},
        "include_apps_instructions": False,
        "include_collaboration_mode_instructions": False,
        "include_environment_context": False,
        "include_permissions_instructions": False,
        "mcp_servers": {name: {"enabled": False} for name in servers},
        "notify": [],
        "project_doc_max_bytes": 0,
        "skills": {"include_instructions": False, "bundled": {"enabled": False}},
        "tools": {"experimental_request_user_input": {"enabled": False}, "update_plan": {"enabled": False}},
        "web_search": "disabled",
    }


def bare_catalogue(command, config):
    """Codex's catalogue of models without the tools it gives them, as a
    file: for `model_catalog_json`."""
    got = None
    try:
        got = subprocess.run([command, "debug", "models"] + config, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                             stderr=subprocess.PIPE, timeout=START / 2)
        catalogue = json.loads(got.stdout)
        models = catalogue["models"]
        for m in models:
            m.pop("tool_mode", None)
            m.pop("multi_agent_version", None)
            m.update({"apply_patch_tool_type": None, "experimental_supported_tools": [], "shell_type": "disabled", "supports_search_tool": False})
        if not models:
            raise ValueError
    except (OSError, ValueError, KeyError, TypeError, AttributeError, subprocess.SubprocessError):
        why = tidy((got.stderr.decode("utf-8", "replace").strip().splitlines() or [""])[-1]) if got and got.returncode else ""
        raise Gone("this Codex can't be had without its tools, which a talking tab must not have" + (": " + why if why else ""))
    data = json.dumps(catalogue).encode()
    path = os.path.join(cache_dir(), "models-%s.json" % hashlib.sha256(data).hexdigest()[:16])
    # (whole or not there: another chat may be reading it)
    fd, part = tempfile.mkstemp(dir=os.path.dirname(path))
    with os.fdopen(fd, "wb") as f:
        f.write(data)
    os.replace(part, path)
    return path


def with_parent():
    """For codex as it starts: asked to go should this script be killed."""
    try:
        import ctypes
        prctl = ctypes.CDLL(None, use_errno=True).prctl
    except Exception:
        return None
    # (PR_SET_PDEATHSIG)
    return lambda: prctl(1, int(signal.SIGTERM), 0, 0, 0) and None


def family(pid):
    """`pid` and every process under it, each with its start time."""
    under, started = collections.defaultdict(list), {}
    for entry in os.listdir("/proc"):
        if entry.isdigit():
            try:
                # (bytes: a name is cut at 15 of them, in the middle of a
                # letter maybe)
                with open("/proc/%s/stat" % entry, "rb") as f:
                    fields = f.read().rpartition(b")")[2].split()
            except OSError:
                continue
            under[int(fields[1])].append(int(entry))
            started[int(entry)] = fields[19]
    found, look = {}, [pid]
    while look:
        p = look.pop()
        if p in started and p not in found:
            found[p] = started[p]
            look += under[p]
    return found


class Codex:
    """The app-server: what it says comes to `events` as ("codex", object),
    and ("codex", None) once it is gone."""

    def __init__(self, command, config, events):
        # its last lines on stderr, each with when it came
        self.last = collections.deque(maxlen=20)
        self.number = 0
        self.waiting = {}
        if not shutil.which(command):
            raise FileNotFoundError(command)
        self.child = subprocess.Popen([command, "app-server"] + config, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                      stderr=subprocess.PIPE, start_new_session=True, preexec_fn=with_parent())
        self.errors = threading.Thread(target=self.read_errors, daemon=True)
        self.errors.start()
        threading.Thread(target=self.read, args=(events,), daemon=True).start()

    def read(self, events):
        for line in self.child.stdout:
            try:
                said = json.loads(line)
            except ValueError:
                continue
            if isinstance(said, dict):
                events.put(("codex", said))
        events.put(("codex", None))

    def read_errors(self):
        for line in self.child.stderr:
            if line.strip():
                self.last.append((time.monotonic(), line.decode("utf-8", "replace")))

    def say(self, message):
        try:
            self.child.stdin.write(json.dumps(message).encode() + b"\n")
            self.child.stdin.flush()
        except (OSError, ValueError):
            # (gone: its stdout says so in a moment)
            pass

    def call(self, method, params, done=None, failed=None):
        self.number += 1
        self.waiting[self.number] = (done, failed)
        self.say({"id": self.number, "method": method, "params": params})

    def answered(self, message):
        done, failed = self.waiting.pop(message.get("id"), (None, None))
        if "error" in message:
            if failed:
                failed(str((message["error"] or {}).get("message", "")) or "refused")
        elif done:
            done(message.get("result") or {})

    def why(self):
        """How it went, by its last word on stderr, if that was just now."""
        try:
            code = self.child.wait(GRACE)
        except subprocess.TimeoutExpired:
            code = None
        if code is not None and code < 0:
            # (ended from outside, or crashed: nothing it said is why)
            try:
                return "codex was ended by " + signal.Signals(-code).name
            except ValueError:
                return "codex was ended by signal %d" % -code
        self.errors.join(GRACE)
        words, since = "", time.monotonic() - RECENT
        for line in reversed([line for at, line in self.last if at >= since]):
            # (a line of its log: when, how bad and where in it are nobody's)
            said = re.sub(r"^\S+T\S+Z?\s+(ERROR|WARN|INFO)\s+[\w:]+:\s*", "", tidy(line))
            if said and not said.startswith("WARNING: proceeding"):
                words = said
                break
        return "codex left" + (" with code %d" % code if code is not None else "") + (": " + words if words else "")

    def leave(self):
        """Shut its stdin and let it finish; then as `kill`."""
        try:
            self.child.stdin.close()
        except OSError:
            pass
        try:
            self.child.wait(LEAVE)
        except subprocess.TimeoutExpired:
            self.kill()

    def kill(self):
        """End it and all it started."""
        procs = family(self.child.pid) if self.child.poll() is None else {}
        for sig, wait in ((signal.SIGTERM, GRACE), (signal.SIGKILL, 0.5)):
            for pid in procs:
                try:
                    os.kill(pid, sig)
                except OSError:
                    pass
            until = time.monotonic() + wait
            while procs and time.monotonic() < until:
                self.child.poll()
                # (the same process still: a number is given out again)
                procs = {p: at for p, at in procs.items() if family_member(p) == at}
                time.sleep(0.02)


def family_member(pid):
    """A process's start time, or None where it is gone or a zombie."""
    try:
        with open("/proc/%d/stat" % pid, "rb") as f:
            fields = f.read().rpartition(b")")[2].split()
        return None if fields[0] == b"Z" else fields[19]
    except OSError:
        return None


class Message:
    """A user message of the panel's: codex's input for it, or in `refusal`
    why it can't be sent."""

    def __init__(self, line, chat):
        self.uuid = str(line.get("uuid") or uuid.uuid4())
        self.message = line.get("message") or {}
        self.input = []
        self.refusal = ""
        # the turn that would not take it: it waits for the next
        self.past = None
        content = self.message.get("content")
        if isinstance(content, str):
            content = [{"type": "text", "text": content}]
        for block in content or []:
            kind = block.get("type")
            source = block.get("source") or {}
            if kind == "text":
                self.text(str(block.get("text", "")))
            elif kind == "image":
                url = source.get("url") or "data:%s;base64,%s" % (source.get("media_type", "image/png"), source.get("data", ""))
                self.input.append({"type": "image", "url": url})
            elif kind == "document" and source.get("type") == "text":
                self.text(str(source.get("data", "")))
            elif kind == "document" and chat:
                self.refusal = "Codex can't read a PDF on this tab, where it has no tools: attach it on a code tab, or paste its text"
            elif kind == "document":
                try:
                    self.text("The attached PDF is saved at " + self.keep(source.get("data", "")))
                except (OSError, ValueError) as err:
                    self.refusal = "the PDF could not be passed on to Codex: " + str(err)
            else:
                self.refusal = "Codex can't be sent a " + str(kind)
        if not self.input and not self.refusal:
            self.refusal = "there was nothing in the message"

    def text(self, words):
        self.input.append({"type": "text", "text": words})

    @staticmethod
    def keep(data):
        import base64
        path = os.path.join(cache_dir(), "pdf-%s.pdf" % uuid.uuid4().hex)
        with os.fdopen(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "wb") as f:
            f.write(base64.b64decode(data))
        return path


class Bridge:
    def __init__(self, args):
        self.args = args
        self.chat = args.chat
        self.mode = args.permission_mode
        self.model = args.model
        self.effort = args.effort
        # a change of the model is being looked up: no turn begins on the old
        self.picking = False
        self.cwd = os.getcwd()
        self.events = queue.SimpleQueue()
        self.codex = None
        # the thread, once it is open, codex's record of it (a file) and the
        # model it runs on
        self.thread = ""
        self.record = ""
        self.running = ""
        self.turns = 0
        # the turn: None between turns, "" while it is asked for, its id
        self.turn = None
        self.interrupted = False
        self.words = ""
        # messages not yet given to codex; the one being steered into the
        # turn; those it has agreed to, but not taken up yet
        self.queue = collections.deque()
        self.steering = None
        self.steered = []
        # codex says which message it has taken up, by our id for it
        self.names_messages = False
        # codex's items by id (every thread's), the text of those being
        # written and of those that were, the tool rows still going ({item id: [row ids]}) and the
        # items that have had theirs
        self.items = {}
        self.writing = {}
        self.said = {}
        self.rows = {}
        self.shown = set()
        # leave: what is still to be asked, and what is being. The panel
        # has room for one question at a time
        self.asks = collections.deque()
        self.asking = None
        self.asked = 0
        # the panel has shut our stdin
        self.shut = False

    # ---- to the panel ----

    def out(self, message):
        try:
            sys.stdout.write(json.dumps(message) + "\n")
            sys.stdout.flush()
        except BrokenPipeError:
            # (nobody reads this any more)
            os.dup2(os.open(os.devnull, os.O_WRONLY), 1)
            raise Gone("")

    def init(self):
        self.out({"type": "system", "subtype": "init", "session_id": self.thread, "model": self.running, "slash_commands": []})

    def echo(self, message):
        self.out({"type": "user", "isReplay": True, "uuid": message.uuid, "message": message.message})

    def result(self, error=""):
        self.out({"type": "result", "subtype": "error_during_execution" if error else "success", "is_error": bool(error),
                  "result": error or self.words, "session_id": self.thread})

    def event(self, event):
        self.out({"type": "stream_event", "event": event, "session_id": self.thread})

    def assistant(self, block):
        self.out({"type": "assistant", "message": {"role": "assistant", "content": [block]}, "session_id": self.thread})

    def tool(self, ref, name, given):
        self.assistant({"type": "tool_use", "id": ref, "name": name, "input": given})

    def tool_done(self, ref, words="", error=False):
        self.out({"type": "user", "session_id": self.thread, "message": {"role": "user", "content": [
            {"type": "tool_result", "tool_use_id": ref, "content": words[-OUTPUT:], "is_error": error}]}})

    # ---- the run of it ----

    def run(self):
        command, config = self.args.command, []
        for pair in self.args.config:
            config += ["-c", pair]
        if self.chat:
            if not shutil.which(command):
                raise FileNotFoundError(command)
            catalogue = bare_catalogue(command, config)
            config += ["-c", "model_catalog_json=" + json.dumps(catalogue)]
        self.codex = Codex(command, config, self.events)
        threading.Thread(target=self.read_panel, daemon=True).start()
        self.codex.call("initialize", {"clientInfo": {"name": "criticality_shell", "title": "Criticality shell", "version": "1"},
                                       "capabilities": {"optOutNotificationMethods": UNHEARD}}, self.greeted, self.no_start)
        until = time.monotonic() + START
        while not (self.shut and self.idle()):
            try:
                kind, said = self.events.get(timeout=None if self.thread else max(0.01, until - time.monotonic()))
            except queue.Empty:
                raise Gone("codex did not start in %d seconds" % START)
            if kind == "codex":
                if said is None:
                    raise Gone(self.codex.why())
                self.heard(said)
            elif said is None:
                self.shut = True
                self.refuse_all()
            else:
                self.told(said)
        self.codex.leave()

    def idle(self):
        """Nothing under way, and nothing to do."""
        return self.turn is None and not self.queue

    def read_panel(self):
        for line in sys.stdin.buffer:
            try:
                said = json.loads(line)
            except ValueError:
                continue
            if isinstance(said, dict):
                self.events.put(("panel", said))
        self.events.put(("panel", None))

    # ---- the thread ----

    def no_start(self, why):
        raise Gone("codex would not start: " + (SIGNED_OUT if expired(why) else tidy(why)))

    def greeted(self, _):
        self.codex.say({"method": "initialized"})
        if self.chat:
            # (the user's MCP servers, to leave each of them out by name)
            self.codex.call("config/read", {"cwd": self.cwd}, lambda r: self.open((r.get("config") or {}).get("mcp_servers") or {}), self.no_start)
        else:
            self.open({})

    def open(self, servers):
        # (no `cwd` in it: it is ours already, and codex writes a folder it
        # is given down as trusted in the user's config)
        policy, sandbox = self.policy()
        params = {"approvalPolicy": policy, "approvalsReviewer": "user",
                  "sandbox": "read-only" if sandbox["type"] == "readOnly" else "workspace-write"}
        if self.model:
            params["model"] = self.model
        if self.chat:
            params["config"] = quiet_config(servers)
            params["developerInstructions"] = ""
        if self.args.instructions:
            params["baseInstructions" if self.chat else "developerInstructions"] = self.args.instructions
        if self.args.resume:
            self.codex.call("thread/resume", {**params, "threadId": self.args.resume, "excludeTurns": True}, self.opened, self.not_resumed)
        else:
            self.codex.call("thread/start", params, self.opened, self.no_start)

    def not_resumed(self, why):
        # (only where there is no such thread: the panel forgets the id then.
        # A config or a file that can be put right keeps it.)
        if re.search(r"no rollout found|\b(thread|session|conversation)( id)?( \S+)? (was )?not found|(no such|unknown|invalid) (thread|session|conversation)( id)?\b(?! metadata)", why, re.I):
            raise Gone("No conversation found with the id " + self.args.resume)
        raise Gone("codex can't go on with this thread for now: " + tidy(why))

    def opened(self, r):
        self.thread = str((r.get("thread") or {}).get("id") or self.args.resume)
        self.record = str((r.get("thread") or {}).get("path") or "")
        self.running = str(r.get("model") or self.model)
        # (what it said as it started is not why it goes, should it)
        self.codex.last.clear()
        self.init()
        self.next()

    def policy(self):
        """The mode, as codex has it: when it asks, and its sandbox."""
        if self.chat or self.mode == "plan":
            return "never", {"type": "readOnly", "networkAccess": False}
        return ("on-request" if self.mode == "auto" else "untrusted",
                {"type": "workspaceWrite", "writableRoots": [], "networkAccess": False, "excludeTmpdirEnvVar": False, "excludeSlashTmp": False})

    # ---- your messages ----

    def next(self):
        """Give codex the next message: a turn for it, or into the one
        under way."""
        while self.thread and self.queue:
            message = self.queue[0]
            if self.turn is None and self.picking:
                return
            if self.turn is None:
                self.queue.popleft()
                if not message.refusal:
                    self.begin(message)
                    return
                self.taken(message)
                self.result(message.refusal)
            else:
                if self.turn and not self.steering and not self.interrupted and not message.refusal and message.past != self.turn:
                    self.steering = self.queue.popleft()
                    self.codex.call("turn/steer", {"threadId": self.thread, "expectedTurnId": self.turn, "input": message.input,
                                                   "clientUserMessageId": message.uuid}, self.steered_in, self.not_steered)
                return

    def begin(self, message):
        self.turn = ""
        self.interrupted = False
        self.words = ""
        policy, sandbox = self.policy()
        params = {"threadId": self.thread, "input": message.input, "clientUserMessageId": message.uuid,
                  "approvalPolicy": policy, "approvalsReviewer": "user", "sandboxPolicy": sandbox}
        if self.model:
            params["model"] = self.model
        if self.effort:
            params["effort"] = self.effort

        def begun(r):
            if self.turn == "":
                self.turn = str((r.get("turn") or {}).get("id") or "")
            self.taken(message)
            if self.interrupted:
                self.interrupt()
            self.next()

        def refused(why):
            # (said back all the same: left out, it would be sent again
            # and again)
            self.taken(message)
            self.over(self.failure(why))

        self.codex.call("turn/start", params, begun, refused)

    def taken(self, message):
        """A message is with codex: said back, as claude does, and a turn
        after the first is announced."""
        self.echo(message)
        if self.turns > 0:
            self.init()
        self.turns += 1

    def steered_in(self, _):
        message, self.steering = self.steering, None
        if message is None:
            return
        if self.names_messages:
            self.steered.append(message)
        else:
            self.echo(message)
        self.next()

    def not_steered(self, _):
        # (the turn has just ended, or is one that takes none)
        message, self.steering = self.steering, None
        if message is None:
            return
        message.past = self.turn
        self.queue.appendleft(message)
        self.next()

    def interrupt(self):
        self.interrupted = True
        if self.turn:
            self.codex.call("turn/interrupt", {"threadId": self.thread, "turnId": self.turn})

    # ---- from the panel ----

    def told(self, m):
        kind = m.get("type")
        if kind == "user":
            self.queue.append(Message(m, self.chat))
            self.next()
        elif kind == "control_response":
            r = m.get("response") or {}
            if self.asking and r.get("request_id") == self.asking["id"]:
                ask, self.asking = self.asking, None
                ask["answer"](r.get("subtype") != "error" and (r.get("response") or {}).get("behavior") == "allow")
                self.ask_next()
        elif kind == "control_request":
            self.ordered(str(m.get("request_id", "")), m.get("request") or {})

    def ordered(self, ref, request):
        what = request.get("subtype")
        error = ""
        if what == "interrupt":
            if self.turn is not None:
                self.interrupt()
            elif self.queue:
                # (the thread is not open yet: nothing of it was sent)
                self.queue.clear()
                self.result()
        elif what == "set_model":
            self.set_model(str(request.get("model") or ""), ref)
            return
        elif what == "set_permission_mode":
            mode = MODES.get(str(request.get("mode")))
            if mode:
                self.mode = mode
            else:
                error = "no such mode"
        elif what == "side_question":
            error = "a side question is not to be had with Codex"
        else:
            error = "not to be had with Codex"
        self.reply(ref, error)

    def reply(self, ref, error=""):
        self.out({"type": "control_response", "response": {"subtype": "error", "request_id": ref, "error": error} if error
                  else {"subtype": "success", "request_id": ref, "response": {}}})

    def set_model(self, model, ref):
        """The model from the next turn on; none named: Codex's own, which
        has to be named to it, as a turn with none keeps the last."""
        listed = []
        self.picking = True

        def pick(name):
            choose(name)
            self.picking = False
            self.next()

        def choose(name):
            chosen = next((m for m in listed if name in (m.get("model"), m.get("id"))), None) if name else \
                next((m for m in listed if m.get("isDefault")), None)
            if not name and not chosen:
                self.reply(ref, "Codex does not say which model is its own")
                return
            self.model = name or str(chosen.get("model") or chosen.get("id"))
            self.running = self.model
            # (an effort the new one does not have would fail its turn)
            if self.effort and chosen and self.effort not in efforts(chosen):
                self.effort = str(chosen.get("defaultReasoningEffort") or "")
            self.reply(ref)

        def have(r):
            listed.extend(r.get("data") or [])
            if model:
                pick(model)
            else:
                self.codex.call("config/read", {"cwd": self.cwd}, lambda c: pick(str((c.get("config") or {}).get("model") or "")), lambda _: pick(""))

        self.codex.call("model/list", {"includeHidden": True}, have, lambda _: have({}))

    # ---- from codex ----

    def heard(self, m):
        method, params = m.get("method"), m.get("params") or {}
        if not method:
            self.codex.answered(m)
        elif "id" in m:
            self.wanted(m["id"], method, params)
        elif method in ("item/started", "item/completed"):
            item = params.get("item") or {}
            self.items[item.get("id")] = item
            if self.ours(params):
                (self.item_started if method == "item/started" else self.item_done)(item)
        elif method == "item/fileChange/patchUpdated":
            item = self.items.get(params.get("itemId"))
            if item and params.get("changes"):
                item["changes"] = params["changes"]
        elif method == "item/agentMessage/delta":
            if self.ours(params):
                self.delta(params.get("itemId"), str(params.get("delta") or ""))
        elif method == "serverRequest/resolved":
            self.settled(params.get("requestId"))
        elif method == "model/rerouted":
            if self.ours(params) and params.get("toModel"):
                self.running = str(params["toModel"])
        elif method == "turn/started":
            if self.ours(params) and self.turn is None:
                # (one that codex begins by itself)
                self.turn = str((params.get("turn") or {}).get("id") or "")
                self.interrupted = False
                self.words = ""
                self.init()
        elif method == "turn/completed":
            if self.ours(params):
                self.completed(params.get("turn") or {})
        # (an `error` it goes on from says willRetry; one it does not is in
        # turn/completed, which follows)

    def ours(self, params):
        """Not a subagent's: those are threads of their own."""
        return params.get("threadId", self.thread) == self.thread

    def failure(self, message, info=None):
        return SIGNED_OUT[0].upper() + SIGNED_OUT[1:] if expired(message, info) else tidy(message) or "the turn failed"

    def completed(self, turn):
        if self.turn and turn.get("id") and turn["id"] != self.turn:
            return
        error = ""
        if turn.get("status") == "failed":
            told = turn.get("error") or {}
            error = self.failure(str(told.get("message") or ""), told.get("codexErrorInfo"))
        elif turn.get("status") == "completed":
            # a command left going (a server, say) has not failed
            for refs in self.rows.values():
                for ref in refs:
                    self.tool_done(ref, "still going when the turn ended")
        self.over(error)

    def over(self, error=""):
        """The turn is done: its result, and on to what waits."""
        self.cut()
        self.said.clear()
        self.rows.clear()
        self.items.clear()
        self.asks.clear()
        self.asking = None
        waiting = self.steered + ([self.steering] if self.steering else [])
        self.steered, self.steering = [], None
        # Never taken up: they have a turn of their own. After an interrupt
        # they are not sent, nor said back: the panel says so of them.
        if self.interrupted:
            self.queue.clear()
        else:
            self.queue.extendleft(reversed(waiting))
        self.turn = None
        self.result(error)
        self.next()

    def delta(self, ref, words):
        if not words:
            return
        if ref not in self.writing:
            self.writing[ref] = ""
            self.event({"type": "content_block_start", "index": 0, "content_block": {"type": "text", "text": ""}})
        self.writing[ref] += words
        self.event({"type": "content_block_delta", "index": 0, "delta": {"type": "text_delta", "text": words}})

    def written(self, ref, text):
        """A message is whole. It goes before the end of its block, as
        claude sends it, so that it takes the place of its pieces."""
        streamed = self.writing.pop(ref, None) is not None
        if text.strip() and self.said.get(ref) != text:
            self.said[ref] = self.words = text
            self.assistant({"type": "text", "text": text})
        if streamed:
            self.event({"type": "content_block_stop", "index": 0})

    def cut(self):
        """What was being written goes no further, as far as is known."""
        for ref in list(self.writing):
            self.written(ref, self.writing[ref])

    def item_started(self, item):
        kind = item.get("type")
        if kind == "userMessage":
            self.mine(item)
        elif kind == "reasoning":
            self.event({"type": "content_block_start", "index": 0, "content_block": {"type": "thinking", "thinking": ""}})
        else:
            self.show(item)

    def item_done(self, item):
        kind, ref = item.get("type"), item.get("id")
        if kind == "userMessage":
            self.mine(item)
        elif kind == "agentMessage":
            # (questions with no words round them are still for you)
            asked = "\n".join("- " + str(q.get("title")) for q in item.get("questions") or [] if isinstance(q, dict))
            self.written(ref, str(item.get("text") or self.writing.get(ref) or asked))
        elif kind == "plan":
            self.written(ref, str(item.get("text") or ""))
        else:
            self.show(item, True)
            words = str(item.get("aggregatedOutput") or (item.get("error") or {}).get("message") or item.get("status") or "")
            for row in self.rows.pop(ref, []):
                self.tool_done(row, words, item.get("status") in ("failed", "declined"))

    def mine(self, item):
        """A message of yours is in the conversation now."""
        name = item.get("clientId")
        if name:
            self.names_messages = True
            for message in [m for m in self.steered + [self.steering] if m and m.uuid == name]:
                # (codex breaks off what it was saying, with no word on it)
                self.cut()
                self.echo(message)
                if message is self.steering:
                    self.steering = None
                else:
                    self.steered.remove(message)
                self.next()

    # ---- the rows of its tools ----

    def show(self, item, whole=False):
        """The rows for an item, once each. `whole`: all that will be known
        of it is."""
        ref = item.get("id")
        if ref in self.shown:
            return
        rows = self.rows_of(item, whole)
        if rows:
            self.shown.add(ref)
            self.rows[ref] = [ref if i == 0 else "%s-%d" % (ref, i) for i in range(len(rows))]
            for row, (name, given) in zip(self.rows[ref], rows):
                self.tool(row, name, given)

    def rows_of(self, item, whole=False):
        """An item as claude's tools would have it: [(tool, input)]."""
        kind = item.get("type")
        if kind == "commandExecution":
            return [("Bash", {"command": self.command(item)})]
        if kind == "fileChange":
            return [self.change_row(c) for c in item.get("changes") or []]
        if kind == "mcpToolCall":
            given = item.get("arguments")
            return [("mcp__%s__%s" % (item.get("server"), item.get("tool")), given if isinstance(given, dict) else {"arguments": given})]
        if kind == "webSearch":
            action = item.get("action") or {}
            query = item.get("query") or action.get("query") or action.get("url") or action.get("pattern") or ""
            # (what for is often known only once it is done)
            return [("WebSearch", {"query": str(query)})] if query or whole else []
        if kind == "imageView":
            return [("Read", {"file_path": str(item.get("path") or "")})]
        if kind == "dynamicToolCall":
            given = item.get("arguments")
            return [(str(item.get("tool")), given if isinstance(given, dict) else {"arguments": given})]
        if kind == "collabAgentToolCall":
            return [(str(item.get("tool") or "agent"), {"description": str(item.get("prompt") or "")})]
        if kind == "imageGeneration" and whole:
            return [("ImageGeneration", {"file_path": str(item.get("savedPath") or "")})]
        return []

    def command(self, item, params=None):
        """A command as it is shown, with the folder it runs in where that
        is not the tab's: the model may name any."""
        params = params or {}
        command = inner_command(str(params.get("command") or item.get("command") or ""))
        cwd = str(params.get("cwd") or item.get("cwd") or "")
        if not cwd or os.path.realpath(cwd) == os.path.realpath(self.cwd):
            return command
        return "cd %s; %s" % (shlex.quote(cwd), command)

    def change_row(self, change):
        path = os.path.join(self.cwd, str(change.get("path") or ""))
        how = change.get("kind") or {}
        if how.get("type") == "add":
            return "Write", {"file_path": path}
        if how.get("type") == "delete":
            return "Delete", {"file_path": path}
        if how.get("move_path"):
            return "Edit", {"file_path": os.path.join(self.cwd, how["move_path"]), "description": "moved from " + path}
        return "Edit", {"file_path": path}

    # ---- leave ----

    def wanted(self, ref, method, params):
        """Codex asks something, and waits for ever for an answer."""
        def answer(result):
            self.codex.say({"id": ref, "result": result})

        if method == "item/commandExecution/requestApproval":
            offered = [d for d in params.get("availableDecisions") or [] if isinstance(d, str)]
            no = "decline" if "decline" in offered or not offered else "cancel"
            item = self.items.get(params.get("itemId")) or {}
            host = (params.get("networkApprovalContext") or {}).get("host")
            if host:
                name, given = "Network", {"description": "reach " + str(host)}
            elif params.get("kind") == "writeStdin":
                # (which may be running outside the sandbox)
                name, given = "Input to a command", {"command": self.command(item, params), "description": "Type into this command, which is running"}
            else:
                # In `auto` it is asked only for one that is to run outside
                # the sandbox; else also once more for one that failed inside
                # it, and that is told by its approvalId. Of a first question
                # it does not say, but its record of the call does. Each goes
                # by a name of its own: leave given to Bash for good is not
                # leave for this.
                sandboxed = False if self.mode == "auto" or params.get("approvalId") else self.sandboxed(params)
                name = "Bash" if sandboxed else "Bash outside the sandbox" if sandboxed is False else "Bash, maybe outside the sandbox"
                given = {"command": self.command(item, params)}
                if sandboxed is None:
                    given["description"] = "Codex does not say whether this keeps to its sandbox"
            if params.get("reason"):
                given["description"] = "; ".join([str(params["reason"])] + ([given["description"]] if "description" in given else []))
            self.ask(ref, params, name, given, lambda yes: answer({"decision": "accept" if yes else no}))
        elif method == "item/fileChange/requestApproval":
            changes = (self.items.get(params.get("itemId")) or {}).get("changes") or []
            rows = [self.change_row(c) for c in changes]
            names = {name for name, _ in rows}
            given = {"file_path": ", ".join(g["file_path"] for _, g in rows) or str(params.get("grantRoot") or "files it does not name")}
            why = [str(params["reason"])] if params.get("reason") else []
            why += [g["description"] for _, g in rows if "description" in g]
            if params.get("grantRoot"):
                why.append("and to write anywhere under %s from now on" % params["grantRoot"])
            if why:
                given["description"] = "; ".join(why)
            # (leave given to Edit for good is not leave to delete, nor for
            # what is outside the folder, or guarded in it)
            name = names.pop() if len(names) == 1 else "Edit and delete" if "Delete" in names else "Edit"
            where = {self.place(c) for c in changes} - {""} | ({"outside the folder"} if params.get("grantRoot") or not changes else set())
            if where:
                name = " ".join(["Edit" if name == "Write" else name, " and ".join(sorted(where, reverse=True))])
            self.ask(ref, params, name, given, lambda yes: answer({"decision": "accept" if yes else "decline"}), not where)
        elif method == "item/permissions/requestApproval":
            wants = params.get("permissions") or {}
            given = {"description": permissions_in_words(wants) + (": " + str(params["reason"]) if params.get("reason") else "")}
            self.ask(ref, params, "Permissions", given, lambda yes: answer({"permissions": wants if yes else {}, "scope": "turn"}))
        elif method == "mcpServer/elicitation/request":
            meta = params.get("_meta")
            if isinstance(meta, dict) and meta.get("codex_approval_kind") == "mcp_tool_call":
                self.ask_of_server(ref, params, meta, answer)
            else:
                # (a form of the server's own to fill in: there is none here)
                answer({"action": "decline"})
        elif method == "item/tool/requestUserInput":
            answer({"answers": {}})
        elif method == "item/tool/call":
            answer({"success": False, "contentItems": [{"type": "inputText", "text": "There is no such tool on this panel."}]})
        elif method in ("applyPatchApproval", "execCommandApproval"):
            answer({"decision": {"denied": {"rejection": REFUSED}}})
        else:
            self.codex.say({"id": ref, "error": {"code": -32601, "message": "not supported by this panel"}})

    def ask_of_server(self, ref, params, meta, answer):
        """Leave for a tool of one of your MCP servers. Codex asks for it as
        the server itself would ask something, and does not say for which
        item: the last of that tool still going."""
        server, tool, given = params.get("serverName"), meta.get("tool_name"), meta.get("tool_params")
        item = next((i for i in reversed(self.items.values()) if i.get("type") == "mcpToolCall" and i.get("status") == "inProgress"
                     and (i.get("server"), i.get("tool")) == (server, tool)), {})
        self.ask(ref, {**params, "itemId": item.get("id")}, "mcp__%s__%s" % (server, tool), given if isinstance(given, dict) else {},
                 lambda yes: answer({"action": "accept", "content": {}} if yes else {"action": "decline"}))

    def sandboxed(self, params):
        """Whether the command codex asks about keeps to its sandbox, by the
        model's own call in codex's record of the thread, or the script of
        the model's it comes from: None where neither can be read for sure.
        The question itself says nothing of it."""
        ref = params.get("itemId")
        if not ref or not self.record or not self.ours(params):
            return None
        until = time.monotonic() + WRITTEN
        while True:
            calls = calls_in(self.record, ref)
            if calls:
                found = [keeps_to_sandbox(call) for call in calls]
                break
            # (or from a script of the model's, which has an id of its own)
            found = in_scripts(self.record, inner_command(str(params.get("command") or "")))
            if found or time.monotonic() > until:
                break
            time.sleep(0.02)
        if not found:
            return None
        return False if False in found else None if None in found else True

    def place(self, change):
        """Where a change writes, once links and `..` are followed, if that
        is to be asked about whatever the mode: "outside the folder", or "in
        a guarded place" of it. "" anywhere else in it."""
        top, home = os.path.realpath(self.cwd), os.path.realpath(os.path.expanduser("~"))
        where = "" if change.get("path") else "outside the folder"
        for path in (change.get("path"), (change.get("kind") or {}).get("move_path")):
            if path is None:
                continue
            real = os.path.realpath(os.path.join(self.cwd, str(path)))
            if real == top or not under(real, top):
                return "outside the folder"
            if GUARDED.intersection(os.path.relpath(real, top).lower().split(os.sep)):
                where = "in a guarded place"
            # (the folder is your home, or holds it: whatever is hidden there)
            if under(home, top) and under(real, home) and os.path.relpath(real, home).startswith("."):
                where = "in a guarded place"
        return where

    def ask(self, ref, params, name, given, answer, safe=False):
        if self.chat or self.shut or self.interrupted:
            answer(False)
            return
        item = self.items.get(params.get("itemId"))
        # (its row first, for the answer to be seen on)
        if item and self.ours(params):
            self.show(item)
        self.asked += 1
        rows = self.rows.get(params.get("itemId")) or [str(params.get("itemId") or "")]
        self.asks.append({"id": "codex-%d" % self.asked, "ref": ref, "answer": answer, "safe": safe, "row": rows[0], "name": name, "input": given})
        self.ask_next()

    def ask_next(self):
        while self.asks and not self.asking:
            ask = self.asks.popleft()
            if ask["safe"] and self.mode == "acceptEdits":
                ask["answer"](True)
                continue
            self.asking = ask
            self.out({"type": "control_request", "request_id": ask["id"], "request": {
                "subtype": "can_use_tool", "tool_name": ask["name"], "input": ask["input"], "tool_use_id": ask["row"]}})

    def settled(self, ref):
        """Codex no longer waits for this one."""
        self.asks = collections.deque(a for a in self.asks if a["ref"] != ref)
        if self.asking and self.asking["ref"] == ref:
            self.asking = None
            self.ask_next()

    def refuse_all(self):
        """No answer can come any more."""
        for ask in ([self.asking] if self.asking else []) + list(self.asks):
            ask["answer"](False)
        self.asking = None
        self.asks.clear()


def under(path, top):
    """Whether a path is that folder or in it; both real."""
    return os.path.commonpath([top, path]) == top


def calls_in(record, ref):
    """The calls of that id in codex's record of a thread, each a dict."""
    try:
        with open(record, "rb") as f:
            f.seek(max(0, f.seek(0, os.SEEK_END) - RECORD))
            lines = f.read().split(b"\n")
    except OSError:
        return []
    found = []
    for line in lines:
        if ref.encode() in line:
            try:
                call = json.loads(line)["payload"]
                if call.get("call_id") == ref and str(call.get("type")).endswith("_call"):
                    found.append(call)
            except (ValueError, KeyError, TypeError, AttributeError):
                pass
    return found


def keeps_to_sandbox(call):
    """Whether a call asks for no more than the sandbox gives; None where it
    can't be read."""
    try:
        given = json.loads(call["arguments"])
        # (sandbox_permissions; with_escalated_permissions, as it was)
        return all(v in (None, False, "use_default") for k, v in given.items() if "permissions" in k)
    except (ValueError, KeyError, TypeError, AttributeError):
        return None


def in_scripts(record, command):
    """The same of a command run by a script of the model's (`exec`, where
    all its tools are functions of `tools`): an answer for each call of that
    command in the scripts that may still be running, None among them for a
    script that can't be read. Codex says neither which script asks nor that
    one does."""
    try:
        with open(record, "rb") as f:
            f.seek(max(0, f.seek(0, os.SEEK_END) - RECORD))
            lines = f.read().split(b"\n")
    except OSError:
        return []
    scripts = {}
    for line in lines:
        if b'"custom_tool_call' not in line:
            continue
        try:
            said = json.loads(line)["payload"]
            if said.get("type") == "custom_tool_call" and said.get("name") == "exec":
                scripts[said["call_id"]] = str(said.get("input"))
            elif said.get("type") == "custom_tool_call_output" and re.match(r"Script (completed|failed)\b", said["output"][0]["text"]):
                scripts.pop(said.get("call_id"), None)
        except (ValueError, KeyError, TypeError, AttributeError, IndexError):
            pass
    found = []
    for script in scripts.values():
        calls = commands_of(script)
        found += [None] if calls is None else [keeps for cmd, keeps in calls if cmd == command]
    return found


# A script is read only as far as it is plain: words, numbers, strings with
# no more than the common escapes, and marks. No templates, no regular
# expressions, no escapes in names.
SCRIPT = re.compile(r"""\s+|//[^\n\u2028\u2029]*|(?P<string>"(?:[^"\\\n]|\\[nrt\\'"])*"|'(?:[^'\\\n]|\\[nrt\\'"])*')|(?P<number>\d+(?:\.\d+)?)|(?P<word>[A-Za-z_$][\w$]*)|(?P<mark>[-+*%=<>!&|?:;,.(){}\[\]])""", re.ASCII)
# what could reach a tool by another way than its name
ROUNDABOUT = {"eval", "Function", "constructor", "globalThis", "import", "Reflect", "Proxy", "Object", "this", "with", "self", "window"}


def commands_of(script):
    """Each command a script runs, as (command, whether it keeps to the
    sandbox); None where the script is not plain enough to be sure."""
    marks, at = [], 0
    while at < len(script):
        m = SCRIPT.match(script, at)
        if not m:
            return None
        at = m.end()
        if m.lastgroup == "string":
            marks.append(("string", re.sub(r"\\(.)", lambda e: {"n": "\n", "r": "\r", "t": "\t"}.get(e[1], e[1]), m[0][1:-1])))
        elif m.lastgroup:
            marks.append((m.lastgroup, m[0]))
    marks += [("end", "")] * 4
    found = []
    for i, (kind, text) in enumerate(marks):
        if kind == "word" and text in ROUNDABOUT:
            return None
        # (a part looked up by a name that is worked out: x["exec" + y])
        if text == "[" and kind == "mark" and i and (marks[i - 1][0] == "word" or marks[i - 1][1] in (")", "]")) \
                and not (marks[i + 1][0] == "number" and marks[i + 2] == ("mark", "]")):
            return None
        if kind != "word" or text not in ("tools", "exec_command"):
            continue
        if text == "exec_command":
            # (but as a tool, seen to below)
            if i < 2 or marks[i - 1] != ("mark", ".") or marks[i - 2] != ("word", "tools"):
                return None
            continue
        if marks[i + 1] != ("mark", ".") or marks[i + 2][0] != "word" or marks[i + 3] != ("mark", "("):
            return None
        if marks[i + 2][1] == "exec_command":
            given = plain_object(marks, i + 4)
            if given is None or not isinstance(given.get("cmd"), str):
                return None
            found.append((inner_command(given["cmd"]) if given["cmd"].startswith("/") else given["cmd"], keeps_to_sandbox({"arguments": json.dumps(given)})))
    return found


def plain_object(marks, at):
    """The {name: value, ...}) there, with nothing in it but plain values;
    None for anything else, a name given twice too."""
    given = {}
    if marks[at] != ("mark", "{"):
        return None
    at += 1
    while at + 2 < len(marks) and marks[at] != ("mark", "}"):
        (kind, name), colon, (sort, value) = marks[at:at + 3]
        if kind not in ("word", "string") or colon != ("mark", ":") or name in given:
            return None
        if sort == "number":
            value = float(value)
        elif sort == "word":
            if value not in ("true", "false", "null"):
                return None
            value = {"true": True, "false": False, "null": None}[value]
        elif sort != "string":
            return None
        given[name] = value
        at += 3
        if marks[at] == ("mark", ","):
            at += 1
        elif marks[at] != ("mark", "}"):
            return None
    return given if marks[at] == ("mark", "}") and marks[at + 1] == ("mark", ")") else None


def permissions_in_words(wants):
    """What an item/permissions/requestApproval is after."""
    files, said = wants.get("fileSystem") or {}, []
    if (wants.get("network") or {}).get("enabled"):
        said.append("use the network")
    for how in ("read", "write"):
        if files.get(how):
            said.append("%s %s" % (how, ", ".join(map(str, files[how]))))
    for entry in files.get("entries") or []:
        path = entry.get("path") or {}
        said.append("%s %s" % (entry.get("access"), path.get("path") or path.get("pattern") or json.dumps(path.get("value"))))
    return "; ".join(dict.fromkeys(said)) or "more than it has, without saying what"


def efforts(model):
    return [str(e.get("reasoningEffort")) for e in model.get("supportedReasoningEfforts") or [] if e.get("reasoningEffort")]


def listing(args):
    """--list: whether codex is there and signed in, and its models."""
    said = {"installed": True, "signedIn": False, "why": "", "models": []}
    events = queue.SimpleQueue()
    config = []
    for pair in args.config:
        config += ["-c", pair]
    try:
        codex = Codex(args.command, config, events)
    except OSError:
        said.update(installed=False, why="Codex is not installed")
        return said
    LIVE.append(codex)
    until = time.monotonic() + START / 2

    def ask(method, params):
        got = []
        codex.call(method, params, got.append, lambda why: got.append(Gone(tidy(why))))
        while not got:
            try:
                _, m = events.get(timeout=max(0.01, until - time.monotonic()))
            except queue.Empty:
                raise Gone("codex does not answer")
            if m is None:
                raise Gone(codex.why())
            if "method" not in m:
                codex.answered(m)
            elif "id" in m:
                codex.say({"id": m["id"], "error": {"code": -32601, "message": "not supported"}})
        if isinstance(got[0], Gone):
            raise got[0]
        return got[0]

    try:
        ask("initialize", {"clientInfo": {"name": "criticality_shell", "title": "Criticality shell", "version": "1"}})
        codex.say({"method": "initialized"})
        account = ask("account/read", {})
        said["signedIn"] = account.get("account") is not None or not account.get("requiresOpenaiAuth")
        if not said["signedIn"]:
            said["why"] = "not signed in: run `codex login` in a terminal"
        cursor = None
        while True:
            page = ask("model/list", {"cursor": cursor} if cursor else {})
            for m in page.get("data") or []:
                if not m.get("hidden"):
                    ref = str(m.get("model") or m.get("id"))
                    said["models"].append({"id": ref, "name": str(m.get("displayName") or ref), "default": bool(m.get("isDefault")), "efforts": efforts(m)})
            if not page.get("nextCursor") or page["nextCursor"] == cursor:
                break
            cursor = page["nextCursor"]
    except Gone as err:
        said["why"] = said["why"] or str(err)
    codex.leave()
    return said


MODES = {"manual": "manual", "default": "manual", "auto": "auto", "acceptEdits": "acceptEdits", "plan": "plan"}
# the app-server this script runs, for a signal to end
LIVE = []


def main():
    parser = argparse.ArgumentParser(allow_abbrev=False)
    parser.add_argument("--command", default="codex")
    parser.add_argument("--list", action="store_true")
    parser.add_argument("--chat", action="store_true")
    parser.add_argument("--resume", default="")
    parser.add_argument("--model", default="")
    parser.add_argument("--effort", default="")
    # (one it does not know is the careful one)
    parser.add_argument("--permission-mode", default="manual", type=lambda m: MODES.get(m, "manual"))
    parser.add_argument("--instructions", default="")
    parser.add_argument("-c", dest="config", action="append", default=[])
    args = parser.parse_args()
    try:
        os.getcwd()
    except OSError:
        print("the folder is gone", file=sys.stderr)
        return 1
    bridge = None if args.list else Bridge(args)

    def leave(sig, _):
        for codex in LIVE + ([bridge.codex] if bridge and bridge.codex else []):
            codex.kill()
        os._exit(128 + sig)

    for sig in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        signal.signal(sig, leave)
    if args.list:
        print(json.dumps(listing(args)))
        return 0
    try:
        bridge.run()
    except FileNotFoundError:
        print("Codex is not installed", file=sys.stderr)
        return 127
    except Exception as err:
        # (also one nobody thought of: its line is what the panel shows)
        if bridge.codex:
            bridge.codex.kill()
        if str(err) or not isinstance(err, Gone):
            print(str(err) if isinstance(err, (Gone, OSError)) else "the bridge to codex failed: " + tidy(repr(err)), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    status = main()
    sys.stdout.flush()
    sys.stderr.flush()
    # (not sys.exit: a thread may be reading stdin still, and Python can't
    # wind up under one)
    os._exit(status)
