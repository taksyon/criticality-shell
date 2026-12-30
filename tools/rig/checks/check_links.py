# tools/rig/checks/check_links.py
"""Web links (services/Links.qml): with links.open "browser" one goes to
xdg-open, with "window" to a Firefox with a profile of the shell's own, as
one argument of its own both times, and Ctrl or `links other` turns that
round. What is no http or https address with a host goes nowhere. The
profile is yours alone to read and has the shell's settings in it, and with
no Firefox the default browser gets the link and a toast says so once.
Hyprland is told how large the window is, and brings one that is open to
the workspace in front of you. A link clicked in the editor's own process
reaches the core. The Firefox here is the rig's stand-in, which only writes
down what it was given."""

import json
import os
import re
import signal
import stat
import subprocess
import sys
import time

from rig import REPO, on_rig, static, tool

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_assistant_links as replies  # noqa: E402

RIG = {"group": "links", "config": {"assistant": {"directory": "~/proj"}}}

URL = "https://example.com/guide?a=1&b=2#here"
# what is written -> what a browser is given
CLEANED = [
    (URL, URL),
    ("HTTP://Example.COM/A", "http://example.com/A"),
    ("  https://example.com  ", "https://example.com"),
    ("https://example.com/a b", "https://example.com/a%20b"),
    ("https://example.com/\u00fc", "https://example.com/%C3%BC"),
    ("https://example.com/%2F?q=100%25", "https://example.com/%2F?q=100%25"),
    # Firefox has read a bar as the start of another page
    ("https://example.com/?a|file:///etc/passwd", "https://example.com/?a%7Cfile:///etc/passwd"),
    # nothing a shell would act on
    ("https://example.com/$(reboot)';`x`\"", "https://example.com/$(reboot)%27;%60x%60%22"),
    ("https://example.com/a\n--headless", None),
]
REFUSED = ["", "example.com", "file:///etc/passwd", "javascript:alert(1)", "about:config", "data:text/html,x", "mailto:a@b.example",
           "-P", "--new-instance", "--profile=/x https://example.com", "http:", "http://", "https:///path", "http:example.com",
           "chrome://browser/content", "https://example.com/" + "a" * 40000]


def _calls(rig, n=0):
    """(command, arguments) of what a browser was asked since the nth call."""
    return [(c["cmd"], c["args"]) for c in rig.stub_calls()[n:] if c["cmd"] in ("firefox", "xdg-open")]


def _profile(rig):
    return os.path.join(rig.state_dir, "links", "firefox")


def _firefox(rig, *urls):
    return [("firefox", ["--profile", _profile(rig), "--name", "criticality-links", u]) for u in urls]


def _set(rig, how, **more):
    rig.write_config({"links": dict({"open": how}, **more)})
    rig.wait_probe("Config.links.open", how, 10)


def _goes(rig, n, want, what):
    rig.wait_for(lambda: _calls(rig, n) == want or None, 10, what="%s: %r, not %r" % (what, want, _calls(rig, n)))


def check_links_what_a_browser_is_given(rig):
    """Every address comes out plain, and what is none is refused and
    starts nothing."""
    mark = rig.mark()
    n = len(rig.stub_calls())
    for text, want in CLEANED:
        got = rig.probe("root.make('import QtQml\\nimport Criticality\\nQtObject { function clean(u) { return WebLink.clean(u); } }').clean(%s)" % json.dumps(text))
        if want is None:
            assert not re.search(r"\s", got), "a break in the address: %r" % got
        else:
            assert got == want, (text, got, want)
    for how in ("browser", "window"):
        _set(rig, how)
        for text in REFUSED:
            for other in ("false", "true"):
                assert rig.probe("Links.open(%s, %s)" % (json.dumps(text), other)) == "refused", text[:80]
    assert rig.ipc("links", "open", "file:///etc/passwd") == "refused"
    rig.settle(0.5)
    assert _calls(rig, n) == [], _calls(rig, n)
    assert not os.path.exists(_profile(rig)), "a profile was made with no link to open"
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    _set(rig, "browser")


def check_links_both_settings_and_the_other_way(rig):
    mark = rig.mark()
    try:
        _set(rig, "browser")
        n = len(rig.stub_calls())
        assert rig.ipc("links", "open", URL) == "browser"
        _goes(rig, n, [("xdg-open", [URL])], "links.open browser")
        n = len(rig.stub_calls())
        assert rig.ipc("links", "other", URL) == "window"
        _goes(rig, n, _firefox(rig, URL), "the other way from the browser")
        # the profile: yours alone, with the shell's settings in it
        top = _profile(rig)
        for path, mode in ((top, 0o700), (os.path.dirname(top), 0o700), (os.path.join(top, "user.js"), 0o600),
                           (os.path.join(top, "chrome", "userChrome.css"), 0o600), (os.path.join(top, "chrome", "colours.css"), 0o600)):
            assert stat.S_IMODE(os.stat(path).st_mode) == mode, (path, oct(os.stat(path).st_mode))
        # (and after user.js's own a line on the scheme)
        for name, at in (("user.js", "user.js"), ("userChrome.css", "chrome/userChrome.css"), ("userContent.css", "chrome/userContent.css")):
            with open(os.path.join(REPO, "assets", "links", name)) as a, open(os.path.join(top, at)) as b:
                own, there = a.read(), b.read()
                assert there.startswith(own) and (there == own or name == "user.js"), name
        # settings of an older shell there: written anew, and the rest left
        with open(os.path.join(top, "user.js"), "w") as f:
            f.write("// old\n")
        with open(os.path.join(top, "cookies.sqlite"), "w") as f:
            f.write("mine")
        os.chmod(top, 0o755)
        _set(rig, "window")
        n = len(rig.stub_calls())
        assert rig.ipc("links", "open", URL) == "window"
        _goes(rig, n, _firefox(rig, URL), "links.open window")
        with open(os.path.join(top, "user.js")) as f:
            assert "criticality.linkWindow" in f.read(), "an old user.js was left"
        assert os.path.exists(os.path.join(top, "cookies.sqlite")) and stat.S_IMODE(os.stat(top).st_mode) == 0o700
        n = len(rig.stub_calls())
        assert rig.ipc("links", "other", URL) == "browser"
        _goes(rig, n, [("xdg-open", [URL])], "the other way from the window")
        # several at once: none lost, in their order
        n = len(rig.stub_calls())
        many = ["https://example.com/%d" % i for i in range(5)]
        rig.probe("(%s.forEach(u => Links.open(u)), 1)" % json.dumps(many))
        rig.wait_for(lambda: sorted(_calls(rig, n)) == _firefox(rig, *many) or None, 10, what="five links: %r" % _calls(rig, n))
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _set(rig, "browser")


def check_links_window_in_the_schemes_colours(rig):
    """The window's profile is told the scheme on, each colour the frame is
    drawn in, and whether it is a light one; another scheme by the next link."""
    top = _profile(rig)
    try:
        _set(rig, "window")
        for scheme, light in (("dark", False), ("light", True)):
            rig.write_config({"appearance": {"scheme": scheme}})
            rig.wait_probe("Colours.isLight", light, 10)
            n = len(rig.stub_calls())
            rig.ipc("links", "open", URL)
            _goes(rig, n, _firefox(rig, URL), scheme)
            with open(os.path.join(top, "chrome", "colours.css")) as f:
                told = f.read()
            with open(os.path.join(REPO, "assets", "links", "userChrome.css")) as f:
                used = set(re.findall(r"var\(--crit-([\w-]+)\)", f.read()))
            has = dict(re.findall(r"--crit-([\w-]+): (#[0-9a-f]{6});", told))
            assert used and used <= set(has), "a colour that is not told: %r" % (used - set(has))
            for name, role in (("frame", "crust"), ("bar", "base"), ("text", "text"), ("coolant", "coolant")):
                assert rig.probe("Qt.colorEqual(Colours.%s, '%s')" % (role, has[name])), (scheme, name, has[name])
            assert "color-scheme: %s " % scheme in told, told
            with open(os.path.join(top, "user.js")) as f:
                assert f.read().rstrip().endswith('user_pref("layout.css.prefers-color-scheme.content-override", %d);' % light), scheme
    finally:
        rig.write_config({"appearance": {"scheme": "dark"}})
        _set(rig, "browser")


def check_links_forget_what_an_ended_firefox_left(rig):
    """A Firefox ended with its window open (a logout) owes its clearing:
    the cookies are gone before the next link goes to it, but not from
    under one that runs, nor where nothing is owed."""
    top = _profile(rig)
    cookies = os.path.join(top, "cookies.sqlite")
    site = os.path.join(top, "storage", "default", "https+++example.com")
    addon = os.path.join(top, "storage", "default", "moz-extension+++1")
    owed = 'user_pref("privacy.sanitize.pending", "[{\\"id\\":\\"shutdown\\",\\"itemsToClear\\":[\\"cookiesAndStorage\\"]}]");\n'
    # (its lock, "address:+pid", is a link to nothing)
    lock = os.path.join(top, "lock")
    running = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(300)", "--profile", top])
    other = subprocess.Popen(["sleep", "300"])
    # One that restarted itself has no arguments, but holds its lock file.
    # (Started by the shell, whose user namespace in the rig is its own: it
    # can look at the open files of nothing outside.)
    os.makedirs(top, exist_ok=True)
    told = os.path.join(top, "again")
    rig.probe("(Quickshell.execDetached(['sh', '-c', 'echo $$ >\"$1.new\"; mv \"$1.new\" \"$1\"; exec sleep 300 >\"$2\"', 'sh', %s, %s]), true)" % (json.dumps(told), json.dumps(os.path.join(top, ".parentlock"))))
    rig.wait_for(lambda: os.path.exists(os.path.join(top, ".parentlock")), 5, what="the one that restarted itself")
    with open(told) as f:
        again = int(f.read())
    try:
        _set(rig, "window")
        for what, prefs, pid, kept in (("one that runs", owed, running.pid, True), ("one that restarted itself", owed, again, True),
                                       ("nothing owed", 'user_pref("privacy.sanitize.pending", "[]");\n', None, True),
                                       ("ended", owed, None, False), ("ended, its number another program's now", owed, other.pid, False)):
            for d in (site, addon):
                os.makedirs(d, exist_ok=True)
            with open(cookies, "w") as f:
                f.write("k=v")
            with open(os.path.join(top, "prefs.js"), "w") as f:
                f.write(prefs)
            if os.path.islink(lock):
                os.remove(lock)
            if pid:
                os.symlink("127.0.0.2:+%d" % pid, lock)
            n = len(rig.stub_calls())
            rig.ipc("links", "open", URL)
            _goes(rig, n, _firefox(rig, URL), what)
            assert os.path.exists(cookies) is kept and os.path.exists(site) is kept, what
            assert os.path.exists(addon), "an extension's data went: " + what
    finally:
        os.kill(again, signal.SIGKILL)
        for p in (running, other):
            p.kill()
            p.wait()
        _set(rig, "browser")


def check_links_with_no_firefox(rig):
    """The default browser has them, and that is said once."""
    toasts = "Toasts.toasts.filter(t => t.title === 'No Firefox').length"
    try:
        _set(rig, "window")
        rig.probe("(Links.said = false, Links.firefox = 'no-such-firefox', 1)")
        n = len(rig.stub_calls())
        rig.probe("Links.open(%s)" % json.dumps(URL))
        _goes(rig, n, [("xdg-open", [URL])], "no firefox")
        rig.wait_probe(toasts, 1, 5)
        rig.probe("Links.open(%s)" % json.dumps(URL))
        _goes(rig, n, [("xdg-open", [URL])] * 2, "no firefox, again")
        rig.settle(0.3)
        assert rig.probe(toasts) == 1, "said again"
        # one that comes back is used
        rig.probe("(Links.firefox = 'firefox', 1)")
        n = len(rig.stub_calls())
        rig.probe("Links.open(%s)" % json.dumps(URL))
        _goes(rig, n, _firefox(rig, URL), "firefox there again")
    finally:
        rig.probe("(Links.firefox = 'firefox', Links.said = false, 1)")
        _set(rig, "browser")


def check_links_clicked_and_with_ctrl(rig):
    """A link in the assistant's reply, a click and a click with Ctrl."""
    top = replies._files(rig)
    mark = rig.mark()
    rig.probe("Assistant.code.clear()")
    replies._say(rig, replies.REPLY % top)
    replies._open(rig)
    try:
        rig.wait_for(lambda: replies._href(rig, "example.com/guide") or None, 10, what="the link")
        url = "https://example.com/guide"
        _set(rig, "window")
        # (the plate has the keyboard, so it hears of Ctrl)
        rig.probe(replies.PANE + ".entry.forceActiveFocus()")
        rig.settle(0.3)
        x, y = rig.probe(replies.WORDS % json.dumps("example.com/guide"))
        n = len(rig.stub_calls())
        rig.click(round(x), round(y))
        _goes(rig, n, _firefox(rig, url), "a click")
        n = len(rig.stub_calls())
        held = subprocess.Popen([tool("wtype"), "-M", "ctrl", "-s", "2500", "-m", "ctrl"], env=rig.env(), stdin=subprocess.DEVNULL)
        try:
            time.sleep(0.8)
            rig.click(round(x), round(y))
            _goes(rig, n, [("xdg-open", [url])], "a click with Ctrl")
        finally:
            held.wait(10)
        n = len(rig.stub_calls())
        rig.click(round(x), round(y))
        _goes(rig, n, _firefox(rig, url), "a click after it")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _set(rig, "browser")
        replies._shut(rig)


def check_links_everywhere_the_shell_has_one(rig):
    """The launcher's web search, NetMon's lookup, a place on the map, a
    notification, a QR code: all go where the setting says, and what is no
    web address goes where it did."""
    try:
        _set(rig, "window")
        for call, url in (("Finder.web('hot \\' rod', false)", "https://duckduckgo.com/?q=hot%20%27%20rod"),
                          ("NetMon.lookup('192.0.2.7')", "https://bgp.he.net/ip/192.0.2.7"),
                          ("Maps.browse(51.5, -0.125, 12)", "https://www.openstreetmap.org/?mlat=51.50000&mlon=-0.12500#map=12/51.50000/-0.12500"),
                          ("Notifs.openLink('https://example.com/n')", "https://example.com/n"),
                          ("Files.follow('https://example.com/f')", "https://example.com/f"),
                          ("Instruments.open('https://example.com/q')", "https://example.com/q")):
            n = len(rig.stub_calls())
            rig.probe("(%s, 1)" % call)
            _goes(rig, n, _firefox(rig, url), call)
        n = len(rig.stub_calls())
        rig.probe("(Finder.web('rod', true), 1)")
        _goes(rig, n, [("xdg-open", ["https://duckduckgo.com/?q=rod"])], "the launcher's search with Ctrl")
        n = len(rig.stub_calls())
        rig.probe("(Instruments.open('tel:123'), 1)")
        _goes(rig, n, [("xdg-open", ["tel:123"])], "a telephone number")
    finally:
        _set(rig, "browser")


def check_links_window_in_hyprland(rig):
    """The rule for its size, sent again as that changes; and one open on
    another workspace is brought to this one before the link goes to it."""
    evals = lambda: [e for e in json.loads(rig.ctl("evals")) if "criticality-links" in e]  # noqa: E731
    rig.wait_for(lambda: evals() or None, 10, what="the rule sent as the shell starts")
    assert 'size = "min(480,monitor_w*0.9) min(860,monitor_h*0.9)"' in evals()[-1], evals()[-1]
    assert "float = true, center = true" in evals()[-1] and "set_enabled(false)" in evals()[-1]
    address = None
    try:
        _set(rig, "window", width=600, height=200)
        rig.wait_for(lambda: 'size = "min(600,monitor_w*0.9) min(400,monitor_h*0.9)"' in evals()[-1] or None, 5, what="the new size: %r" % evals()[-1])
        rig.ctl("client", 5, "criticality-links", "Example Mozilla Firefox", 4242)
        find = "Hyprland.toplevels.values.find(t => t.lastIpcObject?.class === 'criticality-links')"
        address = rig.wait_for(lambda: rig.probe(find + "?.address ?? null"), 10, what="the window listed")
        since = len(rig.dispatches())
        n = len(rig.stub_calls())
        rig.ipc("links", "open", URL)
        _goes(rig, n, _firefox(rig, URL), "a link with the window open")
        sent = rig.wait_for(lambda: [d for d in rig.dispatches()[since:] if address in json.dumps(d)] or None, 5, what="the window brought")
        assert "window.move" in json.dumps(sent) and "alter_zorder" in json.dumps(sent), sent
        rig.wait_probe(find + "?.workspace?.name", rig.probe("Hypr.hereWorkspace().name"), 5)
        # here already: only to the front
        since = len(rig.dispatches())
        rig.ipc("links", "open", URL)
        sent = rig.wait_for(lambda: [d for d in rig.dispatches()[since:] if address in json.dumps(d)] or None, 5, what="the window in front")
        assert "window.move" not in json.dumps(sent), sent
    finally:
        if address:
            rig.ctl("shut", address if address.startswith("0x") else "0x" + address)
        _set(rig, "browser", width=480, height=860)


@on_rig(group="links-editor", timeout=180, config={"editor": {"ownProcess": True, "openText": True}, "links": {"open": "window"}})
def check_links_from_an_app_process(rig):
    """The editor in a process of its own: its links are the core's to
    open, and nothing is started from there."""
    import check_editor_process as own

    path = own._file(rig, "links.txt")
    win, app = own._open(rig, path)
    try:
        n = len(rig.stub_calls())
        assert app.probe("Links.open('file:///etc/passwd')") == "refused"
        app.probe("(Procedures.pane.followDoc('https://example.com/doc?a|b'), 1)")
        _goes(rig, n, _firefox(rig, "https://example.com/doc?a%7Cb"), "a link of the editor's")
        n = len(rig.stub_calls())
        app.probe("(Links.open('https://example.com/other', true), 1)")
        _goes(rig, n, [("xdg-open", ["https://example.com/other"])], "the other way")
    finally:
        own._end(rig)


@static
def check_links_have_one_way_out():
    """No part of the shell opens a web link by itself: Qt.openUrlExternally
    is left for a mail address alone, and xdg-open is given no address
    written out beside it."""
    bad = []
    for top in ("services", "modules", "components", "apps"):
        for folder, _dirs, names in os.walk(os.path.join(REPO, top)):
            for name in names:
                if not name.endswith(".qml") or name == "Links.qml":
                    continue
                path = os.path.join(folder, name)
                with open(path) as f:
                    lines = f.read().split("\n")
                for i, line in enumerate(lines):
                    if "openUrlExternally(" in line and "mailto" not in lines[i - 1]:
                        bad.append("%s:%d %s" % (os.path.relpath(path, REPO), i + 1, line.strip()))
                    if '"xdg-open"' in line and re.search(r"https?:", line):
                        bad.append("%s:%d %s" % (os.path.relpath(path, REPO), i + 1, line.strip()))
    assert not bad, "a web link opened past Links: " + "; ".join(bad)


@static
def check_links_profile_keeps_firefox_safe():
    """The settings given to the profile turn off nothing that protects:
    no sandbox, certificate, safe browsing, blocklist, mixed content or
    update setting is named in them, and each line is one plain setting."""
    with open(os.path.join(REPO, "assets", "links", "user.js")) as f:
        lines = [s for s in (line.strip() for line in f) if s and not s.startswith("//")]
    prefs = {}
    for line in lines:
        m = re.fullmatch(r'user_pref\("([\w.\-]+)", (true|false|\d+|"[^"]*")\);', line)
        assert m, "not a setting: " + line
        assert m.group(1) not in prefs, "twice: " + line
        prefs[m.group(1)] = m.group(2)
    for name in prefs:
        assert not re.search(r"sandbox|safebrowsing|blocklist|\bupdate|security\.(?!https_first)|ocsp|mixed_content|useragent|xpinstall|fission", name), name
    assert prefs["browser.contentblocking.category"] == '"strict"' and prefs["dom.security.https_first"] == "true"
    assert prefs["privacy.sanitize.sanitizeOnShutdown"] == "true"
