# tools/rig/checks/check_compiled.py
"""The QML compiled as the package is built: all of it is there and used,
and it never stands in for a source that has changed (compiledqml.h)."""

import glob
import hashlib
import os
import re
import shutil
import stat

# The shell of these checks is the package's own QML, not the working
# tree's: the rig builds no package for a QML edit, so an edited tree has
# files with no compiled ones, and rightly so.
RIG = {"group": "compiled", "start_shell": False,
       "env": {"QT_LOGGING_RULES": "criticality.compiled.debug=true"}}

COMPILED = ("components", "config", "modules", "services")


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
    for name in COMPILED + ("shell.qml",):
        dst = os.path.join(rig.shell_dir, name)
        if os.path.isdir(dst):
            shutil.rmtree(dst)
        shutil.copytree(os.path.join(share, name), dst) if name != "shell.qml" else shutil.copyfile(os.path.join(share, name), dst)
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
    said = re.findall(r"criticality\.compiled: (compiled|source) \"@/qs/([^\"]+)\"", rig.log(since))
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


def check_every_file_is_compiled(rig):
    """The package holds a compiled unit for every QML and JS file it
    installs, named after what the file says."""
    share = os.path.join(rig.pkg, "share", "criticality-shell")
    units = {os.path.basename(p)[:-5] for p in glob.glob(os.path.join(_lib(rig), "compiled", "*", "*.qmlc"))}
    missing = []
    for path in _sources(share):
        with open(os.path.join(share, path), "rb") as f:
            if hashlib.sha256(f.read()).hexdigest() not in units:
                missing.append(path)
    assert not missing, "%d files with no compiled unit: %s" % (len(missing), missing[:10])
    return "%d units" % len(units)


def check_compiled_code_is_used(rig):
    """A shell started from the package's files loads them compiled."""
    _as_packaged(rig)
    compiled, source = _start(rig)
    assert not source, "read as source though compiled: %s" % sorted(source)[:10]
    # (shell.qml and what it reads before the plugin is loaded are not asked for)
    expected = [p for p in _sources(rig.shell_dir) if p.endswith(".qml")]
    assert len(compiled) > 0.9 * len(expected), "%d of %d files were loaded compiled" % (len(compiled), len(expected))
    assert not rig.log_errors(), rig.log_errors()
    # an error still says the file and line it came from
    where = rig.probe("(() => { try { Emoji.shown(null) } catch (e) { return [e.fileName, e.lineNumber] } })()")
    with open(os.path.join(rig.shell_dir, "services", "Emoji.qml")) as f:
        line = next(n for n, text in enumerate(f, 1) if "e.tones.length === 5" in text)
    assert where == ["qs:@/qs/services/Emoji.qml", line], where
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
    with open(rig.wrapper) as f:
        wrapper = f.read()
    own = os.path.dirname(_lib(rig))
    assert own in wrapper, "the wrapper does not name %s" % own
    try:
        with open(rig.wrapper, "w") as f:
            f.write(wrapper.replace(own, lib))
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
