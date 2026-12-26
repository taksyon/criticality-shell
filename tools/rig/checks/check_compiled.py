# tools/rig/checks/check_compiled.py
"""The QML compiled as the package is built: all of it is there and used, in
the shell and in the editor's own process, where Quickshell's `//@ if` lines
give a file another text; and it never stands in for a source that has
changed (compiledqml.h)."""

import glob
import hashlib
import os
import re
import shutil
import stat
import sys

from rig import Skip, on_rig, qml_differs

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_app_process as ground  # noqa: E402
import check_editor_process as editor  # noqa: E402

# The shell of these checks is the package's own files. The rig builds no
# package for a QML edit, so an edited tree has files with no compiled
# ones, and rightly so; here one is built whose QML is the tree's
# (own_qml), or these would judge the QML of some build before.
RIG = {"group": "compiled", "start_shell": False, "own_qml": True,
       "env": {"QT_LOGGING_RULES": "criticality.compiled.debug=true"}}

COMPILED = ("components", "config", "modules", "services", "apps/common")

# The files that may be left to be read as source, with why: those the build
# can't make the texts of (compile-qml.cmake: more than four conditions in
# the `//@ if` lines). None.
AS_SOURCE = {}

# what the conditions of `//@ if` lines come to in each process
CONDITIONS = {'env("CRITICALITY_ROLE") !== "app"': lambda role: role != "app"}


def _as_read(data, role):
    """The bytes Qt is given for a QML file in the core or in an app: as
    they are, or with the lines its `//@ if`s take out made comments
    (Quickshell 0.3.2, QmlScanner::scanQmlFile; the first and the last
    line of what is out stay)."""
    out, scopes, masked = [], [], False
    text = data.decode("utf-8")
    for line in text.split("\n")[:-1] if text.endswith("\n") else text.split("\n"):
        was = masked
        if line.strip().startswith("//@ if "):
            scopes.append(was or not CONDITIONS[line.strip()[7:]](role))
            masked = scopes[-1]
        elif line.strip().startswith("//@ endif"):
            scopes.pop()
            masked = was = bool(scopes) and scopes[-1]
        out.append(("// MASKED: " if was and masked else "") + line + "\n")
    assert not scopes, "an //@ if with no //@ endif"
    made = "".join(out)
    return made.encode("utf-8") if "// MASKED: " in made else data


def _lib(rig):
    """The Criticality module's directory in the rig's package."""
    found = glob.glob(os.path.join(rig.pkg, "lib", "qt-6", "qml", "Criticality"))
    assert len(found) == 1, "the module's directory is not in %s" % rig.pkg
    return found[0]


def _sources(top):
    """The QML and JS files under a shell directory that are compiled."""
    return sorted(os.path.relpath(os.path.join(d, f), top) for sub in COMPILED
                  for d, _, fs in os.walk(os.path.join(top, sub)) for f in fs if f.endswith((".qml", ".js")))


def _as_packaged(rig):
    """The rig's copy of the shell made the package's own files, with the
    one time stamp every file of a Nix store has."""
    share = os.path.join(rig.pkg, "share", "criticality-shell")
    # (all of apps/, links as links)
    for name in ["apps"] + [n for n in COMPILED if not n.startswith("apps/")]:
        dst = os.path.join(rig.shell_dir, name)
        shutil.rmtree(dst)
        shutil.copytree(os.path.join(share, name), dst, symlinks=True)
    shutil.copyfile(os.path.join(share, "shell.qml"), os.path.join(rig.shell_dir, "shell.qml"))
    for d, _, fs in os.walk(rig.shell_dir):
        os.chmod(d, stat.S_IRWXU)
        for f in fs:
            os.chmod(os.path.join(d, f), 0o644)
            os.utime(os.path.join(d, f), (1, 1))


def _start(rig):
    """Start the shell on those files. What the lookup said of each file
    as it loaded: (compiled ones, ones left to be read as source)."""
    since = rig.mark()
    rig.start_shell(sync=False)
    return _said(rig, since)


def _said(rig, since):
    return _told(rig.log(since))


def _told(log):
    said = re.findall(r"criticality\.compiled: (compiled|source) \"@/qs/([^\"]+)\"", log)
    return {p for how, p in said if how == "compiled"}, {p for how, p in said if how == "source"}


def _edit(rig, path, old, new):
    """Change a file and leave its size and time stamp as they were."""
    full = os.path.join(rig.shell_dir, path)
    with open(full) as f:
        text = f.read()
    assert len(old) == len(new) and text.count(old) == 1, (path, old, text.count(old))
    with open(full, "w") as f:
        f.write(text.replace(old, new))
    os.utime(full, (1, 1))


def check_the_package_has_this_trees_qml(rig):
    """The package these checks run is made from the QML as it is in the
    tree, whatever was built before (unless RIG_PKG names one)."""
    if os.environ.get("RIG_PKG"):
        raise Skip("RIG_PKG names the package")
    differ = qml_differs(os.path.join(rig.pkg, "share", "criticality-shell"))
    assert not differ, "%d files of the package are not the tree's: %s" % (len(differ), differ[:10])


def check_every_file_is_compiled(rig):
    """The package holds a compiled unit for every QML and JS file it
    installs, named after what the file says: a unit for the shell and one
    for an app where Quickshell reads two texts in it."""
    share = os.path.join(rig.pkg, "share", "criticality-shell")
    units = {os.path.basename(p)[:-5] for p in glob.glob(os.path.join(_lib(rig), "compiled", "*", "*.qmlc"))}
    missing, two = set(), []
    for path in _sources(share):
        with open(os.path.join(share, path), "rb") as f:
            data = f.read()
        texts = {_as_read(data, role) if path.endswith(".qml") else data for role in ("core", "app")}
        if len(texts) > 1:
            two.append(path)
        if any(hashlib.sha256(text).hexdigest() not in units for text in texts):
            missing.add(path)
    assert missing == set(AS_SOURCE), "files with no compiled unit: %s (known: %s)" % (sorted(missing)[:10], sorted(AS_SOURCE))
    assert {"services/Files.qml", "services/Procedures.qml", "services/Scroll.qml", "services/Sounds.qml"} <= set(two), two
    return "%d units, %d files of two texts" % (len(units), len(two))


def check_compiled_code_is_used(rig):
    """A shell started from the package's files loads them compiled."""
    _as_packaged(rig)
    compiled, source = _start(rig)
    assert source <= set(AS_SOURCE), "read as source though compiled: %s" % sorted(source)[:10]
    # (shell.qml and what it reads before the plugin is loaded are not asked
    # for, nor the apps' stand-ins)
    expected = [p for p in _sources(rig.shell_dir) if p.endswith(".qml") and not p.startswith("apps/")]
    assert len(compiled) > 0.9 * len(expected), "%d of %d files were loaded compiled" % (len(compiled), len(expected))
    assert not rig.log_errors(), rig.log_errors()
    # an error still says the file and line it came from
    where = rig.probe("(() => { try { Emoji.shown(null) } catch (e) { return [e.fileName, e.lineNumber] } })()")
    with open(os.path.join(rig.shell_dir, "services", "Emoji.qml")) as f:
        line = next(n for n, text in enumerate(f, 1) if "e.tones.length === 5" in text)
    assert where == ["qs:@/qs/services/Emoji.qml", line], where
    return "%d files" % len(compiled)


@on_rig(group="compiled_app", start_shell=False, config={"editor": {"ownProcess": True}},
        env={"QT_LOGGING_RULES": "criticality.compiled.debug=true"})
def check_an_app_uses_its_own_units(rig):
    """The editor's process loads its files compiled too, each `//@ if` file
    by its own text: in the shell it has the core's half and in the app it
    has not, from one source."""
    _as_packaged(rig)
    core, source = _start(rig)
    assert source <= set(AS_SOURCE), sorted(source)
    path = editor._file(rig, "compiled.txt")
    _, app = editor._open(rig, path)
    compiled, source = _told(ground._app_log(rig, app))
    assert source <= set(AS_SOURCE), "read as source in the app: %s" % sorted(source)[:10]
    both = {"services/Files.qml", "services/Procedures.qml", "services/Scroll.qml", "services/Sounds.qml"}
    assert both <= core and both <= compiled, (sorted(both - core), sorted(both - compiled))
    # a stand-in, by the name it has there; the editor itself
    assert {"services/Toasts.qml", "modules/editor/EditorPane.qml"} <= compiled, sorted(compiled)
    ask = "[typeof Files.remember, typeof Procedures.hear, typeof Sounds.usbEvent]"
    assert rig.probe(ask) == ["function"] * 3 and app.probe(ask) == ["undefined"] * 3, (rig.probe(ask), app.probe(ask))
    assert not app.log_errors() and not rig.log_errors(), (app.log_errors(), rig.log_errors())
    return "%d files" % len(compiled)


def check_changed_source_is_never_run_from_old_code(rig):
    """A file changed since the build, its path, size and time stamp the
    same (a Nix store gives every file one time stamp), runs as it reads
    now: in a running shell that reloads, and in one started on it."""
    path = "services/Emoji.qml"
    before = "property int recentMax: 36"
    if rig.shell_pid() is None:
        _as_packaged(rig)
        _start(rig)
    assert rig.probe("Emoji.recentMax") == 36

    since = rig.mark()
    _edit(rig, path, before, "property int recentMax: 47")
    # Quickshell watches the files, and loads the shell again in place
    rig.wait_probe("Emoji.recentMax", 47, timeout=30)
    assert path in _said(rig, since)[1], "the reload did not ask for the changed file"

    rig.stop_shell()
    _edit(rig, path, "property int recentMax: 47", "property int recentMax: 58")
    compiled, source = _start(rig)
    assert rig.probe("Emoji.recentMax") == 58, rig.probe("Emoji.recentMax")
    assert source == {path}, "read as source: %s" % sorted(source)
    assert len(compiled) > 100, len(compiled)

    # and with the old text back, its unit is good again
    rig.stop_shell()
    _edit(rig, path, "property int recentMax: 58", before)
    compiled, source = _start(rig)
    assert rig.probe("Emoji.recentMax") == 36 and path in compiled and not source, sorted(source)

    # a file with `//@ if` lines, changed among the lines in question
    path, before, after = "services/Sounds.qml", "property real usbLast: 0", "property real usbLast: 7"
    assert path in compiled and rig.probe("Sounds.usbLast") == 0
    since = rig.mark()
    _edit(rig, path, before, after)
    rig.wait_probe("Sounds.usbLast", 7, timeout=30)
    assert path in _said(rig, since)[1], "the reload did not ask for the changed file"
    rig.stop_shell()
    compiled, source = _start(rig)
    assert rig.probe("Sounds.usbLast") == 7 and source == {path}, sorted(source)
    rig.stop_shell()
    _edit(rig, path, after, before)


def check_another_qt_reads_the_source(rig):
    """Units made by another version of Qt than the one running are left
    alone: the shell comes up from its source."""
    if rig.shell_pid():
        rig.stop_shell()
    _as_packaged(rig)
    lib = os.path.join(rig.dir, "other-qt")
    shutil.copytree(_lib(rig), os.path.join(lib, "Criticality"))
    top = os.path.join(lib, "Criticality", "compiled")
    os.chmod(os.path.dirname(top), 0o755)
    os.chmod(top, 0o755)
    (version,) = os.listdir(top)
    os.chmod(os.path.join(top, version), 0o755)
    os.rename(os.path.join(top, version), os.path.join(top, "6.0.0"))
    # the program behind the package's crit-shell is what names the plugin's
    # directory: one like it, on the copy, behind the rig's crit-shell
    own = os.path.dirname(_lib(rig))
    program = os.path.join(rig.pkg, "libexec", "crit-shell")
    with open(program) as f:
        text = f.read()
    assert own in text, "%s does not name %s" % (program, own)
    with open(rig.wrapper) as f:
        wrapper = f.read()
    assert program in wrapper, "the rig's crit-shell does not run %s" % program
    other = os.path.join(rig.dir, "other-qt-shell")
    with open(other, "w") as f:
        f.write(text.replace(own, lib))
    os.chmod(other, 0o755)
    try:
        with open(rig.wrapper, "w") as f:
            f.write(wrapper.replace(program, other))
        since = rig.mark()
        compiled, source = _start(rig)
        with open("/proc/%d/maps" % rig.shell_pid()) as f:
            assert os.path.join(lib, "Criticality") in f.read(), "the copied plugin was not the one loaded"
        assert not compiled and rig.probe("Emoji.recentMax") == 36, sorted(compiled)[:5]
        assert not rig.log_errors(since), rig.log_errors(since)
    finally:
        rig.stop_shell()
        with open(rig.wrapper, "w") as f:
            f.write(wrapper)
