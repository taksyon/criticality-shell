#!/usr/bin/env python3
# tools/rig/rig.py
"""The test rig: the shell from this working tree on a private desktop.

A Rig is a scratch directory with a headless sway, a private D-Bus, the
fake Hyprland (tools/fake-hyprland.py) and the shell, none of which can see
or touch the real session. tools/rig/README.md has the safety model and how
to write a check; tools/rig/run runs the checks.

    from rig import Rig
    with Rig(size=(1800, 1125)) as rig:
        rig.ipc("settings", "open")
        rig.wait_probe("ShellState.settingsOpen", True)
        print(rig.shot("settings"))

By hand:

    tools/rig/rig.py up [--size 1800x1125] [--scale 1] [--classic] [--config JSON]
    tools/rig/rig.py ipc DIR TARGET FUNCTION [ARGS...]
    tools/rig/rig.py probe DIR EXPRESSION
    tools/rig/rig.py shot DIR NAME
    tools/rig/rig.py ctl DIR ARGS...       the fake Hyprland's ctl
    tools/rig/rig.py errors DIR            the error lines of the shell's log
    tools/rig/rig.py restart DIR [SIGNAL]  stop the shell and start it again
    tools/rig/rig.py down DIR              stop a rig and remove DIR
    tools/rig/rig.py reap                  the same for every rig whose
                                           runner is gone

`up` prints its scratch DIR and stays until Ctrl-C. Only the standard
library; Linux only.
"""

import atexit
import contextlib
import copy
import fcntl
import glob
import hashlib
import json
import os
import re
import resource
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
import urllib.parse

sys.dont_write_bytecode = True

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
from vptr import VirtualPointer  # noqa: E402

# what the shell is made of: copied into the scratch dir at every start
TREE = ["apps", "assets", "components", "config", "hypr", "modules", "services", "tools"]
# the package is built again only when one of these changes
PACKAGE_INPUTS = ["plugin", "helper", "nix", "CMakeLists.txt", "packaging/criticality-reader.desktop",
                  "packaging/criticality-soundtrim.desktop", "packaging/criticality-pictures.desktop",
                  "packaging/criticality.portal", "packaging/criticality-portal.service.in"]
# the QML the package holds, compiled: what check_compiled.py runs
PACKAGE_QML = ["shell.qml", "apps", "components", "config", "modules", "services"]
# the programs a rig needs (nix/rig.nix lists the same)
TOOLS = ["sway", "swaymsg", "grim", "wtype", "dbus-daemon", "dbus-send"]
# and what the static checks use
EXTRA_TOOLS = ["qmllint"]

NIX = ["nix", "--extra-experimental-features", "nix-command flakes"]
# RIG_NIXPKGS: a Nix expression for the package set to build with. The
# default is the `nixpkgs` of the flake registry, which NixOS pins to the
# system's own, so nothing is downloaded. It is not the one flake.lock
# pins: the rig tests against the system's packages.
DEFAULT_PKGS = '(builtins.getFlake "nixpkgs").legacyPackages.${builtins.currentSystem}'

# settings no check may change: the rig shares the machine with a real session
SAFETY = {
    "idle": {"enabled": False, "hosts": {}},
    "battery": {"criticalAction": ""},
    "polkit": {"enabled": False},
    "osd": {"brightness": False},
}

# the environment a rig process starts from: nothing of the real session
# (its Wayland, Hyprland, D-Bus, audio and agents) gets through
ENV_KEEP = ("PATH", "USER", "LOGNAME", "LANG", "LANGUAGE", "TZ", "TZDIR", "LOCALE_ARCHIVE", "TERM", "SHELL", "NIX_PATH", "NIX_SSL_CERT_FILE")
# what a check's `env` may never set: these keep a rig apart from the session
ENV_PROTECTED = (
    "PATH", "HOME", "XDG_RUNTIME_DIR", "XDG_CONFIG_HOME", "XDG_STATE_HOME", "XDG_CACHE_HOME", "XDG_DATA_HOME",
    "WAYLAND_DISPLAY", "DISPLAY", "SWAYSOCK", "DBUS_SESSION_BUS_ADDRESS", "DBUS_SYSTEM_BUS_ADDRESS",
    "HYPRLAND_INSTANCE_SIGNATURE", "CRITICALITY_RIG", "RIG_DIR", "FAKE_HYPRLAND_LUA", "FAKE_HYPRLAND_LOG",
    # (where services/assistant-host.py keeps its jobs, before XDG_RUNTIME_DIR:
    # the real session's directory there would let a rig stop its jobs)
    "CRITICALITY_ASSISTANT_DIR",
)
# sway commands a check's `sway_config` may not hold: they start programs,
# read other files, or undo the rig's own lines
SWAY_REFUSED = re.compile(r"(^|[\s;,])(exec|exec_always|include|output|xwayland)\b")
# the file in a rig's scratch dir that says it was locked (`lock lock`
# through Rig.ipc or `rig.py ipc`). A locked rig is sent no key, ever: its
# passkey field is the one thing in a rig that reaches the real account
LOCKED_FLAG = "locked"

# Every window of the annunciator's board that reads the real machine (its
# load, disks, battery, units and journal). A rig starts with them off
# (alarms.disabled), so no alarm or toast of the machine's comes up under
# a check; Rig(alarms=True) leaves the board as the defaults have it.
# battery.followPlatformProfile goes off with them: the machine's firmware
# profile changing under a check would have the shell ask the rig's absent
# power-profiles daemon to follow, and log an error.
ALARM_BOARD = ["outlet", "pressure", "load", "battery", "charger", "dispatch", "units", "userUnits", "journal", "trip",
               "volume", "drive", "burnup", "restart", "vpn", "netmon", "ids", "firewall"]

# Lines of the shell's output that count as errors (log_errors).
ERROR_PATTERNS = [
    r"^\s*(ERROR|CRITICAL|FATAL)\b",
    r"\b(TypeError|ReferenceError|SyntaxError|RangeError|URIError|EvalError)\b",
    # an uncaught `throw new Error(...)`: "@file.qml[12:-1]: Error: why"
    r"\]: Error: ",
    # a picture or file a QML item was given that is not there
    r"\bCannot open: ",
    r"is not a type",
    r"is not installed",
    r"Property value set multiple times",
    r"Cannot assign",
    r"Unable to assign",
    r"Cannot read property",
    r"Cannot call method",
    r"is not a function",
    r"is not defined",
    r"non-existent property",
    r"Cannot override FINAL",
    r"Binding loop detected",
    r"Type \S+ unavailable",
    r"Failed to load configuration",
    r"failed to load component",
    r"Could not (set|convert|resolve)",
    r"Invalid property (assignment|name)",
    r"Duplicate (signal|method|property) name",
    r"depends on non-(NOTIFYable|bindable) properties",
    r"Possible anchor loop",
    r"Cannot anchor",
    r"Cannot (specify|mix) .* anchors",
]
# Noise: lines the patterns above catch on a clean HEAD too, because of
# where the rig runs and not because of the shell. Keep this list short,
# and say why for each.
ERROR_ALLOW = [
    # no PipeWire in the scratch XDG_RUNTIME_DIR: the rig has no sound, on
    # purpose (the real session's is out of reach)
    r"quickshell\.service\.pipewire\S*: Failed to connect pipewire context",
    # no NetworkManager on the private bus that stands in for the system
    # bus (Rig(system_bus=True) has it)
    r"quickshell\.network: Network will not work\. Could not find an available backend",
    # sway draws with pixman on the rig, so Quickshell finds no render
    # device for window previews (the switcher, the fuel map, the mimic)
    r"quickshell\.wayland\.buffer\.dmabuf: Failed to find render device",
    # the operator's face picture: the rig's HOME has no .face, and the
    # machine may have none in AccountsService (components/OperatorBadge.qml
    # tries one after the other and then draws initials)
    r"OperatorBadge\.qml\[\d+:\d+\]: Cannot open: file://\S*(/\.face|/AccountsService/icons/\S+)$",
]

# the longest piece of an expression one call of the probe carries
PROBE_PART = 4000
IPC_FAILED = re.compile(r"(Target not found\.|Function not found\.|Too (few|many) arguments provided|Unable to parse argument \d+ as)")
ANSI = re.compile(r"\x1b\[[0-9;]*[A-Za-z]")


class RigError(Exception):
    """The rig itself failed: a process did not start, an IPC call failed."""


class ProbeError(RigError):
    """The probe's expression did not compile or threw."""


class Skip(Exception):
    """Raise from a check to skip it: `raise Skip("no qmllint")`."""


class KnownBug(Exception):
    """Raise from a check that has met a known bug of the shell, and
    nothing else: `raise KnownBug("ShellJson.put wrote ...")`. The runner
    says XFAIL (an expected failure) and the run stays green. Raise it
    only on the bug's exact signature, so that any other wrong outcome
    still fails the check."""


class Gone(Exception):
    """Raise from a check that looked for its known bug and found it gone:
    the runner says XPASS, with the text as what to do about the mark. For
    a check that decides this itself, from more than the one run (the CPU
    checks: a state under its budget three runs in a row); a check marked
    with @known_bug gets its XPASS from the runner by passing."""


def known_bug(reason, racy=False):
    """Mark a check as one that meets a known bug of the shell:

        @known_bug("services/ShellJson.qml writes from a stale text")
        def check_put_keeps_outside_edits(rig): ...

    The check raises KnownBug where the bug shows. When a marked check
    passes instead, the runner says XPASS: the bug is gone, take the mark
    out. racy=True is for a bug that only shows on some runs: a pass is
    then a plain PASS."""
    def mark(fn):
        fn.known_bug = (reason, bool(racy))
        return fn
    return mark


def on_rig(**options):
    """Give one check other rig options than its file's RIG; they are laid
    over it, and checks with the same options share a rig:

        @on_rig(lua=False)
        def check_classic(rig): ..."""
    def mark(fn):
        fn.rig_options = options
        return fn
    return mark


def static(fn):
    """Mark a check that needs no rig, in a file that has one. It takes no
    argument and runs with the other static checks."""
    fn.rig_options = None
    return fn


def tmp_base():
    """Where scratch dirs go: $TMPDIR, else /tmp."""
    return tempfile.gettempdir()


def cache_dir():
    d = os.environ.get("RIG_CACHE") or os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "criticality-rig")
    os.makedirs(d, exist_ok=True)
    return d


def pkgs_expr():
    return os.environ.get("RIG_NIXPKGS") or DEFAULT_PKGS


def _hash_paths(paths, extra=""):
    h = hashlib.sha256(extra.encode())
    for top in paths:
        full = os.path.join(REPO, top)
        files = [full] if os.path.isfile(full) else sorted(
            os.path.join(d, f) for d, _, fs in os.walk(full) for f in fs if "__pycache__" not in d
        )
        for f in files:
            h.update(os.path.relpath(f, REPO).encode() + b"\0")
            try:
                with open(f, "rb") as fh:
                    h.update(fh.read())
            except OSError:
                pass
            h.update(b"\0")
    return h.hexdigest()[:16]


def _nix_build(expr, link, what):
    """Build expr unless link (a GC root in the cache) already points at a
    result. One build at a time, so rigs started together share it."""
    if os.path.exists(link):
        return os.path.realpath(link)
    if not shutil.which("nix"):
        raise RigError("%s: not found, and there is no nix to build it with" % what)
    with open(os.path.join(cache_dir(), "lock"), "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if not os.path.exists(link):
            print("rig: building %s with nix (kept in %s)" % (what, cache_dir()), file=sys.stderr, flush=True)
            # (held to some of the machine: left to itself a build of the
            # plugin takes every processor and the memory for as many)
            r = subprocess.run(
                NIX + ["build", "--impure", "--max-jobs", "2", "--cores", "8", "--out-link", link, "--expr", expr],
                cwd=cache_dir(), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
            )
            if r.returncode != 0 or not os.path.exists(link):
                raise RigError("building %s failed:\n%s" % (what, r.stdout[-4000:]))
    return os.path.realpath(link)


def qml_differs(share):
    """The QML and JS files that are not the same in this tree and in a
    package's shell directory, by path. (An app the package does not
    install, the grapher's stand-in for the rig, is left out.)"""
    texts = []
    for top in (REPO, share):
        texts.append({})
        for name in PACKAGE_QML:
            full = os.path.join(top, name)
            for f in [full] if os.path.isfile(full) else [os.path.join(d, f) for d, _, fs in os.walk(full) for f in fs]:
                path = os.path.relpath(f, top)
                if f.endswith((".qml", ".js")) and (name != "apps" or os.path.exists(os.path.join(share, *path.split(os.sep)[:2]))):
                    with open(f, "rb") as fh:
                        texts[-1][path] = fh.read()
    here, there = texts
    return sorted(p for p in here.keys() | there.keys() if here.get(p) != there.get(p))


def package(own_qml=False):
    """The built package whose wrapper and plugin the shell runs with:
    $RIG_PKG, or nix/local.nix of this tree built with nix. It is not
    built again for a QML edit, so the QML in it can be older than the
    tree's; with own_qml it is the tree's, built again if need be."""
    given = os.environ.get("RIG_PKG")
    if given:
        if not os.path.exists(os.path.join(given, "libexec", "crit-shell")):
            raise RigError("RIG_PKG=%s has no libexec/crit-shell" % given)
        return given
    key = _hash_paths(PACKAGE_INPUTS, pkgs_expr())
    expr = "(%s).callPackage %s {}" % (pkgs_expr(), os.path.join(REPO, "nix", "local.nix"))
    pkg = _nix_build(expr, os.path.join(cache_dir(), "pkg-" + key), "the shell's package")
    if not own_qml or not qml_differs(os.path.join(pkg, "share", "criticality-shell")):
        return pkg
    key = _hash_paths(PACKAGE_INPUTS + PACKAGE_QML, pkgs_expr())
    link = os.path.join(cache_dir(), "pkg-qml-" + key)
    pkg = _nix_build(expr, link, "the shell's package with this tree's QML")
    # (one for every QML edit would pile up: the last few are kept)
    for old in sorted(glob.glob(os.path.join(cache_dir(), "pkg-qml-*")), key=lambda p: os.lstat(p).st_mtime)[:-4]:
        if old != link:
            with contextlib.suppress(OSError):
                os.remove(old)
    return pkg


def nix_tools_bin():
    """The bin directory of nix/rig.nix's tools, built when needed."""
    key = _hash_paths(["nix/rig.nix"], pkgs_expr())
    expr = "(%s).callPackage %s {}" % (pkgs_expr(), os.path.join(REPO, "nix", "rig.nix"))
    return os.path.join(_nix_build(expr, os.path.join(cache_dir(), "tools-" + key), "the rig's tools"), "bin")


def missing_tools(names=None):
    return [t for t in (TOOLS + EXTRA_TOOLS if names is None else names) if not shutil.which(t)]


def reexec_with_tools(argv=None, names=None):
    """Make sure the tools (names; all of them when None) are on PATH:
    when one is missing, build nix/rig.nix and start this program again
    with its bin directory in front. Returns at once when nothing is
    missing."""
    if not missing_tools(names):
        return
    if os.environ.get("RIG_REEXEC") == "1":
        raise RigError("still missing after nix/rig.nix: " + ", ".join(missing_tools(names)))
    env = dict(os.environ)
    env["PATH"] = nix_tools_bin() + ":" + env.get("PATH", "")
    env["RIG_REEXEC"] = "1"
    argv = argv or sys.argv
    sys.stdout.flush()
    os.execve(sys.executable, [sys.executable] + argv, env)


def tool(name):
    """The path of one of the rig's tools: from PATH, else from nix/rig.nix."""
    found = shutil.which(name)
    if not found:
        found = shutil.which(name, path=nix_tools_bin())
    if not found:
        raise RigError("no %s on PATH or in nix/rig.nix" % name)
    return found


def deep_merge(base, over):
    """over laid on base, dicts merged key by key; a new dict."""
    out = copy.deepcopy(base)
    for k, v in (over or {}).items():
        if isinstance(v, dict) and isinstance(out.get(k), dict):
            out[k] = deep_merge(out[k], v)
        else:
            out[k] = copy.deepcopy(v)
    return out


def _ancestors():
    pids = set()
    pid = os.getpid()
    while pid > 1 and pid not in pids:
        pids.add(pid)
        try:
            with open("/proc/%d/stat" % pid) as f:
                pid = int(f.read().rsplit(")", 1)[1].split()[1])
        except (OSError, ValueError, IndexError):
            break
    return pids


def start_time(pid):
    """When a process started (clock ticks since boot), or None when it is
    gone. With the pid it names one process for good."""
    try:
        with open("/proc/%d/stat" % pid) as f:
            return int(f.read().rsplit(")", 1)[1].split()[19])
    except (OSError, ValueError, IndexError):
        return None


def in_rig(pid, runtime_dir):
    """True when that process carries this scratch XDG_RUNTIME_DIR."""
    try:
        with open("/proc/%d/environ" % pid, "rb") as f:
            return ("XDG_RUNTIME_DIR=" + runtime_dir).encode() in f.read().split(b"\0")
    except OSError:
        return False


# Where NixOS's name service (nsncd) has its socket: hidden in the shell's
# sandbox (see _sandbox)
NSCD_DIRS = ("/run/nscd",)

CLONE_NEWNS = 0x00020000
CLONE_NEWUSER = 0x10000000
CLONE_NEWNET = 0x40000000
MS_NOSUID, MS_NODEV, MS_NOEXEC, MS_REC, MS_PRIVATE = 2, 4, 8, 16384, 1 << 18


def _sandbox(argv):
    """`rig.py _sandbox -- PROGRAM ARGS...`: run the program in a user,
    mount and network namespace of its own, as the same user (no root
    needed):
    - the network namespace has no interface, so what the program fetches
      has nowhere to go;
    - nsncd's socket is hidden under an empty tmpfs. It is a file, which a
      program reaches from any network namespace, and nsncd looks names up
      in the machine's own: without this every name the shell looked up
      went out as a DNS query (ip-api.com, for the weather's place by IP,
      on every start), though the connection after it had nowhere to go.
      glibc then reads /etc/hosts itself (localhost still resolves) and
      asks the nameservers of /etc/resolv.conf, out of reach here.
    The calls are made here, through libc: util-linux's mount refuses a
    user that isn't root, whatever capabilities the namespace gives it.
    The program runs without them (an exec drops them for a user that
    isn't root in its namespace)."""
    import ctypes

    libc = ctypes.CDLL(None, use_errno=True)
    libc.unshare.argtypes = [ctypes.c_int]
    libc.mount.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_char_p, ctypes.c_ulong, ctypes.c_char_p]

    def check(result, what):
        if result != 0:
            err = ctypes.get_errno()
            raise OSError(err, "%s: %s" % (what, os.strerror(err)))

    if argv[:1] == ["--"]:
        argv = argv[1:]
    if not argv:
        raise OSError(0, "nothing to run")
    uid, gid = os.getuid(), os.getgid()
    check(libc.unshare(CLONE_NEWUSER | CLONE_NEWNS | CLONE_NEWNET), "unshare")
    for name, text in (("setgroups", "deny"), ("uid_map", "%d %d 1" % (uid, uid)), ("gid_map", "%d %d 1" % (gid, gid))):
        with open("/proc/self/" + name, "w") as f:
            f.write(text)
    # (the mounts that follow stay in this namespace)
    check(libc.mount(b"none", b"/", None, MS_REC | MS_PRIVATE, None), "making / private")
    for d in NSCD_DIRS:
        if os.path.isdir(d):
            check(libc.mount(b"tmpfs", d.encode(), b"tmpfs", MS_NOSUID | MS_NODEV | MS_NOEXEC, b"size=16k,mode=755"), "hiding " + d)
    os.execvp(argv[0], argv)


_netns = []


def netns_prefix():
    """The start of a command line that runs a program in the shell's
    sandbox (_sandbox): a network namespace with no interface, and no
    name service to look names up through. RigError where the kernel does
    not allow it."""
    if not _netns:
        pre = [sys.executable, "-I", os.path.abspath(__file__), "_sandbox", "--"]
        try:
            r = subprocess.run(pre + ["true"], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=20)
            _netns.append(pre if r.returncode == 0 else r.stdout.strip() or "exit status %d" % r.returncode)
        except (OSError, subprocess.TimeoutExpired) as e:
            _netns.append(str(e))
    if isinstance(_netns[0], str):
        raise RigError("no sandbox for the shell (%s), so it would reach the real network. "
                       "Rig(network=True) or RIG_NETWORK=1 runs it with the network open." % _netns[0])
    return _netns[0]


def pids_of(runtime_dir):
    """Every process whose environment carries this scratch
    XDG_RUNTIME_DIR, but for this one and its parents."""
    needle = ("XDG_RUNTIME_DIR=" + runtime_dir).encode()
    skip = _ancestors()
    out = []
    for name in os.listdir("/proc"):
        if not name.isdigit() or int(name) in skip:
            continue
        try:
            with open("/proc/%s/environ" % name, "rb") as f:
                if needle in f.read().split(b"\0"):
                    out.append(int(name))
        except OSError:
            pass
    return out


def sweep(runtime_dir, grace=4.0):
    """Stop what still runs in that scratch runtime dir: TERM, then KILL."""
    if not runtime_dir or "crit-rig-" not in runtime_dir or not runtime_dir.endswith("/run"):
        return
    for sig in (signal.SIGTERM, signal.SIGKILL):
        pids = pids_of(runtime_dir)
        if not pids:
            return
        for pid in pids:
            try:
                os.kill(pid, sig)
            except OSError:
                pass
        end = time.monotonic() + grace
        while time.monotonic() < end and pids_of(runtime_dir):
            time.sleep(0.1)


class Image:
    """A screenshot as raw pixels. x and y are in the picture's own pixels
    (the output's logical pixels times its scale)."""

    def __init__(self, width, height, data):
        self.width = width
        self.height = height
        self.data = data

    @classmethod
    def from_ppm(cls, raw):
        # binary PPM (P6), 8 bits a channel: what `grim -t ppm` writes
        fields = []
        i = 0
        while len(fields) < 4:
            while raw[i : i + 1].isspace():
                i += 1
            if raw[i : i + 1] == b"#":
                i = raw.index(b"\n", i) + 1
                continue
            j = i
            while not raw[j : j + 1].isspace():
                j += 1
            fields.append(raw[i:j])
            i = j
        if fields[0] != b"P6" or fields[3] != b"255":
            raise RigError("not an 8-bit binary PPM")
        width, height = int(fields[1]), int(fields[2])
        return cls(width, height, raw[i + 1 : i + 1 + width * height * 3])

    def pixel(self, x, y):
        """(r, g, b) at x, y."""
        o = (int(y) * self.width + int(x)) * 3
        return tuple(self.data[o : o + 3])

    def crop(self, x, y, w, h):
        x, y = max(0, int(x)), max(0, int(y))
        w, h = min(int(w), self.width - x), min(int(h), self.height - y)
        rows = [self.data[((y + r) * self.width + x) * 3 : ((y + r) * self.width + x + w) * 3] for r in range(h)]
        return Image(w, h, b"".join(rows))

    def pixels(self):
        """Every (r, g, b), row by row."""
        d = self.data
        return zip(d[0::3], d[1::3], d[2::3])

    def count(self, colour, tolerance=0):
        """How many pixels are within tolerance (a channel) of colour."""
        r, g, b = colour_of(colour)
        if tolerance == 0:
            return sum(1 for p in self.pixels() if p == (r, g, b))
        return sum(1 for p in self.pixels() if abs(p[0] - r) <= tolerance and abs(p[1] - g) <= tolerance and abs(p[2] - b) <= tolerance)

    def count_if(self, test):
        """How many pixels test((r, g, b)) is true for:
        img.count_if(lambda p: max(p) >= 110) counts the bright ones."""
        return sum(1 for p in self.pixels() if test(p))

    def has(self, colour, tolerance=0, at_least=1):
        return self.count(colour, tolerance) >= at_least

    def colours(self, top=8):
        """The commonest colours: [((r, g, b), count), ...]."""
        seen = {}
        for p in self.pixels():
            seen[p] = seen.get(p, 0) + 1
        return sorted(seen.items(), key=lambda kv: -kv[1])[:top]

    def mean(self):
        n = max(1, self.width * self.height)
        d = self.data
        return (sum(d[0::3]) / n, sum(d[1::3]) / n, sum(d[2::3]) / n)

    def diff(self, other, tolerance=0):
        """How many pixels differ from other (a picture of the same size):
        those with a channel that differs by more than tolerance."""
        if (self.width, self.height) != (other.width, other.height):
            raise RigError("pictures of different sizes")
        if self.data == other.data:
            return 0
        t = max(0, int(tolerance))
        if t >= 255:
            return 0
        # Every channel is given 16 bits of a big integer, so the
        # arithmetic of one channel never reaches the next: 256 + a - b is
        # 1 to 511, and adding 767 - t to it sets the bit of 1024 exactly
        # when a - b > t. The same with b - a, then the bit of each pixel's
        # three channels folded into one and counted. The same count as
        # pixel by pixel in Python, some ten times sooner.
        row = self.width * 3
        step = max(1, 65536 // max(1, self.width))
        n = 0
        for y in range(0, self.height, step):
            lo, hi = y * row, min(self.height, y + step) * row
            ca, cb = self.data[lo:hi], other.data[lo:hi]
            if ca == cb:
                continue
            size = hi - lo
            wa, wb = bytearray(2 * size), bytearray(2 * size)
            wa[1::2], wb[1::2] = ca, cb
            a, b = int.from_bytes(wa, "big"), int.from_bytes(wb, "big")
            lift = _lanes(size, b"\x01\x00")
            over = (767 - t) * _lanes(size, b"\x00\x01")
            m = ((a + lift - b + over) | (b + lift - a + over)) & _lanes(size, b"\x04\x00")
            m |= (m >> 16) | (m >> 32)
            n += (m & _lanes(size, b"\x00\x00\x00\x00\x04\x00")).bit_count()
        return n

    def bbox(self, colour, tolerance=0):
        """The box (x, y, w, h) around every pixel of that colour, or None."""
        r, g, b = colour_of(colour)
        x0 = y0 = x1 = y1 = None
        for row in range(self.height):
            line = self.data[row * self.width * 3 : (row + 1) * self.width * 3]
            for col in range(self.width):
                p = line[col * 3 : col * 3 + 3]
                if abs(p[0] - r) <= tolerance and abs(p[1] - g) <= tolerance and abs(p[2] - b) <= tolerance:
                    x0 = col if x0 is None else min(x0, col)
                    x1 = col if x1 is None else max(x1, col)
                    y0 = row if y0 is None else y0
                    y1 = row
        return None if x0 is None else (x0, y0, x1 - x0 + 1, y1 - y0 + 1)


_LANES = {}


def _lanes(size, pattern):
    """A big integer of `pattern` (bytes, two a channel) once for every
    channel of `size` channels: the masks of Image.diff, kept."""
    key = (size, pattern)
    if key not in _LANES:
        if len(_LANES) > 64:
            _LANES.clear()
        _LANES[key] = int.from_bytes(pattern * (size * 2 // len(pattern)), "big")
    return _LANES[key]


def colour_of(c):
    """(r, g, b) from "#rrggbb" or a tuple."""
    if isinstance(c, str):
        c = c.lstrip("#")
        return (int(c[0:2], 16), int(c[2:4], 16), int(c[4:6], 16))
    return tuple(int(v) for v in c[:3])


_live = set()
# the scratch dir of every rig this program started: (dir, the Rig)
_started = []
_live_lock = threading.Lock()
STOP_SIGNALS = (signal.SIGINT, signal.SIGTERM, signal.SIGHUP)


class _Unbroken:
    """A block that SIGINT, SIGTERM and SIGHUP cannot break into: they are
    noted and acted on when it ends. A teardown runs inside one, so a
    second Ctrl-C does not leave half a rig behind. (Python runs signal
    handlers in the main thread, so only there is there anything to do.)"""

    def __enter__(self):
        self.got = []
        self.old = {}
        if threading.current_thread() is threading.main_thread():
            for s in STOP_SIGNALS:
                old = signal.getsignal(s)
                if old is not None:
                    self.old[s] = old
                    signal.signal(s, lambda signum, _frame: self.got.append(signum))
        return self

    def __exit__(self, *_exc):
        for s, old in self.old.items():
            signal.signal(s, old)
        if self.got:
            # what came meanwhile, now: the handler that was there (an
            # outer block of this kind notes it, Python's own raises
            # KeyboardInterrupt), or the signal's default
            old = self.old[self.got[0]]
            if callable(old):
                old(self.got[0], None)
            elif old == signal.SIG_DFL:
                os.kill(os.getpid(), self.got[0])
        return False


def _stop_all():
    """At exit: stop every rig that is still up, and sweep the runtime dir
    of every rig that ever started, stopped or not."""
    with _Unbroken():
        with _live_lock:
            rigs = list(_live)
            started = list(_started)
        for r in rigs:
            try:
                r.stop()
            except Exception:
                pass
        for d, r in started:
            try:
                sweep(os.path.join(d, "run"), grace=2.0)
                if not r.keep:
                    shutil.rmtree(d, ignore_errors=True)
            except Exception:
                pass


atexit.register(_stop_all)


def _on_signal(signum, _frame):
    raise KeyboardInterrupt("signal %d" % signum)


def install_signal_handlers():
    """SIGTERM and SIGHUP end the program like Ctrl-C does, so every `with
    Rig()` block tears its rig down. Call it once from the main thread.
    (A function of the module, not of a Rig.)"""
    for s in (signal.SIGTERM, signal.SIGHUP):
        signal.signal(s, _on_signal)


def _watch(rig_dir):
    """The watchdog of one rig (`rig.py _watch DIR`, started by the rig).
    It waits on a pipe from the program that started the rig. A byte means
    the rig was stopped in good order. The pipe closing with none means
    that program is gone (kill -9, a closed terminal): what the rig left
    running is stopped, and its scratch dir removed."""
    for s in STOP_SIGNALS:
        signal.signal(s, signal.SIG_IGN)
    try:
        done = os.read(0, 1)
    except OSError:
        done = b""
    if done:
        return 0
    sweep(os.path.join(rig_dir, "run"))
    if not os.path.exists(os.path.join(rig_dir, "kept")):
        shutil.rmtree(rig_dir, ignore_errors=True)
    return 0


def _owner(rig_dir):
    try:
        with open(os.path.join(rig_dir, "owner.json")) as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def reap(say=None):
    """Stop every rig under tmp_base() whose runner is gone (its pid and
    start time are in the rig's owner.json), and remove its scratch dir
    unless it was kept on purpose. A rig whose runner lives is left alone,
    and so is a dir with no owner.json. Returns the dirs it dealt with."""
    done = []
    base = tmp_base()
    try:
        names = sorted(os.listdir(base))
    except OSError:
        return done
    for name in names:
        d = os.path.join(base, name)
        if not name.startswith("crit-rig-") or name == "crit-rig-results" or not os.path.isdir(d):
            continue
        owner = _owner(d)
        if not owner or start_time(int(owner.get("pid", 0))) == owner.get("start"):
            continue
        run_dir = os.path.join(d, "run")
        left = len(pids_of(run_dir))
        kept = os.path.exists(os.path.join(d, "kept"))
        if kept and not left:
            continue
        sweep(run_dir)
        if not kept:
            shutil.rmtree(d, ignore_errors=True)
        done.append(d)
        if say:
            say("rig: reaped %s (its runner, pid %s, is gone; %d processes stopped)" % (d, owner.get("pid"), left))
    return done


@contextlib.contextmanager
def no_core(pid):
    """For a check that crashes this process on purpose: within, a crash of
    it leaves no core file (the machine keeps only so many, the ones of real
    crashes among them), and its line in the machine's journal says the
    limit was 1, by which the live shell's annunciator passes it over
    (journalProbe in services/Alarms.qml). Hold it until the process is gone
    or up again. A crash nobody planned still rings."""
    old = resource.prlimit(pid, resource.RLIMIT_CORE)
    resource.prlimit(pid, resource.RLIMIT_CORE, (1, old[1]))
    try:
        yield
    finally:
        # (a shell Quickshell starts again is the same process)
        with contextlib.suppress(ProcessLookupError):
            resource.prlimit(pid, resource.RLIMIT_CORE, old)


class Rig:
    """One private desktop with the shell on it. Use it in a `with` block.

    size       the output's size in logical pixels, (width, height)
    scale      the output's scale (2 makes a HiDPI screen of the same
               logical size)
    lua        True: the fake Hyprland is a Lua-config one (0.57+); False:
               the classic syntax
    config     shell.json overrides, a nested dict laid over
               assets/shell.default.json; the safety keys always win
    probe      False runs the shell without CRITICALITY_RIG=1 (no probe)
    network    True opens the network: by default the shell runs in a
               network namespace with no interface, and curl and wget are
               stand-ins
    alarms     True leaves the annunciator's board reading the real
               machine; by default those windows are off (ALARM_BOARD),
               and so is battery.followPlatformProfile
    files      {path under the scratch dir: text} written before the shell
               first starts ({"data/applications/x.desktop": "..."})
    system_bus True lets the shell reach the real system bus (UPower,
               NetworkManager, BlueZ, logind); by default it gets none
    renderer   sway's renderer: "pixman" (software), or "gles2" for checks
               that need screen capture inside the shell
    env        more environment variables for the shell (none of
               ENV_PROTECTED)
    sway_config  more lines for sway's config (window rules and the like;
               no exec, include, output or xwayland)
    start_shell  False brings up everything but the shell (start it later
               with start_shell())
    keep       True leaves the scratch dir behind after stop()
    shots_dir  where shot() saves (default: shots/ in the scratch dir)
    """

    def __init__(self, size=(1800, 1125), scale=1, lua=True, config=None, probe=True, network=False, system_bus=False,
                 renderer="pixman", env=None, sway_config=None, start_shell=True, keep=False, shots_dir=None,
                 ready_timeout=90, attach=None, alarms=False, files=None, own_qml=False):
        self.size = (int(size[0]), int(size[1]))
        self.scale = scale
        self.lua = bool(lua)
        self.config = config or {}
        self.probe_enabled = bool(probe)
        self.network = bool(network) or os.environ.get("RIG_NETWORK") == "1"
        self.system_bus = bool(system_bus)
        self.alarms = bool(alarms)
        self.own_qml = bool(own_qml)
        self.files = dict(files or {})
        self.renderer = renderer
        self.extra_env = dict(env or {})
        refused = sorted(k for k in self.extra_env if k in ENV_PROTECTED)
        if refused:
            raise RigError("a rig's env may not set %s: they keep it apart from the real session" % ", ".join(refused))
        self.sway_config = list(sway_config or [])
        for line in self.sway_config:
            if SWAY_REFUSED.search(line.strip()):
                raise RigError("a rig's sway_config may not hold %r (no exec, include, output or xwayland)" % line)
        for path in self.files:
            if os.path.isabs(path) or ".." in path.split("/"):
                raise RigError("a rig's files go under its scratch dir: %r" % path)
        self.want_shell = bool(start_shell)
        self.keep = bool(keep)
        self.ready_timeout = ready_timeout
        self.attached = attach is not None
        self.dir = os.path.abspath(attach) if attach else None
        self.shots_dir = shots_dir
        self.procs = {}
        self.tools_bin = ""
        self.shell = None
        self.wayland = None
        self.swaysock = None
        self._pointer = None
        self._stopped = False
        self._stopping = False
        self._watchdog = None
        self._shot_n = 0
        self._meta = {}
        # failure_shot: a path. While it is set, a wait that times out
        # saves a screenshot there, so the picture shows the screen as the
        # check failed and not as its cleanup left it (the runner sets it)
        self.failure_shot = None
        self._waits = 0
        self._failure_shots = 0
        if self.attached:
            with open(os.path.join(self.dir, "rig.json")) as f:
                saved = json.load(f)
            self._meta = saved
            self.size, self.scale = tuple(saved["size"]), saved["scale"]
            self.lua, self.network, self.system_bus = saved["lua"], saved["network"], saved["system_bus"]
            self.probe_enabled = saved["probe"]
            self.wayland, self.swaysock = saved["wayland"], saved["swaysock"]
            self.tools_bin = saved["tools_bin"]
            self.pkg = saved.get("pkg")
            self._paths()

    # ---- paths and environment -------------------------------------

    def _paths(self):
        d = self.dir
        self.run_dir = os.path.join(d, "run")
        self.shell_dir = os.path.join(d, "shell")
        self.bin_dir = os.path.join(d, "bin")
        self.home = os.path.join(d, "home")
        self.work_dir = os.path.join(d, "work")
        self.config_path = os.path.join(d, "config", "criticality", "shell.json")
        self.state_dir = os.path.join(d, "state", "criticality")
        self.shell_log = os.path.join(d, "shell.log")
        self.dispatch_log = os.path.join(d, "dispatch.log")
        self.wrapper = os.path.join(d, "crit-shell")
        self.fake = os.path.join(self.shell_dir, "tools", "fake-hyprland.py")
        if not self.shots_dir:
            self.shots_dir = os.path.join(d, "shots")

    def env(self, wayland=True):
        """The environment every rig process runs in."""
        d = self.dir
        e = {k: v for k, v in os.environ.items() if k in ENV_KEEP or k.startswith("LC_")}
        # a check's own variables first: the rig's are laid over them
        e.update(self.extra_env)
        path = [self.bin_dir] + ([self.tools_bin] if self.tools_bin else []) + [os.environ.get("PATH", "")]
        bus = "unix:path=" + os.path.join(self.run_dir, "bus")
        e.update({
            "PATH": ":".join(path),
            "HOME": self.home,
            "XDG_RUNTIME_DIR": self.run_dir,
            "XDG_CONFIG_HOME": os.path.join(d, "config"),
            "XDG_STATE_HOME": os.path.join(d, "state"),
            "XDG_CACHE_HOME": os.path.join(d, "cache"),
            "XDG_DATA_HOME": os.path.join(d, "data"),
            "DBUS_SESSION_BUS_ADDRESS": bus,
            "HYPRLAND_INSTANCE_SIGNATURE": "fake",
            "FAKE_HYPRLAND_LUA": "1" if self.lua else "0",
            "FAKE_HYPRLAND_LOG": self.dispatch_log,
            "PYTHONDONTWRITEBYTECODE": "1",
            "XDG_CURRENT_DESKTOP": "Hyprland",
            "XDG_SESSION_TYPE": "wayland",
            "RIG_DIR": d,
        })
        if not self.system_bus:
            # no system services at all: the private bus stands in
            e["DBUS_SYSTEM_BUS_ADDRESS"] = bus
        elif "DBUS_SYSTEM_BUS_ADDRESS" in os.environ:
            e["DBUS_SYSTEM_BUS_ADDRESS"] = os.environ["DBUS_SYSTEM_BUS_ADDRESS"]
        if self.probe_enabled:
            e["CRITICALITY_RIG"] = "1"
        if wayland and self.wayland:
            e["WAYLAND_DISPLAY"] = self.wayland
            e["SWAYSOCK"] = self.swaysock or ""
        if not e["XDG_RUNTIME_DIR"].startswith(d + os.sep) or "crit-rig-" not in d:
            raise RigError("the rig's XDG_RUNTIME_DIR is not in its scratch dir: " + e["XDG_RUNTIME_DIR"])
        return e

    # ---- start and stop --------------------------------------------

    def __enter__(self):
        self.start()
        return self

    def __exit__(self, *_exc):
        self.stop()
        return False

    def start(self):
        if self.attached:
            return self
        try:
            self._start()
        except BaseException:
            self.stop()
            raise
        return self

    def _spawn(self, name, argv, env, log, **kw):
        out = open(os.path.join(self.dir, log), "ab")
        try:
            p = subprocess.Popen(argv, env=env, stdin=subprocess.DEVNULL, stdout=out, stderr=subprocess.STDOUT,
                                 start_new_session=True, cwd=self.work_dir, **kw)
        finally:
            out.close()
        self.procs[name] = p
        return p

    def _start(self):
        pkg = package(self.own_qml)
        self.pkg = pkg
        need = missing_tools(TOOLS)
        self.tools_bin = nix_tools_bin() if need else ""
        if not self.network:
            netns_prefix()
        self.dir = tempfile.mkdtemp(prefix="crit-rig-", dir=tmp_base())
        with _live_lock:
            _live.add(self)
            _started.append((self.dir, self))
        self._paths()
        # who started it, for `rig.py reap`; and a watchdog that stops the
        # rig when this program dies without stopping it
        with open(os.path.join(self.dir, "owner.json"), "w") as f:
            json.dump({"pid": os.getpid(), "start": start_time(os.getpid())}, f)
        self._watchdog = subprocess.Popen(
            [sys.executable, "-I", os.path.abspath(__file__), "_watch", self.dir], stdin=subprocess.PIPE,
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True, cwd="/",
            env={"PATH": os.environ.get("PATH", ""), "PYTHONDONTWRITEBYTECODE": "1"})
        for sub in ("run", "bin", "home", "work", "config/criticality", "state", "cache", "data", "shots"):
            os.makedirs(os.path.join(self.dir, sub), exist_ok=True)
        os.makedirs(self.shots_dir, exist_ok=True)
        os.chmod(self.run_dir, 0o700)
        self.sync_tree()
        self._install_bin()
        self._write_wrapper()
        self.write_config(self.config, replace=True)
        # Quickshell watches only the desktop-entry folders that are there
        # as it starts
        os.makedirs(os.path.join(self.dir, "data", "applications"), exist_ok=True)
        for path, text in self.files.items():
            full = os.path.join(self.dir, path)
            os.makedirs(os.path.dirname(full), exist_ok=True)
            with open(full, "w") as f:
                f.write(text)

        # the private bus
        conf = os.path.join(self.dir, "bus.conf")
        with open(conf, "w") as f:
            f.write(
                '<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" '
                '"http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">\n<busconfig>\n  <type>session</type>\n'
                "  <listen>unix:path=%s</listen>\n  <policy context=\"default\">\n"
                '    <allow send_destination="*" eavesdrop="true"/>\n    <allow eavesdrop="true"/>\n    <allow own="*"/>\n'
                "  </policy>\n</busconfig>\n" % os.path.join(self.run_dir, "bus")
            )
        bus = self._spawn("dbus", [tool("dbus-daemon"), "--config-file=" + conf, "--nofork"], self.env(wayland=False), "bus.log")
        self.wait_for(lambda: os.path.exists(os.path.join(self.run_dir, "bus")), 20, what="the private bus", proc=bus)

        # headless sway
        scfg = os.path.join(self.dir, "sway.cfg")
        w, h = round(self.size[0] * self.scale), round(self.size[1] * self.scale)
        with open(scfg, "w") as f:
            # no Xwayland: its display would be a socket in the machine's
            # /tmp/.X11-unix, outside the scratch dir
            f.write("xwayland disable\n")
            f.write("output HEADLESS-1 resolution %dx%d scale %s position 0 0\n" % (w, h, self.scale))
            f.write("".join(line + "\n" for line in self.sway_config))
        senv = self.env(wayland=False)
        senv.update({"WLR_BACKENDS": "headless", "WLR_RENDERER": self.renderer, "WLR_LIBINPUT_NO_DEVICES": "1"})
        if self.renderer != "pixman" and os.path.exists("/dev/dri/renderD128"):
            senv["WLR_RENDER_DRM_DEVICE"] = "/dev/dri/renderD128"
        sway = self._spawn("sway", [tool("sway"), "-c", scfg], senv, "sway.log")

        def sockets():
            names = os.listdir(self.run_dir)
            way = [n for n in names if re.fullmatch(r"wayland-\d+", n)]
            ipc = [n for n in names if re.fullmatch(r"sway-ipc\..*\.sock", n)]
            return (way[0], os.path.join(self.run_dir, ipc[0])) if way and ipc else None

        self.wayland, self.swaysock = self.wait_for(sockets, 30, what="sway's sockets", proc=sway)
        self.wait_for(lambda: self._swaymsg("-t", "get_version", check=False).returncode == 0, 20, what="sway's IPC", proc=sway)

        # the fake Hyprland
        fake = self._spawn("hyprland", [sys.executable, "-I", self.fake, "serve"], self.env(), "hyprland.log")
        hypr = os.path.join(self.run_dir, "hypr", "fake")
        self.wait_for(lambda: all(os.path.exists(os.path.join(hypr, s)) for s in (".socket.sock", ".socket2.sock", ".fake-ctl.sock")),
                      20, what="the fake Hyprland", proc=fake)

        self._meta = {"size": self.size, "scale": self.scale, "lua": self.lua, "network": self.network,
                      "system_bus": self.system_bus, "probe": self.probe_enabled, "wayland": self.wayland,
                      "swaysock": self.swaysock, "tools_bin": self.tools_bin, "pkg": pkg, "shell_pid": None}
        self._save_meta()
        if self.want_shell:
            self.start_shell(sync=False)

    def _save_meta(self):
        # rig.json: what Rig(attach=DIR) needs to drive this rig
        tmp = os.path.join(self.dir, "rig.json.tmp")
        with open(tmp, "w") as f:
            json.dump(self._meta, f)
        os.replace(tmp, os.path.join(self.dir, "rig.json"))

    def sync_tree(self):
        """Copy the working tree's QML and assets into the scratch dir (the
        shell runs from the copy, so an edit mid-run changes nothing until
        the next start or restart_shell())."""
        os.makedirs(self.shell_dir, exist_ok=True)
        skip = shutil.ignore_patterns("__pycache__", "*.pyc", "rig")
        for name in TREE:
            dst = os.path.join(self.shell_dir, name)
            if os.path.exists(dst):
                shutil.rmtree(dst)
            shutil.copytree(os.path.join(REPO, name), dst, symlinks=True, ignore=skip if name == "tools" else shutil.ignore_patterns("__pycache__", "*.pyc"))
        shutil.copy2(os.path.join(REPO, "shell.qml"), os.path.join(self.shell_dir, "shell.qml"))

    def _script(self, path, body):
        with open(path, "w") as f:
            f.write(body)
        os.chmod(path, 0o755)

    def _install_bin(self):
        py = sys.executable
        # the fake claude
        shutil.copy2(os.path.join(HERE, "fake_claude.py"), os.path.join(self.dir, "fake_claude.py"))
        self._script(os.path.join(self.bin_dir, "claude"), '#!/bin/sh\nexec "%s" -I "%s" "$@"\n' % (py, os.path.join(self.dir, "fake_claude.py")))
        # and the fake codex, beside it: a tab whose engine is codex runs it
        # behind services/assistant-codex.py
        shutil.copy2(os.path.join(HERE, "fake_codex.py"), os.path.join(self.dir, "fake_codex.py"))
        self._script(os.path.join(self.bin_dir, "codex"), '#!/bin/sh\nexec "%s" -I "%s" "$@"\n' % (py, os.path.join(self.dir, "fake_codex.py")))
        # hyprctl: the fake Hyprland answers under that name
        self._script(
            os.path.join(self.bin_dir, "hyprctl"),
            '#!%s -I\nimport sys\nfake = %r\nsys.argv[0] = "hyprctl"\n'
            'exec(compile(open(fake).read(), fake, "exec"), {"__name__": "__main__", "__file__": fake})\n' % (py, self.fake),
        )
        # journalctl: the journal window's follow is fed by the check
        # (journal.jsonl); every other call reaches the real one
        shutil.copy2(os.path.join(HERE, "fake_journalctl.py"), os.path.join(self.dir, "fake_journalctl.py"))
        self._script(os.path.join(self.bin_dir, "journalctl"), '#!/bin/sh\nexec "%s" -I "%s" "$@"\n' % (py, os.path.join(self.dir, "fake_journalctl.py")))
        # the commands that must not really run
        import stub
        with open(os.path.join(HERE, "stub.py")) as f:
            self._script(os.path.join(self.dir, "stub.py"), "#!%s -I\n" % py + f.read())
        for name in stub.RULES:
            if self.network and name in stub.NETWORK:
                continue
            os.symlink("../stub.py", os.path.join(self.bin_dir, name))

    def _write_wrapper(self):
        # the package's crit-shell (its subcommands; behind it, its PATH,
        # fonts and plugin), pointed at the copy, and at itself as the
        # command the shell starts its apps with
        src = os.path.join(self.pkg, "bin", "crit-shell")
        with open(src) as f:
            text = f.read()
        share = os.path.join(self.pkg, "share", "criticality-shell")
        if "-p " + share not in text or "CRITICALITY_COMMAND=" + src not in text:
            raise RigError("%s does not run `quickshell -p %s`, or does not say what it is: the wrapper has changed" % (src, share))
        self._script(self.wrapper, text.replace(share, self.shell_dir).replace("CRITICALITY_COMMAND=" + src, "CRITICALITY_COMMAND=" + self.wrapper))

    def start_shell(self, sync=True, wait=True):
        """Start the shell (after stop_shell(), or with start_shell=False)."""
        if self.shell_pid():
            raise RigError("the shell is already running")
        if sync:
            self.sync_tree()
        # in a network namespace of its own: what the shell fetches by
        # itself (the weather, exchange rates) has nowhere to go
        argv = ([] if self.network else netns_prefix()) + [self.wrapper]
        self.shell = self._spawn("shell", argv, self.env(), "shell.log")
        self._meta["shell_pid"] = self.shell.pid
        self._save_meta()
        if wait:
            self.wait_ready()
        return self.shell.pid

    def wait_ready(self, timeout=None):
        """Wait until the shell answers IPC (and the probe, when it is on)."""
        def up():
            if self._ipc_raw(["show"], check=False, timeout=15).returncode != 0:
                return False
            if not self.probe_enabled:
                return True
            r = self._ipc_raw(["call", "rig", "probe", "1 + 1"], check=False, timeout=15)
            return r.returncode == 0 and '"value":2' in r.stdout

        try:
            self.wait_for(up, timeout or self.ready_timeout, interval=0.3, what="the shell to answer IPC", proc=self.shell)
        except RigError as e:
            raise RigError("%s\n--- the end of its log ---\n%s" % (e, "\n".join(self.log().splitlines()[-40:])))

    def shell_pid(self):
        """The shell's pid, or None when it is not running."""
        if self.shell is not None and self.shell.poll() is None:
            return self.shell.pid
        if not self.dir:
            return None
        # not a child of this object's: the pid in rig.json (an attached
        # rig, or a shell that another `rig.py restart DIR` started),
        # while that process is still one of the rig's
        try:
            with open(os.path.join(self.dir, "rig.json")) as f:
                pid = json.load(f).get("shell_pid")
        except (OSError, ValueError, TypeError):
            return None
        if pid and (self.shell is None or pid != self.shell.pid) and in_rig(pid, self.run_dir):
            return pid
        return None

    def stop_shell(self, sig="TERM", timeout=20):
        """Send the shell a signal ("TERM", "KILL", "INT", "SEGV", ... or a
        number) and wait for it to be gone. Returns its exit status."""
        signum = sig if isinstance(sig, int) else getattr(signal, "SIG" + sig.upper().replace("SIG", "", 1))
        if self.shell is None or (self.shell.poll() is not None and self.shell_pid()):
            # not a child of this program, so no exit status
            pid = self.shell_pid()
            if pid:
                os.kill(pid, signum)
                try:
                    self.wait_for(lambda: not in_rig(pid, self.run_dir), timeout, what="the shell to be gone")
                except RigError:
                    os.kill(pid, signal.SIGKILL)
                    self.wait_for(lambda: not in_rig(pid, self.run_dir), 10, what="the shell to be gone")
            return None
        if self.shell.poll() is None:
            os.kill(self.shell.pid, signum)
        try:
            return self.shell.wait(timeout)
        except subprocess.TimeoutExpired:
            os.kill(self.shell.pid, signal.SIGKILL)
            return self.shell.wait(10)

    def restart_shell(self, sig="TERM", sync=True):
        """Stop the shell with that signal and start it again from the tree
        as it is now. State and settings files are kept."""
        self.stop_shell(sig)
        return self.start_shell(sync=sync)

    def stop(self):
        """Tear everything down. Safe to call twice, and a signal cannot
        break into it: Ctrl-C and SIGTERM wait until it is done."""
        if self._stopped or self._stopping or self.attached or not self.dir:
            return
        self._stopping = True
        try:
            with _Unbroken():
                self._stop()
                self._stopped = True
        finally:
            self._stopping = False

    def _stop(self):
        if self._pointer:
            try:
                self._pointer.close()
            except Exception:
                pass
            self._pointer = None
        order = ["shell"] + [n for n in reversed(list(self.procs)) if n != "shell"]
        for sig, grace in ((signal.SIGTERM, 5.0), (signal.SIGKILL, 3.0)):
            for name in order:
                p = self.procs.get(name)
                if p is not None and p.poll() is None:
                    try:
                        p.send_signal(sig)
                    except OSError:
                        pass
                    if name == "shell" and sig == signal.SIGTERM:
                        try:
                            p.wait(grace)
                        except subprocess.TimeoutExpired:
                            pass
            end = time.monotonic() + grace
            while time.monotonic() < end and any(p.poll() is None for p in self.procs.values()):
                time.sleep(0.1)
        # what the shell left behind (helpers in their own sessions)
        sweep(self.run_dir)
        with _live_lock:
            _live.discard(self)
        if self.keep:
            # for `rig.py reap`: left behind on purpose
            with open(os.path.join(self.dir, "kept"), "w") as f:
                f.write("kept by --keep or Rig(keep=True); remove this directory when done\n")
        else:
            shutil.rmtree(self.dir, ignore_errors=True)
        # the watchdog last: until here it would still clear up after a kill
        w, self._watchdog = self._watchdog, None
        if w is not None:
            try:
                w.stdin.write(b"k")
                w.stdin.close()
                w.wait(10)
            except (OSError, ValueError, subprocess.TimeoutExpired):
                pass

    # ---- waiting ---------------------------------------------------

    def wait_for(self, predicate, timeout=10, interval=0.1, what=None, proc=None):
        """Call predicate() until it returns something true, and return
        that. RigError after timeout seconds. An exception from predicate
        counts as "not yet" (the last one is named in the error)."""
        end = time.monotonic() + timeout
        last = None
        self._waits += 1
        try:
            while True:
                try:
                    v = predicate()
                    last = None
                    if v:
                        return v
                except (RigError, AssertionError, OSError, ValueError, KeyError, IndexError, TypeError) as e:
                    last = e
                if proc is not None and proc.poll() is not None:
                    raise RigError("%s: the process exited with %s" % (what or "waiting", proc.returncode))
                if time.monotonic() >= end:
                    if self._waits == 1:
                        self.note_failure()
                    raise RigError("timed out after %gs waiting for %s%s" % (timeout, what or getattr(predicate, "__name__", "a condition"),
                                                                               " (last error: %s)" % last if last else ""))
                time.sleep(interval)
        finally:
            self._waits -= 1

    def note_failure(self):
        """Save a screenshot at failure_shot, when that is set: the screen
        as it is at the moment something failed. A later one replaces it.
        Never raises."""
        if not self.failure_shot or self._failure_shots >= 8 or not self.wayland:
            return
        self._failure_shots += 1
        try:
            subprocess.run([tool("grim"), "-o", "HEADLESS-1", self.failure_shot], env=self.env(), stdin=subprocess.DEVNULL,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=30)
        except Exception:
            pass

    def wait_probe(self, expr, want=True, timeout=10):
        """Wait until probe(expr) equals want, or want(value) is true when
        want is a function. Returns the value."""
        seen = []

        def ok():
            v = self.probe(expr)
            seen[:] = [v]
            return (want(v) if callable(want) else v == want) and (True, v)

        try:
            return self.wait_for(ok, timeout, what=expr)[1]
        except RigError as e:
            raise RigError("%s: %s stayed %r" % (e, expr, seen[0] if seen else None))

    def plates(self):
        """Which plates of the frame window are out: {"dashboard": False,
        "launcher": True, ..., "current": "clock"}. The names are those of
        services/Stacking.qml; "popouts" is the bar's panel, and "current"
        says which one it is ("" for none)."""
        return self.probe("root.plates('')")

    def wait_plate(self, name, out=True, timeout=10):
        """Wait until that plate is out (or away). For a panel of the bar
        give its own name: wait_plate("clock")."""
        def ok():
            p = self.plates()
            now = p[name] if name in p and name != "current" else p["current"] == name
            assert now is out, "%s is %s; the plates: %s" % (name, "out" if now else "away", p)
            return True
        self.wait_for(ok, timeout, what="the %s plate to be %s" % (name, "out" if out else "away"))

    def spot(self, key, value, top="null"):
        """Where the middle of the first item on show whose property `key`
        is `value` is, (x, y), or None: rig.spot("text", "CLAUDE CODE").
        It is looked for in the frame window, whose coordinates are the
        screen's, or under `top`, a probe expression for an item; for an
        item of a window of sway's add that window's rect."""
        at = self.probe("root.spot(root.find(%s, %s, %s))" % (top, json.dumps(key), json.dumps(value)))
        return None if at is None else (at[0], at[1])

    def at_rest(self, where, timeout=5, what="it at rest"):
        """What `where()` gives (a spot, a window's rect) once it has given
        the same three times over a quarter of a second. For a click on what
        may still be sliding into its place: a fixed pause is too short on a
        busy machine."""
        def same():
            seen = [where()]
            for _ in range(2):
                time.sleep(0.13)
                seen.append(where())
            return seen[0] if seen[0] and seen[0] == seen[1] == seen[2] else None
        return self.wait_for(same, timeout, what=what)

    def settle(self, seconds=0.3):
        """A plain pause, for an animation to finish before a screenshot."""
        time.sleep(seconds)

    # ---- the shell: IPC, probe, log -----------------------------------

    def _ipc_raw(self, args, check=True, timeout=30):
        try:
            r = subprocess.run([self.wrapper, "ipc"] + [str(a) for a in args], env=self.env(), stdin=subprocess.DEVNULL,
                               stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=timeout)
        except subprocess.TimeoutExpired:
            if check:
                raise RigError("ipc %s: no answer in %ss" % (" ".join(map(str, args)), timeout))
            return subprocess.CompletedProcess(args, 124, "", "timeout")
        if check and r.returncode != 0:
            raise RigError("ipc %s failed (%d): %s" % (" ".join(map(str, args)), r.returncode, ANSI.sub("", r.stderr + r.stdout).strip()))
        return r

    def ipc(self, target, fn, *args):
        """`crit-shell ipc call TARGET FN ARGS...`: what it printed, without
        the last newline. RigError when the call fails (no such target or
        function, wrong arguments). An argument written like a list,
        "[a, b]", is split by Quickshell's command line: avoid the
        brackets."""
        if (target, fn) == ("lock", "lock") and self.dir:
            # written down before the call, and for an attached Rig too:
            # from here on type() and key() refuse (see _wtype)
            with open(os.path.join(self.dir, LOCKED_FLAG), "w"):
                pass
        out = self._ipc_raw(["call", target, fn] + list(args)).stdout
        # Quickshell exits with 0 whatever happened: its complaints are told
        # by their words
        if IPC_FAILED.match(out):
            raise RigError("ipc call %s %s %s: %s" % (target, fn, " ".join(map(str, args)), out.strip()))
        return out[:-1] if out.endswith("\n") else out

    def ipc_show(self):
        """The shell's own IPC listing (`ipc show`): {target: [function
        signatures]}, a signature as the shell prints it: "function
        open(name: string): void"."""
        out = {}
        target = None
        for line in ANSI.sub("", self._ipc_raw(["show"]).stdout).splitlines():
            m = re.match(r"^target (\S+)", line)
            if m:
                target = m.group(1)
                out[target] = []
            elif target and line.strip():
                out[target].append(line.strip())
        return out

    def ipc_functions(self):
        """The same by name only: {target: ["open", "close", ...]}."""
        return {t: [m.group(1) for m in (re.match(r"function (\w+)\(", sig) for sig in sigs) if m] for t, sigs in self.ipc_show().items()}

    def probe(self, expr):
        """Evaluate a JavaScript expression inside the shell, against its
        singletons (qs.services, qs.config, Instruments), and return the
        value (through JSON). ProbeError when it does not compile or
        throws. `root` in an expression is modules/rig/RigProbe.qml, which
        reaches what no singleton holds: root.frame(), root.panel(name),
        root.plates(), root.find(top, key, value), root.spot(item)."""
        if not self.probe_enabled:
            raise RigError("this rig runs without the probe")
        # percent-encoded: the command line would split "[1, 2]" as a list
        text = urllib.parse.quote(expr, safe="")
        if len(text) <= PROBE_PART:
            raw = self.ipc("rig", "probeEncoded", text)
        else:
            # (a long call is lost now and then: modules/rig/RigProbe.qml)
            name = "p%d-%d" % (threading.get_ident(), time.monotonic_ns())
            for i in range(0, len(text), PROBE_PART):
                self.ipc("rig", "probePart", name, text[i:i + PROBE_PART])
            raw = self.ipc("rig", "probeParts", name)
        try:
            answer = json.loads(raw)
        except ValueError:
            raise ProbeError("%s: not JSON: %r" % (expr, raw[:200]))
        if not answer.get("ok"):
            raise ProbeError("%s: %s" % (expr, answer.get("error")))
        return answer.get("value")

    def log(self, since=0):
        """The shell's output so far (stdout and stderr, colours removed),
        from character offset since."""
        try:
            with open(self.shell_log, errors="replace") as f:
                return ANSI.sub("", f.read())[since:]
        except OSError:
            return ""

    def mark(self):
        """Where the log ends now: pass it as `since` later."""
        return len(self.log())

    def log_errors(self, since=0, allow=()):
        """The log lines that look like errors: QML load errors, "is not a
        type", "Property value set multiple times", TypeError and
        ReferenceError lines and the like (ERROR_PATTERNS), but for the
        known noise (ERROR_ALLOW) and any more regexes in allow."""
        allowed = [re.compile(p) for p in list(ERROR_ALLOW) + list(allow)]
        wanted = [re.compile(p) for p in ERROR_PATTERNS]
        out = []
        for line in self.log(since).splitlines():
            if any(p.search(line) for p in wanted) and not any(p.search(line) for p in allowed):
                out.append(line)
        return out

    def log_file(self):
        """The shell's own log file (services/Logging.qml), as text."""
        try:
            with open(os.path.join(self.state_dir, "shell.log"), errors="replace") as f:
                return f.read()
        except OSError:
            return ""

    # ---- settings and state files -------------------------------------

    def read_config(self):
        """The scratch shell.json, as a dict."""
        with open(self.config_path) as f:
            return json.load(f)

    def write_config(self, overrides, replace=False):
        """Lay overrides (a nested dict) over the scratch shell.json and
        write it; the running shell picks the change up. replace=True
        starts again from assets/shell.default.json. The safety keys are
        forced every time. Returns what was written."""
        if replace or not os.path.exists(self.config_path):
            with open(os.path.join(REPO, "assets", "shell.default.json")) as f:
                base = json.load(f)
            base = deep_merge(base, {"assistant": {"command": "claude", "directory": self.work_dir}})
            if not self.alarms:
                base = deep_merge(base, {"alarms": {"disabled": list(ALARM_BOARD)}, "battery": {"followPlatformProfile": False}})
        else:
            base = self.read_config()
        conf = deep_merge(deep_merge(base, overrides), SAFETY)
        conf["idle"]["hosts"] = {}
        # a machine's own entry of hosts is laid over the rest by the shell:
        # it may not set a safety key either, nor take one out with a null
        # (a section that is null, or not an object, goes too: a null
        # section would put every key of it back to its default)
        for entry in (conf.get("hosts") or {}).values():
            for section, keys in SAFETY.items():
                if isinstance(entry, dict) and section in entry and not isinstance(entry[section], dict):
                    del entry[section]
                if isinstance(entry, dict) and isinstance(entry.get(section), dict):
                    for key in keys:
                        entry[section].pop(key, None)
        tmp = self.config_path + ".tmp"
        with open(tmp, "w") as f:
            json.dump(conf, f, indent=4)
            f.write("\n")
        os.replace(tmp, self.config_path)
        return conf

    def state_path(self, name):
        """A file in the shell's state dir ($XDG_STATE_HOME/criticality)."""
        return os.path.join(self.state_dir, name)

    def read_state(self, name, default=None):
        """A state file: parsed when its name ends in .json, else text.
        default when it is missing or half written."""
        try:
            with open(self.state_path(name)) as f:
                return json.load(f) if name.endswith(".json") else f.read()
        except (OSError, ValueError):
            return default

    def write_state(self, name, data):
        """Write a state file: a dict or list as JSON, a str as it is."""
        path = self.state_path(name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path + ".tmp", "w") as f:
            f.write(data if isinstance(data, str) else json.dumps(data, indent=1))
        os.replace(path + ".tmp", path)
        return path

    # ---- the fake Hyprland ---------------------------------------------

    def ctl(self, *args):
        """`fake-hyprland.py ctl ARGS...` (workspace 3, special scratch,
        client 3 CLASS TITLE PID, focus ADDRESS, ...): what it printed."""
        r = subprocess.run([sys.executable, "-I", self.fake, "ctl"] + [str(a) for a in args], env=self.env(),
                           stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=20)
        if r.returncode != 0:
            raise RigError("ctl %s failed: %s" % (" ".join(map(str, args)), r.stdout.strip()))
        # every ctl command answers something ("ok", an address). Nothing
        # at all is the fake's control thread dead of a bad argument, and
        # then no later call works either
        if not r.stdout.strip():
            raise RigError("ctl %s: no answer: the fake Hyprland's control thread has died (a bad argument, now or earlier?); "
                           "see hyprland.log in the scratch dir" % " ".join(map(str, args)))
        return r.stdout.strip()

    def hyprctl(self, *args):
        """`hyprctl ARGS...` against the fake Hyprland: what it printed."""
        r = subprocess.run([os.path.join(self.bin_dir, "hyprctl")] + [str(a) for a in args], env=self.env(),
                           stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=20)
        return r.stdout.strip()

    def dispatches(self, since=0):
        """Every dispatch the fake Hyprland was sent, a line each, from
        index since."""
        try:
            with open(self.dispatch_log) as f:
                return f.read().splitlines()[since:]
        except OSError:
            return []

    # ---- stand-in commands ----------------------------------------------

    def claude_calls(self):
        """The prompts the fake claude was sent: [{"args": [...], "text": ...}]."""
        return self._json_lines(os.path.join(self.dir, "claude.log"))

    def codex_calls(self):
        """What the fake codex was sent (services/assistant-codex.py talks to
        it): [{"args": [...], "method": ..., "params": {...}}]."""
        return self._json_lines(os.path.join(self.dir, "codex.log"))

    def stub_calls(self, cmd=None):
        """The calls of the stand-in commands (systemctl, loginctl, curl,
        xdg-open, ...): [{"cmd": ..., "args": [...], "passed": bool}]."""
        calls = self._json_lines(os.path.join(self.dir, "stubs.log"))
        return [c for c in calls if cmd is None or c["cmd"] == cmd]

    @staticmethod
    def _json_lines(path):
        try:
            with open(path) as f:
                return [json.loads(line) for line in f if line.strip()]
        except OSError:
            return []

    # ---- keyboard --------------------------------------------------------

    def locked(self):
        """True once this rig was locked through its own IPC (`lock lock`).
        It stays so: a rig cannot be unlocked."""
        return bool(self.dir) and os.path.exists(os.path.join(self.dir, LOCKED_FLAG))

    def _wtype(self, args):
        # the one way from a rig to the real account: the lock screen's
        # passkey goes to PAM (pam_unix), which a scratch HOME does not
        # change
        if self.locked():
            raise RigError("no key is sent to a locked rig: a passkey typed there would go to the real PAM for the real user")
        # F24 first: a wtype run loses its first key while sway takes in the
        # new keyboard, and nothing in the shell is bound to F24
        r = subprocess.run([tool("wtype"), "-k", "F24", "-s", "90"] + args, env=self.env(), stdin=subprocess.DEVNULL,
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=120)
        if r.returncode != 0:
            raise RigError("wtype failed: " + r.stdout.strip())
        time.sleep(0.05)

    def type(self, text, delay_ms=15, enter=False):
        """Type text into whatever has the keyboard. enter=True ends with
        Return in the same run."""
        self._wtype(["-d", str(int(delay_ms)), "--", text] if not enter else ["-d", str(int(delay_ms)), text, "-s", "80", "-k", "Return"])

    def key(self, *keys):
        """Press keys one after another. A key is an XKB name ("Return",
        "Escape", "Tab", "Down", "a"), with modifiers in front when wanted:
        "ctrl+shift+Tab", "alt+F4", "super+a"."""
        args = []
        names = {"super": "logo", "win": "logo", "control": "ctrl", "meta": "alt"}
        for k in keys:
            parts = k.split("+") if len(k) > 1 else [k]
            mods = [names.get(m.lower(), m.lower()) for m in parts[:-1]]
            # a short pause each side of the key, so the modifier's own
            # event is in before it and out after it
            for m in mods:
                args += ["-M", m, "-s", "25"]
            args += ["-k", parts[-1]]
            for m in reversed(mods):
                args += ["-s", "25", "-m", m]
            args += ["-s", "40"]
        self._wtype(args)

    def key_until(self, keys, predicate, timeout=4, tries=3, what=None):
        """Press keys (one name or a list), then wait for predicate() as
        wait_for does. Once in some hundred runs a key sent with wtype
        does not arrive; when nothing has happened after timeout seconds
        the keys are pressed again, up to `tries` times in all. Use it for
        a key whose effect can be waited for; not for one that would undo
        itself when it did arrive late."""
        keys = [keys] if isinstance(keys, str) else list(keys)
        for attempt in range(tries):
            self.key(*keys)
            try:
                self._waits += 1
                try:
                    return self.wait_for(predicate, timeout, what=what)
                finally:
                    self._waits -= 1
            except RigError as e:
                if attempt == tries - 1:
                    self.note_failure()
                    raise RigError("%s (%s pressed %d times)" % (e, "+".join(keys) if len(keys) == 1 else " ".join(keys), tries))

    # ---- pointer ---------------------------------------------------------

    @property
    def pointer(self):
        """The rig's mouse (vptr.VirtualPointer): move, click, press,
        release, glide, drag, wheel, scroll. Logical pixels."""
        if self._pointer is None:
            self._pointer = VirtualPointer(os.path.join(self.run_dir, self.wayland), self.size[0], self.size[1])
        return self._pointer

    def move(self, x, y):
        """Put the pointer at x, y (a hover)."""
        self.pointer.move(x, y)

    def click(self, x=None, y=None, button="left"):
        """Click at x, y (or where the pointer is): "left", "right", "middle"."""
        self.pointer.click(x, y, button)

    def drag(self, start, end, button="left", steps=12):
        """Press at start (x, y), glide to end, release."""
        self.pointer.drag(start, end, button, steps)

    def wheel(self, notches=1, horizontal=False):
        """Mouse wheel notches where the pointer is; positive is down."""
        self.pointer.wheel(notches, horizontal)

    # ---- pictures and windows ---------------------------------------------

    def shot(self, name=None):
        """Save a screenshot as NAME.png in shots_dir; returns its path."""
        if not name:
            self._shot_n += 1
            name = "shot-%02d" % self._shot_n
        path = os.path.join(self.shots_dir, re.sub(r"[^A-Za-z0-9._-]+", "_", name) + ".png")
        r = subprocess.run([tool("grim"), "-o", "HEADLESS-1", path], env=self.env(), stdin=subprocess.DEVNULL,
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=60)
        if r.returncode != 0:
            raise RigError("grim failed: " + r.stdout.strip())
        return path

    def image(self, region=None):
        """The screen (or region = (x, y, w, h) in logical pixels) as an
        Image: pixel(), count(), has(), colours(), mean(), diff(), bbox(),
        crop(). Its own pixels are logical pixels times the scale."""
        args = [tool("grim"), "-t", "ppm"]
        args += ["-g", "%d,%d %dx%d" % tuple(region)] if region else ["-o", "HEADLESS-1"]
        r = subprocess.run(args + ["-"], env=self.env(), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=60)
        if r.returncode != 0:
            raise RigError("grim failed: " + r.stderr.decode(errors="replace").strip())
        return Image.from_ppm(r.stdout)

    def pixel(self, x, y):
        """(r, g, b) of the screen at logical x, y."""
        return self.image((int(x), int(y), 1, 1)).pixel(0, 0)

    def wait_still(self, region=None, timeout=15, interval=0.35, tolerance=0, slack=0):
        """Wait until the screen (or region) has stopped changing: two
        pictures `interval` apart differ in no more than `slack` pixels,
        a channel counted as changed past `tolerance`. Returns the last
        picture. The bar's clock and gauges never stand still: give a
        region, or view() for the screen without the bar."""
        last = [self.image(region)]

        def same():
            time.sleep(interval)
            now = self.image(region)
            was, last[0] = last[0], now
            return now.diff(was, tolerance) <= slack

        self.wait_for(same, timeout, interval=0.01, what="the picture to stand still")
        return last[0]

    def view(self):
        """The screen without the bar's strip (its clock and gauges move
        every second), as a region for image() and wait_still()."""
        side, width = self.probe("(n => [Tokens.bar.sideOn(n), Tokens.bar.widthOn(n)])(Quickshell.screens[0]?.name ?? '')")
        w, h = self.size
        strip = int(width) + 8
        if side == "right":
            return (0, 0, w - strip, h)
        if side == "top":
            return (0, strip, w, h - strip)
        if side == "bottom":
            return (0, 0, w, h - strip)
        return (strip, 0, w - strip, h)

    def _swaymsg(self, *args, check=True):
        r = subprocess.run([tool("swaymsg"), "-s", self.swaysock] + list(args), env=self.env(), stdin=subprocess.DEVNULL,
                           stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=20)
        if check and r.returncode != 0:
            raise RigError("swaymsg %s failed: %s" % (" ".join(args), (r.stderr or r.stdout).strip()))
        return r

    def swaymsg(self, *args):
        """Run a sway command on the rig's sway: what it printed."""
        return self._swaymsg(*args).stdout

    def windows(self):
        """The toplevel windows sway holds (the shell's own windows, and
        any client a check starts): [{"title", "app_id", "pid", "rect":
        (x, y, w, h), "focused", "floating", "visible"}]. Layer surfaces
        (the bar, the drawers, popups) are not windows: probe for those."""
        tree = json.loads(self._swaymsg("-t", "get_tree", "-r").stdout)
        out = []

        def walk(node, floating):
            for key, fl in (("nodes", floating), ("floating_nodes", True)):
                for child in node.get(key, []):
                    walk(child, fl)
            if node.get("pid") and node.get("type") in ("con", "floating_con"):
                r = node["rect"]
                out.append({"title": node.get("name") or "", "app_id": node.get("app_id") or "", "pid": node["pid"],
                            "rect": (r["x"], r["y"], r["width"], r["height"]), "focused": bool(node.get("focused")),
                            "floating": floating or node.get("type") == "floating_con", "visible": bool(node.get("visible"))})

        walk(tree, False)
        return out

    def usable_area(self):
        """What sway leaves to windows after the shell's exclusive zones
        (the bar and the frame): (x, y, w, h)."""
        r = json.loads(self._swaymsg("-t", "get_workspaces").stdout)[0]["rect"]
        return (r["x"], r["y"], r["width"], r["height"])

    def notify(self, summary, body="", urgency=None, timeout=20000, app="rig"):
        """Send a desktop notification on the rig's own bus (and no
        other); returns its id. urgency: 0 low, 1 normal, 2 critical."""
        bus = self.env()["DBUS_SESSION_BUS_ADDRESS"]
        hints = "dict:string:variant:" + ("urgency,byte:%d" % urgency if urgency is not None else "")
        r = subprocess.run(
            [tool("dbus-send"), "--bus=" + bus, "--print-reply=literal", "--dest=org.freedesktop.Notifications",
             "/org/freedesktop/Notifications", "org.freedesktop.Notifications.Notify",
             "string:" + app, "uint32:0", "string:", "string:" + summary, "string:" + body, "array:string:", hints, "int32:%d" % timeout],
            env=self.env(), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=20)
        if r.returncode != 0:
            raise RigError("dbus-send failed: " + r.stdout.strip())
        return int(r.stdout.split()[-1])

    def spawn(self, argv, name=None):
        """Start a client of your own on the rig's desktop (a terminal, a
        test window). It is stopped with the rig. Returns the Popen."""
        name = name or "client-%d" % len(self.procs)
        return self._spawn(name, list(argv), self.env(), name + ".log")


def _cli(argv):
    if len(argv) < 2 or argv[1] in ("-h", "--help", "help"):
        print(__doc__)
        return 0
    cmd = argv[1]
    if cmd == "_watch":
        return _watch(argv[2])
    if cmd == "_sandbox":
        try:
            _sandbox(argv[2:])
        except OSError as e:
            print("rig sandbox: %s" % (e.strerror or e), file=sys.stderr)
            return 126
    if cmd == "reap":
        if not reap(print):
            print("nothing to reap under " + tmp_base())
        return 0
    if cmd == "up":
        opts = {}
        rest = argv[2:]
        while rest:
            a = rest.pop(0)
            if a == "--size":
                opts["size"] = tuple(int(v) for v in rest.pop(0).lower().split("x"))
            elif a == "--scale":
                opts["scale"] = float(rest.pop(0))
            elif a == "--classic":
                opts["lua"] = False
            elif a == "--config":
                opts["config"] = json.loads(rest.pop(0))
            else:
                print("unknown option " + a, file=sys.stderr)
                return 2
        try:
            reexec_with_tools(names=TOOLS)
        except RigError as e:
            print("rig: %s" % e, file=sys.stderr)
            return 2
        install_signal_handlers()
        with Rig(**opts) as rig:
            print("rig up in %s (shell pid %s); Ctrl-C stops it" % (rig.dir, rig.shell_pid()), flush=True)
            try:
                while rig.shell_pid():
                    time.sleep(0.5)
                print("the shell has exited")
            except KeyboardInterrupt:
                pass
        return 0
    if len(argv) < 3:
        print(__doc__)
        return 2
    if cmd == "down":
        d = os.path.abspath(argv[2])
        run_dir = os.path.join(d, "run")
        if not os.path.basename(d).startswith("crit-rig-") or not os.path.isdir(run_dir):
            print("not a rig's scratch dir: " + d, file=sys.stderr)
            return 2
        sweep(run_dir)
        left = len(pids_of(run_dir))
        if not left:
            shutil.rmtree(d, ignore_errors=True)
        print("stopped; %d left%s" % (left, "" if left else "; %s removed" % d))
        return 0
    rig = Rig(attach=argv[2])
    if cmd == "ipc":
        print(rig.ipc(*argv[3:]))
    elif cmd == "probe":
        print(json.dumps(rig.probe(" ".join(argv[3:]))))
    elif cmd == "shot":
        print(rig.shot(argv[3] if len(argv) > 3 else None))
    elif cmd == "ctl":
        print(rig.ctl(*argv[3:]))
    elif cmd == "errors":
        print("\n".join(rig.log_errors()))
    elif cmd == "restart":
        rig.stop_shell(argv[3] if len(argv) > 3 else "TERM")
        print("shell pid %s" % rig.start_shell())
    else:
        print(__doc__)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(_cli(sys.argv))
