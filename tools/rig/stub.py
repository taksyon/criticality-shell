# tools/rig/stub.py
"""Stand-ins for the commands a rig's shell must never really run: the ones
that sleep, lock or switch off the machine, change the backlight or the
radios, open a browser, use the network, or rebuild the system.

The rig copies this file into its scratch dir and puts it on PATH under
each name in RULES. A call is written to stubs.log beside the copy, a JSON
line each ({"cmd": ..., "args": [...], "passed": true|false}). A call that
only reads (systemctl status, loginctl list-sessions, brightnessctl get) is
passed on to the real command further down PATH; the rest end here.
ddcutil ends here even when it reads: see ddcutil() for its made-up monitors.
"""

import json
import os
import sys
import time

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
    # (ddcutil never: it would talk to the monitors of the real desk, and
    # write to them. Its stand-ins are in ddcutil() below.)
    if name == "libinput":
        # (never the real touchpad: a hand on it is no part of a check)
        return "record" not in args
    if name == "rfkill":
        return not {"block", "unblock", "toggle"} & set(args)
    return False


def dconf(args):
    """dconf on a store of its own, dconf.json beside the stand-in ({key:
    value}, for a check to fill in and read): the rig's bus has no dconf
    service, and the real one is the user's desktop."""
    path = os.path.join(HERE, "dconf.json")
    try:
        with open(path) as f:
            store = json.load(f)
    except (OSError, ValueError):
        store = {}
    if args[:1] == ["read"] and len(args) == 2:
        if args[1] in store:
            print(store[args[1]])
        return 0
    if args[:1] == ["write"] and len(args) == 3:
        store[args[1]] = args[2]
    elif args[:1] == ["reset"] and len(args) == 2:
        store.pop(args[1], None)
    else:
        return 1
    with open(path + ".new", "w") as f:
        json.dump(store, f)
    os.replace(path + ".new", path)
    return 0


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
    # (answered by dconf() above)
    "dconf": 0,
    # the link window (services/Links.qml): never the machine's own Firefox
    "firefox": 0,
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


def ddcutil(args):
    """The monitors a check has left beside the stand-in, in the file
    `ddcutil-monitors` ({"DP-1": {"bus": 8, "value": 50}}): found by
    `detect`, read by `getvcp` (after its "reads" seconds, if it has them),
    set by `setvcp`, which takes the file's "takes" seconds and fails only
    then for one "asleep". With no such file, none."""
    path = os.path.join(HERE, "ddcutil-monitors")
    try:
        with open(path) as f:
            told = json.load(f)
    except (OSError, ValueError):
        return 0
    screens = told["screens"]
    if "detect" in args:
        for name, m in screens.items():
            print(f"Display\n   I2C bus:          /dev/i2c-{m['bus']}\n   DRM connector:    card1-{name}")
        return 0
    bus = args[args.index("--bus") + 1] if "--bus" in args else ""
    mine = next((m for m in screens.values() if str(m["bus"]) == bus), None)
    if "setvcp" in args:
        time.sleep(told.get("takes", 0))
    if mine is None or mine.get("asleep"):
        return 1
    if "getvcp" in args:
        time.sleep(mine.get("reads", 0))
        print(f"VCP 10 C {mine['value']} 100")
    elif "setvcp" in args:
        with open(os.path.join(HERE, f"ddcutil-set-{bus}"), "a") as f:
            f.write(args[-1] + "\n")
    return 0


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
    if name == "ddcutil":
        return ddcutil(args)
    if name == "dconf":
        return dconf(args)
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
