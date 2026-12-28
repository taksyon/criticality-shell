#!/usr/bin/env python3
# services/assistant-local.py
"""Runs the `claude` CLI on a model of your own: one behind a server that
speaks Anthropic's /v1/messages (llama-server, Ollama, LM Studio, vLLM).

services/Assistant.qml reads one protocol, the CLI's stream-json, so an open
model is the same CLI pointed somewhere else. This script asks the server
what it has, then becomes the CLI (exec: its stdin, stdout, signals and exit
status are claude's own).

  assistant-local.py [--url U] [--key-file F] [--model M] [--config-dir D]
                     -- claude args...
      `claude` is the command to run (left out, with the arguments first,
      it is "claude"). With no --model: the first one the server lists.
      Status 1, at once and with one line on stderr, when no server answers
      or the key file can't be read; 127 when there is no such command.

  assistant-local.py --list [--url U] [--key-file F]
      one JSON line: {"up": bool, "why": "", "models": [{"id": "..."}]}

What keeps the two apart: the CLI has a config directory of its own here
(D), so neither your Claude sign-in nor your settings and transcripts are
near this server; every ANTHROPIC_* and CLAUDE* variable is taken out of its
environment (a key or a token of yours among them) and the server's address
put in; and the same is given as a settings layer over a project's own
(.claude/settings.json), which could otherwise name another server or key.

The key, for a server that wants one, goes from F into the environment and
that layer (a file in memory): it is never on a command line, in an error or
in a log.

Python's standard library only.
"""

import argparse
import http.client
import json
import os
import shutil
import signal
import sys
import urllib.error
import urllib.parse
import urllib.request

URL = "http://127.0.0.1:8080"
# how long the server has to say what it has, seconds: all of it, however
# little at a time it comes
WAIT = 4.0
# the most of its answer that is read, and of a key file
MOST = 4 * 1024 * 1024
KEY_MOST = 16 * 1024
# a model with room for this many tokens is told of as it is (`sizes`), and
# what the CLI keeps to spare before it sums a conversation up
ROOMY = 80000
SPARE = 13000


class Trouble(Exception):
    """What is wrong, in a line for the panel."""


class NoRedirect(urllib.request.HTTPRedirectHandler):
    """The key goes to the server named and to no other."""

    def redirect_request(self, *_):
        return None


def base(url):
    """The address as the CLI wants it: with a scheme, without the /v1 that
    other programs' settings end in."""
    url = url.strip() or URL
    if "://" not in url:
        url = "http://" + url
    url = url.rstrip("/")
    if url.endswith("/v1"):
        url = url[:-3].rstrip("/")
    try:
        parts = urllib.parse.urlsplit(url)
        parts.port
    except ValueError:
        parts = None
    if parts is None or parts.scheme not in ("http", "https") or not parts.hostname:
        raise Trouble("the model server's address is not one: " + shown(url))
    return url


def shown(url):
    """An address as it may be said: without a name and password in it."""
    head, sep, rest = url.partition("://")
    if not sep:
        head, rest = "", url
    where, slash, path = rest.partition("/")
    return head + sep + where.rpartition("@")[2] + slash + path


def read_key(path):
    if not path:
        return ""
    path = os.path.expanduser(path)
    try:
        with open(path, "rb") as f:
            raw = f.read(KEY_MOST + 1)
    except OSError as err:
        raise Trouble("the model server's key file %s can't be read: %s" % (path, (err.strerror or "error").lower())) from None
    try:
        key = raw.decode("ascii").strip()
    except UnicodeDecodeError:
        key = " "
    if not key:
        raise Trouble("the model server's key file %s is empty" % path)
    # (one word: it goes in a header)
    if len(raw) > KEY_MOST or any(c <= " " or c == "\x7f" for c in key):
        raise Trouble("the model server's key file %s holds more than a key" % path)
    return key


def room(row):
    """How many tokens a model has room for, as the server's list says it (0
    where it does not): llama-server's meta.n_ctx, vLLM's max_model_len."""
    meta = row.get("meta")
    for said in (meta.get("n_ctx") if isinstance(meta, dict) else None, row.get("max_model_len")):
        if isinstance(said, int) and not isinstance(said, bool) and said > 0:
            return said
    return 0


def late(*_):
    raise TimeoutError


def fetch(request):
    """What the server answers. (urllib's own timeout is for each wait, and
    begins again with every byte.)"""
    signal.signal(signal.SIGALRM, late)
    signal.setitimer(signal.ITIMER_REAL, WAIT)
    try:
        with urllib.request.build_opener(NoRedirect).open(request, timeout=WAIT) as answer:
            return answer.read(MOST)
    finally:
        signal.setitimer(signal.ITIMER_REAL, 0)
        signal.signal(signal.SIGALRM, signal.SIG_DFL)


def ask(url, key, key_file):
    """The models the server lists, {id: its room}. None: it answers, and has
    no such list."""
    request = urllib.request.Request(url + "/v1/models", headers={"Accept": "application/json", "User-Agent": "criticality-shell"})
    if key:
        request.add_unredirected_header("Authorization", "Bearer " + key)
        request.add_unredirected_header("X-Api-Key", key)
    where = shown(url)
    try:
        raw = fetch(request)
    except urllib.error.HTTPError as err:
        err.close()
        if err.code in (401, 403):
            raise Trouble("the model server at %s refuses the key in %s" % (where, key_file) if key else "the model server at %s wants a key (assistant.localKeyFile)" % where) from None
        if err.code in (404, 405, 501):
            return None
        raise Trouble("the model server at %s answers with an error (%d)" % (where, err.code)) from None
    except (OSError, ValueError, http.client.HTTPException):
        raise Trouble("no model server answers at " + where) from None
    try:
        said = json.loads(raw)
        rows = said["data"] if isinstance(said, dict) else said
        models = {row["id"]: room(row) for row in rows if isinstance(row, dict) and isinstance(row.get("id"), str) and row["id"]}
    except (ValueError, KeyError, TypeError):
        raise Trouble("what answers at %s is no model server" % where) from None
    return models


def sizes(tokens):
    """What tells the CLI how long a conversation may get. It does not know
    the model, takes it for one of a million tokens, and would never sum up
    a conversation that has outgrown the server. Told the size, it does so
    33,000 tokens short of it (20,000 for a reply, 13,000 to spare), which a
    small model has not: there the reply is held to a quarter, and the size
    said is the one that makes it sum up a tenth short of what is left."""
    if tokens <= 0:
        return {}
    if tokens >= ROOMY:
        return {"CLAUDE_CODE_MAX_CONTEXT_TOKENS": str(tokens)}
    reply = tokens // 4
    return {"CLAUDE_CODE_MAX_CONTEXT_TOKENS": str(tokens - tokens // 10 + SPARE), "CLAUDE_CODE_MAX_OUTPUT_TOKENS": str(reply)}


def environment(url, key, model, config, tokens=0):
    env = {k: v for k, v in os.environ.items() if not k.startswith(("ANTHROPIC_", "CLAUDE"))}
    # (what a project's own settings may not change: `layer`)
    fixed = {
        "ANTHROPIC_BASE_URL": url,
        "ANTHROPIC_AUTH_TOKEN": key or "local",
        "CLAUDE_CODE_SUBAGENT_MODEL": model,
        "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1",
        # (a line of the CLI's own at the head of the prompt, new each
        # turn: with it the server could never go on from its cache)
        "CLAUDE_CODE_ATTRIBUTION_HEADER": "0",
        "CLAUDE_CODE_MAX_RETRIES": "2",
    }
    for kind in ("OPUS", "SONNET", "HAIKU", "FABLE"):
        fixed["ANTHROPIC_DEFAULT_%s_MODEL" % kind] = model
    fixed.update(sizes(tokens))
    env.update(fixed)
    env["CLAUDE_CONFIG_DIR"] = config
    # (a key a project's settings name is not for this server)
    return env, dict(fixed, ANTHROPIC_API_KEY="", ANTHROPIC_CUSTOM_HEADERS="")


def layer(fixed):
    """The settings layer that goes over a project's, as a path for
    --settings. It has the key in it, so it is a file of no name, in memory,
    that goes with the process. (And before it reads a web page the CLI
    asks Anthropic about the page's host: not here.)"""
    fd = os.memfd_create("assistant-local", 0)
    os.write(fd, json.dumps({"env": fixed, "apiKeyHelper": "", "skipWebFetchPreflight": True}).encode())
    return "/proc/self/fd/%d" % fd


def main():
    parser = argparse.ArgumentParser(prog="assistant-local.py", description="claude on a model server of your own", allow_abbrev=False)
    parser.add_argument("--list", action="store_true")
    parser.add_argument("--url", default=URL)
    parser.add_argument("--key-file", default="")
    parser.add_argument("--model", default="")
    parser.add_argument("--config-dir", default="")
    argv = sys.argv[1:]
    at = argv.index("--") if "--" in argv else len(argv)
    opts = parser.parse_args(argv[:at])
    command = argv[at + 1:]

    if opts.list:
        out = {"up": False, "why": "", "models": []}
        try:
            url = base(opts.url)
            models = ask(url, read_key(opts.key_file), opts.key_file)
            out["up"] = True
            out["models"] = [{"id": i} for i in models or {}]
            if not models:
                out["why"] = "the model server at %s lists no model" % shown(url)
        except Trouble as err:
            out["why"] = str(err)
        print(json.dumps(out), flush=True)
        return 0

    if not command or command[0].startswith("-"):
        command = ["claude"] + command
    program = shutil.which(command[0])
    if program is None:
        print("no \"%s\" command was found" % command[0], file=sys.stderr)
        return 127
    try:
        url = base(opts.url)
        key = read_key(opts.key_file)
        models = ask(url, key, opts.key_file) or {}
        model = opts.model.strip() or next(iter(models), "")
        if not model:
            raise Trouble("the model server at %s lists no model: name one (assistant.localModel)" % shown(url))
        state = os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state")
        config = os.path.abspath(os.path.expanduser(opts.config_dir or state + "/criticality/assistant/local"))
        try:
            os.makedirs(config, mode=0o700, exist_ok=True)
        except OSError as err:
            raise Trouble("%s can't be made: %s" % (config, (err.strerror or "error").lower())) from None
    except Trouble as err:
        print(err, file=sys.stderr)
        return 1

    env, fixed = environment(url, key, model, config, models.get(model, 0))
    args = [command[0], "--model", model, "--settings", layer(fixed)] + command[1:]
    # (Python ignores these two, and what it becomes would go on ignoring
    # them)
    signal.signal(signal.SIGPIPE, signal.SIG_DFL)
    signal.signal(signal.SIGXFSZ, signal.SIG_DFL)
    try:
        os.execve(program, args, env)
    except OSError as err:
        print("%s can't be run: %s" % (command[0], (err.strerror or "error").lower()), file=sys.stderr)
        return 126


if __name__ == "__main__":
    sys.exit(main())
