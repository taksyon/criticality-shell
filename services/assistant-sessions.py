#!/usr/bin/env python3
# services/assistant-sessions.py
"""Claude Code's own record of its past conversations, read for the
assistant's history (services/Assistant.qml, lookOutside and openOutside):
the transcripts the CLI keeps in <config dir>/projects/<project>/<session>.jsonl,
one file a conversation, wherever it was had (the panel, a terminal, the
other laptop through a synced ~/.claude). Read only: nothing is written
by it. (The shell writes one thing there: the name you give a conversation,
in <session>.name.json beside its transcript.)

    assistant-sessions.py list PROJECTS --cap N [--only NAME]...
                          [--except NAME]... [--keep PREFIX] [--not ID]...
                          [--time ID]...
    assistant-sessions.py read PROJECTS FILE [--since MS [--last MS]]

`list` prints one JSON array, newest first, of at most N conversations:
[{"session", "title", "at", "dir", "file", "where"}], and "name" where the
conversation was given one in the shell. It goes by file names and times
(the file's mtime is `at`, epoch ms), and reads only the head and the end of
the newest files for a title (the name it has in Claude Code, else Claude
Code's few words on it, the last given of either, else your first message)
and the folder it was had in (its `cwd`, else the project's name read back
as a path). Left out:
Syncthing's conflict copies (*.sync-conflict-*) and anything else not named
by a session id, transcripts of a subagent (a folder of the session's, or
a file whose records are a sidechain), one with no message of yours in
its head (a slash command does not count), a session given with --not, and scratch projects under /tmp
(-tmp-*) unless they are --keep or in it (the home directory, as a
project name: a home under /tmp is not scratch). --only lists those
projects alone, wherever they are; --except leaves those out. A session
given with --time (one the panel has put away) is no conversation of the
list, nor counted in it: it comes after them as {"session", "at", "kept":
true}, for when its file last changed, with its "name" if it has a name file
("" for a name taken back).

`read` prints one JSON object, the conversation in the shell's own shape
for a tab's log: {"session", "dir", "first", "log": [{role, body, tag,
outcome, at, why}], "whole"}, the last 300 rows (as the shell keeps),
`first` the number of the first of them among those read. A transcript can
be hundreds of MB: it is read from its end, a MB and then more, until there
are rows enough (or, with --since, until one no newer than that, epoch ms),
and never more than its last 64 MB; `whole` is whether that was all of it.
With --last, when the last message known was said, there is "beside" too:
the messages within ten minutes of it that are among the rows read and not
among those handed over, or null where the file was not read as far back as
that (it is read on for them, to the same 64 MB, only where there are more
new rows than are handed over).
A row's words are cut at 100000 characters. FILE must be a transcript under
PROJECTS.
Python's standard library only.
"""

import datetime as dt
import json
import os
import re
import sys

SESSION = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.jsonl$")
# how much of a file is read for its title and folder, and how much of its
# end for a title given late (/rename)
HEAD = 128 * 1024
END = 128 * 1024
# the rows a conversation is read back with (Channel.dump keeps as many)
ROWS = 300
# how much of a transcript's end is read for them: each only when the one
# before it had too few
TAILS = (1 << 20, 4 << 20, 16 << 20, 64 << 20)
# a message's time here and on the tab is the same within this, ms
# (Channel.sameRow)
NEAR = 600000
# the most of one row's words that is handed over
WORDS = 100000
# what the CLI puts in a message of yours that you did not write
NOT_SAID = ("<local-command-", "<task-notification", "<system-reminder>", "<command-message>", "<bash-stdout>", "<bash-stderr>", "Caveat:")


def project_name(path):
    """The project folder the CLI keeps a directory's sessions in."""
    return re.sub(r"[^A-Za-z0-9]", "-", path)


def said(content):
    """What you wrote in a user record, "" for none: a slash command as you
    typed it, the text of its text blocks, nothing the CLI added."""
    if isinstance(content, str):
        parts = [content]
    elif isinstance(content, list):
        parts = [b.get("text", "") for b in content if isinstance(b, dict) and b.get("type") == "text"]
    else:
        return ""
    out = []
    for p in parts:
        p = str(p or "").strip()
        if not p:
            continue
        if p.startswith("<command-name>"):
            name = re.search(r"<command-name>(.*?)</command-name>", p, re.S)
            args = re.search(r"<command-args>(.*?)</command-args>", p, re.S)
            p = ((name.group(1).strip() if name else "") + " " + (args.group(1).strip() if args else "")).strip()
        elif p.startswith(NOT_SAID) or p.startswith("[Request interrupted"):
            continue
        if p:
            out.append(p)
    return "\n\n".join(out)


def yours(o):
    """The words of a message you wrote, from a record, or ""."""
    if o.get("type") != "user" or o.get("isSidechain") or o.get("isMeta") or o.get("isCompactSummary") or o.get("isVisibleInTranscriptOnly"):
        return ""
    m = o.get("message")
    return said(m.get("content")) if isinstance(m, dict) else ""


def head(path):
    """What the head of a transcript says (its end too, for the title): its
    title, cwd, where it was had, and whether it is a sidechain; None for one
    to leave out."""
    try:
        with open(path, "rb") as f:
            data = f.read(HEAD)
            f.seek(max(len(data), f.seek(0, os.SEEK_END) - END))
            end = f.read(END)
    except OSError:
        return None
    lines = data.split(b"\n")
    if len(data) == HEAD:
        lines = lines[:-1]
    custom = ai = first = cwd = where = ""
    side = None
    for line in lines:
        try:
            o = json.loads(line)
        except ValueError:
            continue
        if not isinstance(o, dict):
            continue
        # (a subagent's transcript: its first message is a sidechain's)
        if side is None and "isSidechain" in o:
            side = o["isSidechain"] is True
            if side:
                return None
        t = o.get("type")
        if t == "custom-title" and o.get("customTitle"):
            custom = str(o["customTitle"])
        elif t == "ai-title" and o.get("aiTitle"):
            ai = str(o["aiTitle"])
        if not cwd and isinstance(o.get("cwd"), str):
            cwd = o["cwd"]
        if not where and isinstance(o.get("entrypoint"), str):
            where = o["entrypoint"]
        # (a slash command alone, /config say, is no conversation: the
        # first message that is not one)
        if not first:
            words = yours(o)
            if words and not re.match(r"^/[\w:-]+(\s|$)", words):
                first = words
    if not first:
        return None
    # (its first line may be the rest of one: that does not parse)
    for line in end.split(b"\n"):
        if b'-title"' not in line:
            continue
        try:
            o = json.loads(line)
        except ValueError:
            continue
        if not isinstance(o, dict):
            continue
        if o.get("type") == "custom-title" and o.get("customTitle"):
            custom = str(o["customTitle"])
        elif o.get("type") == "ai-title" and o.get("aiTitle"):
            ai = str(o["aiTitle"])
    title = custom or ai or first.split("\n")[0]
    return {"title": title.strip()[:120], "cwd": cwd, "where": where}


def given(path):
    """The name a conversation was given in the shell, from the file beside
    its transcript: "" for one taken back, None for none."""
    try:
        with open(path[: -len("jsonl")] + "name.json", "rb") as f:
            name = json.loads(f.read(4096)).get("name")
    except (OSError, ValueError, AttributeError):
        return None
    return name.strip()[:120] if isinstance(name, str) else None


def folder(project, cwd):
    """Where the conversation was had: its cwd when that is the project's
    own folder (the CLI resumes a session only there), else the project's
    name read back (each dash a slash: a guess, as a dash in a name is lost)."""
    if cwd and project_name(cwd) == project:
        return cwd
    guess = "/" + project[1:].replace("-", "/") if project.startswith("-") else ""
    if guess and os.path.isdir(guess) and project_name(os.path.realpath(guess)) == project:
        return guess
    return cwd or guess


def listing(projects, cap, only, leave, keep, skip, timed):
    files = []
    times = {}
    names = {}
    try:
        dirs = list(os.scandir(projects))
    except OSError:
        return []
    for d in dirs:
        if not d.is_dir(follow_symlinks=False):
            continue
        if only and d.name not in only:
            continue
        if d.name in leave:
            continue
        if not only and d.name.startswith("-tmp-") and not (keep and (d.name == keep or d.name.startswith(keep + "-"))):
            continue
        try:
            entries = list(os.scandir(d.path))
        except OSError:
            continue
        for e in entries:
            if ".sync-conflict-" in e.name or not SESSION.match(e.name) or e.name[:-6] in skip:
                continue
            try:
                if not e.is_file(follow_symlinks=False):
                    continue
                mtime = e.stat(follow_symlinks=False).st_mtime_ns
                if e.name[:-6] in timed:
                    times[e.name[:-6]] = max(mtime, times.get(e.name[:-6], 0))
                    name = given(e.path)
                    if name is not None:
                        names[e.name[:-6]] = {"name": name}
                else:
                    files.append((mtime, d.name, e.path, e.name[:-6]))
            except OSError:
                continue
    files.sort(reverse=True)
    out = []
    # (a head read for each one left out too, but not without end)
    for mtime, project, path, session in files[: cap * 3 + 20]:
        if len(out) >= cap:
            break
        h = head(path)
        if h is None:
            continue
        o = {"session": session, "title": h["title"], "at": mtime // 1000000, "dir": folder(project, h["cwd"]), "file": path, "where": h["where"]}
        name = given(path)
        if name:
            o["name"] = name
        out.append(o)
    return out + [{"session": s, "at": t // 1000000, "kept": True, **names.get(s, {})} for s, t in times.items()]


def summary(tool, i):
    """What a tool is used on, in a line (Assistant.summary, as the shell
    writes a tool's row)."""
    i = i if isinstance(i, dict) else {}
    for k in ("command", "plan", "file_path", "notebook_path", "pattern", "url", "query", "description", "prompt", "skill"):
        if i.get(k) is not None:
            return str(i[k])
    return "" if not i else json.dumps(i, separators=(",", ":"))


def purpose(tool, i):
    d = i.get("description") if isinstance(i, dict) else None
    return "" if d is None or str(d) == summary(tool, i) else str(d).strip()


def stamp(o):
    try:
        return int(dt.datetime.fromisoformat(str(o.get("timestamp", "")).replace("Z", "+00:00")).timestamp() * 1000)
    except ValueError:
        return 0


def tail_of(path, most):
    """The whole lines in the last `most` bytes of a file, and whether that
    is all of it."""
    with open(path, "rb") as f:
        size = f.seek(0, os.SEEK_END)
        start = max(0, size - most)
        f.seek(start)
        data = f.read(most)
    lines = data.split(b"\n")
    # (the first is the rest of a line that began before)
    return (lines[1:] if start > 0 else lines), start == 0


def reaches(rows, at):
    return any(0 < r["at"] <= at for r in rows)


def read_back(path, since=0, last=0):
    """The rows of a transcript's end, as many as are wanted, with the
    folder it was had in and whether the whole of it was read."""
    project = os.path.basename(os.path.dirname(path))
    for most in TAILS:
        lines, whole = tail_of(path, most)
        rows, cwd = rows_of(lines, project)
        if whole:
            break
        if len(rows) > ROWS:
            # (`last` is before all that is handed over: on to it)
            if not last or rows[-ROWS]["at"] <= last or reaches(rows, last - NEAR):
                break
        elif since and reaches(rows, since):
            break
    return rows, cwd, whole


def rows_of(lines, project):
    rows = []
    tools = {}
    cwd = ""
    for line in lines:
        # (most lines are none of these: not parsed)
        if b'"type":"user"' not in line and b'"type":"assistant"' not in line and b'"compact_boundary"' not in line:
            continue
        try:
            o = json.loads(line)
        except ValueError:
            continue
        if not isinstance(o, dict) or o.get("isSidechain"):
            continue
        # (the project's own folder, not one it went to later: the end of
        # the file alone may not have where it began)
        if isinstance(o.get("cwd"), str) and (not cwd or project_name(cwd) != project):
            cwd = o["cwd"]
        t = o.get("type")
        at = stamp(o)
        m = o.get("message") if isinstance(o.get("message"), dict) else {}
        if t == "system" and o.get("subtype") == "compact_boundary":
            rows.append({"role": "note", "body": "the conversation was compacted here: Claude went on from a summary of what came before", "at": at})
        elif t == "user":
            for b in m.get("content") if isinstance(m.get("content"), list) else []:
                if isinstance(b, dict) and b.get("type") == "tool_result" and b.get("tool_use_id") in tools:
                    rows[tools.pop(b["tool_use_id"])]["outcome"] = "err" if b.get("is_error") else "ok"
            words = yours(o)
            if words:
                rows.append({"role": "you", "body": words, "at": at})
        elif t == "assistant":
            if o.get("isApiErrorMessage"):
                words = said(m.get("content"))
                if words:
                    rows.append({"role": "note", "body": words, "at": at})
                continue
            for b in m.get("content") if isinstance(m.get("content"), list) else []:
                if not isinstance(b, dict):
                    continue
                if b.get("type") == "text" and str(b.get("text", "")).strip():
                    rows.append({"role": "claude", "body": str(b["text"]), "at": at})
                elif b.get("type") == "tool_use":
                    name = str(b.get("name", ""))
                    tools[b.get("id")] = len(rows)
                    rows.append({"role": "tool", "body": summary(name, b.get("input")), "tag": name, "outcome": "run", "at": at, "why": purpose(name, b.get("input"))})
    for r in rows:
        r.setdefault("tag", "")
        r.setdefault("why", "")
        if len(r["body"]) > WORDS:
            r["body"] = r["body"][:WORDS] + "\n\n(cut here: it goes on in Claude Code's own record)"
        # (no result: the turn was cut short, as a tool the shell saw
        # go unfinished)
        r["outcome"] = "err" if r.get("outcome") == "run" else r.get("outcome", "")
    return rows, cwd


def main(argv):
    if len(argv) < 3 or argv[1] not in ("list", "read"):
        print(__doc__, file=sys.stderr)
        return 2
    projects = os.path.realpath(argv[2])
    if argv[1] == "read":
        more = dict(zip(argv[4::2], argv[5::2]))
        if len(argv) % 2 or not set(more) <= {"--since", "--last"} or not all(v.isdecimal() for v in more.values()):
            return 2
        since, last = int(more.get("--since", 0)), int(more.get("--last", 0))
        path = os.path.realpath(argv[3])
        project = os.path.dirname(path)
        if os.path.dirname(project) != projects or not SESSION.match(os.path.basename(path)):
            print("not a transcript under " + projects, file=sys.stderr)
            return 1
        try:
            rows, cwd, whole = read_back(path, since, last)
        except OSError as e:
            print(str(e), file=sys.stderr)
            return 1
        first = max(0, len(rows) - ROWS)
        out = {"session": os.path.basename(path)[:-6], "dir": folder(os.path.basename(project), cwd), "first": first, "log": rows[first:], "whole": whole}
        if last:
            out["beside"] = [r for r in rows[:first] if r["role"] in ("you", "claude") and abs(r["at"] - last) < NEAR] if whole or reaches(rows, last - NEAR) else None
        json.dump(out, sys.stdout)
        print()
        return 0
    cap, only, leave, keep, skip, timed = 40, set(), set(), "", set(), set()
    args = argv[3:]
    while args:
        flag = args.pop(0)
        if not args:
            return 2
        value = args.pop(0)
        if flag == "--cap":
            cap = max(0, int(value))
        elif flag == "--only":
            only.add(value)
        elif flag == "--except":
            leave.add(value)
        elif flag == "--keep":
            keep = value
        elif flag == "--not":
            skip.add(value)
        elif flag == "--time":
            timed.add(value)
        else:
            return 2
    json.dump(listing(projects, cap, only, leave, keep, skip, timed) if cap > 0 else [], sys.stdout)
    print()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
