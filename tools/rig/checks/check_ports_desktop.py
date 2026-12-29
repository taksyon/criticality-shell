# tools/rig/checks/check_ports_desktop.py
"""The port map of machines that are no laptops (the plugin's portdesk,
portleaders and DeskCalibration, modules/hardware/PortDesk and its wizard),
on made-up ones, each a /sys and a /proc of files (check_ports.Machine):
how one is drawn, its parts and which port is on which, a card taken out or
put in, layouts that last and that others can use, what an older layout
keeps, what is never asked to be unplugged (all but what is known to do no harm), the round behind the machine,
the draft, the labels, and a whole calibration with the pointer."""

import json
import os
import random
import shutil
import subprocess
import sys

from check_ports import A, MAP, PANE, Machine, _cross, _good_machine
from check_ports import _back as _laptop_back

RIG = {"group": "ports", "timeout": 200, "split": 4}

WIZ = "Ports.deskWizard"
BOARD = ("RIGROCK", "B9 Rig Pro")
BLANK = ("System manufacturer", "System Product Name", "System Version")
SLOT1 = "0000:00:01.0/0000:01:00.0"
SLOT2 = "0000:00:1c.0/0000:03:00.0"
KEYS = "10000 0 0 0 0 0 1000000 0 0 fffffffffffffffe"
# an input device's keys and ways to move: letters; a mouse; louder, softer, mute
INPUTS = {"keyboard": (KEYS, "0"), "mouse": ("ff0000 0 0 0 0", "103"), "volume": ("e000000000000 0", "0")}
# a USB interface's class, subclass and protocol
FACES = {"hub": "09 00 00", "hid": "03 00 00", "storage": "08 06 50", "sound": "01 01 00", "video": "0e 01 00",
         "bluetooth": "e0 01 01", "net": "ff ff 00", "own": "ff 00 00", "boot": "03 01 01", "printer": "07 01 02"}


class Desk(Machine):
    """A desktop of files: PCI devices by their path from the root, and
    what is on them."""

    def __init__(self, rig, name, dmi=BLANK, board=BOARD, chassis=3):
        super().__init__(rig, "desk-" + name, dmi, chassis)
        for f, v in zip(("board_vendor", "board_name"), board or ()):
            self.write("sys/class/dmi/id/" + f, v)
        self.inputs = 0
        self.mounts = []

    def pci(self, path, vendor, device, sub=("1849", "0001"), kind="0c0330"):
        base = "sys/devices/pci0000:00/%s/" % path
        for f, v in (("vendor", vendor), ("device", device), ("subsystem_vendor", sub[0]), ("subsystem_device", sub[1]), ("class", kind)):
            self.write(base + f, "0x" + v)

    def usb(self, number, side, path=A):
        self.bus(number, side, path.split("/")[-1], "/".join(["pci0000:00"] + path.split("/")[:-1]))

    def screen(self, path, card, name, on, called=None):
        real = "sys/devices/pci0000:00/%s/drm/card%d/card%d-%s" % (path, card, card, name)
        self.write(real + "/status", "connected" if on else "disconnected")
        with open(self.path(real, "edid"), "wb") as f:
            if called:
                f.write(bytes([0, 255, 255, 255, 255, 255, 255, 0]) + bytes(46) + bytes([0, 0, 0, 0xfc, 0])
                        + called.encode().ljust(13, b"\n") + bytes(56))
        link = "sys/class/drm/card%d-%s" % (card, name)
        if not os.path.lexists(self.path(link)):
            self.link(link, self.path(real))

    def net(self, name, path, on):
        base = "sys/class/net/" + name
        self.write(base + "/type", 1)
        self.write(base + "/carrier", int(on))
        self.write(base + "/speed", 1000)
        if not os.path.lexists(self.path(base + "/device")):
            self.link(base + "/device", self.path("sys/devices/pci0000:00", path))

    def sound(self, path):
        real = "sys/devices/pci0000:00/%s/sound/card0" % path
        self.write(real + "/id", "rigcard")
        self.link("sys/class/sound/card0", self.path(real))

    def plug(self, device, name, mbps=480, hub=False, fixed=False, kinds=()):
        """`kinds`: what its interfaces are (FACES). With none, nothing says
        what the thing is for."""
        super().plug(device, name, mbps, hub, fixed)
        for n, kind in enumerate(("hub",) if hub else kinds):
            self.face(device, n, kind)

    def face(self, device, n, kind, driver=None):
        at = "sys/bus/usb/devices/%s/%s:1.%d" % (device, device, n)
        for f, v in zip(("bInterfaceClass", "bInterfaceSubClass", "bInterfaceProtocol"), FACES[kind].split()):
            self.write(at + "/" + f, v)
        if driver:
            self.link(at + "/driver", "../../../bus/usb/drivers/" + driver)

    def hand(self, device, *kinds, at=None, bus="0003", maker="1234"):
        """`device` on USB, or what is at `at`, is a keyboard, a mouse or
        both."""
        for kind in kinds:
            self.inputs += 1
            if not at:
                self.face(device, self.inputs, "hid")
            real = "%s/input/input%d" % (at or "sys/devices/pci0000:00/%s/usb1/%s/%s:1.%d" % (A, device, device, self.inputs), self.inputs)
            self.write(real + "/id/bustype", bus)
            self.write(real + "/id/vendor", maker)
            for f, v in (("key", INPUTS[kind][0]), ("rel", INPUTS[kind][1]), ("abs", "0")):
                self.write(real + "/capabilities/" + f, v)
            self.link("sys/class/input/input%d" % self.inputs, self.path(real))

    def adapter(self, device, kind, name):
        """What a USB device is of another class: ("bluetooth", "hci0")."""
        real = "sys/devices/pci0000:00/%s/usb1/%s/%s:1.0" % (A, device, device)
        os.makedirs(self.path(real, kind, name), exist_ok=True)
        self.face(device, 0, kind)
        self.link("sys/class/%s/%s" % (kind, name), self.path(real, kind, name))
        return real

    def route(self, *names):
        """The way out goes by these."""
        self.write("proc/net/route", "\n".join(["Iface\tDestination\tGateway\tFlags\tRefCnt\tUse\tMetric\tMask"]
                                               + ["%s\t00000000\t0101A8C0\t0003\t0\t0\t100\t00000000" % n for n in names]))

    def drive(self, device, name, number, where=None, bus=1):
        leaf = device.split("/")[-1]
        self.face(leaf, 0, "storage")
        real = "sys/devices/pci0000:00/%s/usb%d/%s/%s:1.0/host6/block/%s" % (A, bus, device, leaf, name)
        self.write(real + "/dev", number)
        os.makedirs(self.path(real, "holders"), exist_ok=True)
        self.link("sys/class/block/" + name, self.path(real))
        if where:
            self.mounts.append("30 1 %s / %s rw,relatime - ext4 /dev/%s rw" % (number, where, name))
        self.write("proc/self/mountinfo", "\n".join(self.mounts))


def _tower(rig, name="tower", gpu=True, **more):
    """Eight USB ports on the board and lights on a header of it, two jacks,
    a network port, and a graphics card or the processor's own graphics.
    A keyboard, a mouse, a stick that is mounted, one that is not, a screen
    and the network cable are in."""
    m = Desk(rig, name, **more)
    # (as on any machine: something is mounted, and there is a table of routes)
    m.mounts = ["29 1 259:2 / / rw,relatime - ext4 /dev/nvme0n1p2 rw"]
    m.write("sys/devices/pci0000:00/0000:00:06.0/nvme/nvme0/nvme0n1/nvme0n1p2/dev", "259:2")
    m.link("sys/class/block/nvme0n1p2", m.path("sys/devices/pci0000:00/0000:00:06.0/nvme/nvme0/nvme0n1/nvme0n1p2"))
    m.route()
    m.pci("0000:00:00.0", "8086", "4660", ("1849", "4660"), "060000")
    m.pci(A, "8086", "7ae0")
    m.usb(1, 2)
    m.usb(2, 3)
    for n in range(1, 9):
        m.port("usb1-port%d" % n, "hotplug", None, "usb2-port%d" % n if n <= 4 else None)
    for n in range(1, 5):
        m.port("usb2-port%d" % n, "hotplug", None, "usb1-port%d" % n)
    m.port("usb1-port9", "unknown")
    m.pci("0000:00:1f.6", "8086", "1a1c", kind="020000")
    m.net("eno1", "0000:00:1f.6", True)
    m.net("wlan0", "0000:00:1f.6", True)
    m.write("sys/class/net/wlan0/wireless/x", 1)
    m.pci("0000:00:1f.3", "8086", "7ad0", kind="040300")
    m.sound("0000:00:1f.3")
    m.jack("Line Out Jack", False)
    m.jack("Rear Mic Jack", False)
    m.jack("HDMI/DP,pcm=3 Jack", True)
    if gpu:
        _gpu(m)
    else:
        m.pci("0000:00:02.0", "8086", "4680", kind="030000")
        m.screen("0000:00:02.0", 1, "HDMI-A-1", True, "Rig Screen")
        m.screen("0000:00:02.0", 1, "DP-1", False)
    m.plug("1-1", "Rig Keyboard", 12)
    m.hand("1-1", "keyboard")
    m.plug("1-2", "Rig Mouse", 12)
    m.hand("1-2", "keyboard", "mouse")
    m.plug("1-3", "Backup Disk")
    m.drive("1-3", "sda", "8:0", "/mnt/backup")
    m.plug("1-4", "Loose Stick")
    m.drive("1-4", "sdb", "8:16")
    m.plug("1-9", "Rig Lights", 12)
    return m


def _sold(rig, name="sold"):
    """A tower as a shop builds one, in the shape of a real one (its
    `ports dump`): a name of its own that begins with the maker's, every port
    of the board said to be in one place, two hubs on the board, one of them
    for the sockets inside the case (pumps) and one behind the case's own
    ports, lights and a wireless that are soldered on, two receivers that are
    each a keyboard and a mouse, two screens of one model."""
    m = Desk(rig, name, dmi=("RIGSAIR", "RIGSAIR RIGOUR i1", "G01"))
    m.pci("0000:00:00.0", "8086", "a700", ("1043", "8882"), "060000")
    m.pci(A, "8086", "7a60", ("1043", "8882"))
    m.write("sys/devices/pci0000:00/%s/index" % A, 1)
    m.usb(1, 2)
    m.usb(2, 3)
    spot = ("top", "left")
    twos = [1, 3, 4, 5, 6, 7, 8, 9, 10]
    for three, two in enumerate(twos, 1):
        m.port("usb1-port%d" % two, "hotplug", spot, "usb2-port%d" % three)
        m.port("usb2-port%d" % three, "hotplug", spot, "usb1-port%d" % two)
    for n in (2, 11, 12, 13, 14):
        m.port("usb1-port%d" % n, "not used", spot)
    for n in (15, 16):
        m.port("usb1-port%d" % n, "unknown")
    m.plug("1-2", "Rig Lights", 12, fixed=True)
    for port, called in (("1-5", "Receiver One"), ("1-6", "Receiver Two")):
        m.plug(port, called)
        m.hand(port, "keyboard", "mouse")
    m.plug("1-7", "Wireless Headset", 12)
    m.plug("1-8", "USB2.1 Hub", hub=True)
    m.plug("2-7", "USB3.1 Hub", 5000, hub=True)
    m.plug("1-10", "", hub=True)
    m.write("sys/bus/usb/devices/1-10/idVendor", "0424")
    m.write("sys/bus/usb/devices/1-10/idProduct", "3803")
    m.plug("1-11", "USB2.0 Hub", hub=True, fixed=True)
    m.plug("1-13", "USB2.0 Hub", hub=True, fixed=True)
    for n in range(1, 5):
        m.port("1-11-port%d" % n, "unknown")
        m.port("1-13-port%d" % n, "hotplug", spot)
    m.plug("1-11.4", "Sound Box")
    m.plug("1-13.1", "Pump One")
    m.plug("1-13.2", "Pump Two", 12)
    m.plug("1-14", "", 12, fixed=True)
    nic = "0000:00:1c.2/0000:06:00.0"
    m.pci(nic, "10ec", "8125", ("1043", "87d7"), "020000")
    m.write("sys/devices/pci0000:00/%s/index" % nic, 2)
    m.net("eno1", nic, True)
    m.route("eno1")
    m.pci("0000:00:1f.3", "8086", "7a50", ("1043", "8882"), "040300")
    m.sound("0000:00:1f.3")
    for jack in ("Rear Mic", "Front Mic", "Line", "Line Out", "Front Headphone", "SPDIF Phantom"):
        m.jack(jack + " Jack", jack in ("Line Out", "SPDIF Phantom"))
    m.pci(SLOT1, "10de", "2684", ("196e", "13b3"), "030000")
    for n in (1, 2, 3):
        m.screen(SLOT1, 1, "DP-%d" % n, n > 1, "Rig Screen" if n > 1 else None)
    m.screen(SLOT1, 1, "HDMI-A-1", False)
    return m


def _gpu(m, path=SLOT1, card=1, screens=(True, False, False), device="2786"):
    m.pci(path, "10de", device, ("1043", "88b4"), "030000")
    for n, on in enumerate(screens):
        m.screen(path, card, "DP-%d" % (n + 1), on, "Rig Screen" if on else None)
    m.screen(path, card, "HDMI-A-1", False)


def _out(m, path):
    """A card taken out of its slot, with all that is on it."""
    drm = m.path("sys/class/drm")
    for f in os.listdir(drm):
        if path in os.path.realpath(os.path.join(drm, f)):
            os.unlink(os.path.join(drm, f))
    shutil.rmtree(m.path("sys/devices/pci0000:00", path))


def _w(rig, call):
    return rig.probe("(() => { const r = %s.%s; return r === undefined ? true : r; })()" % (WIZ, call))


def _at(rig, prop):
    return rig.probe("%s.%s" % (WIZ, prop))


def _back(rig):
    rig.probe("(() => { %s.cancel(); return true; })()" % WIZ)
    _laptop_back(rig)


def _modules(rig, of=MAP):
    return {m["id"]: m for m in rig.probe(of + ".modules")}


def _files(m):
    out = []
    for top, _, names in os.walk(m.user):
        out += [os.path.relpath(os.path.join(top, n), m.user) for n in names]
    return sorted(out)


def _draw(rig, part, kinds):
    """The ports of a part, along its middle: { label: key }."""
    at = _modules(rig, WIZ)[part]
    out = {}
    for i, kind in enumerate(kinds):
        along = (i + 0.5) / len(kinds)
        tall = at["h"] * 450 > at["w"] * 210
        key = _w(rig, "addPort('%s', '%s', %f, %f)" % (part, kind, at["x"] + at["w"] * (0.5 if tall else along), at["y"] + at["h"] * (along if tall else 0.5)))
        assert key > 0, (part, kind)
        out[[p for p in _at(rig, "placed") if p["key"] == key][0]["label"]] = key
    return out


def _begin(rig, m):
    got = m.on()
    rig.probe("(() => { %s.settleMs = 150; %s.remindMs = 60000; return true; })()" % (WIZ, WIZ))
    _w(rig, "begin()")
    return got


def _tell(rig, port):
    """The thing asked about is in that port."""
    before = _at(rig, "asking")
    _w(rig, "answer(%d)" % port)
    assert _at(rig, "error") == "" and _at(rig, "asking") != before, (_at(rig, "error"), before)


# ---- how it is drawn, and its parts ----------------------------------------

def check_the_view(rig):
    """By the kind of case; where it is not said, by a display of its own;
    and the user's choice over both, kept, until it is given back."""
    try:
        for i, (chassis, panel, view) in enumerate(((3, False, "tower"), (7, False, "tower"), (6, True, "tower"), (13, True, "compact"), (35, False, "compact"),
                                                    (3, True, "tower"), (2, True, "laptop"), (1, False, "tower"), (None, False, "tower"), (10, True, "laptop"))):
            m = Desk(rig, "view-%d" % i, chassis=chassis)
            if panel:
                m.video("eDP-1", True)
            m.on()
            assert rig.probe(MAP + ".view") == view, (chassis, panel, view)
            assert rig.probe(MAP + ".viewSure") is (chassis == 10), chassis
        for how, laptop in (("compact", False), ("laptop", True), ("tower", False)):
            assert rig.ipc("ports", "view", how) == "set"
            assert m.on().laptop is laptop and rig.probe(MAP + ".view") == how and rig.probe(MAP + ".viewChosen") is True
        assert rig.ipc("ports", "view", "auto") == "set"
        assert m.on().laptop is True and rig.probe(MAP + ".viewChosen") is False
        assert rig.ipc("ports", "view", "rack") != "set"
    finally:
        _back(rig)


def check_a_tower_with_a_graphics_card(rig):
    """The board's ports and the card's, each on its own part; the wireless
    and the card's own sound left out, and nothing else. A connector that
    never had a screen may not be one."""
    try:
        m = _tower(rig)
        got = m.on()
        parts = _modules(rig)
        assert set(parts) == {"board", "supply", "card-1"}, parts
        assert parts["board"]["what"] == BOARD[1] and parts["board"]["turn"] == 90 and parts["board"]["face"] == "back"
        assert rig.probe(MAP + ".machine") == " ".join(BOARD)
        by = {}
        for p in got.all:
            by.setdefault((p["module"], p["type"]), []).append(p)
        assert {k: len(v) for k, v in by.items()} == {("board", "usb-a"): 9, ("board", "ethernet"): 1, ("board", "audio"): 2, ("card-1", "displayport"): 3, ("card-1", "hdmi"): 1}, by
        screens = by[("card-1", "displayport")]
        assert [p["connected"] for p in screens] == [True, False, False] and screens[0]["deviceName"] == "Rig Screen", screens
        assert [p["possible"] for p in screens] == [False, True, True], screens
        assert by[("board", "ethernet")][0]["connected"] is True
        assert not any(p["placed"] or p["side"] for p in got.all), got.all
        text = rig.ipc("ports", "dump")
        assert "drawn as: tower" in text and "card-1 [card]" in text, text
    finally:
        _back(rig)


def check_a_tower_with_graphics_of_its_own(rig):
    """No card: the screens' sockets are the board's."""
    try:
        got = _tower(rig, "igpu", gpu=False).on()
        assert set(_modules(rig)) == {"board", "supply"}
        assert {p["type"]: p["module"] for p in got.all if p["type"] in ("hdmi", "displayport")} == {"hdmi": "board", "displayport": "board"}
    finally:
        _back(rig)


def check_small_machines_and_unknown_ones(rig):
    """A mini PC and an all-in-one are a box with two faces, known by their
    model; the all-in-one's own display is no port. A machine that says
    nothing at all is a tower with no name, and can be calibrated too."""
    try:
        for name, chassis in (("mini", 35), ("aio", 13)):
            m = _tower(rig, name, gpu=False, dmi=("Rigelink", "SER9", "V1"), chassis=chassis)
            m.screen("0000:00:02.0", 1, "eDP-1", name == "aio")
            got = m.on()
            parts = _modules(rig)
            assert set(parts) == {"chassis-back", "chassis-front"}, parts
            assert not any("eDP" in p["id"] for p in got.all) and {p["module"] for p in got.all} == {"chassis-back"}, got.all
        for name, board in (("placeholder", ("Default string", "To be filled by O.E.M.")), ("nameless", None)):
            m = Desk(rig, name, dmi=BLANK if board else None, board=board, chassis=3 if board else None)
            got = m.on()
            assert got.all == [] and set(_modules(rig)) == {"board", "supply"} and rig.probe(MAP + ".machine") == "Unknown machine", got.all
            _begin(rig, m)
            _w(rig, "go('draw')")
            _draw(rig, "board", ["usb-a", "power"])
            assert _w(rig, "save()") is True
            assert len(_files(m)) == 1 and _files(m)[0].startswith("desktop/"), _files(m)
            assert len([p for p in m.read().all if p["placed"]]) == 2
            assert _modules(rig)["board"]["exports"] is False
            assert rig.ipc("ports", "exportPart", "board", m.path("x.json")) != "written" and not os.path.exists(m.path("x.json"))
    finally:
        _back(rig)


def check_a_tower_from_a_shop(rig):
    """The shape of a real one: its name once, the network chip on the board
    and the graphics card in a slot, no place believed, the ports in the
    order of their numbers, each jack with what goes into it, and what is in
    a port is no mere possibility."""
    try:
        got = _sold(rig).on()
        assert rig.probe(MAP + ".machine") == "RIGSAIR RIGOUR i1"
        assert rig.probe(MAP + ".view") == "tower" and set(_modules(rig)) == {"board", "supply", "card-1"}
        assert not any(p["side"] for p in got.all), [(p["label"], p["side"]) for p in got.all]
        by = {}
        for p in got.all:
            by.setdefault((p["module"], p["type"]), []).append(p)
        # (nine sockets, two nothing is said of, and four on each hub of the board)
        assert {k: len(v) for k, v in by.items()} == {("board", "usb-a"): 19, ("board", "ethernet"): 1, ("board", "audio"): 5,
                                                     ("card-1", "displayport"): 3, ("card-1", "hdmi"): 1}, by
        order = [[int(n) for n in p["id"].split("/")[-1].split(".")] for p in by[("board", "usb-a")]]
        assert order == sorted(order), order
        assert got.one("usb2/11.4")["possible"] is False and got.one("usb2/11.3")["possible"] is True
        named = got.one("usb2/10")["deviceName"]
        assert "hub" in named or named == "USB device 0424:3803", named
        assert got.one("Line Out Jack")["deviceName"] == "Speakers", got.all
    finally:
        _back(rig)


# ---- layouts ---------------------------------------------------------------

def _calibrated(rig, m):
    """`m` with eight ports placed; the screen, the network, the keyboard
    and the mouse told; the lights said to be inside."""
    _begin(rig, m)
    _w(rig, "go('draw')")
    keys = _draw(rig, "board", ["usb-a", "usb-a", "usb-a", "ethernet"])
    keys.update(_draw(rig, "card-1", ["displayport", "displayport", "displayport", "hdmi"]))
    _w(rig, "go('occupied')")
    for _ in range(12):
        t = [t for t in _at(rig, "things") if t["key"] == _at(rig, "asking")]
        if not t:
            break
        to = {"Rig Keyboard": "USB-A", "Rig Mouse": "USB-A 2", "Rig Screen": "DisplayPort 2"}.get(t[0]["name"])
        if to:
            _tell(rig, keys[to])
        else:
            _w(rig, "isInside()" if t[0]["name"] == "Rig Lights" else "later()")
    assert _w(rig, "save()") is True, _at(rig, "error")
    return m.read()


def _placed(got):
    return {p["label"]: (p["module"], round(p["fx"], 3), round(p["fy"], 3), p["connected"]) for p in got.all if p["placed"]}


def check_a_card_taken_out_and_put_back(rig):
    """A calibrated graphics card is pulled out: it is said to be gone, its
    ports are off the map and all else is as it was. Another in its slot is
    flagged as new, the old one as swapped. Put back, even with the buses
    numbered anew, it has its ports again."""
    try:
        m = _tower(rig, "swap")
        got = _calibrated(rig, m)
        lights = "pci-%s/usb2/9" % A
        placed = _placed(got)
        assert len(placed) == 8 and placed["USB-A"][3] and placed["DisplayPort 2"][3] and placed["Ethernet"][3], placed
        assert lights not in got.ids(), got.ids()
        assert len(_files(m)) == 1, _files(m)

        _out(m, SLOT1)
        got = m.on()
        parts = _modules(rig)
        assert parts["card-1"]["state"] == "gone" and parts["board"]["state"] == "", parts
        assert _placed(got) == {k: v for k, v in placed.items() if v[0] == "board"}, got.all
        assert lights not in got.ids() and rig.probe(MAP + ".calibrated") is True

        _gpu(m, device="7550", screens=(True, False))
        got = m.on()
        states = {p["state"] for p in _modules(rig).values() if p["kind"] == "card"}
        assert states == {"swapped", "new"}, _modules(rig)
        assert set(_placed(got)) == {"USB-A", "USB-A 2", "USB-A 3", "Ethernet"}, got.all

        _out(m, SLOT1)
        # (the buses dealt out anew: 1 is 5 now, and the card is card2)
        _gpu(m, "0000:00:01.0/0000:05:00.0", card=2)
        got = m.on()
        assert _placed(got) == placed, got.all
        assert all(p["state"] == "" for p in _modules(rig).values()), _modules(rig)
    finally:
        _back(rig)


def check_two_cards_alike(rig):
    """Two of one model stay two: what is on one is never said to be on the
    other, after a save and with one of them gone too."""
    try:
        m = _tower(rig, "twins")
        _gpu(m, SLOT2, card=2, screens=(False, True))
        m.on()
        parts = _modules(rig)
        assert {"card-1", "card-2"} < set(parts) and parts["card-1"]["y"] != parts["card-2"]["y"], parts
        _begin(rig, m)
        _w(rig, "go('draw')")
        first, second = _draw(rig, "card-1", ["displayport"]), _draw(rig, "card-2", ["displayport"])
        _w(rig, "go('occupied')")
        told = 0
        for _ in range(12):
            key = _at(rig, "asking")
            if not key:
                break
            if "DP-" not in key:
                _w(rig, "later()")
                continue
            right, wrong = (first, second) if "01:00.0" in key else (second, first)
            _w(rig, "answer(%d)" % list(wrong.values())[0])
            assert "can't be" in _at(rig, "error"), "a screen of one card was taken for the other's"
            _tell(rig, list(right.values())[0])
            told += 1
        assert told == 2, told
        assert _w(rig, "save()") is True
        assert {(p["module"], p["connected"]) for p in m.read().all if p["placed"]} == {("card-1", True), ("card-2", True)}
        _out(m, SLOT1)
        got = m.on()
        states = {k: v["state"] for k, v in _modules(rig).items() if v["kind"] == "card"}
        assert states == {"card-1": "gone", "card-2": ""}, states
        assert [(p["module"], p["connected"]) for p in got.all if p["placed"]] == [("card-2", True)], got.all
    finally:
        _back(rig)


def check_a_boards_layout_in_another_case(rig):
    """The board's part of a calibration, exported, is the board's in
    another machine: the same ports on it, live, and said to be the shell's
    and not the user's. On another board it is nothing."""
    try:
        m = _tower(rig, "from")
        _calibrated(rig, m)
        out = m.path("board.json")
        assert rig.ipc("ports", "exportPart", "board", out) == "written"
        with open(out) as f:
            text = f.read()
        said = json.loads(text)
        assert said["schemaVersion"] == 2 and said["module"]["is"] == list(BOARD) and len(said["module"]["ports"]) == 4, said
        # (nothing of whose machine it was)
        assert not any(w in text for w in ("Rig Keyboard", "Rig Mouse", "Rig Screen", "eno1", "0000:01:00")), text
        other = _tower(rig, "to", gpu=False, dmi=("Another", "Machine", "X"))
        other.raw(os.path.join(other.shipped, "modules"), "board-x.json", text)
        got = other.on()
        placed = [p for p in got.all if p["placed"]]
        assert len(placed) == 4 and {p["positionSource"] for p in placed} == {"shipped"} and not any(p["calibrated"] for p in placed), placed
        assert {p["label"] for p in placed if p["connected"]} == {"USB-A", "USB-A 2", "Ethernet"}, placed
        last = _tower(rig, "no", gpu=False, board=("RIGROCK", "Another Board"))
        last.raw(os.path.join(last.shipped, "modules"), "board-x.json", text)
        assert not any(p["placed"] for p in last.on().all)
    finally:
        _back(rig)


def check_what_an_older_layout_holds(rig):
    """A file of the laptop's kind, made for this machine by an older shell:
    what was hidden stays hidden and what was placed keeps a side and a
    place. It is never written to, before a save or after."""
    try:
        m = _tower(rig, "older", dmi=("Maker", "Model One", "V1"))
        name = "maker-model-one-v1.json"
        m.layout(m.user, name, [{"label": "Mine", "type": "usb-a", "side": "front", "position": 0.25, "usb2": "pci-%s/usb2/1" % A}],
                 hidden=["pci-%s/usb2/9" % A])
        with open(os.path.join(m.user, name)) as f:
            before = f.read()
        got = m.on()
        one = [p for p in got.all if p["label"] == "Mine"]
        assert len(one) == 1 and one[0]["side"] == "front" and one[0]["placed"] and one[0]["connected"] and one[0]["calibrated"], got.all
        assert not any(i.endswith("usb2/9") for i in got.ids()), got.ids()
        _begin(rig, m)
        _w(rig, "go('draw')")
        _draw(rig, "board", ["usb-a"])
        assert _w(rig, "save()") is True
        got = m.read()
        assert sorted(p["label"] for p in got.all if p["placed"]) == ["Mine", "USB-A"] and not any(i.endswith("usb2/9") for i in got.ids()), got.all
        with open(os.path.join(m.user, name)) as f:
            assert f.read() == before
        assert len(_files(m)) == 2, _files(m)
        # drawn as a laptop, it is the older file's machine again
        assert rig.ipc("ports", "view", "laptop") == "set"
        got = m.read()
        assert got.laptop and [p["label"] for p in got.all if p["calibrated"]] == ["Mine"], got.all
    finally:
        _back(rig)


def check_desk_layouts_that_cannot_be_used(rig):
    """Garbled, or from a newer shell: it is said, the ports are listed all
    the same, and a new calibration puts the file aside, not over it."""
    try:
        m = _tower(rig, "garbled")
        _begin(rig, m)
        _w(rig, "go('draw')")
        _draw(rig, "board", ["usb-a"])
        assert _w(rig, "save()") is True
        name = _files(m)[0]
        with open(os.path.join(m.user, name)) as f:
            newer = f.read().replace('"schemaVersion": 2', '"schemaVersion": 3')
        for text, word in (("{ not json", "not JSON"), (newer, "newer")):
            m.raw(m.user, name, text)
            got = m.on()
            assert word in got.error and len(got.all) == 16 and not any(p["placed"] for p in got.all), (got.error, len(got.all))
            _begin(rig, m)
            _w(rig, "go('draw')")
            _draw(rig, "board", ["usb-a"])
            assert _w(rig, "save()") is True
            with open(os.path.join(m.user, name + ".unreadable")) as f:
                assert f.read() == text
            assert m.read().error == ""
    finally:
        _back(rig)


# ---- the calibration -------------------------------------------------------

def check_nothing_needed_is_unplugged(rig):
    """The only keyboard (a mouse that calls itself one too is not counted
    on), the only mouse, a drive that is mounted and a
    screen are linked by asking alone, each with its reason; a stick nothing
    is mounted from may be pulled out to see; the network says what goes
    with it. A second keyboard frees none: it may be a security key."""
    try:
        m = _tower(rig, "needs")
        _begin(rig, m)
        _w(rig, "go('draw')")
        keys = _draw(rig, "board", ["usb-a", "usb-a"])
        _w(rig, "go('occupied')")
        things = {t["name"]: t for t in _at(rig, "things")}
        why = {n: (t["traces"], t["why"]) for n, t in things.items()}
        assert why["Rig Keyboard"] == (False, "it may be the only keyboard") and why["Rig Mouse"] == (False, "it is the only mouse"), why
        assert why["Backup Disk"] == (False, "it is mounted at /mnt/backup"), why
        assert why["Loose Stick"][0] is True and why["Rig Screen"][0] is False, why
        assert [t["warn"] for t in things.values() if "network" in t["warn"]], things
        for name in ("Rig Keyboard", "Backup Disk", "Rig Screen"):
            _w(rig, "ask('%s')" % things[name]["key"])
            _w(rig, "trace()")
            assert _at(rig, "tracing") == "", name
        # a keyboard pulled out all the same: nothing is lost
        m.pull("1-1")
        m.read()
        assert _at(rig, "step") == "occupied" and len(_at(rig, "placed")) == 2
        m.plug("1-1", "Rig Keyboard", 12)
        m.plug("1-5", "Second Keyboard", 12)
        m.hand("1-5", "keyboard")
        m.read()
        why = {t["name"]: (t["traces"], t["why"]) for t in _at(rig, "things")}
        assert why["Rig Keyboard"] == why["Second Keyboard"] == (False, "something may be typed or pointed with it"), why
        # out and in again, and told
        _w(rig, "ask('%s')" % things["Loose Stick"]["key"])
        _w(rig, "trace()")
        rig.wait_probe(WIZ + ".tracing", "out")
        m.pull("1-4")
        m.read()
        rig.wait_probe(WIZ + ".tracing", "gone")
        m.plug("1-4", "Loose Stick")
        m.read()
        rig.wait_probe(WIZ + ".tracing", "back")
        _tell(rig, keys["USB-A 2"])
        assert [(p["label"], p["deviceName"]) for p in _at(rig, "placed") if p["connected"]] == [("USB-A 2", "Loose Stick")]
    finally:
        _back(rig)


def check_what_else_is_needed(rig):
    """What the desk or the network hangs on by a longer way: the adapter a
    wireless keyboard is on, the USB network adapter the way out goes by, a
    second drive of a mounted btrfs, a drive on the other half of a hub whose
    halves nothing pairs, a screen over USB-C or a USB adapter. A security
    key, and a keyboard on PS/2 that may not be there, are none to be left
    with. A network that is not the way out may go, with a word."""
    try:
        m = _tower(rig, "webs")
        m.pull("1-1")
        shutil.rmtree(m.path("sys/devices/pci0000:00", A, "usb1/1-1"))
        os.unlink(m.path("sys/class/input/input1"))
        m.plug("1-1", "Rig Wireless", 12)
        m.adapter("1-1", "bluetooth", "hci0")
        m.hand(None, "keyboard", at="sys/devices/virtual/misc/uhid/0005:1234:5678.0001", bus="0005")
        m.plug("1-5", "Security Key", 12)
        m.hand("1-5", "keyboard", maker="1050")
        m.hand(None, "keyboard", at="sys/devices/platform/i8042/serio0", bus="0011")
        m.plug("1-6", "Net Adapter")
        m.plug("1-7", "Other Net")
        for port, name in (("1-6", "enu1"), ("1-7", "enu2")):
            real = m.adapter(port, "net", name)
            m.write("sys/class/net/%s/carrier" % name, 1)
            m.link("sys/class/net/%s/device" % name, m.path(real))
        m.route("enu1")
        m.write("sys/fs/btrfs/aaaa/devices/sdb", "")
        m.write("sys/fs/btrfs/aaaa/devices/sda", "")
        m.plug("1-8", "Glass Box")
        m.write("sys/bus/usb/devices/1-8/idVendor", "17e9")
        _begin(rig, m)
        _w(rig, "go('occupied')")
        things = {t["name"]: t for t in _at(rig, "things")}
        why = {n: (t["traces"], t["why"]) for n, t in things.items()}
        assert why["Rig Wireless"] == (False, "it may be the only keyboard"), why
        assert why["Security Key"] == (False, "something may be typed or pointed with it"), why
        assert why["Net Adapter"] == (False, "the network comes in by it") and why["Glass Box"] == (False, "a screen may be on it"), why
        assert why["Other Net"][0] is True and "network" in things["Other Net"]["warn"] and things["Security Key"]["warn"] == "", things
        assert why["Loose Stick"] == (False, "it is mounted at /mnt/backup"), why

        # a hub in a port whose halves nothing pairs, a mounted drive on the
        # faster one; and a USB-C screen with a hub in it
        m = Desk(rig, "halves")
        m.pci(A, "8086", "7ae0")
        m.usb(1, 2)
        m.usb(2, 3)
        m.typec(0, "source")
        m.port("usb1-port1", "hotplug")
        m.port("usb1-port2", "hotplug", connector="port0")
        m.port("usb2-port1", "hotplug")
        m.plug("1-1", "Slow Side", hub=True)
        m.plug("2-1", "Fast Side", 5000, hub=True)
        m.plug("2-1.1", "Rig Drive", 5000)
        m.drive("2-1/2-1.1", "sdc", "8:32", "/home", bus=2)
        m.plug("1-2", "Screen Hub", hub=True)
        mode = "sys/class/typec/port0/port0-partner/port0-partner.0"
        m.write(mode + "/svid", "ff01")
        m.write(mode + "/active", "yes")
        _begin(rig, m)
        _w(rig, "go('occupied')")
        why = {t["name"].split(":")[0]: (t["traces"], t["why"]) for t in _at(rig, "things")}
        assert why["Slow Side"] == why["Fast Side"] == (False, "the running system is on it"), why
        assert [w for n, w in why.items() if n.startswith("Screen Hub")] == [(False, "a screen stays where it is")], why
    finally:
        _back(rig)


def _why(rig, m):
    """What may be pulled out of `m` to see, and why the rest may not, by
    name; and none of the rest can be asked for all the same."""
    _begin(rig, m)
    if _at(rig, "step") == "resume":
        _w(rig, "startOver()")
    _w(rig, "go('occupied')")
    things = _at(rig, "things")
    for t in things:
        assert t["traces"] is (t["why"] == ""), t
        if not t["traces"]:
            _w(rig, "ask('%s')" % t["key"])
            _w(rig, "trace()")
            assert _at(rig, "tracing") == "", t
    return {t["name"]: t["why"] for t in things}


def _bare(rig, name, **more):
    """A box with two USB controllers' halves, nothing in them, and nothing
    the firmware pairs or links."""
    m = Desk(rig, name, **more)
    m.mounts = ["29 1 0:30 / / rw,relatime - tmpfs none rw"]
    m.write("proc/self/mountinfo", m.mounts[0])
    m.route()
    m.pci(A, "8086", "7ae0")
    m.usb(1, 2)
    m.usb(2, 3)
    for n in range(1, 7):
        m.port("usb1-port%d" % n)
        m.port("usb2-port%d" % n)
    return m


CANT = "what hangs on it can't be told"
CABLE = "a screen or the power may come by the same cable"


def check_a_usb_c_cable_nothing_links(rig):
    """Where the kernel doesn't say which USB port a USB-C connector is on,
    one cable is two things here: the drive the system runs from, or the only
    keyboard on a Thunderbolt dock, is never offered as the other one. Nor is
    the hub of a USB-C screen, whether or not there is a connector to see,
    nor what may be on a dock's cable; a plain stick is, by the side of a
    plain partner."""
    try:
        m = _bare(rig, "loose-root")
        m.typec(0, "source")
        m.plug("2-1", "Root SSD", 5000)
        m.drive("2-1", "sda", "8:0", "/", bus=2)
        m.plug("1-3", "Loose Stick")
        m.drive("1-3", "sdb", "8:16")
        why = _why(rig, m)
        assert why == {"Root SSD": "the running system is on it", "USB-C device": CANT, "Loose Stick": ""}, why

        # a dock: its own controller is behind a bridge that can be removed,
        # and its USB 2 side is on a port of the machine
        m = _bare(rig, "loose-dock")
        m.typec(0, "source")
        dock = "0000:00:07.0/0000:20:00.0"
        m.pci(dock, "8086", "15ec")
        m.write("sys/devices/pci0000:00/%s/removable" % dock, "removable")
        m.usb(3, 2, dock)
        m.port("usb3-port1")
        m.plug("3-1", "Dock Keyboard", 12)
        m.hand("3-1", "keyboard")
        m.write("sys/bus/thunderbolt/devices/0-1/device_name", "Rig Dock")
        m.plug("1-1", "Dock Sound", kinds=("sound",))
        why = _why(rig, m)
        assert why == {"USB-C device": CANT, "Dock Sound": "a dock may hang on the same cable"}, why
        m.link("sys/bus/thunderbolt/devices/0-0/usb4_port1/connector", "../../../port0")
        why = _why(rig, m)
        assert why == {"Rig Dock": CANT, "Dock Sound": CABLE}, why

        # a screen with a hub in it: with a connector, and with none to see
        for seen in (True, False):
            m = _bare(rig, "loose-screen-%d" % seen)
            m.pci("0000:00:02.0", "8086", "4680", kind="030000")
            m.screen("0000:00:02.0", 1, "DP-1", True, "Only Screen")
            m.plug("1-1", "Screen Hub", hub=True)
            if seen:
                m.typec(0, "source")
                mode = "sys/class/typec/port0/port0-partner/port0-partner.0"
                m.write(mode + "/svid", "ff01")
                m.write(mode + "/active", "yes")
            why = _why(rig, m)
            assert why["Screen Hub"] == CABLE and why["Only Screen"] == "a screen stays where it is", why
            assert all(why.values()) and len(why) == 2 + seen, why
    finally:
        _back(rig)


def check_a_card_in_its_slot(rig):
    """A memory card in a slot that is not on USB may hold what is in use."""
    try:
        m = _tower(rig, "card", chassis=35)
        real = "sys/devices/pci0000:00/0000:00:1a.0/mmc_host/mmc0"
        m.write(real + "/mmc0:0001/type", "SD")
        m.write(real + "/mmc0:0001/name", "RIGSD")
        m.link("sys/class/mmc_host/mmc0", m.path(real))
        m.write(real + "/mmc0:0001/block/mmcblk0/dev", "179:0")
        m.link("sys/class/block/mmcblk0", m.path(real, "mmc0:0001/block/mmcblk0"))
        m.mounts.append("31 1 179:0 / / rw,relatime - ext4 /dev/mmcblk0 rw")
        m.write("proc/self/mountinfo", "\n".join(m.mounts))
        why = _why(rig, m)
        assert why["SD card RIGSD"] == "the card may be in use", why
    finally:
        _back(rig)


def check_only_what_is_known_may_go(rig):
    """Every part of a thing has to be known, and known to do no harm: a
    stick, a sound box with a volume wheel, a camera and headphones may be
    pulled out. What has an interface nothing names, what a program has to
    itself, a receiver whose keyboard is asleep, a Bluetooth adapter with
    nothing awake on it, a storage device with no drive to be seen, and a
    drive while a mount can't be traced to its own may not."""
    try:
        m = _bare(rig, "known")
        m.jack("Line Out Jack", True)
        m.plug("1-1", "Sound Box", kinds=("sound", "sound"))
        m.hand("1-1", "volume")
        m.plug("1-2", "Camera", kinds=("video",))
        m.plug("1-3", "Loose Stick")
        m.drive("1-3", "sdb", "8:16")
        why = _why(rig, m)
        assert why == {"Sound Box": "", "Camera": "", "Loose Stick": "", "What is in the “Line Out” sound jack": ""}, why
        m.face("1-1", 5, "own")
        os.unlink(m.path("sys/class/block/sdb"))
        m.face("1-2", 1, "video", driver="usbfs")
        m.plug("1-4", "Mystery")
        m.plug("1-5", "Receiver", kinds=("boot",))
        m.plug("1-6", "Radio", kinds=("bluetooth",))
        why = _why(rig, m)
        assert {n: why[n] for n in ("Sound Box", "Camera", "Loose Stick", "Mystery", "Receiver", "Radio")} == {
            "Sound Box": CANT, "Camera": CANT, "Loose Stick": CANT, "Mystery": CANT,
            "Receiver": "something may be typed or pointed with it", "Radio": "a wireless keyboard or mouse may be on it"}, why
        m = _bare(rig, "blind")
        m.plug("1-3", "Loose Stick")
        m.drive("1-3", "sdb", "8:16")
        m.write("proc/self/mountinfo", "30 1 0:45 / /mnt/x rw - btrfs /dev/mapper/gone rw")
        assert _why(rig, m) == {"Loose Stick": "whether it is mounted can't be told"}
    finally:
        _back(rig)


def check_a_network_by_a_longer_way(rig):
    """The cable of a bridge, of a VLAN on a bond, one some other route goes
    by, and any cable under a tunnel stay in; one nothing uses may go, with
    a word. The text of `ports dump` has no hardware address in it."""
    try:
        def made(name, *routes):
            m = _bare(rig, name)
            m.pci("0000:00:1f.6", "8086", "1a1c", kind="020000")
            m.net("eno1", "0000:00:1f.6", True)
            m.route(*routes)
            return m

        cable = "Cable (eno1)"
        m = made("bridge", "br0", "enx001122334455")
        m.write("sys/class/net/br0/lower_eno1/x", 1)
        m.write("sys/class/net/enx001122334455/device/x", 1)
        assert _why(rig, m)[cable] == "the network comes in by it"
        text = rig.ipc("ports", "dump")
        assert "the way out goes by: br0, enx…, eno1" in text and "001122334455" not in text, text
        m = made("wire")
        assert _why(rig, m)[cable] == ""
        assert [t["warn"] for t in _at(rig, "things")] == ["A network goes with it until it is back in."]
        with open(m.path("proc/net/route"), "a") as f:
            f.write("eno1\t0000A8C0\t00000000\t0001\t0\t0\t100\t00FFFFFF\n")
        assert _why(rig, m)[cable] == "a network that is in use is on it"
        m = made("vlan", "bond0.7")
        m.write("sys/class/net/bond0.7/lower_bond0/x", 1)
        m.write("sys/class/net/bond0/lower_eno1/x", 1)
        assert _why(rig, m)[cable] == "the network comes in by it"
        m = made("tunnel", "tun0")
        m.write("sys/class/net/tun0/type", 65534)
        assert _why(rig, m)[cable] == "the network may come in by it"
        m = made("mute")
        os.unlink(m.path("proc/net/route"))
        assert _why(rig, m)[cable] == "whether the network comes in by it can't be told"
    finally:
        _back(rig)


# A process with a table of mounts of its own (its own user and mount
# namespaces, in an empty root): each name it is given on its stdin is
# mounted, or taken off again. The kernel marks its /proc/PID/mountinfo at
# each as it does the real one's; nothing of the machine is touched.
MOUNTER = r"""
import ctypes, os, sys
libc = ctypes.CDLL(None, use_errno=True)
def ok(r, what):
    if r != 0:
        raise OSError(ctypes.get_errno(), what)
uid, gid = os.getuid(), os.getgid()
ok(libc.unshare(0x10000000 | 0x20000), "unshare")
for f, v in (("setgroups", "deny"), ("uid_map", "0 %d 1" % uid), ("gid_map", "0 %d 1" % gid)):
    with open("/proc/self/" + f, "w") as out:
        out.write(v)
ok(libc.mount(b"none", b"/", None, 0x4000 | 0x40000, None), "private")
top = sys.argv[1]
ok(libc.mount(b"none", top.encode(), b"tmpfs", 0, None), "root")
os.chroot(top)
os.chdir("/")
os.mkdir("/late")
print("up", flush=True)
for line in sys.stdin:
    if line.strip() == "off":
        ok(libc.umount2(b"/late", 0), "umount")
    else:
        ok(libc.mount(line.strip().encode(), b"/late", b"tmpfs", 0, None), "mount")
    print("done", flush=True)
"""


def check_a_drive_mounted_too_late(rig):
    """With the window open a mount is heard of as it is made, by the
    kernel's word on the list of mounts and no reading asked for: a stick
    that might be pulled out no longer may, and one that was to be pulled out
    at that moment is said to stay. Shut, the list is let go of; and a
    laptop never has it open."""
    def held():
        fds = "/proc/%d/fd" % rig.shell_pid()
        out = []
        for fd in os.listdir(fds):
            try:
                out.append(os.readlink(os.path.join(fds, fd)))
            except OSError:
                pass
        return [f for f in out if f.endswith("/mountinfo") or f.endswith("proc/swaps")]

    m = _tower(rig, "late")
    os.makedirs(m.path("root"))
    os.unlink(m.path("proc/self/mountinfo"))
    child = subprocess.Popen([sys.executable, "-c", MOUNTER, m.path("root")], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)

    def mount(what):
        child.stdin.write(what + "\n")
        child.stdin.flush()
        assert child.stdout.readline() == "done\n"

    def stick():
        return [(t["traces"], t["why"]) for t in _at(rig, "things") if t["name"] == "Loose Stick"][0]

    ear = "root.made.find(o => o.objectName === 'rigEar')"
    try:
        assert child.stdout.readline() == "up\n"
        m.link("proc/self/mountinfo", "/proc/%d/mountinfo" % child.pid)
        m.write("proc/swaps", "Filename\tType\tSize\tUsed\tPriority")
        before = held()
        rig.ipc("hardware", "open")
        rig.wait_probe(MAP + ".running", True)
        _begin(rig, m)
        _w(rig, "go('occupied')")
        rig.probe("(() => { root.make(%s); return true; })()" % json.dumps(
            "import QtQuick\nimport qs.services\nItem { id: ear; objectName: 'rigEar'; property var said: [];"
            " Connections { target: Ports.deskWizard; function onSaid(what) { ear.said = ear.said.concat([what]); } } }"))
        assert stick() == (True, ""), stick()
        mount("/dev/sdb")
        rig.wait_for(lambda: stick() == (False, "it is mounted at /late"), 5, what="the mount heard of")
        mount("off")
        rig.wait_for(lambda: stick() == (True, ""), 5, what="the unmount heard of")
        _w(rig, "ask('%s')" % [t["key"] for t in _at(rig, "things") if t["name"] == "Loose Stick"][0])
        _w(rig, "trace()")
        rig.wait_probe(WIZ + ".tracing", "out")
        mount("/dev/sdb")
        rig.wait_probe(WIZ + ".tracing", "", 5)
        assert rig.probe(ear + ".said") == ["stays"] and stick() == (False, "it is mounted at /late"), rig.probe(ear + ".said")
        assert len(held()) == len(before) + 2, held()
        rig.ipc("hardware", "close")
        rig.wait_probe(MAP + ".running", False)
        assert len(held()) == len(before), held()
        _good_machine(rig, "late-laptop").on()
        rig.ipc("hardware", "open")
        rig.wait_probe(MAP + ".running && " + MAP + ".laptop", True)
        assert len(held()) == len(before), held()
    finally:
        child.stdin.close()
        child.wait(10)
        rig.probe("(() => { const o = %s; root.made = root.made.filter(m => m !== o); if (o) o.destroy(); return true; })()" % ear)
        _back(rig)


def check_the_last_look_before_unplugging(rig):
    """UNPLUG IT AND SEE goes by what is so as it is pressed, not by what
    was read before."""
    try:
        m = _tower(rig, "last-look")
        _begin(rig, m)
        _w(rig, "go('occupied')")
        stick = [t for t in _at(rig, "things") if t["name"] == "Loose Stick"][0]
        assert stick["traces"] is True, stick
        m.write("proc/self/mountinfo", "\n".join(m.mounts + ["40 1 8:16 / /mnt/late rw - ext4 /dev/sdb rw"]))
        _w(rig, "ask('%s')" % stick["key"])
        reads = rig.probe(MAP + ".reads")
        _w(rig, "trace()")
        rig.wait_probe("%s.reads > %d" % (MAP, reads), True)
        assert _at(rig, "tracing") == "", _at(rig, "tracing")
        assert [t["why"] for t in _at(rig, "things") if t["name"] == "Loose Stick"] == ["it is mounted at /mnt/late"]
    finally:
        _back(rig)


def check_full_ports_in_the_round(rig):
    """Ports whose things were put off are among the numbers: it is said
    before anybody goes behind the machine, with the way back; and no more
    once they are told or left out."""
    try:
        m = _tower(rig, "full-ports")
        _begin(rig, m)
        _w(rig, "go('draw')")
        keys = _draw(rig, "board", ["usb-a", "usb-a", "usb-a"])
        rig.ipc("hardware", "open")
        _w(rig, "go('empty')")
        said = "root.find(%s, 'objectName', 'deskAmong')" % PANE
        rig.wait_probe(said + ".visible", True)
        text = rig.probe(said + ".text")
        # (the screen and the cable go into none of them)
        assert text.startswith("5 things that are plugged in have no port told: ") and "Rig Keyboard" in text and "Backup Disk" in text, text
        assert "Rig Screen" not in text and "eno1" not in text, text
        rig.settle(0.3)
        rig.shot("desk-full-ports")
        _press(rig, "Tell their ports first")
        rig.wait_probe(WIZ + ".step", "occupied")
        for name, port in (("Rig Keyboard", "USB-A"), ("Rig Mouse", "USB-A 2")):
            _w(rig, "ask('%s')" % {t["name"]: t["key"] for t in _at(rig, "things")}[name])
            _tell(rig, keys[port])
        _w(rig, "go('empty')")
        rig.wait_probe(said + ".text.startsWith('3 things')", True)
        _w(rig, "leaveOut(%d)" % keys["USB-A 3"])
        # (what is not on show is not found)
        rig.wait_probe("%s === null" % said, True)
    finally:
        _back(rig)


def check_a_round_left_alone(rig):
    """Somebody who never comes back: once the reminders end the machine may
    lock itself again, and the round still hears; the next thing put in
    keeps it awake once more."""
    def awake():
        out = []

        def walk(node):
            out.append(node.get("idle_inhibitors", {}).get("application", "none") != "none")
            for c in node.get("nodes", []) + node.get("floating_nodes", []):
                walk(c)
        walk(json.loads(rig.swaymsg("-t", "get_tree", "-r")))
        return any(out)

    try:
        m = _tower(rig, "left")
        _begin(rig, m)
        _w(rig, "go('draw')")
        _draw(rig, "board", ["usb-a", "usb-a"])
        _w(rig, "go('empty')")
        rig.ipc("hardware", "open")
        rig.wait_for(lambda: _window(rig), 10, what="the window")
        assert not awake()
        rig.probe("(() => { %s.remindMs = 60; %s.listen(); return true; })()" % (WIZ, WIZ))
        rig.wait_for(awake, 5, what="the screen held on")
        rig.wait_probe(WIZ + ".quiet", True, 10)
        rig.wait_for(lambda: not awake(), 5, what="the screen let go")
        assert _at(rig, "listening") == "waiting"
        rig.probe("(() => { %s.remindMs = 60000; return true; })()" % WIZ)
        m.plug("1-6", "Dongle", 12)
        m.read()
        rig.wait_probe(WIZ + ".next", 2)
        assert _at(rig, "quiet") is False
        rig.wait_for(awake, 5, what="the screen held on again")
    finally:
        _back(rig)


def check_no_automount_in_the_round(rig):
    """The stick that is carried round is not mounted at each port, however
    drives are mounted otherwise."""
    def arrives(n):
        """A stick in UDisks' words; whether it is being mounted."""
        name = "/org/freedesktop/UDisks2/%s/rig" + str(n)
        o = {name % "drives": {"org.freedesktop.UDisks2.Drive": {"Model": {"data": "Rig Stick"}}},
             name % "block_devices": {"org.freedesktop.UDisks2.Block": {"Drive": {"data": name % "drives"}, "Device": {"data": list(b"/dev/rig%d\0" % n)}},
                                      "org.freedesktop.UDisks2.Filesystem": {"MountPoints": {"data": []}}}}
        return rig.probe("(() => { Drives.scanned = true; Drives.drives = []; Drives.take(%s); const on = Drives.busy['/dev/rig%d'] === 'mount'; Drives.drives = []; return on; })()"
                         % (json.dumps(json.dumps({"data": [o]})), n))
    try:
        rig.write_config({"drives": {"automount": True}})
        rig.wait_probe("Config.drives.automount", True, 15)
        m = _tower(rig, "carried")
        rig.ipc("hardware", "open")
        rig.wait_probe(MAP + ".running", True)
        _begin(rig, m)
        assert arrives(1) is True
        _w(rig, "go('draw')")
        _draw(rig, "board", ["usb-a", "usb-a"])
        _w(rig, "go('empty')")
        _w(rig, "listen()")
        assert _at(rig, "listening") == "waiting"
        assert arrives(2) is False
        _w(rig, "stop()")
        # (heard at the last port, it is still in: UDisks can be slower)
        assert arrives(3) is False
        _w(rig, "go('review')")
        assert arrives(4) is True
    finally:
        _back(rig)
        rig.write_config({"drives": {"automount": False}})


def check_the_wizard_on_a_tower_from_a_shop(rig):
    """What is soldered on is not asked about, and can be taken back. Two
    receivers that are each a keyboard and a mouse both stay in. Two screens
    of one model are told apart, and the last connector of a card is worked
    out. The front's jacks go on the front. What is left over goes off the
    map at one press and stays off."""
    try:
        m = _sold(rig, "round-shop")
        _begin(rig, m)
        parts = _modules(rig, WIZ)
        assert parts["board"]["front"] == 2 and parts["board"]["knows"]["audio"] == 3, parts["board"]
        panel = _w(rig, "addPanel('front')")
        parts = _modules(rig, WIZ)
        assert parts["board"]["front"] == 0 and parts[panel]["knows"] == {"audio": 2}, parts
        _w(rig, "go('draw')")
        for part in ("board", panel, "card-1"):
            _w(rig, "drawKnown('%s')" % part)
        drawn = {}
        for p in _at(rig, "placed"):
            drawn.setdefault(p["module"], set()).add(p["label"])
        assert drawn == {"board": {"Rear Mic", "Line", "Line Out", "Ethernet"}, panel: {"Front Mic", "Front Headphone"},
                         "card-1": {"DisplayPort", "DisplayPort 2", "DisplayPort 3", "HDMI"}}, drawn
        keys = {p["label"]: p["key"] for p in _at(rig, "placed")}
        keys.update(_draw(rig, "board", ["usb-a"] * 4))
        _w(rig, "go('occupied')")
        things = {t["name"]: t for t in _at(rig, "things")}
        inside = {i["name"]: i["id"] for i in _at(rig, "inside")}
        assert "Rig Lights" in inside and len(inside) == 2 and "Rig Lights" not in things, (inside, things)
        for name in ("Receiver One", "Receiver Two"):
            assert (things[name]["traces"], things[name]["why"]) == (False, "it may be the only keyboard and mouse"), things[name]
        assert things["Cable (eno1)"]["traces"] is False and things["Cable (eno1)"]["port"] == "Ethernet", things
        assert {t["connector"] for t in things.values() if t["screen"]} == {"DP-2", "DP-3"} and {"Rig Screen on DP-2", "Rig Screen on DP-3"} < set(things), things
        _w(rig, "notInside('%s')" % inside["Rig Lights"])
        assert "Rig Lights" in {t["name"] for t in _at(rig, "things")}
        # (a screen or a cable is on no socket of the board)
        rig.ipc("hardware", "open")
        rig.wait_for(lambda: rig.spot("text", "What is plugged in", top=PANE) or rig.spot("text", "3  What is plugged in", top=PANE), 10, what="the wizard on show")
        for name, offered in (("Rig Screen on DP-2", False), ("Cable (eno1)", False), ("Pump One", True)):
            _w(rig, "ask('%s')" % things[name]["key"])
            rig.settle(0.2)
            assert bool(rig.spot("text", "It is inside the machine", top=PANE)) is offered, name
        for name, port in (("Rig Screen on DP-2", "DisplayPort"), ("Rig Screen on DP-3", "DisplayPort 3"), ("Receiver One", "USB-A"), ("Receiver Two", "USB-A 2")):
            _w(rig, "ask('%s')" % things[name]["key"])
            _w(rig, "answer(%d)" % keys[port])
            assert _at(rig, "error") == "", (name, _at(rig, "error"))
        for name in ("Rig Lights", "Pump One", "Pump Two"):
            _w(rig, "ask('%s')" % {t["name"]: t["key"] for t in _at(rig, "things")}[name])
            _w(rig, "isInside()")
        _w(rig, "go('review')")
        placed = {p["label"]: p for p in _at(rig, "placed")}
        assert placed["DisplayPort 2"]["linked"] is True and placed["DisplayPort 2"]["id"], placed
        # (three of the nine, the two pumps' neighbours; what has something
        # in it is not left off without a word)
        assert len(_at(rig, "rest")) == 6, _at(rig, "rest")
        _w(rig, "hideRest()")
        assert _at(rig, "rest") == []
        assert _w(rig, "save()") is True, _at(rig, "error")
        for _ in range(2):
            got = m.on()
            assert {p["deviceName"].split(":")[0] for p in got.all if not p["placed"]} >= {"Wireless Headset", "Sound Box"}, got.all
            assert all(p["connected"] for p in got.all if not p["placed"]), got.all
            assert not {"Rig Lights", "Pump One", "Pump Two"} & {p["deviceName"] for p in got.all}, got.all
        ids = [i for p in got.all if p["placed"] for i in [p["id"]]]
        assert len(ids) == len(set(ids)) == 14, ids
        # with all but one drawn or off the map, the board's one word for
        # every port is no truer of the last
        _w(rig, "begin()")
        _w(rig, "go('draw')")
        _draw(rig, "board", ["usb-a"])
        keys = {p["label"]: p["key"] for p in _at(rig, "placed") if p["type"] == "usb-a" and not p["linked"]}
        assert len(keys) == 3, keys
        _w(rig, "go('occupied')")
        for name, key in zip(("Wireless Headset", "Sound Box", "USB3.1 Hub"), keys.values()):
            _w(rig, "ask('%s')" % {t["name"]: t["key"] for t in _at(rig, "things")}[name])
            _w(rig, "answer(%d)" % key)
            assert _at(rig, "error") == "", (name, _at(rig, "error"))
        assert _w(rig, "save()") is True, _at(rig, "error")
        left = [p for p in m.read().all if not p["calibrated"]]
        assert len(left) == 1 and left[0]["side"] == "", left
    finally:
        _back(rig)


def check_nothing_else_is_heard_in_the_round(rig):
    """While somebody is behind the machine: a screen that falls asleep and
    wakes and a pump that starts anew are no plug in the next port."""
    try:
        m = _tower(rig, "asleep")
        _begin(rig, m)
        _w(rig, "go('draw')")
        keys = _draw(rig, "board", ["usb-a", "usb-a"])
        _w(rig, "go('occupied')")
        _w(rig, "ask('%s')" % [t["key"] for t in _at(rig, "things") if t["name"] == "Rig Lights"][0])
        _w(rig, "isInside()")
        _w(rig, "go('empty')")
        _w(rig, "listen()")
        for there in (False, True):
            m.screen(SLOT1, 1, "DP-1", there, "Rig Screen" if there else None)
            if there:
                m.plug("1-9", "Rig Lights", 12)
            else:
                m.pull("1-9")
            m.read()
            rig.settle(0.4)
        assert _at(rig, "listening") == "waiting" and _at(rig, "next") == 1 and _at(rig, "heard") == {}, _at(rig, "heard")
        m.plug("1-6", "Dongle", 12)
        m.read()
        rig.wait_probe(WIZ + ".next", 2)
        assert [p["heard"] for p in _at(rig, "placed") if p["key"] == keys["USB-A"]] == ["Dongle"]
    finally:
        _back(rig)


def check_the_sign_on_a_screen(rig):
    """The screen a question is about has its connector's name at its top:
    above all else there, and clicks go through it."""
    mark = rig.mark()
    try:
        rig.probe("(() => { root.make(\"import QtQuick\\nimport Quickshell\\nimport qs.modules.hardware\\nItem { objectName: 'rigSign'; property var sign: ScreenSign { screen: Quickshell.screens[0]; connector: 'DP-2' } }\"); return true; })()")
        rig.settle(0.5)
        rig.shot("desk-sign")
        layers = rig.probe("root.made.find(o => o.objectName === 'rigSign').sign.width")
        assert layers > 100, layers
        assert not rig.log_errors(since=mark)
    finally:
        rig.probe("(() => { const o = root.made.find(o => o.objectName === 'rigSign'); root.made = root.made.filter(m => m !== o); if (o) o.destroy(); return true; })()")


def check_the_round_behind_the_machine(rig):
    """Each empty port by its number, with nobody at the screen: what comes
    in is the next port's, its own sound for what is wrong, a reminder and
    no going on when nothing comes, the next left out after two quick
    replugs; and a port passed over put right after, by one move."""
    ear = "root.made.find(o => o.objectName === 'rigEar')"
    try:
        m = _tower(rig, "round")
        _begin(rig, m)
        _w(rig, "go('draw')")
        keys = _draw(rig, "board", ["usb-a"] * 6)
        assert [p["number"] for p in _at(rig, "placed")] == [1, 2, 3, 4, 5, 6]
        _w(rig, "go('occupied')")
        for name in ("USB-A", "USB-A 2"):  # (the keyboard's and the mouse's)
            _tell(rig, keys[name])
        _w(rig, "go('empty')")
        assert [s["label"] for s in _at(rig, "sequence")] == ["USB-A 3", "USB-A 4", "USB-A 5", "USB-A 6"], _at(rig, "sequence")
        rig.probe("(() => { root.make(%s); return true; })()" % json.dumps(
            "import QtQuick\nimport qs.services\nItem { id: ear; objectName: 'rigEar'; property var said: [];"
            " Connections { target: Ports.deskWizard; function onSaid(what) { ear.said = ear.said.concat([what]); } } }"))
        rig.probe("(() => { %s.remindMs = 300; %s.listen(); return true; })()" % (WIZ, WIZ))

        def heard(*what):
            rig.wait_for(lambda: [w for w in rig.probe(ear + ".said") if w != "remind"] == list(what), 10,
                         what="%s, not %s" % (what, rig.probe(ear + ".said")))
            rig.probe("(() => { %s.said = []; return true; })()" % ear)

        rig.wait_for(lambda: rig.probe(ear + ".said").count("remind") >= 2, 10, what="two reminders")
        assert _at(rig, "next") == 1 and _at(rig, "listening") == "waiting"
        rig.probe("(() => { %s.stop(); %s.remindMs = 60000; %s.listen(); %s.said = []; return true; })()" % (WIZ, WIZ, WIZ, ear))

        def put(port):
            m.plug("1-%d" % port, "Dongle", 12)
            m.read()

        def pull(port):
            m.pull("1-%d" % port)
            m.read()

        put(5)
        heard("linked")
        assert _at(rig, "heard")["label"] == "USB-A 3" and _at(rig, "next") == 2
        pull(5)
        put(5)
        heard("already")
        assert _at(rig, "next") == 2
        pull(5)
        # two at once are sent out again
        m.plug("1-6", "Dongle", 12)
        m.plug("1-7", "Dongle", 12)
        m.read()
        heard("several")
        m.pull("1-6", "1-7")
        m.read()
        rig.wait_probe(WIZ + ".listening", "waiting")
        put(6)
        heard("linked")
        # (long enough that the first of the two is not settled on)
        rig.probe("(() => { %s.settleMs = 1500; return true; })()" % WIZ)
        pull(6)
        put(6)
        pull(6)
        put(6)
        heard("skipped")
        rig.probe("(() => { %s.settleMs = 150; return true; })()" % WIZ)
        assert _at(rig, "next") == 4, _at(rig, "sequence")
        pull(6)
        put(7)
        heard("linked", "done")
        pull(7)
        assert _at(rig, "listening") == ""
        got = [(s["number"], s["linked"], s["passed"]) for s in _at(rig, "sequence")]
        assert got == [(1, True, False), (2, True, False), (3, False, True), (4, True, False)], got
        ids = {s["label"]: s["key"] for s in _at(rig, "sequence")}
        # what was heard at 2 was in 3
        _w(rig, "moveHeard(%d, %d)" % (ids["USB-A 4"], ids["USB-A 5"]))
        assert [s["linked"] for s in _at(rig, "sequence")] == [True, False, True, True], _at(rig, "sequence")
        assert _w(rig, "save()") is True
        m.plug("1-6", "Dongle", 12)
        assert [p["label"] for p in m.read().all if p["deviceName"] == "Dongle"] == ["USB-A 5"]
        ports = [p for p in rig.probe(MAP + ".ports") if p["placed"]]
        assert len({p["id"] for p in ports}) == len(ports) == 6, ports
    finally:
        rig.probe("(() => { const o = %s; root.made = root.made.filter(m => m !== o); if (o) o.destroy(); return true; })()" % ear)
        _back(rig)


def check_the_draft(rig):
    """Cancelled, or cut off, what was done is kept beside the layouts and
    offered again; the map is as it was until SAVE, and SAVE clears it."""
    try:
        m = _tower(rig, "draft")
        _begin(rig, m)
        _w(rig, "moveModule('board', 0.5, 0.1)")
        _w(rig, "go('draw')")
        keys = _draw(rig, "board", ["usb-a", "usb-a"])
        _w(rig, "go('occupied')")
        _tell(rig, keys["USB-A"])
        rig.wait_for(lambda: [f[:15] for f in _files(m)] == ["desktop/drafts/"], 5, what="the draft")
        _w(rig, "cancel()")
        got = m.on()
        assert not any(p["placed"] for p in got.all) and rig.probe(MAP + ".calibrated") is False
        _begin(rig, m)
        assert _at(rig, "step") == "resume"
        _w(rig, "resume()")
        assert _at(rig, "step") == "occupied" and [(p["label"], p["linked"]) for p in _at(rig, "placed")] == [("USB-A", True), ("USB-A 2", False)]
        assert abs(_modules(rig, WIZ)["board"]["x"] - 0.5) < 0.01
        assert _w(rig, "save()") is True
        saved = _files(m)
        assert len(saved) == 1 and "drafts" not in saved[0], saved
        # begun again and nothing changed: no draft
        _begin(rig, m)
        assert _at(rig, "step") == "shape"
        _w(rig, "cancel()")
        rig.settle(0.6)
        assert _files(m) == saved, _files(m)
    finally:
        _back(rig)


# ---- the drawing -----------------------------------------------------------

def check_the_labels(rig):
    """Ports anywhere on a face, up to forty of them: no label on another or
    on the face, all inside, and no two lines across each other."""
    dice = random.Random(7)
    try:
        for turn in range(60):
            n = dice.choice((1, 2, 7, 16, 25, 40))
            wide, high, left, right = 900, dice.choice((600, 1100)), 260, 640
            ports, y = [], 20.0
            while len(ports) < n:
                # a row of one to four, near each other as sockets are
                x = dice.uniform(left + 5, right - 60)
                for _ in range(dice.randint(1, 4)):
                    if len(ports) < n and x < right - 4:
                        ports.append({"x": x, "y": y + dice.uniform(0, 2), "module": "a" if y < high / 2 else "b"})
                    x += dice.uniform(14, 50)
                y += dice.uniform(6, 2 * high / n)
                y = y if y < high - 20 else 20 + dice.uniform(0, 5)
            room = {"left": left, "right": right, "width": wide, "height": high, "labelWide": 200, "labelHigh": 40, "gap": 4, "heading": 16, "row": 4, "lane": 5}
            got = rig.probe("%s.leaders(%s, %s).map(l => ({ left: l.left, y: l.y, high: l.high, heads: l.heads, line: l.line.map(p => [p.x, p.y]) }))" % (MAP, json.dumps(ports), json.dumps(room)))
            assert len(got) == n
            for side in (True, False):
                column = sorted((g["y"] - g["high"] / 2 - (16 if g["heads"] else 0), g["y"] + g["high"] / 2) for g in got if g["left"] is side)
                assert all(a[1] <= b[0] + 0.01 for a, b in zip(column, column[1:])), (turn, "labels overlap", column)
                assert not column or (column[0][0] >= -0.01 and column[-1][1] <= high + 0.01), (turn, "outside", column)
                assert not column or min(b - a for a, b in column) >= 20, (turn, "too low to read", n)
            for i, a in enumerate(got):
                assert abs(a["line"][0][0] - ports[i]["x"]) < 0.01 and abs(a["line"][-1][0] - (200 if a["left"] else 700)) < 0.01, a
                for b in got[i + 1:]:
                    for p, q in zip(a["line"], a["line"][1:]):
                        for r, t in zip(b["line"], b["line"][1:]):
                            assert not _cross(p, q, r, t), (turn, "lines cross", a, b)
    finally:
        _back(rig)


def _window(rig):
    return [w["rect"] for w in rig.windows() if w["title"] == "Penetrations"][0]


def _press(rig, text):
    at = rig.wait_for(lambda: rig.spot("text", text, top=PANE), 10, what="%r in the window" % text)
    rect = _window(rig)
    rig.click(round(rect[0] + at[0]), round(rect[1] + at[1]))


def _on_back(rig, fx, fy):
    """Where a place on the back, as the wizard draws it, is on the screen."""
    at = rig.probe("(f => { const p = f.at(%f, %f), h = root.find(f, 'objectName', 'faceHand'), q = h.parent.mapToItem(null, p.x, p.y); return [q.x, q.y]; })"
                   "(root.find(root.find(%s, 'objectName', 'wizardDesk'), 'objectName', 'portFace'))" % (fx, fy, PANE))
    rect = _window(rig)
    return round(rect[0] + at[0]), round(rect[1] + at[1])


def check_a_whole_desktop_with_the_pointer(rig):
    """A machine built by hand, its firmware full of placeholders, at a
    large text size: from CALIBRATE to a finished drawing with the pointer
    alone, and nothing that is plugged in taken out."""
    mark = rig.mark()
    try:
        rig.write_config({"appearance": {"fontScale": 1.35}})
        rig.wait_probe("Tokens.font.scale", 1.35, 15)
        m = _tower(rig, "built", board=("Default string", "Default string"))
        m.on()
        rig.ipc("hardware", "open")
        rig.wait_probe("Hardware.pane !== null && Hardware.pane.picked", "map")
        m.read()
        rig.probe("(() => { %s.settleMs = 150; return true; })()" % WIZ)
        rig.settle(0.8)
        rig.shot("desk-1-first")
        _press(rig, "Calibrate")  # (sway gives the window the keys and clicks after the first)
        if _at(rig, "step") == "idle":
            _press(rig, "Calibrate")
        rig.wait_probe(WIZ + ".step", "shape")
        rig.settle(0.4)
        # the board, dragged a little down
        board = _modules(rig, WIZ)["board"]
        x, y = _on_back(rig, board["x"] + board["w"] / 2, board["y"] + board["h"] / 2)
        rig.drag((x, y), (x, y + 20))
        rig.wait_for(lambda: _modules(rig, WIZ)["board"]["y"] > board["y"] + 0.01, 5, what="the board moved")
        rig.settle(0.3)
        rig.shot("desk-2-shape")
        _press(rig, "Next")
        rig.wait_probe(WIZ + ".step", "draw")
        _press(rig, "USB-A")
        rig.settle(0.3)
        board = _modules(rig, WIZ)["board"]
        for i in range(5):
            rig.click(*_on_back(rig, board["x"] + board["w"] * 0.5, board["y"] + board["h"] * (0.1 + 0.15 * i)))
            rig.wait_for(lambda: len(_at(rig, "placed")) == i + 1, 5, what="%d ports drawn" % (i + 1))
        rig.settle(0.3)
        rig.shot("desk-3-draw")
        _press(rig, "Next")
        rig.wait_probe(WIZ + ".step", "occupied")
        rig.settle(0.3)
        rig.shot("desk-4-occupied")
        assert rig.spot("text", "Which port is “Rig Keyboard” in?", top=PANE), "the keyboard is not asked about"
        one = [p for p in _at(rig, "placed") if p["label"] == "USB-A"][0]
        rig.click(*_on_back(rig, one["fx"], one["fy"]))
        rig.wait_for(lambda: rig.spot("text", "Which port is “Rig Mouse” in?", top=PANE), 5, what="the mouse asked about")
        two = [p for p in _at(rig, "placed") if p["label"] == "USB-A 2"][0]
        rig.settle(0.3)
        rig.click(*_on_back(rig, two["fx"], two["fy"]))
        rig.wait_for(lambda: [p["linked"] for p in _at(rig, "placed")].count(True) == 2, 5, what="two told")
        _press(rig, "4  The empty ports")
        rig.wait_probe(WIZ + ".step", "empty")
        rig.settle(0.3)
        rig.shot("desk-5-empty")
        _press(rig, "Start")
        rig.wait_probe(WIZ + ".listening", "waiting")
        for n, port in enumerate((5, 6, 7)):
            m.plug("1-%d" % port, "Dongle", 12)
            m.read()
            rig.wait_probe(WIZ + ".sequence.filter(s => s.linked).length", n + 1)
            if n == 1:
                rig.settle(0.3)
                rig.shot("desk-6-round")
            m.pull("1-%d" % port)
            m.read()
            if n == 1:
                # stopped in the middle, what was heard at 2 dragged to 3 and
                # back, and on from there
                _press(rig, "Stop")
                rig.wait_probe(WIZ + ".listening", "")
                rig.settle(0.3)
                rig.shot("desk-7-heard")
                for a, b, linked in ((1, 2, [True, False, True]), (2, 1, [True, True, False])):
                    tags = "(top => { const out = []; (function walk(i) { if (i.objectName === 'heardTag') out.push(i); for (const c of i.children) walk(c); })(top); return out; })(%s)" % PANE
                    ends = [rig.probe("(t => { const q = t.mapToItem(null, 60, t.height / 2); return [q.x, q.y]; })(%s[%d])" % (tags, i)) for i in (a, b)]
                    rect = _window(rig)
                    rig.drag(*[(round(rect[0] + x), round(rect[1] + y)) for x, y in ends])
                    rig.wait_probe(WIZ + ".sequence.map(s => s.linked)", linked)
                _press(rig, "Start")
                rig.wait_probe(WIZ + ".listening", "waiting")
        rig.wait_probe(WIZ + ".listening", "")
        _press(rig, "Next")
        rig.wait_probe(WIZ + ".step", "review")
        rig.settle(0.3)
        rig.shot("desk-8-review")
        _press(rig, "Save")
        rig.wait_probe(WIZ + ".step", "idle")
        got = rig.probe(MAP + ".ports.filter(p => p.placed)")
        assert len(got) == 5 and all(p["calibrated"] and p["mapped"] for p in got), got
        rig.wait_for(lambda: rig.spot("text", "Recalibrate", top=PANE), 5, what="RECALIBRATE")
        rig.settle(0.5)
        rig.shot("desk-9-done")
        assert not rig.log_errors(since=mark)
    finally:
        _back(rig)
        rig.write_config({"appearance": {"fontScale": 1}})


def check_what_a_full_desktop_looks_like(rig):
    """Twenty-six ports on two faces at a large text size, for whoever reads
    the run's pictures: a face, one part alone, and a card that is gone.
    Every label is high enough to read."""
    mark = rig.mark()
    try:
        rig.write_config({"appearance": {"fontScale": 1.35}})
        rig.wait_probe("Tokens.font.scale", 1.35, 15)
        m = _tower(rig, "full")
        _begin(rig, m)
        panel = _w(rig, "addPanel('front')")
        _w(rig, "go('draw')")
        board = _modules(rig, WIZ)["board"]
        for kind, x, y in (("ps2", 0.5, 0.04), ("usb-a", 0.3, 0.13), ("usb-a", 0.7, 0.13), ("hdmi", 0.5, 0.22), ("displayport", 0.5, 0.32), ("optical", 0.3, 0.42),
                           ("usb-a", 0.3, 0.5), ("usb-a", 0.7, 0.5), ("usb-c", 0.5, 0.6), ("ethernet", 0.6, 0.7), ("usb-a", 0.3, 0.8), ("usb-a", 0.7, 0.8),
                           ("audio", 0.2, 0.92), ("audio", 0.5, 0.92), ("audio", 0.8, 0.92)):
            _w(rig, "addPort('board', '%s', %f, %f)" % (kind, board["x"] + board["w"] * x, board["y"] + board["h"] * y))
        _draw(rig, "card-1", ["displayport", "displayport", "displayport", "hdmi"])
        _draw(rig, "supply", ["power"])
        front = _draw(rig, panel, ["usb-a", "usb-a", "usb-c", "audio", "audio", "sd"])
        _w(rig, "go('occupied')")
        _tell(rig, front["USB-A 7"])
        assert _w(rig, "save()") is True
        m.read()
        rig.ipc("hardware", "open")
        rig.wait_for(lambda: rig.spot("text", "PORT MAP", top=PANE), 10, what="the window")
        rig.settle(0.8)
        shown = "root.find(%s, 'objectName', 'portDesk')" % PANE
        sheet = "root.find(%s, 'objectName', 'portFace')" % shown
        assert rig.probe(shown + ".faces") == ["back", "front"]
        assert rig.probe(sheet + ".lines.every(l => l.high >= Tokens.t(20))") is True
        # (nothing of a label is cut, and what has no live state says so)
        cut = "(top => { const out = []; (function walk(i) { if (i.visible === false) return; if (i.truncated === true) out.push(i.text); for (const c of i.children) walk(c); })(top); return out; })(%s)" % shown
        assert rig.probe(cut) == [], rig.probe(cut)
        rig.shot("desk-full-wide")
        rig.swaymsg('[title="^Penetrations$"] floating enable, resize set 1180 900, move position 80 60')
        rig.wait_probe(shown + ".wide", False, 10)
        tall = sheet + ".lines.every(l => l.high >= Tokens.t(33))"
        for face, n in (("back", 20), ("front", 6)):
            rig.probe("(() => { %s.face = '%s'; return true; })()" % (shown, face))
            rig.settle(0.3)
            assert rig.probe(shown + ".faces") == [face] and rig.probe(sheet + ".shown.length") == n
            assert rig.probe(tall) is True and rig.probe(cut) == [], (face, rig.probe(cut))
            rig.shot("desk-full-" + face)
        assert rig.spot("text", "Front  ·  1 in use", top=PANE), "the front's tab doesn't say what is in use"
        rig.probe("(() => { %s.zoom = 'board'; return true; })()" % shown)
        rig.settle(0.3)
        rig.shot("desk-full-board")
        rig.probe("(() => { %s.zoom = ''; %s.face = 'back'; return true; })()" % (shown, shown))
        _out(m, SLOT1)
        m.read()
        rig.settle(0.3)
        rig.shot("desk-full-gone")
        assert not rig.log_errors(since=mark)
    finally:
        _back(rig)
        rig.write_config({"appearance": {"fontScale": 1}})
