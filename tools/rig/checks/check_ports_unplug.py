# tools/rig/checks/check_ports_unplug.py
"""What a desktop's port calibration must never have anybody pull out, by the
ways that are easily missed (check_ports_desktop.py has the plain ones): a
drive in use that the list of mounts says nothing of, a screen's hub where the
kernel doesn't know it for one, what changes with nobody told of it, another
thing asked about under the first one's word, and a machine that is only
called a laptop. And that an ordinary tower still has something to offer."""

import shutil

from check_ports import MAP, PANE, Machine
from check_ports_desktop import CABLE, CANT, WIZ, _at, _back, _bare, _begin, _draw, _tower, _w, _why

RIG = {"group": "ports", "timeout": 150, "split": 2}

STICK = "Loose Stick"


def _stick(rig, name, port="1-3"):
    """A box with one stick that nothing is known to use."""
    m = _bare(rig, name)
    m.plug(port, STICK)
    m.drive(port, "sdb", "8:16")
    m.write("proc/swaps", "Filename\tType\tSize\tUsed\tPriority")
    return m


def _block(m, name, number, **files):
    real = "sys/devices/virtual/block/" + name
    m.write(real + "/dev", number)
    m.link("sys/class/block/" + name, m.path(real))
    for f, v in files.items():
        m.write(real + "/" + f.replace("__", "/"), v)


def _thing(rig, name):
    return [t for t in _at(rig, "things") if t["name"] == name][0]


def check_a_drive_in_use_with_no_mount_to_see(rig):
    """The shell sees its own mounts. A file system that is on for somebody
    else (a container, a service with mounts of its own), or that was taken
    off its place while still in use, is in the kernel's list by its kind; a
    loop device or zram can be laid over a drive with nothing said at the
    drive; a program of root's (FUSE) can have a drive open and show its
    files itself; and what is being written to has its writes under way."""
    try:
        for n, fs in enumerate(("ext4", "xfs", "f2fs")):
            m = _stick(rig, "elsewhere-%d" % n)
            assert _why(rig, m) == {STICK: ""}
            m.write("sys/fs/%s/sdb/x" % fs, 1)
            assert _why(rig, m) == {STICK: "a file system on it is in use"}, fs
        m = _stick(rig, "elsewhere-btrfs")
        m.write("sys/fs/btrfs/aaaa/devices/sdb", "")
        assert _why(rig, m) == {STICK: "a file system on it is in use"}
        m = _stick(rig, "elsewhere-crypt")
        _block(m, "dm-0", "254:0", dm__name="vault")
        m.write("sys/class/block/sdb/holders/dm-0/x", 1)
        m.write("sys/fs/ext4/dm-0/x", 1)
        assert _why(rig, m) == {STICK: "a file system on it is in use"}

        m = _stick(rig, "looped")
        _block(m, "loop0", "7:0", loop__backing_file="/dev/sdb")
        assert _why(rig, m) == {STICK: "a volume that is open is on it"}
        m.write("proc/self/mountinfo", "\n".join(m.mounts + ["40 1 7:0 / /mnt/image rw - ext4 /dev/loop0 rw"]))
        assert _why(rig, m) == {STICK: "it is mounted at /mnt/image"}
        # (a file on some other drive is no reason)
        m = _stick(rig, "looped-file")
        _block(m, "loop0", "7:0", loop__backing_file="/home/x/sdb")
        assert _why(rig, m) == {STICK: ""}

        m = _stick(rig, "zram")
        _block(m, "zram0", "252:0", backing_dev="none")
        m.write("proc/swaps", "Filename\tType\tSize\tUsed\tPriority\n/dev/zram0 partition 1 0 100")
        assert _why(rig, m) == {STICK: ""}
        m.write("sys/devices/virtual/block/zram0/backing_dev", "/dev/sdb")
        assert _why(rig, m) == {STICK: "it holds swap"}

        fuse = "41 1 0:60 / /mnt/x rw - fuse%s %s rw,user_id=%d,group_id=0"
        for n, (kind, source, user, free) in enumerate(((".gvfsd-fuse", "gvfsd-fuse", 1000, True), (".sshfs", "box:/srv", 0, True), (".lxcfs", "lxcfs", 0, True),
                                                        (".dislocker", "dislocker", 0, False))):
            m = _stick(rig, "fuse-%d" % n)
            m.write("proc/self/mountinfo", "\n".join(m.mounts + [fuse % (kind, source, user)]))
            assert _why(rig, m) == {STICK: "" if free else "whether it is mounted can't be told"}, kind

        m = _stick(rig, "written")
        m.write("sys/class/block/sdb/inflight", "       0        0")
        assert _why(rig, m) == {STICK: ""}
        m.write("sys/class/block/sdb/inflight", "       0       12")
        assert _why(rig, m) == {STICK: "it is being read or written just now"}
    finally:
        _back(rig)


def check_a_hub_that_may_be_a_screens(rig):
    """A USB-C controller that says nothing of its partner's other modes: the
    hub in the port may be the screen's that is being looked at. Nor may a hub
    go whose other half the firmware pairs with a port that is empty, with the
    drive in use on it. A stick in such a port is no screen."""
    try:
        def made(name, screen):
            m = _bare(rig, name)
            m.typec(0, "source")
            m.port("usb1-port6", connector="port0")
            m.pci("0000:00:02.0", "8086", "4680", kind="030000")
            if screen:
                m.screen("0000:00:02.0", 1, screen, True, "Only Screen")
            return m

        for n, screen in enumerate(("DP-1", None)):
            m = made("quiet-screen-%d" % n, screen)
            m.plug("1-6", "Screen Hub", hub=True)
            assert _why(rig, m)["Screen Hub"] == CABLE, screen
            m.pull("1-6")
            m.plug("1-6", "Screen Sound", kinds=("sound",))
            assert _why(rig, m)["Screen Sound"] == CABLE, screen
            m.pull("1-6")
            m.plug("1-6", STICK)
            m.drive("1-6", "sdb", "8:16")
            assert _why(rig, m)[STICK] == "", screen
        # a connector that says nothing of a partner, with a hub in its port
        m = made("no-partner", "HDMI-A-1")
        m.typec(0)
        m.plug("1-6", "Mute Hub", hub=True)
        assert _why(rig, m)["Mute Hub"] == CABLE
        # (the only screen there is hangs on a socket of its own)
        m = made("other-screen", "HDMI-A-1")
        m.plug("1-6", "Desk Hub", hub=True)
        assert _why(rig, m)["Desk Hub"] == ""
        m.link("sys/bus/usb/devices/usb1/1-0:1.0/usb1-port6/peer", "../../usb2-port5")
        m.link("sys/bus/usb/devices/usb2/2-0:1.0/usb2-port5/peer", "../../usb1-port6")
        m.plug("2-2", "Desk Hub Fast", 5000, hub=True)
        m.plug("2-2.1", "Home Drive", 5000)
        m.drive("2-2/2-2.1", "sdc", "8:32", "/home", bus=2)
        assert _why(rig, m)["Desk Hub"] == "the running system is on it"
    finally:
        _back(rig)


def check_a_usb_c_connector_put_away(rig):
    """A connector that was said to be inside the machine still counts for
    what is in its USB half: the power may come by it."""
    try:
        m = _bare(rig, "put-away")
        m.typec(0, "sink")
        m.port("usb1-port6", connector="port0")
        _begin(rig, m)
        _w(rig, "go('occupied')")
        _w(rig, "isInside()")
        assert _at(rig, "things") == []
        m.plug("1-6", "Power Sound", kinds=("sound",))
        m.read()
        assert [(t["name"], t["why"]) for t in _at(rig, "things")] == [("Power Sound", "the machine may have its power from it")]
    finally:
        _back(rig)


def check_what_nobody_is_told_of(rig):
    """While something is wanted out the machine is read again and again: not
    all that makes it needed is told by the kernel (a route, a file system on
    in another place). It stops once that is over."""
    try:
        m = _tower(rig, "untold")
        _begin(rig, m)
        _w(rig, "go('occupied')")
        _w(rig, "ask('%s')" % _thing(rig, "Cable (eno1)")["key"])
        _w(rig, "trace()")
        rig.wait_probe(WIZ + ".tracing", "out")
        m.route("eno1")
        rig.wait_probe(WIZ + ".tracing", "", 6)
        assert _thing(rig, "Cable (eno1)")["why"] == "the network comes in by it"
        rig.settle(0.5)
        reads = rig.probe(MAP + ".reads")
        rig.settle(3)
        assert rig.probe(MAP + ".reads") == reads
        # an address with its routes in a table of its own: a neighbour is seen
        m.route()
        m.write("proc/net/arp", "IP address       HW type     Flags       HW address            Mask     Device\n"
                "10.0.0.9         0x1         0x0         00:00:00:00:00:00     *        eno1")
        m.read()
        assert _thing(rig, "Cable (eno1)")["traces"] is True
        with open(m.path("proc/net/arp"), "a") as f:
            f.write("10.0.0.1         0x1         0x2         02:00:00:00:00:01     *        eno1\n")
        m.read()
        assert _thing(rig, "Cable (eno1)")["why"] == "a network that is in use is on it"
        # a wireless adapter that has lost its network for a moment
        m.plug("1-7", "Air Net")
        real = m.adapter("1-7", "net", "wlu1")
        m.write("sys/class/net/wlu1/carrier", 0)
        m.link("sys/class/net/wlu1/device", m.path(real))
        m.read()
        assert _thing(rig, "Air Net")["traces"] is True
        m.route("wlu1")
        m.read()
        assert _thing(rig, "Air Net")["why"] == "the network comes in by it"
        # taken by a program (a virtual machine) while it is wanted out
        m.plug("1-8", "Sound Box", kinds=("sound",))
        m.read()
        _w(rig, "ask('%s')" % _thing(rig, "Sound Box")["key"])
        _w(rig, "trace()")
        rig.wait_probe(WIZ + ".tracing", "out")
        m.link("sys/bus/usb/devices/1-8/1-8:1.0/driver", "../../../bus/usb/drivers/usbfs")
        rig.wait_probe(WIZ + ".tracing", "", 8)
    finally:
        _back(rig)


def check_nothing_else_is_asked_about_meanwhile(rig):
    """The thing that is looked for goes out, comes back and goes again: all
    the while it is the one asked about, never the keyboard that is next in
    the list, and the port pressed is its own."""
    try:
        m = _tower(rig, "flicker")
        _begin(rig, m)
        _w(rig, "go('draw')")
        keys = _draw(rig, "board", ["usb-a", "usb-a"])
        _w(rig, "go('occupied')")
        stick = _thing(rig, STICK)["key"]
        _w(rig, "ask('%s')" % stick)
        _w(rig, "trace()")
        rig.wait_probe(WIZ + ".tracing", "out")
        for state in ("gone", "back", "gone"):
            if state == "gone":
                m.pull("1-4")
            else:
                m.plug("1-4", STICK)
            m.read()
            assert (_at(rig, "tracing"), _at(rig, "asking")) == (state, stick), state
        _w(rig, "answer(%d)" % keys["USB-A 2"])
        m.plug("1-4", STICK)
        m.read()
        assert {t["name"]: t["port"] for t in _at(rig, "things")}[STICK] == "USB-A 2"
        assert _thing(rig, "Rig Keyboard")["port"] == ""
    finally:
        _back(rig)


def check_a_keyboard_that_starts_anew(rig):
    """A receiver with no port told that drops off USB for a moment is not
    taken for the stick that is carried round, and its port is not put down
    as port 1; the stick itself is heard."""
    try:
        m = _tower(rig, "anew")
        _begin(rig, m)
        _w(rig, "go('draw')")
        _draw(rig, "board", ["usb-a", "usb-a"])
        _w(rig, "go('empty')")
        _w(rig, "listen()")
        m.pull("1-1")
        m.read()
        m.plug("1-1", "Rig Keyboard", 12)
        m.hand("1-1", "keyboard")
        m.read()
        rig.settle(0.6)
        assert (_at(rig, "listening"), _at(rig, "next"), [s["heard"] for s in _at(rig, "sequence")]) == ("waiting", 1, ["", ""])
        m.plug("1-6", "Spare Stick")
        m.read()
        rig.wait_probe(WIZ + ".sequence.map(s => s.heard)", ["Spare Stick", ""])
    finally:
        _back(rig)


def check_the_words_send_nobody_to_the_wrong_plug(rig):
    """Step 3 has nothing pulled out but by its key, which looks once more;
    the stick for the round is a spare one, and not the keyboard's dongle."""
    try:
        m = _tower(rig, "words")
        rig.ipc("hardware", "open")
        rig.wait_probe(MAP + ".running", True)
        _begin(rig, m)
        _w(rig, "go('draw')")
        _draw(rig, "board", ["usb-a", "usb-a"])
        _w(rig, "go('occupied')")
        _w(rig, "ask('%s')" % _thing(rig, STICK)["key"])
        rig.wait_for(lambda: rig.spot("text", "Unplug it and see", top=PANE), 5, what="the key")
        texts = "(() => { const out = []; (function walk(i) { if (i.visible && typeof i.text === 'string') out.push(i.text); for (const c of i.children) walk(c); })(%s); return out; })()" % PANE
        said = [t for t in rig.probe(texts) if t.startswith("Press the port on the drawing")]
        assert len(said) == 1 and "press UNPLUG IT AND SEE before you touch it" in said[0] and "unplug it and see which" not in said[0], said
        _w(rig, "go('empty')")
        rig.wait_for(lambda: [t for t in rig.probe(texts) if t.startswith("Take a spare USB stick")], 5, what="a spare stick asked for")
        said = [t for t in rig.probe(texts) if t.startswith("Take a spare USB stick")][0]
        assert "not the dongle of your keyboard or mouse" in said, said
    finally:
        _back(rig)


def check_a_box_that_is_called_a_laptop(rig):
    """A small machine whose firmware calls it a notebook, or one the user
    has drawn as a laptop: with no battery it is not told to have everything
    pulled out, and it can be drawn as what it is."""
    title = "root.find(%s, 'objectName', 'wizardTitle').text" % PANE
    try:
        for n, (chassis, how) in enumerate(((10, None), (3, "laptop"))):
            m = _tower(rig, "called-%d" % n, chassis=chassis)
            shutil.rmtree(m.path("sys/class/power_supply"), ignore_errors=True)
            m.on()
            if how:
                assert rig.ipc("ports", "view", how) == "set"
                m.read()
            assert rig.probe(MAP + ".laptop") is True and rig.probe(MAP + ".viewSure") is False
            rig.ipc("hardware", "open")
            rig.ipc("ports", "calibrate")
            rig.wait_probe("Ports.wizard.step", "start")
            rig.wait_probe(title, "Is this a laptop?")
            assert rig.spot("text", "Leave everything plugged in", top=PANE) or rig.probe(
                "(() => { let hit = false; (function walk(i) { if (i.visible && typeof i.text === 'string' && i.text.startsWith('Leave everything plugged in')) hit = true; for (const c of i.children) walk(c); })(%s); return hit; })()" % PANE)
            rig.probe("(() => { Ports.wizard.cancel(); return true; })()")
        m = Machine(rig, "true-laptop")
        m.on()
        assert rig.probe(MAP + ".viewSure") is True
        rig.ipc("ports", "calibrate")
        rig.wait_probe(title, "Unplug everything")
    finally:
        rig.probe("(() => { Ports.wizard.cancel(); return true; })()")
        _back(rig)


def check_an_ordinary_tower_has_something_to_offer(rig):
    """A stick, a sound dongle, headphones and a printer may all be pulled
    out to see, by the side of a receiver that may not; a printer that a
    program has to itself (it is printing) or that is a scanner too is asked
    about."""
    try:
        m = _tower(rig, "ordinary")
        m.jack("Line Out Jack", True)
        m.plug("1-5", "Sound Dongle", 12, kinds=("sound", "sound"))
        m.hand("1-5", "volume")
        m.plug("1-6", "Printer", kinds=("printer",))
        why = _why(rig, m)
        assert {n: why[n] for n in (STICK, "Sound Dongle", "Printer", "What is in the “Line Out” sound jack")} == dict.fromkeys(
            (STICK, "Sound Dongle", "Printer", "What is in the “Line Out” sound jack"), ""), why
        assert why["Rig Keyboard"] and why["Rig Mouse"] and why["Backup Disk"] and why["Rig Screen"], why
        assert _thing(rig, "Printer")["warn"] == "Not while it is printing."
        m.face("1-6", 1, "own")
        assert _why(rig, m)["Printer"] == CANT
        shutil.rmtree(m.path("sys/bus/usb/devices/1-6"))
        m.plug("1-6", "Printer")
        m.face("1-6", 0, "printer", driver="usbfs")
        assert _why(rig, m)["Printer"] == CANT
    finally:
        _back(rig)
