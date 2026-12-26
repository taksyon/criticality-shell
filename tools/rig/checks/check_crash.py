# tools/rig/checks/check_crash.py
"""A shell that crashes comes back: Quickshell starts it again, whichever of
the new shell and the crash reporter reads the crash record first, and its
crash handler has the stack it needs."""

import ctypes
import glob
import os
import resource
import signal
import struct
import subprocess
import sys
import time

from rig import Skip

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


# ---- the handler's stack: ptrace, as the rig's shell is our child -------------

SEIZE, CONT, STEP, TO_SYSCALL, GETREGS, DETACH = 0x4206, 7, 9, 24, 12, 17
SYSGOOD = 1
EXECVE = 59


class Regs(ctypes.Structure):
    """x86-64's user_regs_struct."""
    _fields_ = [(n, ctypes.c_ulonglong) for n in (
        "r15 r14 r13 r12 rbp rbx r11 r10 r9 r8 rax rcx rdx rsi rdi orig_rax rip cs eflags rsp ss "
        "fs_base gs_base ds es fs gs").split()]


def _ptrace(what, pid, addr=0, data=0):
    libc = ctypes.CDLL(None, use_errno=True)
    libc.ptrace.argtypes = [ctypes.c_long, ctypes.c_long, ctypes.c_void_p, ctypes.c_void_p]
    libc.ptrace.restype = ctypes.c_long
    if libc.ptrace(what, pid, addr, data) == -1:
        e = ctypes.get_errno()
        raise OSError(e, "ptrace %d: %s" % (what, os.strerror(e)))


def _stopped(pid, end):
    """The signal the traced thread next stops with."""
    while time.monotonic() < end:
        got, status = os.waitpid(pid, os.WNOHANG | 0x40000000)  # __WALL
        if got:
            assert os.WIFSTOPPED(status), "the shell ended in its crash handler: status %#x" % status
            return os.WSTOPSIG(status)
        time.sleep(0.0002)
    raise AssertionError("the shell's crash handler did not get to the new shell")


def handler_stack(pid):
    """SIGSEGV to that shell, followed to where its crash handler starts the
    new shell: the size of the stack the handler was given, how much of it
    was used, and whether the page under it is closed. The shell goes on by
    itself then."""
    end = time.monotonic() + 60
    regs = Regs()

    def look():
        _ptrace(GETREGS, pid, 0, ctypes.addressof(regs))
        return regs

    _ptrace(SEIZE, pid, 0, SYSGOOD)
    try:
        # (the main thread is given it, as long as it is not stopped)
        os.kill(pid, signal.SIGSEGV)
        sig = _stopped(pid, end)
        while sig != signal.SIGSEGV:
            _ptrace(CONT, pid, 0, sig)
            sig = _stopped(pid, end)
        # one step takes the signal in: at the handler's first instruction,
        # its third argument the ucontext_t, which has the stack_t
        _ptrace(STEP, pid, 0, sig)
        _stopped(pid, end)
        with open("/proc/%d/mem" % pid, "rb") as mem:
            mem.seek(look().rdx + 16)
            base, _flags, size = struct.unpack("QixxxxQ", mem.read(24))
            top = base + size
            assert base <= regs.rsp < top, "the handler is not on the signal stack"
            deepest = regs.rsp
            while True:
                _ptrace(TO_SYSCALL, pid)
                _stopped(pid, end)
                deepest = min(deepest, look().rsp)
                if regs.orig_rax == EXECVE:
                    break
            # (what it wrote below that between two calls: a new page is all
            # noughts)
            mem.seek(base)
            deepest = min(deepest, top - len(mem.read(size).lstrip(b"\0")))
        with open("/proc/%d/maps" % pid) as f:
            closed = any("-%x ---p" % base in line for line in f)
        return size, top - deepest, closed
    finally:
        try:
            _ptrace(DETACH, pid)
        except OSError:
            pass


def check_handler_has_its_stack(rig):
    """The crash handler runs on a stack of the plugin's with room to spare
    and a closed page under it, not on the small one Quickshell takes from
    the heap."""
    if os.uname().machine != "x86_64" or not sys.platform.startswith("linux"):
        raise Skip("reads x86-64 registers")
    pid = rig.shell_pid()
    resource.prlimit(pid, resource.RLIMIT_CORE, (1, resource.prlimit(pid, resource.RLIMIT_CORE)[1]))
    time.sleep(11)
    since = rig.mark()
    size, used, closed = handler_stack(pid)
    rig.wait_for(lambda: 'Launching config: "' in rig.log(since), 20, what="Quickshell to start the shell again", proc=rig.shell)
    rig.wait_ready(60)
    # (the next check counts the reports)
    folder = os.path.join(rig.dir, "cache", "quickshell", "crashes")
    for path in rig.wait_for(lambda: glob.glob(os.path.join(folder, "**", "report.txt"), recursive=True), 20, what="the crash report"):
        os.remove(path)
    assert used * 2 < size, "the handler used %d bytes, of a stack of %d" % (used, size)
    assert closed, "no closed page under the handler's stack"
    return "%d KB used of %d" % (used // 1024, size // 1024)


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
