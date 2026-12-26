# tools/rig/checks/check_crash.py
"""A shell that crashes comes back: Quickshell starts it again, whichever of
the new shell and the crash reporter reads the crash record first."""

import glob
import os
import resource
import signal
import subprocess
import time

RIG = {"group": "crash"}

# Quickshell's record for starting a crashed shell again, and how much of a
# file one read of its (QIODevice's buffer) takes
RECORD = "/memfd:quickshell:instance_info"
BLOCK = 16384


def record_of(pid):
    """The path of that shell's crash record, under /proc."""
    d = "/proc/%d/fd" % pid
    for fd in os.listdir(d):
        try:
            if os.readlink(os.path.join(d, fd)).startswith(RECORD):
                return os.path.join(d, fd)
        except OSError:
            pass
    raise AssertionError("the shell holds no %s: Quickshell's crash handler has changed (plugin/src/crashinfo.h)" % RECORD)


def shells_of(rig):
    """The pids of the shells Quickshell lists in the rig."""
    out = subprocess.run([rig.wrapper, "list", "--all"], env=rig.env(), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                         stderr=subprocess.STDOUT, text=True, timeout=30).stdout
    return [int(line.split()[-1]) for line in out.splitlines() if "Process ID:" in line]


def check_record_read_twice(rig):
    """Two readers of the crash record that share its offset, the second
    after the first, both get the shell's config path."""
    # (opening it through /proc gives a file of our own, with its own offset)
    fd = os.open(record_of(rig.shell_pid()), os.O_RDONLY)
    try:
        first, second = os.read(fd, BLOCK), os.read(fd, BLOCK)
    finally:
        os.close(fd)
    path = os.path.join(rig.shell_dir, "shell.qml").encode("utf-16-be")
    assert path in first, "no config path in the record: %r" % first[:400]
    assert second == first, "the second reader gets %d bytes, not the record: a crashed shell may not come back" % len(second)


def check_comes_back(rig):
    """A shell older than 10 s that gets a SIGSEGV is started again, twice
    over: one shell, in the same process, and a crash report that names it."""
    pid = rig.shell_pid()
    # no core file of it (a limit of 1 is "none" for a core_pattern that is
    # a program): the machine keeps those of real crashes
    resource.prlimit(pid, resource.RLIMIT_CORE, (1, resource.prlimit(pid, resource.RLIMIT_CORE)[1]))
    config = os.path.join(rig.shell_dir, "shell.qml")
    for _ in range(2):
        # (Quickshell leaves a shell that crashes sooner down)
        time.sleep(11)
        since = rig.mark()
        os.kill(pid, signal.SIGSEGV)
        rig.wait_for(lambda: 'Launching config: "' in rig.log(since), 20, what="Quickshell to start the shell again", proc=rig.shell)
        assert 'Launching config: "%s"' % config in rig.log(since), "\n".join(rig.log(since).splitlines()[:12])
        rig.wait_ready(60)
        assert rig.shell_pid() == pid, "the shell's pid was %s and is %s" % (pid, rig.shell_pid())
        # its report, written by the other reader
        reports = os.path.join(rig.dir, "cache", "quickshell", "crashes", "**", "report.txt")

        def reported():
            found = glob.glob(reports, recursive=True)
            assert len(found) == 1, found
            with open(found[0]) as f:
                text = f.read()
            assert "Config Path: " + config + "\n" in text, text[-3000:]
            os.remove(found[0])
            return True
        rig.wait_for(reported, 20, what="the crash report")
        shells = shells_of(rig)
        assert shells == [pid], "the shells running: %s, not %s alone" % (shells, pid)
