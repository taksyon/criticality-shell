# tools/rig/checks/check_assistant_archive.py
"""The assistant's conversations put away, in a file of their own
(assistant-archive.json beside assistant.json, services/Assistant.qml
archiveStore): written when one is put away, taken back, forgotten or
named, and never by the save at a turn's events, which then stays as
cheap with many put away as with none (the time it takes is said).

Checked too: a state file from before keeps them in assistant.json, and
they move over once; an archive file that can't be read is never written
over (putting one away is refused, the old place's are kept); one
mended, or changed by another program, is taken as it is; one that
reads but can't be written loses nothing put away meanwhile.
"""

import contextlib
import json
import os

# (no naming turn: a title stays the first message, at once)
RIG = {"group": "assistant-archive", "config": {"assistant": {"nameModel": ""}}, "timeout": 180}

ARCHIVE = "assistant-archive.json"
STATE = "assistant.json"
TITLES = "Assistant.%s.archive.map(a => a.title)"
# spaces after assistant.json, for its read to end after the archive file's
SLOW = 96 * 1024 * 1024


def row(role, body):
    return {"role": role, "body": body, "tag": "", "outcome": "", "at": 1766570000000}


def put_away(title, at):
    return {"title": title, "at": at, "session": "s-" + str(at), "dir": "", "log": [row("you", title)], "named": True, "tab": "chat"}


def text(rig, name):
    with open(rig.state_path(name)) as f:
        return f.read()


def said(rig, words):
    """A conversation on the chat tab: a message of yours and a reply."""
    rig.probe("Assistant.chat.add('you', %s)" % json.dumps(words))
    rig.probe("Assistant.chat.add('claude', 'a reply')")


def no_archive_key(state):
    return all("archive" not in v for v in state.values() if isinstance(v, dict))


@contextlib.contextmanager
def scene(rig):
    """Nothing on the chat tab and nothing put away, before and after;
    no error line in between."""
    def clean():
        rig.wait_probe("Assistant.loaded", True, 20)
        rig.wait_probe("Assistant.archiveStore.ready", True, 10)
        rig.probe("(Assistant.chat.clear(), Assistant.code.clear(), Assistant.save(), true)")
        if rig.probe("Assistant.archiveStore.broken") == "":
            rig.probe("(Assistant.chat.archive = [], Assistant.code.archive = [], Assistant.saveArchive(), true)")
            rig.wait_probe("Assistant.archiveStore.pending", False, 5)

    clean()
    mark = rig.mark()
    try:
        yield
        errors = rig.log_errors(since=mark)
        assert not errors, errors
    finally:
        if not rig.shell_pid():
            rig.start_shell(sync=False)
        clean()


def restart(rig, state=None, archive=None):
    """The shell stopped, the two files written (None: left; False:
    removed), and started again."""
    rig.stop_shell("TERM")
    for name, data in ((STATE, state), (ARCHIVE, archive)):
        if data is False:
            if os.path.exists(rig.state_path(name)):
                os.remove(rig.state_path(name))
        elif data is not None:
            rig.write_state(name, data)
    rig.start_shell(sync=False)
    rig.wait_probe("Assistant.loaded", True, 20)
    rig.wait_probe("Assistant.archiveStore.ready", True, 10)


def check_put_away_goes_to_its_own_file(rig):
    """NEW puts the conversation in assistant-archive.json; assistant.json
    holds none put away; a save (as at each of a turn's events) leaves the
    archive file alone; forget takes it out; a file gone while the shell
    runs has them kept in assistant.json again."""
    with scene(rig):
        said(rig, "why is the fan loud")
        rig.probe("Assistant.chat.reset()")
        assert rig.probe("Assistant.chat.log.count") == 0
        rig.wait_for(lambda: [a["title"] for a in (rig.read_state(ARCHIVE) or {}).get("chat", [])] == ["why is the fan loud"], 5, what="the archive file")
        assert rig.probe("Assistant.archiveHome") is True
        rig.probe("Assistant.save()")
        assert no_archive_key(rig.read_state(STATE)), rig.read_state(STATE)
        # a turn's saves: the archive file is not written
        before = (text(rig, ARCHIVE), os.stat(rig.state_path(ARCHIVE)).st_mtime_ns)
        said(rig, "another one")
        rig.probe("(Assistant.save(), Assistant.save(), Assistant.save())")
        rig.settle(0.3)
        assert (text(rig, ARCHIVE), os.stat(rig.state_path(ARCHIVE)).st_mtime_ns) == before
        # taken back: the one on the plate goes in its place
        rig.probe("Assistant.chat.resume(0)")
        rig.wait_for(lambda: [a["title"] for a in rig.read_state(ARCHIVE).get("chat", [])] == ["another one"], 5, what="resume written")
        assert rig.probe("Assistant.chat.log.get(0).body") == "why is the fan loud"
        rig.probe("Assistant.chat.forget(0)")
        rig.wait_for(lambda: rig.read_state(ARCHIVE) == {}, 5, what="forget written")
        # gone while the shell runs: kept in the old place again
        rig.probe("Assistant.chat.reset()")
        rig.wait_for(lambda: len(rig.read_state(ARCHIVE, {}).get("chat", [])) == 1, 5, what="put away again")
        os.remove(rig.state_path(ARCHIVE))
        rig.wait_probe("Assistant.archiveHome", False, 5)
        rig.probe("Assistant.save()")
        # (this file is written while the shell goes on)
        rig.wait_for(lambda: [a["title"] for a in rig.read_state(STATE)["chat"]["archive"]] == ["why is the fan loud"], 5, what="the old place written")


def check_old_place_moves_over_once(rig):
    """A state file from before, with the conversations put away in it and
    no archive file: they are shown, written to the archive file at once,
    and gone from assistant.json at its next save; after a restart they
    are still there."""
    with scene(rig):
        prefs = {"model": "", "effort": "", "mode": "manual", "ultracode": False}
        old = {
            "tabs": ["chat", "code"], "tab": "chat",
            "chat": {"session": "", "dir": "", "first": 0, "log": [], "prefs": prefs, "archive": [put_away("old chat", 1766500000001)]},
            "code": {"session": "", "dir": "", "first": 0, "log": [], "prefs": prefs,
                     "archive": [put_away("old code", 1766500000002), put_away("older code", 1766500000003)]},
        }
        restart(rig, state=old, archive=False)
        assert rig.probe(TITLES % "chat") == ["old chat"]
        assert rig.probe(TITLES % "code") == ["old code", "older code"]
        rig.wait_for(lambda: rig.read_state(ARCHIVE) is not None, 5, what="the archive file written")
        got = rig.read_state(ARCHIVE)
        assert [a["title"] for a in got["chat"]] == ["old chat"] and [a["title"] for a in got["code"]] == ["old code", "older code"], got
        rig.probe("Assistant.save()")
        assert no_archive_key(rig.read_state(STATE)), rig.read_state(STATE)
        restart(rig)
        assert rig.probe(TITLES % "chat") == ["old chat"]
        assert rig.probe(TITLES % "code") == ["old code", "older code"]


def check_slow_conversations_wipe_nothing_put_away(rig):
    """assistant.json read after the archive file was (a busy machine; here
    it is made long): the archive file's are kept, not emptied by the old
    place that has none, and NEW adds to them; and the old place's still
    move over at once when there is no archive file."""
    with scene(rig):
        prefs = {"model": "", "effort": "", "mode": "manual", "ultracode": False}

        def slow(archive):
            chat = {"session": "", "dir": "", "first": 0, "log": [], "prefs": prefs}
            if archive:
                chat["archive"] = archive
            return json.dumps({"tabs": ["chat", "code"], "tab": "chat", "chat": chat}) + " " * SLOW

        restart(rig, state=slow([]), archive={"chat": [put_away("kept", 1766500000011), put_away("kept too", 1766500000012)]})
        assert rig.probe(TITLES % "chat") == ["kept", "kept too"]
        said(rig, "one more")
        rig.probe("Assistant.chat.reset()")
        rig.wait_for(lambda: sorted(a["title"] for a in rig.read_state(ARCHIVE)["chat"]) == ["kept", "kept too", "one more"], 5, what="NEW added to the archive file")
        restart(rig, state=slow([put_away("old chat", 1766500000013)]), archive=False)
        assert rig.probe(TITLES % "chat") == ["old chat"]
        rig.wait_for(lambda: rig.read_state(ARCHIVE) is not None, 5, what="the archive file written")
        assert [a["title"] for a in rig.read_state(ARCHIVE)["chat"]] == ["old chat"]


def check_garbled_archive_file_is_never_written_over(rig):
    """An archive file that can't be read is left as it is: the old
    place's are shown and kept in assistant.json, putting one away (NEW,
    closing a tab) is refused and leaves the conversation where it is;
    mended, it is taken as it is, and NEW works again."""
    with scene(rig):
        prefs = {"model": "", "effort": "", "mode": "manual", "ultracode": False}
        state = {
            "tabs": ["chat", "code"], "tab": "chat",
            "chat": {"session": "", "dir": "", "first": 0, "log": [row("you", "still here"), row("claude", "a reply")], "prefs": prefs,
                     "archive": [put_away("from the old place", 1766500000004)]},
        }
        garbled = '{"chat": [{"title": "mend me"'
        restart(rig, state=state, archive=garbled)
        assert rig.probe("Assistant.archiveStore.broken") != ""
        assert rig.probe(TITLES % "chat") == ["from the old place"]
        assert rig.probe("Assistant.archiveHome") is False
        rig.probe("Assistant.chat.reset()")
        assert rig.probe("Assistant.chat.log.count") == 2, "refused: the conversation stays"
        assert rig.probe(TITLES % "chat") == ["from the old place"]
        key = rig.probe("Assistant.openTab()")
        try:
            rig.probe("Assistant.channel(%s).add('you', 'on a tab')" % json.dumps(key))
            assert "can't be read" in rig.probe("Assistant.closeTab(%s)" % json.dumps(key))
            assert rig.probe("Assistant.channel(%s).opened" % json.dumps(key)) is True
        finally:
            rig.probe("Assistant.channel(%s).clear()" % json.dumps(key))
            assert rig.probe("Assistant.closeTab(%s)" % json.dumps(key)) == "closed"
        rig.probe("Assistant.save()")
        assert text(rig, ARCHIVE) == garbled
        assert [a["title"] for a in rig.read_state(STATE)["chat"]["archive"]] == ["from the old place"]
        # mended: taken, and the old place goes at the next save
        rig.write_state(ARCHIVE, {"chat": [put_away("mended", 1766500000005)]})
        rig.wait_probe(TITLES % "chat", ["mended"], 5)
        rig.wait_probe("Assistant.archiveHome", True, 5)
        rig.probe("Assistant.chat.reset()")
        assert rig.probe("Assistant.chat.log.count") == 0
        rig.wait_for(lambda: [a["title"] for a in rig.read_state(ARCHIVE)["chat"]] == ["still here", "mended"], 5, what="put away on the mended file")
        # (kept in the old place too until the archive file was written)
        rig.wait_for(lambda: no_archive_key(rig.read_state(STATE, {})) or None, 5, what="assistant.json without them")


def check_archive_write_that_fails_loses_nothing(rig):
    """The archive file reads but can't be written (it points into a
    folder that can't be written to): a conversation put away meanwhile
    is kept in assistant.json too, and taken from there at a restart over
    the file's older version; once the file can be written it lands
    there, and assistant.json lets go of it."""
    with scene(rig):
        rig.write_state(ARCHIVE, {"chat": [put_away("written before", 1766500000007)]})
        rig.wait_probe(TITLES % "chat", ["written before"], 5)
        rig.wait_probe("Assistant.archiveHome", True, 5)
        shut = os.path.join(rig.dir, "shut")
        os.makedirs(shut, exist_ok=True)
        real = os.path.join(shut, ARCHIVE)
        try:
            # (QSaveFile writes beside the file a link points to)
            os.replace(rig.state_path(ARCHIVE), real)
            os.symlink(real, rig.state_path(ARCHIVE))
            os.chmod(shut, 0o555)
            said(rig, "put away while it fails")
            rig.probe("Assistant.chat.reset()")
            assert rig.probe("Assistant.chat.log.count") == 0
            rig.settle(0.5)
            assert rig.probe("Assistant.archiveStore.pending") is True, "the write did not fail"
            assert rig.probe("Assistant.archiveHome") is False
            assert [a["title"] for a in rig.read_state(ARCHIVE)["chat"]] == ["written before"]
            state = rig.read_state(STATE)
            assert [a["title"] for a in state["chat"]["archive"]] == ["put away while it fails", "written before"], state
            restart(rig)
            assert rig.probe(TITLES % "chat") == ["put away while it fails", "written before"]
            # written once it can be
            os.chmod(shut, 0o755)
            rig.probe("Assistant.archiveStore.flush()")
            rig.wait_probe("Assistant.archiveStore.pending", False, 5)
            assert [a["title"] for a in rig.read_state(ARCHIVE)["chat"]] == ["put away while it fails", "written before"]
            rig.wait_for(lambda: (lambda st: no_archive_key(st) and "archiveWaiting" not in st or None)(rig.read_state(STATE, {})), 5, what="assistant.json letting go of them")
        finally:
            os.chmod(shut, 0o755)
            if os.path.islink(rig.state_path(ARCHIVE)):
                os.remove(rig.state_path(ARCHIVE))
                if os.path.exists(real):
                    os.replace(real, rig.state_path(ARCHIVE))


def check_outside_change_is_taken(rig):
    """Another program writes the archive file: the history follows, and
    the next one put away is put on that version."""
    with scene(rig):
        rig.write_state(ARCHIVE, {"code": [put_away("from outside", 1766500000006)]})
        rig.wait_probe(TITLES % "code", ["from outside"], 5)
        rig.probe("Assistant.code.add('you', 'from here')")
        rig.probe("Assistant.code.reset()")
        rig.wait_for(lambda: [a["title"] for a in rig.read_state(ARCHIVE).get("code", [])] == ["from here", "from outside"], 5, what="put away on the outside version")


FILL = r"""(function() {
    const arch = [];
    for (let a = 0; a < 200; a++) {
        const log = [];
        for (let i = 0; i < 100; i++)
            log.push({role: i % 2 ? "claude" : "you", body: "row " + i + " of conversation " + a + ": " + "lorem ipsum dolor sit amet ".repeat(12), tag: "", outcome: "", at: 1766500000000 + i, why: ""});
        arch.push({title: "conversation " + a, at: 1766500000000 + a, session: "s-" + a, dir: "", log: log, named: true, tab: "code"});
    }
    Assistant.code.archive = arch;
    Assistant.saveArchive();
    return arch.length;
})()"""

TIME = r"""(function() {
    const t0 = Date.now();
    for (let i = 0; i < 20; i++)
        Assistant.save();
    return (Date.now() - t0) / 20;
})()"""


def check_save_does_not_write_what_is_put_away(rig):
    """With 200 conversations of 100 rows put away (about 8 MB of JSON),
    a save writes only the tabs: assistant.json stays small. Says how long
    a save took."""
    with scene(rig):
        said(rig, "a turn")
        assert rig.probe(FILL) == 200
        rig.wait_probe("Assistant.archiveStore.pending", False, 10)
        ms = min(rig.probe(TIME) for _ in range(3))
        size = os.path.getsize(rig.state_path(STATE))
        assert size < 50000, size
        return "save() with 200 put away of 100 rows: %.2f ms, assistant.json %d bytes, %s %d bytes" % (ms, size, ARCHIVE, os.path.getsize(rig.state_path(ARCHIVE)))
