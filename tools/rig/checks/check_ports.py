# tools/rig/checks/check_ports.py
"""The port map (services/Ports, modules/hardware/PortMap, the plugin's
LaptopPorts and PortCalibration) on made-up machines, each a /sys and a
/proc of files: which ports are found and which are not, the checks on the
firmware's positions, the order of their sources, the two halves of a port
made one, a hub's devices on the port it is in, the layout files, the whole
calibration with its odd cases, and the drawing at several sizes."""

import json
import os
import shutil

RIG = {"group": "ports", "timeout": 150, "split": 4}

MAP = "Ports.map"
WIZ = "Ports.wizard"
PANE = "Hardware.pane"
A = "0000:00:14.0"
B = "0000:00:0d.0"


class Machine:
    """A machine of files. Its USB ports are named as the kernel names
    them; what is plugged in is put on it and taken off as files are."""

    def __init__(self, rig, name, dmi=("Maker", "Model One", "V1"), chassis=10):
        self.rig = rig
        self.top = os.path.join(rig.dir, "ports-" + name)
        shutil.rmtree(self.top, ignore_errors=True)
        self.user = os.path.join(self.top, "user")
        self.shipped = os.path.join(self.top, "shipped")
        for d in ("sys/bus/usb/devices", "sys/devices", "proc", "shipped"):
            os.makedirs(os.path.join(self.top, d))
        if dmi:
            for f, v in zip(("sys_vendor", "product_name", "product_version"), dmi):
                self.write("sys/class/dmi/id/" + f, v)
        if chassis:
            self.write("sys/class/dmi/id/chassis_type", chassis)
        if chassis == 10:
            self.write("sys/class/power_supply/BAT0/type", "Battery")
        self.jacks = {}

    def path(self, *p):
        return os.path.join(self.top, *p)

    def write(self, path, text):
        os.makedirs(os.path.dirname(self.path(path)), exist_ok=True)
        with open(self.path(path), "w") as f:
            f.write("%s\n" % text)

    def link(self, path, target):
        os.makedirs(os.path.dirname(self.path(path)), exist_ok=True)
        os.symlink(target, self.path(path))

    def bus(self, number, side, pci=A, parent="pci0000:00"):
        real = "sys/devices/%s/%s/usb%d" % (parent, pci, number)
        self.write(real + "/speed", 480 if side == 2 else 10000)
        self.link("sys/bus/usb/devices/usb%d" % number, self.path(real))

    def port(self, kernel, connect="hotplug", place=None, peer=None, connector=None):
        """`kernel`: "usb3-port2", or "3-2-port1" on a hub. `place`: panel,
        horizontal, and "lid" or "dock"."""
        hub, _, _n = kernel.rpartition("-port")
        inter = hub[3:] + "-0:1.0" if hub.startswith("usb") else hub + ":1.0"
        base = "sys/bus/usb/devices/%s/%s/%s" % (hub, inter, kernel)
        os.makedirs(self.path(base), exist_ok=True)
        if connect is not None:
            self.write(base + "/connect_type", connect)
        if place:
            for f, v in (("panel", place[0]), ("horizontal_position", place[1]), ("vertical_position", "upper"),
                         ("lid", "yes" if "lid" in place else "no"), ("dock", "yes" if "dock" in place else "no")):
                self.write(base + "/physical_location/" + f, v)
        if peer:
            self.link(base + "/peer", "../../" + peer)
        if connector:
            self.link(base + "/connector", "../../" + connector)

    def plug(self, device, name, mbps=480, hub=False, fixed=False):
        base = "sys/bus/usb/devices/" + device
        for f, v in (("product", name), ("speed", mbps), ("bDeviceClass", "09" if hub else "00"),
                     ("removable", "fixed" if fixed else "removable")):
            self.write(base + "/" + f, v)

    def pull(self, *devices):
        for d in devices:
            shutil.rmtree(self.path("sys/bus/usb/devices", d))

    def typec(self, number, partner=None):
        """`partner`: None, "sink" (it charges us) or "source"."""
        real = "sys/devices/platform/RIGC000:00/typec/port%d" % number
        self.write(real + "/power_role", "source [sink]" if partner == "sink" else "[source] sink")
        gone = self.path(real, "port%d-partner" % number)
        shutil.rmtree(gone, ignore_errors=True)
        if partner:
            os.makedirs(gone)
        if not os.path.lexists(self.path("sys/class/typec/port%d" % number)):
            self.link("sys/class/typec/port%d" % number, self.path(real))

    def jack(self, name, on):
        self.jacks[name] = on
        with open(self.path("jacks"), "w") as f:
            f.write("".join("rigcard\t%s\t%d\n" % (n, v) for n, v in self.jacks.items()))

    def video(self, name, on, pci="0000:00:02.0"):
        real = "sys/devices/pci0000:00/%s/drm/card1/card1-%s" % (pci, name)
        self.write(real + "/status", "connected" if on else "disconnected")
        if not os.path.lexists(self.path("sys/class/drm/card1-" + name)):
            self.link("sys/class/drm/card1-" + name, self.path(real))

    def layout(self, where, name, ports, machine=("Maker", "Model One", "V1"), **more):
        said = dict(zip(("vendor", "product", "version"), machine)) if machine else {"name": "unknown-machine"}
        d = {"schemaVersion": 1, "machine": said, "ports": ports}
        d.update(more)
        self.raw(where, name, json.dumps(d))

    def raw(self, where, name, text):
        os.makedirs(where, exist_ok=True)
        with open(os.path.join(where, name), "w") as f:
            f.write(text)

    # ---- the shell on it ----
    def on(self):
        """Have the shell read this machine in the real one's place."""
        self.rig.probe("(() => { %s.userDir = %s; %s.shippedDir = %s; %s.root = %s; return true; })()" % (
            MAP, json.dumps(self.user), MAP, json.dumps(self.shipped), MAP, json.dumps(self.top)))
        return self.read()

    def read(self):
        n = self.rig.probe(MAP + ".reads")
        self.rig.probe("(() => { %s.rescan(); return true; })()" % MAP)
        self.rig.wait_probe("%s.reads > %d" % (MAP, n), True, 10)
        return Ports(self.rig)


class Ports:
    def __init__(self, rig):
        self.all = rig.probe(MAP + ".ports")
        self.loose = rig.probe(MAP + ".unresolved")
        self.dock = rig.probe(MAP + ".viaDock")
        self.laptop = rig.probe(MAP + ".laptop")
        self.error = rig.probe(MAP + ".layoutError")

    def one(self, ident):
        found = [p for p in self.all if p["id"].endswith(ident)]
        assert len(found) == 1, (ident, self.all)
        return found[0]

    def ids(self):
        return [p["id"] for p in self.all]


def _test_machine_a(rig, name="a"):
    """The laptop of the work order: every external port has the same
    placeholder for a place, and one pair of halves alone is named."""
    m = Machine(rig, name, ("RIGNOVO", "83XX", "Rig 9 2-in-1"), 31)
    m.bus(1, 2, B)
    m.bus(2, 3, B)
    m.bus(3, 2, A)
    m.bus(4, 3, A)
    blank = ("unknown", "left")
    m.port("usb1-port1", "not used", ("top", "left"))
    for n in (1, 2, 3):
        m.port("usb2-port%d" % n, "hotplug", blank)
    for n in (1, 3, 5):
        m.port("usb3-port%d" % n, "hotplug", blank)
    m.port("usb3-port2", "hotplug", blank, "usb4-port1")
    m.port("usb3-port4", "hardwired", ("front", "center", "lid"))
    m.port("usb3-port6", "hardwired", blank)
    m.port("usb4-port1", "hotplug", blank, "usb3-port2")
    m.port("usb4-port2", "not used", ("top", "left"))
    m.plug("3-4", "Integrated Camera", fixed=True)
    m.plug("3-6", "Fingerprint reader", 12, fixed=True)
    for n in (0, 1, 2):
        m.typec(n)
    m.jack("Headphone Jack", False)
    m.jack("Headset Mic Jack", False)
    m.jack("HDMI/DP,pcm=5 Jack", False)
    for n in (1, 2, 3):
        m.video("DP-%d" % n, False)
    m.video("eDP-1", True)
    return m


def _good_machine(rig, name="good"):
    """Firmware that says where things are."""
    m = Machine(rig, name)
    m.bus(1, 2)
    m.bus(2, 3)
    for n, place in ((1, ("left", "left")), (2, ("left", "right")), (3, ("right", "left")), (4, ("right", "left")), (5, ("back", "left"))):
        m.port("usb1-port%d" % n, "hotplug", place, "usb2-port%d" % n)
        m.port("usb2-port%d" % n, "hotplug", place, "usb1-port%d" % n)
    m.port("usb1-port6", "hardwired", ("front", "center", "lid"))
    m.port("usb1-port7", "not used")
    m.plug("1-6", "Webcam", fixed=True)
    return m


def _back(rig):
    """The shell on the real machine again, the wizard and the window shut."""
    rig.probe("(() => { %s.cancel(); %s.root = ''; %s.userDir = '/nonexistent-rig'; %s.shippedDir = ''; return true; })()" % (WIZ, MAP, MAP, MAP))
    rig.ipc("hardware", "close")


# ---- what is found ---------------------------------------------------------

def check_machine_a_before_calibration(rig):
    """Four USB ports and the jack; the camera, the reader and what the
    firmware calls unused are none; every placeholder place is refused; the
    USB 3 halves nothing pairs are unresolved and not ports."""
    try:
        got = _test_machine_a(rig).on()
        assert got.laptop is True
        assert got.ids() == ["pci-%s/usb2/%d" % (A, n) for n in (1, 2, 3, 5)] + ["jack-rigcard/Headphone"], got.ids()
        assert {(p["side"], p["positionSource"], p["calibrated"]) for p in got.all} == {("", "none", False)}, got.all
        usb3 = [u["id"] for u in got.loose if u["kind"] == "usb3"]
        assert usb3 == ["pci-%s/usb3/%d" % (B, n) for n in (1, 2, 3)], got.loose
        assert len([u for u in got.loose if u["kind"] == "typec"]) == 3, got.loose
        # the pair the firmware names is one port, whole
        assert got.one("usb2/2")["missingHalf"] == "" and got.one("usb2/1")["missingHalf"] == "usb3"
        text = rig.ipc("ports", "dump")
        assert "usb3-port2 = pci-%s/usb2/2; usb4-port1 = pci-%s/usb3/1" % (A, A) in text, text
        assert "Integrated Camera" in text.split("every kernel USB port")[1], text
    finally:
        _back(rig)


def check_good_firmware_is_used_as_approximate(rig):
    """Good firmware puts each port on its side, never as confirmed. The
    words are for one who faces the side: on the right side "left" is the
    front end, at the back it is a seated user's right. Two in one third are
    spaced in it, their order said to be unknown."""
    try:
        m = _good_machine(rig)
        got = m.on()
        assert len(got.all) == 5 and not got.loose, got.all
        assert {p["positionSource"] for p in got.all} == {"firmware"} and not any(p["calibrated"] for p in got.all), got.all
        at = {p["id"][-1]: (p["side"], round(p["position"], 3), p["orderKnown"]) for p in got.all}
        assert at == {"1": ("left", 0.167, True), "2": ("left", 0.833, True), "3": ("right", 0.778, False),
                      "4": ("right", 0.889, False), "5": ("back", 0.833, True)}, at
        assert all(p["type"] == "usb-a" for p in got.all), got.all
    finally:
        _back(rig)


def check_firmware_that_is_not_believed(rig):
    """Every port in one spot: none is. The two halves of one apart, a
    port in the lid, on a dock, on the top or the foot: that port is not.
    And with no physical_location at all there are ports and no places."""
    try:
        m = Machine(rig, "same")
        m.bus(1, 2)
        for n in (1, 2, 3):
            m.port("usb1-port%d" % n, "hotplug", ("left", "center"))
        assert {p["positionSource"] for p in m.on().all} == {"none"}
        m = Machine(rig, "mixed")
        m.bus(1, 2)
        m.bus(2, 3)
        m.port("usb1-port1", "hotplug", ("left", "left"), "usb2-port1")
        m.port("usb2-port1", "hotplug", ("right", "left"), "usb1-port1")
        for n, place in ((2, ("left", "left", "lid")), (3, ("right", "left", "dock")), (4, ("top", "left")), (5, ("bottom", "left")), (6, ("right", "center"))):
            m.port("usb1-port%d" % n, "hotplug", place)
        got = m.on()
        assert {p["id"][-1]: p["side"] for p in got.all} == {"6": "right", "1": "", "2": "", "3": "", "4": "", "5": ""}, got.all
        m = Machine(rig, "noplace")
        m.bus(1, 2)
        m.port("usb1-port1")
        m.port("usb1-port2", None)
        m.port("usb1-port3", "unknown")
        m.port("usb1-port4", "hardwired")
        got = m.on()
        assert [(p["id"][-1], p["possible"], p["side"]) for p in got.all] == [("1", False, ""), ("2", True, ""), ("3", True, "")], got.all
    finally:
        _back(rig)


def check_nothing_to_read(rig):
    """A machine with no USB, no DMI, no typec, no jacks: no ports, no
    crash, and a window that says so and offers a calibration."""
    mark = rig.mark()
    try:
        m = Machine(rig, "empty", None, None)
        m.write("sys/class/power_supply/BAT0/type", "Battery")
        got = m.on()
        assert got.all == [] and got.loose == [] and got.laptop is True and got.error == "", vars(got)
        assert rig.probe(MAP + ".machine") == "Unknown machine"
        rig.ipc("hardware", "open")
        rig.wait_for(lambda: rig.spot("text", "No port has a place yet", top=PANE), 10, what="the drawing says it has no port")
        assert rig.spot("text", "Calibrate", top=PANE), "no CALIBRATE key"
        assert rig.spot("text", "Port positions not confirmed", top=PANE)
        assert not rig.log_errors(since=mark)
    finally:
        _back(rig)


def check_hubs(rig):
    """A device on a hub is on the laptop port the hub is in, and the hub's
    own ports are none. A hub on the board is the machine's: its ports are
    listed, and what is in one shows there."""
    try:
        m = _good_machine(rig, "hub")
        m.plug("1-1", "Desk Hub", hub=True)
        m.plug("2-1", "Desk Hub", 5000, hub=True)
        m.port("1-1-port1")
        m.port("1-1-port2")
        m.plug("1-1.2", "Rig Mouse", 12)
        m.plug("2-1.1", "Rig Disk", 5000)
        got = m.on()
        assert len(got.all) == 5 and not got.loose, got.all
        one = got.one("usb2/1")
        assert one["connected"] and "Rig Mouse" in one["deviceName"] and "Rig Disk" in one["deviceName"], one
        assert [p["connected"] for p in got.all].count(True) == 1, got.all
        m = Machine(rig, "inside")
        m.bus(1, 2)
        m.port("usb1-port1")
        m.port("usb1-port2", "hardwired")
        m.plug("1-2", "Board Hub", hub=True, fixed=True)
        m.port("1-2-port1")
        m.port("1-2-port2")
        m.port("1-2-port3", "not used")
        m.plug("1-2.2", "Rig Stick")
        got = m.on()
        assert [p["id"].split("usb2/")[1] for p in got.all] == ["1", "2.1", "2.2"], got.all
        assert [p["connected"] for p in got.all] == [False, False, True] and got.all[2]["deviceName"] == "Rig Stick", got.all
    finally:
        _back(rig)


def check_usb_a_and_hdmi(rig):
    """USB-A and HDMI alone, no USB-C class: every kind is known, and a
    screen on the HDMI shows. The built-in panel is no port."""
    try:
        m = Machine(rig, "plain")
        m.bus(1, 2)
        m.port("usb1-port1")
        m.port("usb1-port2")
        m.video("HDMI-A-1", False)
        m.video("eDP-1", True)
        got = m.on()
        assert [(p["type"], p["connected"]) for p in got.all] == [("usb-a", False), ("usb-a", False), ("hdmi", False)], got.all
        m.video("HDMI-A-1", True)
        assert m.read().all[2]["connected"] is True
        assert rig.probe(WIZ + ".kinds") == ["usb-a", "hdmi"]
    finally:
        _back(rig)


def check_a_desktop_with_nothing_placed(rig):
    """No laptop, and no drawing of one: the ports in a list with what is
    in them and no made-up places, and a CALIBRATE that finds them."""
    try:
        m = Machine(rig, "desktop", chassis=3)
        m.bus(1, 2)
        m.port("usb1-port1")
        m.port("usb1-port2")
        m.plug("1-2", "Rig Stick")
        got = m.on()
        assert got.laptop is False and len(got.all) == 2
        assert {(p["side"], p["positionSource"], p["placed"]) for p in got.all} == {("", "none", False)}, got.all
        rig.ipc("hardware", "open")
        rig.wait_for(lambda: rig.spot("text", "USB-A 2  ·  Rig Stick  ·  USB 2, 480 Mb/s", top=PANE), 10, what="the stick's line")
        assert rig.probe("root.find(%s, 'objectName', 'portDiagram') === null" % PANE) is True
        assert rig.spot("text", "Calibrate", top=PANE)
    finally:
        _back(rig)


def check_a_docks_ports_are_not_the_laptops(rig):
    """A controller that came with a Thunderbolt dock: none of its ports is
    listed, and its devices are "via dock"."""
    try:
        m = _good_machine(rig, "dock")
        dock = "0000:05:00.0"
        m.bus(3, 2, dock, "pci0000:00/0000:00:07.0")
        m.write("sys/devices/pci0000:00/0000:00:07.0/%s/removable" % dock, "removable")
        m.port("usb3-port1")
        m.plug("3-1", "Dock Keyboard", 12)
        m.write("sys/bus/thunderbolt/devices/0-1/device_name", "Rig Dock")
        got = m.on()
        assert len(got.all) == 5 and not any(p["connected"] for p in got.all), got.all
        assert got.dock == ["Rig Dock", "Dock Keyboard"], got.dock
    finally:
        _back(rig)


# ---- the layouts -----------------------------------------------------------

def _saved(n, side="left", position=0.5, pci=A, **more):
    d = {"label": "Port %s" % n, "type": "usb-a", "side": side, "position": position, "usb2": "pci-%s/usb2/%s" % (pci, n)}
    d.update(more)
    return d


def check_which_source_wins(rig):
    """The user's calibration before the shipped layout, that before the
    firmware, port by port; and a saved port is the same one after the bus
    numbers have changed."""
    try:
        m = _good_machine(rig, "order")
        m.layout(m.shipped, "any-name.json", [_saved(1, "back", 0.1), _saved(2, "front", 0.2)])
        m.layout(m.shipped, "another.json", [_saved(3, "front", 0.9)], machine=("Maker", "Model Two", "V1"))
        m.layout(m.user, "mine.json", [_saved(1, "right", 0.3)])
        got = m.on()
        assert len(got.all) == 5, got.ids()
        said = {p["id"][-1]: (p["positionSource"], p["side"], p["calibrated"]) for p in got.all}
        assert said == {"1": ("user", "right", True), "2": ("shipped", "front", False), "3": ("firmware", "right", False),
                        "4": ("firmware", "right", False), "5": ("firmware", "back", False)}, said
        # the half the firmware pairs with a calibrated one is that port's
        assert got.one("usb2/1")["missingHalf"] == ""
        again = Machine(rig, "renumbered")
        again.bus(7, 2)
        again.bus(5, 3)
        again.port("usb7-port1", "hotplug", None, "usb5-port1")
        again.port("usb5-port1", "hotplug", None, "usb7-port1")
        again.plug("5-1", "Rig Disk", 10000)
        again.layout(again.user, "mine.json", [_saved(1, "right", 0.3)])
        one = again.on().one("usb2/1")
        assert one["calibrated"] and one["connected"] and one["speed"] == "USB 3, 10 Gb/s", one
    finally:
        _back(rig)


def check_layouts_that_cannot_be_used(rig):
    """Garbled, from a newer shell, for another machine under this one's
    name: said in words, and the ports are there without it. A port of a
    layout that makes no sense costs that port alone. Saving puts an
    unreadable file aside."""
    try:
        m = _good_machine(rig, "broken")
        name = "maker-model-one-v1.json"
        for text, why in (("{ not json", "not JSON"), ("[1]", "not a layout"), ('{"schemaVersion": 1}', "names another machine")):
            m.raw(m.user, name, text)
            got = m.on()
            assert why in got.error and len(got.all) == 5 and not got.all[0]["calibrated"], (text, got.error)
        m.layout(m.user, name, [_saved(1)], schemaVersion=2)
        assert "newer version" in m.read().error
        m.layout(m.user, name, [{"type": "usb-a"}, _saved(1, position="x"), _saved(2, "top"), _saved(3, position=7), _saved(3), 5, _saved(4, type="warp")])
        got = m.read()
        assert got.error == "" and [(p["id"][-1], p["position"]) for p in got.all if p["calibrated"]] == [("3", 1)], got.all
        # the window says so, and a new calibration can still be saved
        m.raw(m.user, name, "{ mine, half mended")
        m.read()
        rig.ipc("hardware", "open")
        rig.wait_probe("Hardware.open", True)
        rig.wait_for(lambda: "Calibrate to make a new one" in rig.probe("root.find(%s, 'objectName', 'portMap').contentItem.children[0].children.map(c => c.text ?? '').join(' ')" % PANE), 10, what="the window's word on it")
        rig.probe("(() => { %s.only('pci-%s/usb2/1'); %s.place('usb-a', 'Mended', 'left', 0.5); return true; })()" % (WIZ, A, WIZ))
        assert rig.probe(MAP + ".layoutError") == ""
        with open(os.path.join(m.user, name + ".unreadable")) as f:
            assert f.read() == "{ mine, half mended"
        nameless = Machine(rig, "nameless", None)
        nameless.bus(1, 2)
        nameless.port("usb1-port1")
        nameless.layout(nameless.user, "unknown-machine.json", [_saved(1)], machine=None)
        assert nameless.on().all[0]["calibrated"] is True
    finally:
        _back(rig)


# ---- the calibration -------------------------------------------------------

def _step(rig, want):
    rig.wait_probe(WIZ + ".step", want, 10)


def _do(rig, call):
    rig.probe("(() => { %s.%s; return true; })()" % (WIZ, call))


def _begin(rig, m):
    m.on()
    rig.ipc("hardware", "open")
    rig.wait_probe("Hardware.open", True)
    m.read()
    rig.probe("(() => { %s.settleMs = 200; %s.stuckMs = 15000; %s.begin(); return true; })()" % (WIZ, WIZ, WIZ))
    _step(rig, "start")


def _files(m):
    return sorted(os.listdir(m.user)) if os.path.isdir(m.user) else []


def check_a_whole_calibration(rig):
    """Machine A from nothing to a finished map by the wizard alone: each
    port once, both halves of it one port, the camera never asked about;
    nothing is written before Save, and what is written is read again."""
    mark = rig.mark()
    try:
        m = _test_machine_a(rig, "round")
        m.typec(1, "sink")
        _begin(rig, m)
        assert rig.probe(WIZ + ".stillPlugged") == ["The charger"], rig.probe(WIZ + ".stillPlugged")
        m.typec(1)
        m.read()
        assert rig.probe(WIZ + ".stillPlugged") == []
        _do(rig, "next()")
        _step(rig, "plug")
        rounds = [
            # (the halves of one port on two controllers, as this one has them)
            ([("3-1", "Rig Disk", 480), ("2-1", "Rig Disk", 10000)], 0, "left", 0.15, "usb-c"),
            ([("3-3", "Rig Dongle", 12)], 1, "left", 0.35, "usb-c"),
            ([("3-2", "Rig Dongle", 12)], None, "left", 0.6, "usb-a"),
            ([("3-5", "Rig Dongle", 12)], 2, "right", 0.2, "usb-c"),
        ]
        for i, (devices, c, side, at, kind) in enumerate(rounds):
            for d in devices:
                m.plug(*d)
            if c is not None:
                m.typec(c, "source")
            m.read()
            _step(rig, "place")
            found = rig.probe(WIZ + ".found")
            assert found["type"] == kind and devices[0][1] in found["name"] and found["side"] == "", found
            _do(rig, "place('%s', '', '%s', %s)" % (kind, side, at))
            _step(rig, "unplug")
            m.pull(*[d[0] for d in devices])
            if c is not None:
                m.typec(c)
            m.read()
            _step(rig, "plug")
            assert rig.probe(WIZ + ".done") == i + 1
        m.jack("Headphone Jack", True)
        m.jack("Headset Mic Jack", True)
        m.read()
        _step(rig, "place")
        assert rig.probe(WIZ + ".found.type") == "audio"
        _do(rig, "place('audio', 'My own words', 'right', 0.5)")
        m.jack("Headphone Jack", False)
        m.jack("Headset Mic Jack", False)
        m.read()
        _step(rig, "plug")
        _do(rig, "finish()")
        _step(rig, "review")
        assert _files(m) == [], "written before Save"
        assert [p["missingHalf"] for p in rig.probe(WIZ + ".placed")] == ["", "usb3", "", "usb3", ""]
        _do(rig, "save()")
        _step(rig, "idle")
        # on the map at once, with nothing read again
        got = Ports(rig)
        assert [(p["label"], p["type"]) for p in got.all] == [
            ("Left USB-C", "usb-c"), ("Left USB-C 2", "usb-c"), ("Left USB-A", "usb-a"), ("Right USB-C", "usb-c"), ("My own words", "audio")], got.all
        assert all(p["calibrated"] and p["mapped"] for p in got.all) and not [u for u in got.loose if u["kind"] == "typec"], got.loose
        assert _files(m) == ["rignovo-83xx-rig-9-2-in-1.json"], _files(m)
        # the same from the file, and live
        m.plug("2-1", "Rig Disk", 10000)
        m.jack("Headphone Jack", True)
        got = m.read()
        assert [p["label"] for p in got.all if p["connected"]] == ["Left USB-C", "My own words"], got.all
        # for others: no words of the user's own
        out = m.path("shared.json")
        assert rig.ipc("ports", "exportTo", out).strip() == "written"
        with open(out) as f:
            text = f.read()
        assert "My own words" not in text and "Rig Disk" not in text and json.loads(text)["schemaVersion"] == 1, text
        assert not rig.log_errors(since=mark)
    finally:
        _back(rig)


def check_a_round_with_a_usb_3_drive(rig):
    """Machine A as it was seen to answer, a USB 3 drive going round: in
    USB-A its USB 3 half, paired by the firmware; in a USB-C port the
    connector and the USB 3 half alone; the charger a connector and nothing
    more. Each is one port, and the USB 2 halves left over are unresolved
    and no ports. A dongle in a second round finds its port by the
    connector and adds the half."""
    try:
        m = _test_machine_a(rig, "drive")
        _begin(rig, m)
        _do(rig, "next()")
        _step(rig, "plug")
        for device, c, partner, side, at in (("4-1", None, None, "left", 0.7), ("2-2", 0, "source", "left", 0.2),
                                             (None, 1, "sink", "left", 0.4), ("2-3", 2, "source", "right", 0.3)):
            if c is not None:
                m.typec(c, partner)
            if device:
                m.plug(device, "USB DISK 3.0", 5000)
            m.read()
            _step(rig, "place")
            kind = "usb-a" if c is None else "usb-c"
            assert rig.probe(WIZ + ".found.type") == kind
            _do(rig, "place('%s', '', '%s', %s)" % (kind, side, at))
            if c is not None:
                m.typec(c)
            if device:
                m.pull(device)
            m.read()
            _step(rig, "plug")
        _do(rig, "finish()")
        assert [p["missingHalf"] for p in rig.probe(WIZ + ".placed")] == ["", "usb2", "both", "usb2"]
        _do(rig, "save()")
        got = m.read()
        assert [(p["label"], p["calibrated"]) for p in got.all] == [
            ("Left USB-C", True), ("Left USB-C 2", True), ("Left USB-A", True), ("Right USB-C", True), ("Headphone", False)], got.all
        assert {u["id"] for u in got.loose} == {"pci-%s/usb2/%d" % (A, n) for n in (1, 3, 5)} | {"pci-%s/usb3/1" % B}, got.loose
        _begin(rig, m)
        _do(rig, "next()")
        m.typec(0, "source")
        m.plug("3-1", "Dongle", 12)
        m.read()
        _step(rig, "known")
        assert rig.probe(WIZ + ".found.label") == "Left USB-C" and rig.probe(WIZ + ".found.added") is True
        _do(rig, "skip()")
        m.typec(0)
        m.pull("3-1")
        m.read()
        _step(rig, "plug")
        _do(rig, "finish()")
        _do(rig, "save()")
        m.plug("3-1", "Dongle", 12)
        assert [(p["label"], p["deviceName"]) for p in m.read().all if p["connected"]] == [("Left USB-C", "Dongle")]
    finally:
        _back(rig)


def check_cancelling_changes_nothing(rig):
    """Cancelled at each step, and with the window shut in the middle, the
    saved layout is the file it was."""
    try:
        m = _good_machine(rig, "cancel")
        name = "maker-model-one-v1.json"
        m.layout(m.user, name, [_saved(1, "left", 0.25)])
        with open(os.path.join(m.user, name)) as f:
            before = f.read()

        def same():
            assert _files(m) == [name]
            with open(os.path.join(m.user, name)) as f:
                assert f.read() == before
            assert [p["position"] for p in m.read().all if p["calibrated"]] == [0.25]

        for stop in ("start", "plug", "place", "unplug", "known", "review", "shut"):
            shutil.rmtree(m.path("sys/bus/usb/devices/1-2"), ignore_errors=True)
            shutil.rmtree(m.path("sys/bus/usb/devices/1-1"), ignore_errors=True)
            _begin(rig, m)
            if stop != "start":
                _do(rig, "next()")
                _step(rig, "plug")
            if stop in ("place", "unplug", "review", "shut"):
                m.plug("1-2", "Rig Stick")
                m.read()
                _step(rig, "place")
            if stop in ("unplug", "review"):
                _do(rig, "place('usb-a', 'x', 'right', 0.9)")
                _step(rig, "unplug")
            if stop == "known":
                m.plug("1-1", "Rig Stick")
                m.read()
                _step(rig, "known")
            if stop == "review":
                _do(rig, "finish()")
                _step(rig, "review")
            if stop == "shut":
                rig.ipc("hardware", "close")
            else:
                _do(rig, "cancel()")
            _step(rig, "idle")
            same()
    finally:
        _back(rig)


def check_the_wizards_odd_cases(rig):
    """Two devices at once are sent out again; a hub with devices on it is
    one device; a port done before is named, and can be placed anew; the
    other half found later joins its port, by itself or by "the same port";
    nothing for a while says so; a port placed by hand has no live state;
    what stays in at the start is part of the machine."""
    try:
        m = Machine(rig, "odd")
        m.bus(1, 2)
        m.bus(2, 3)
        for n in (1, 2, 3, 4):
            m.port("usb1-port%d" % n)
            m.port("usb2-port%d" % n)
        m.port("usb1-port5", "unknown")
        # a hub nobody can take out, on a port the firmware calls a socket
        m.plug("1-4", "Board Hub", hub=True)
        m.port("1-4-port1")
        _begin(rig, m)
        assert rig.probe(WIZ + ".stillPlugged") == ["Board Hub"]
        _do(rig, "next()")
        _step(rig, "plug")
        # two at once
        m.plug("1-1", "One")
        m.plug("1-2", "Two")
        m.read()
        _step(rig, "several")
        m.pull("1-1")
        m.read()
        assert rig.probe(WIZ + ".step") == "several"
        m.pull("1-2")
        m.read()
        _step(rig, "plug")
        # a hub with two things on it is one
        m.plug("1-1", "Desk Hub", hub=True)
        m.plug("1-1.1", "One")
        m.plug("1-1.2", "Two")
        m.read()
        _step(rig, "place")
        _do(rig, "place('usb-a', 'First', 'left', 0.2)")
        m.pull("1-1", "1-1.1", "1-1.2")
        m.read()
        _step(rig, "plug")
        # the same port again, now with its other half
        m.plug("1-1", "Disk")
        m.plug("2-3", "Disk", 5000)
        m.read()
        _step(rig, "known")
        assert rig.probe(WIZ + ".found.label") == "First" and rig.probe(WIZ + ".found.added") is True
        _do(rig, "replace()")
        _step(rig, "place")
        assert rig.probe(WIZ + ".found.side") == "left"
        _do(rig, "place('usb-a', 'First', 'left', 0.3)")
        m.pull("1-1", "2-3")
        m.read()
        _step(rig, "plug")
        assert [(p["label"], p["position"], p["missingHalf"]) for p in rig.probe(WIZ + ".placed")] == [("First", 0.3, "")]
        # a USB 2 half, then the USB 3 one put on the same spot
        m.plug("1-2", "Dongle", 12)
        m.read()
        _step(rig, "place")
        _do(rig, "place('usb-a', 'Second', 'right', 0.5)")
        m.pull("1-2")
        m.read()
        _step(rig, "plug")
        m.plug("2-1", "Half a hub", 5000)
        m.read()
        _step(rig, "place")
        _do(rig, "place('usb-a', 'Third', 'right', 0.51)")
        rig.wait_probe(WIZ + ".mergeWith", 1)
        _do(rig, "merge()")
        _step(rig, "unplug")
        m.pull("2-1")
        m.read()
        _step(rig, "plug")
        assert [(p["label"], p["missingHalf"]) for p in rig.probe(WIZ + ".placed")] == [("First", ""), ("Second", "")]
        # a port of the hub on the board
        m.plug("1-4.1", "Stick")
        m.read()
        _step(rig, "place")
        _do(rig, "place('usb-a', 'Behind the board', 'front', 0.5)")
        m.pull("1-4.1")
        m.read()
        _step(rig, "plug")
        # nothing comes
        rig.probe("(() => { %s.stuckMs = 200; %s.manual(); return true; })()" % (WIZ, WIZ))
        _step(rig, "place")
        _do(rig, "place('hdmi', 'By hand', 'back', 0.5)")
        _step(rig, "plug")
        rig.wait_probe(WIZ + ".stuck", True, 5)
        _do(rig, "finish()")
        _do(rig, "save()")
        _step(rig, "idle")
        got = m.read()
        assert [(p["label"], p["mapped"]) for p in got.all if p["calibrated"]] == [
            ("First", True), ("Second", True), ("By hand", False), ("Behind the board", True)], got.all
        # one port is left that nobody tried; the maybe port and the hub are
        # gone from the list
        assert [p["id"][-6:] for p in got.all if not p["calibrated"]] == ["usb2/3"], got.all
        m.plug("1-4.1", "Stick")
        assert [p["label"] for p in m.read().all if p["connected"]] == ["Behind the board"]
        # hidden, and one alone placed anew without a round
        assert rig.probe("%s.hide('pci-%s/usb2/3')" % (MAP, A)) == ""
        assert len(m.read().all) == 4
        _do(rig, "only('pci-%s/usb2/2')" % A)
        _step(rig, "place")
        _do(rig, "place('usb-a', 'Second', 'right', 0.8)")
        _step(rig, "idle")
        got = m.read()
        assert len(got.all) == 4 and got.one("usb2/2")["position"] == 0.8, got.all
    finally:
        _back(rig)


def _press(rig, text):
    at = rig.wait_for(lambda: rig.spot("text", text, top=PANE), 10, what="%r in the window" % text)
    rect = [w["rect"] for w in rig.windows() if w["title"] == "Penetrations"][0]
    rig.click(round(rect[0] + at[0]), round(rect[1] + at[1]))


def check_the_wizard_by_its_keys(rig):
    """A port placed with the pointer alone, from CALIBRATE to SAVE: a
    press on the drawing's right edge is where it goes, and the distances
    in mm put it to the hair."""
    try:
        m = Machine(rig, "hand")
        m.bus(1, 2)
        m.port("usb1-port1")
        m.on()
        rig.ipc("hardware", "open")
        rig.wait_probe("Hardware.pane !== null && Hardware.pane.picked", "map")
        rig.probe("(() => { %s.settleMs = 200; return true; })()" % WIZ)
        m.read()
        rig.settle(0.5)
        _press(rig, "Calibrate")  # (sway gives the window the keys and clicks after the first)
        if rig.probe(WIZ + ".step") == "idle":
            _press(rig, "Calibrate")
        _step(rig, "start")
        _press(rig, "Everything is out")
        _step(rig, "plug")
        m.plug("1-1", "Rig Stick")
        m.read()
        _step(rig, "place")
        rig.settle(0.3)
        at = rig.probe("(d => { const p = d.anchor('right', 0.25); const q = d.mapToItem(null, p.x + 3, p.y); return [q.x, q.y]; })(root.find(%s, 'objectName', 'wizardDiagram'))" % PANE)
        rect = [w["rect"] for w in rig.windows() if w["title"] == "Penetrations"][0]
        rig.click(round(rect[0] + at[0]), round(rect[1] + at[1]))
        rig.wait_for(lambda: rig.spot("text", "Right side, 25% of the way from the hinge", top=PANE), 5, what="the place marked")
        rig.shot("ports-place")
        for field, mm in (("fromHinge", "60"), ("wholeSide", "200")):
            at = rig.probe("(f => { const q = f.mapToItem(null, f.width / 2, f.height / 2); return [q.x, q.y]; })(root.find(%s, 'objectName', '%s'))" % (PANE, field))
            rig.click(round(rect[0] + at[0]), round(rect[1] + at[1]))
            rig.type(mm)
        rig.wait_for(lambda: rig.spot("text", "Right side, 30% of the way from the hinge", top=PANE), 5, what="the place by its distances")
        _press(rig, "It is here")
        _step(rig, "unplug")
        m.pull("1-1")
        m.read()
        _step(rig, "plug")
        _press(rig, "Finish")
        _step(rig, "review")
        _press(rig, "Save")
        _step(rig, "idle")
        p = Ports(rig).all[0]
        assert p["label"] == "Right USB-A" and abs(p["position"] - 0.3) < 0.001, p
        assert rig.wait_for(lambda: rig.spot("text", "Recalibrate", top=PANE), 5, what="RECALIBRATE")
    finally:
        _back(rig)


# ---- the drawing -----------------------------------------------------------

SAMPLES = {
    "few": [("left", 0.2), ("right", 0.5)],
    "crowded": [("left", 0.10), ("left", 0.13), ("left", 0.16), ("left", 0.19), ("right", 0.95), ("right", 0.97), ("right", 1.0)],
    "round": [("left", 0.5), ("right", 0.1), ("right", 0.15), ("back", 0.4), ("back", 0.45), ("back", 0.5), ("front", 0.0), ("front", 1.0)],
    "many": [("left", i / 11) for i in range(12)],
}
DRAWING = ("import QtQuick\nimport Quickshell\nimport qs.config\nimport qs.modules.hardware\n"
           "FloatingWindow { objectName: 'rigDrawing'; visible: true; color: 'black'; implicitWidth: 1100; implicitHeight: 700;"
           " PortDiagram { objectName: 'drawing' } }")


def _cross(a, b, c, d):
    def turn(p, q, r):
        return (q[0] - p[0]) * (r[1] - p[1]) - (q[1] - p[1]) * (r[0] - p[0])
    return turn(a, b, c) * turn(a, b, d) < -1e-6 and turn(c, d, a) * turn(c, d, b) < -1e-6


def check_the_drawing_at_any_size(rig):
    """Sample layouts at several sizes and text scales: each anchor is on
    the body's edge at its port's share of it, no label is on another or on
    the body, all are inside, and no two lines cross."""
    rig.probe("(() => { root.make(%s); return true; })()" % json.dumps(DRAWING))
    d = "root.find(root.made.find(o => o.objectName === 'rigDrawing').contentItem, 'objectName', 'drawing')"
    try:
        for scale in (1, 1.35):
            rig.write_config({"appearance": {"fontScale": scale}})
            rig.wait_probe("Tokens.font.scale", scale, 15)
            for name, ports in SAMPLES.items():
                rows = [{"id": str(i), "label": "Port %d" % i, "type": "usb-a", "side": s, "position": p, "mapped": True,
                         "connected": i % 2 == 0, "calibrated": i % 3 == 0, "deviceName": "Thing"} for i, (s, p) in enumerate(ports)]
                for w, h in ((620, 260), (1000, 460), (1600, 900)):
                    got = rig.probe("(d => { d.width = %d; d.ports = %s; d.height = Math.max(%d, d.leastHeight); const b = d.body;"
                                    " return { h: d.height, body: [b.x, b.y, b.width, b.height], spots: d.spots.map(s => ({ id: s.port.id, at: [s.at.x, s.at.y],"
                                    " box: [s.box.x, s.box.y, s.box.width, s.box.height], line: s.line.map(p => [p.x, p.y]) })) }; })(%s)" % (w, json.dumps(rows), h, d))
                    where = (name, scale, w, h)
                    bx, by, bw, bh = got["body"]
                    h = got["h"]
                    assert len(got["spots"]) == len(ports), where
                    for s in got["spots"]:
                        side, p = ports[int(s["id"])]
                        want = {"left": (bx, by + bh * p), "right": (bx + bw, by + bh * p), "back": (bx + bw * p, by), "front": (bx + bw * p, by + bh)}[side]
                        assert abs(s["at"][0] - want[0]) < 1 and abs(s["at"][1] - want[1]) < 1, (where, s, want)
                        x, y, lw, lh = s["box"]
                        assert x >= -1 and y >= -1 and x + lw <= w + 1 and y + lh <= h + 1 and lw > 20 and lh > 5, (where, s)
                        assert x + lw <= bx or x >= bx + bw or y + lh <= by or y >= by + bh, (where, "on the body", s)
                    for i, a in enumerate(got["spots"]):
                        for b in got["spots"][i + 1:]:
                            (x, y, lw, lh), (x2, y2, lw2, lh2) = a["box"], b["box"]
                            assert x + lw <= x2 + 0.5 or x2 + lw2 <= x + 0.5 or y + lh <= y2 + 0.5 or y2 + lh2 <= y + 0.5, (where, "labels overlap", a, b)
                            for p, q in zip(a["line"], a["line"][1:]):
                                for r, t in zip(b["line"], b["line"][1:]):
                                    assert not _cross(p, q, r, t), (where, "lines cross", a, b)
    finally:
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.probe("(() => { const o = root.made.find(m => m.objectName === 'rigDrawing'); root.made = root.made.filter(m => m !== o); if (o) o.destroy(); return true; })()")


def check_what_the_map_looks_like(rig):
    """The page as it is drawn, confirmed and not, for whoever reads the
    run's pictures; and the port pointed at is the one lit."""
    mark = rig.mark()
    try:
        m = _good_machine(rig, "seen")
        m.jack("Headphone Jack", True)
        m.layout(m.user, "mine.json", [_saved(1, "left", 0.2, label="Left USB-C", type="usb-c"), _saved(2, "left", 0.3, label="Left USB-A")])
        m.plug("1-1", "Rig Disk")
        m.on()
        rig.ipc("hardware", "open")
        rig.wait_for(lambda: rig.spot("text", "Left USB-C", top=PANE), 10, what="a label")
        m.read()
        drawn = "root.find(%s, 'objectName', 'portDiagram')" % PANE
        rig.probe("(() => { %s.hot = 'pci-%s/usb2/1'; return true; })()" % (drawn, A))
        rig.wait_for(lambda: rig.spot("text", "Left side, 20% of the way from the hinge. Position confirmed by you.", top=PANE), 5, what="the port's details")
        rig.settle(0.5)
        rig.shot("ports-map")
        assert not rig.log_errors(since=mark)
    finally:
        _back(rig)
