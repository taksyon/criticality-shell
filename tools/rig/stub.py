# tools/rig/stub.py
"""Stand-ins for the commands a rig's shell must never really run: the ones
that sleep, lock or switch off the machine, change the backlight or the
radios, open a browser, use the network, or rebuild the system.

The rig copies this file into its scratch dir and puts it on PATH under
each name in RULES. A call is written to stubs.log beside the copy, a JSON
line each ({"cmd": ..., "args": [...], "passed": true|false}). A call that
only reads (systemctl status, loginctl list-sessions, brightnessctl get) is
passed on to the real command further down PATH; the rest end here.
"""

import json
import os
import sys

HERE = os.path.dirname(os.path.realpath(__file__))

SYSTEMCTL_READS = {
    "list-units", "list-unit-files", "list-timers", "list-sockets", "list-jobs", "list-dependencies",
    "status", "show", "cat", "is-active", "is-enabled", "is-failed", "is-system-running", "get-default",
}
LOGINCTL_READS = {
    "list-sessions", "list-users", "list-seats", "session-status", "show-session", "user-status",
    "show-user", "seat-status", "show-seat",
}


def verb(args):
    for a in args:
        if not a.startswith("-"):
            return a
    return ""


def active(name, args):
    """A user unit a check has said runs (a line of active-units beside the
    stand-in): `systemctl is-active` says yes for it here, as the rig's
    shell has no user manager to ask."""
    if name != "systemctl" or verb(args) != "is-active":
        return False
    try:
        with open(os.path.join(HERE, "active-units")) as f:
            units = {line.strip() for line in f if line.strip()}
    except OSError:
        return False
    return any(a in units for a in args)


def reads(name, args):
    """True when the call changes nothing and may reach the real command."""
    if name == "systemctl":
        return verb(args) in SYSTEMCTL_READS | {""}
    if name == "loginctl":
        return verb(args) in LOGINCTL_READS | {""}
    if name == "brightnessctl":
        return not {"set", "s"} & set(args)
    if name == "ddcutil":
        return "setvcp" not in args
    if name == "libinput":
        # (never the real touchpad: a hand on it is no part of a check)
        return "record" not in args
    if name == "rfkill":
        return not {"block", "unblock", "toggle"} & set(args)
    return False


# name: the exit status of a call that ends here
RULES = {
    "systemctl": 0,
    "loginctl": 0,
    "brightnessctl": 0,
    "ddcutil": 0,
    "rfkill": 0,
    "libinput": 0,
    "shutdown": 0,
    "reboot": 0,
    "poweroff": 0,
    "halt": 0,
    "hyprlock": 0,
    "hyprshutdown": 0,
    "xdg-open": 0,
    # `uwsm check is-active` must say no
    "uwsm": 1,
    # no unit of the real user manager, ever: the assistant's host
    # (services/assistant-host.py) then starts by its own double fork
    "systemd-run": 1,
    # the update panel's and the plant room's commands (updates.rebuild,
    # updates.switchGeneration, ...), refused as sudo with no password
    # would be: nothing of the real system is rebuilt from a rig
    "sudo": 1,
    "nixos-rebuild": 1,
    "home-manager": 1,
    # curl's "could not connect"
    "curl": 7,
    "wget": 4,
}
NETWORK = ("curl", "wget")


def main():
    name = os.path.basename(sys.argv[0])
    args = sys.argv[1:]
    passed = reads(name, args) and not active(name, args)
    try:
        with open(os.path.join(HERE, "stubs.log"), "a") as log:
            log.write(json.dumps({"cmd": name, "args": args, "passed": passed}) + "\n")
    except OSError:
        pass
    if active(name, args):
        return 0
    if name == "libinput" and not passed:
        # a recording a check has left beside the stand-in
        try:
            with open(os.path.join(HERE, "libinput-record")) as f:
                sys.stdout.write(f.read())
        except OSError:
            pass
    if passed:
        mine = os.path.join(HERE, "bin")
        for d in os.environ.get("PATH", "").split(":"):
            real = os.path.join(d, name)
            if d and os.path.realpath(d) != os.path.realpath(mine) and os.access(real, os.X_OK):
                os.execv(real, [name] + args)
        return 127
    return RULES.get(name, 0)


if __name__ == "__main__":
    sys.exit(main())
