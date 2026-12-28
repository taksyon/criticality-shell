# tools/rig/checks/check_hardware.py
"""The penetrations, the hardware window: it opens on the port map
(check_ports.py has that page), the survey is read when the
window opens and on REFRESH or F5, never while it is shut, the bus picked
is the one lit, and its helper reads ports and their abilities out of
sysfs."""

import json
import os
import subprocess
import sys
import tempfile
import time

from rig import static

RIG = {"group": "hardware", "timeout": 120}

TITLE = "Penetrations"
PANE = "Hardware.pane"
HELPER = os.path.join(os.path.dirname(__file__), "..", "..", "..", "services", "hardware-survey.py")
# the key of the bus drawn as chosen in the list on the left
LIT = "root.find(%s, 'chosen', true)?.modelData.key ?? ''" % PANE
GROUPS = ["usb", "typec", "display", "audio", "storage", "camera", "network", "power", "pci", "board"]


def _rect(rig):
    """The window's rect, read twice alike (sway lists a new window first
    without its title bar)."""
    last = [None]

    def still():
        found = [w["rect"] for w in rig.windows() if w["title"] == TITLE]
        now = found[0] if found else None
        same = now is not None and now == last[0]
        last[0] = now
        if not same:
            time.sleep(0.2)
        return same

    rig.wait_for(still, 10, what="the window still")
    return last[0]


def _click(rig, text):
    at = rig.spot("text", text, top=PANE)
    assert at, "no %r in the window" % text
    rect = _rect(rig)
    rig.click(round(rect[0] + at[0]), round(rect[1] + at[1]))


def check_survey_on_open_and_refresh_only(rig):
    """Shut, nothing is read; opened, every bus is read, with the port map
    on show and no bus lit; a bus picked (a click, or Up and Down) is the one lit
    and shows its cards; the REFRESH key and F5 read again; shut again, it
    is let go and nothing more is read."""
    mark = rig.mark()
    before = rig.probe("Hardware.surveys")
    assert rig.probe("Hardware.open") is False
    assert rig.probe("Hardware.groups.length") == 0
    rig.ipc("hardware", "open")
    try:
        rig.wait_probe("Hardware.open", True)
        rig.wait_probe(PANE + " !== null", True)
        rig.wait_probe("Hardware.surveys > %d" % before, True, 20)
        assert rig.probe("Hardware.groups.map(g => g.key)") == GROUPS, rig.probe("Hardware.groups.map(g => g.key)")
        assert rig.probe("Hardware.error") == ""
        # the board is on every machine, the rig's too
        board = rig.probe("Hardware.groups.find(g => g.key === 'board').cards.map(c => c.title)")
        assert "Board and firmware" in board, board
        rig.wait_for(lambda: rig.spot("text", "PENETRATIONS", top=PANE), 10, what="the window's name")
        # the port map is the page, from the start, and no bus is lit
        assert rig.probe(PANE + ".picked") == "map"
        rig.wait_probe(LIT, "")
        assert rig.probe("root.find(%s, 'objectName', 'portMap') !== null" % PANE) is True
        # (sway gives a window the clicks after the first: one on its header)
        rect = _rect(rig)
        rig.click(rect[0] + rect[2] // 2, rect[1] + 40)
        rig.settle(0.3)
        _click(rig, "BOARD")
        rig.wait_probe(PANE + ".picked", "board")
        rig.wait_probe(LIT, "board")
        rig.wait_for(lambda: rig.spot("text", "Board and firmware", top=PANE), 10, what="the board's card")
        n = rig.probe("Hardware.surveys")
        _click(rig, "REFRESH")
        rig.wait_probe("Hardware.surveys > %d" % n, True, 20)
        # the keys: Up and Down step through the pages (round the ends, by
        # way of the port map), F5 reads again
        rig.key("Up")
        rig.wait_probe(PANE + ".picked", "pci")
        rig.wait_probe(LIT, "pci")
        rig.key("Down")
        rig.key("Down")
        rig.wait_probe(PANE + ".picked", "map")
        rig.wait_probe(LIT, "")
        rig.key("Down")
        rig.wait_probe(PANE + ".picked", "usb")
        n = rig.probe("Hardware.surveys")
        rig.key("F5")
        rig.wait_probe("Hardware.surveys > %d" % n, True, 20)
        # a new read keeps the bus picked, and it lit
        rig.wait_probe(LIT, "usb")
        # nothing of the window's own: Escape leaves it open
        rig.key("Escape")
        rig.settle(0.3)
        assert rig.probe("Hardware.open") is True
    finally:
        rig.ipc("hardware", "close")
    rig.wait_probe("Hardware.open", False)
    rig.wait_probe("Hardware.groups.length", 0)
    n = rig.probe("Hardware.surveys")
    rig.settle(2.0)
    assert rig.probe("Hardware.surveys") == n, "a survey ran with the window shut"
    assert not rig.log_errors(since=mark)


def _write(root, path, text):
    full = os.path.join(root, path)
    os.makedirs(os.path.dirname(full), exist_ok=True)
    with open(full, "w") as f:
        f.write(text)


@static
def check_helper_reads_a_made_up_machine():
    """The helper on a sysfs of its own: a USB-C port with a charger on it
    and DisplayPort, a USB 3 socket holding a drive, a worn battery, a
    screen named in its EDID. Each said in plain words, and the worn
    battery marked for a look. What is the machine's own is not said to be
    plugged in (a Thunderbolt host router), a jack is known by its switch
    and not its name, and a radio switched off is said once, on its
    adapter's card, and is no fault."""
    with tempfile.TemporaryDirectory() as root:
        t = "sys/class/typec/port0/"
        for f, v in {"power_role": "[source] sink", "data_role": "[host] device", "usb_capability": "usb2 [usb3]",
                     "usb_power_delivery_revision": "3.0", "power_operation_mode": "usb_power_delivery",
                     "port0.0/svid": "ff01", "port0.0/active": "yes"}.items():
            _write(root, t + f, v)
        _write(root, "sys/class/typec/port0-partner/supports_usb_power_delivery", "yes")
        # (a root hub is a link into its controller's directory, as in /sys)
        os.makedirs(os.path.join(root, "sys/devices/pci0000:00/0000:00:14.0/usb2"))
        os.makedirs(os.path.join(root, "sys/bus/usb/devices"))
        os.symlink("../../../devices/pci0000:00/0000:00:14.0/usb2", os.path.join(root, "sys/bus/usb/devices/usb2"))
        hub = "sys/bus/usb/devices/usb2/"
        _write(root, hub + "speed", "10000")
        _write(root, hub + "maxchild", "2")
        _write(root, hub + "2-0:1.0/usb2-port1/connect_type", "hotplug")
        _write(root, hub + "2-0:1.0/usb2-port1/physical_location/panel", "front")
        _write(root, hub + "2-0:1.0/usb2-port1/physical_location/horizontal_position", "center")
        _write(root, hub + "2-0:1.0/usb2-port2/connect_type", "not used")
        dev = "sys/bus/usb/devices/2-1/"
        for f, v in {"product": "Rig Stick", "speed": "5000", "bDeviceClass": "00", "bMaxPower": "896mA",
                     "2-1:1.0/bInterfaceClass": "08"}.items():
            _write(root, dev + f, v)
        _write(root, "sys/class/power_supply/BAT0/uevent",
               "POWER_SUPPLY_TYPE=Battery\nPOWER_SUPPLY_STATUS=Discharging\nPOWER_SUPPLY_CAPACITY=40\n"
               "POWER_SUPPLY_ENERGY_FULL=30000000\nPOWER_SUPPLY_ENERGY_FULL_DESIGN=60000000\n")
        _write(root, "sys/class/power_supply/ucsi-source-psy-USBC000:002/uevent",
               "POWER_SUPPLY_TYPE=USB\nPOWER_SUPPLY_ONLINE=1\nPOWER_SUPPLY_USB_TYPE=C [PD] PD_PPS\n")
        edid = bytearray(128)
        edid[8:10] = b"\x10\xac"
        edid[54:72] = b"\0\0\0\xfc\0RIG PANEL\n     "
        os.makedirs(os.path.join(root, "sys/class/drm/card0-HDMI-A-1"))
        _write(root, "sys/class/drm/card0-HDMI-A-1/status", "connected")
        _write(root, "sys/class/drm/card0-HDMI-A-1/modes", "3840x2160\n1920x1080\n")
        with open(os.path.join(root, "sys/class/drm/card0-HDMI-A-1/edid"), "wb") as f:
            f.write(edid)
        tb = "sys/bus/thunderbolt/devices/"
        _write(root, tb + "domain0/security", "user")
        for f, v in {"0-0/device_name": "Rig Host", "0-0/vendor_name": "Rig", "0-0/generation": "4", "0-0/usb4_port1/link": "none",
                     "0-1/device_name": "Rig Dock", "0-1/vendor_name": "Rig", "0-1/generation": "3", "0-1/authorized": "1"}.items():
            _write(root, tb + f, v)
        _write(root, "proc/bus/input/devices",
               'N: Name="Microsoft Keyboard"\nB: EV=120013\n\nN: Name="Lid Switch"\nB: EV=21\nB: SW=1\n\n'
               'N: Name="Rig Jack"\nB: EV=21\nB: SW=14\n\nN: Name="Rig HDMI/DP,pcm=3"\nB: EV=21\nB: SW=140\n')
        _write(root, "sys/class/bluetooth/hci0/uevent", "")
        for n, (name, kind, soft, hard) in enumerate([("hci0", "bluetooth", "1", "0"), ("rig_bluetooth", "bluetooth", "1", "0"),
                                                      ("rig_wwan", "wwan", "0", "1")]):
            for f, v in {"name": name, "type": kind, "soft": soft, "hard": hard}.items():
                _write(root, "sys/class/rfkill/rfkill%d/%s" % (n, f), v)
        for f, v in {"mmcblk0/device/name": "RIGSD", "mmcblk0/device/type": "SD", "mmcblk0/size": "62333952",
                     "mmcblk0boot0/device/name": "RIGSD", "mmcblk0boot0/size": "8192"}.items():
            _write(root, "sys/class/block/" + f, v)
        out = subprocess.run([sys.executable, "-I", HELPER, "--root", root], capture_output=True, text=True, timeout=20)
    assert out.returncode == 0, out.stderr
    groups = {g["key"]: g["cards"] for g in json.loads(out.stdout)["groups"]}
    assert [k for k in groups] == GROUPS, list(groups)
    errors = [c for cs in groups.values() for c in cs if c["tag"] == "ERROR"]
    assert not errors, errors
    c = groups["typec"][0]
    assert c["state"] == "live" and "power delivery 3.0" in c["line"] and "DisplayPort" in c["line"], c
    assert "power a device" in c["line"], c
    # the machine's own end of Thunderbolt is not a device plugged in
    host, dock = [[c for c in groups["typec"] if c["tag"] == tag][0] for tag in ("0-0", "0-1")]
    assert host["state"] == "idle" and "machine's own USB4 controller, with 1 port" in host["line"], host
    assert dock["state"] == "live" and "A Thunderbolt 3 device plugged in" in dock["line"], dock
    assert ["AUTHORISED", "yes"] in dock["rows"], dock
    ports = [c for c in groups["usb"] if c["tag"] == "PORT"]
    assert len(ports) == 1, ports
    assert ports[0]["state"] == "live" and "10 Gb/s" in ports[0]["line"], ports
    assert ports[0]["line"].endswith("on the front centre."), ports
    assert ["HOLDS", "Rig Stick"] in ports[0]["rows"], ports
    stick = [c for c in groups["usb"] if c["title"] == "Rig Stick"][0]
    assert "mass storage" in stick["line"] and "5 Gb/s" in stick["line"], stick
    root_hub = [c for c in groups["usb"] if c["tag"] == "usb2"][0]
    assert ["PCI", "0000:00:14.0"] in root_hub["rows"], root_hub
    bat = groups["power"][0]
    assert bat["state"] == "warn" and "holds 50%" in bat["line"], bat
    supply = groups["power"][1]
    assert supply["title"] == "USB-C supply 2" and supply["state"] == "live" and ["USB TYPE", "PD"] in supply["rows"], supply
    hdmi = groups["display"][0]
    assert hdmi["state"] == "live" and "an HDMI output" in hdmi["line"] and "3840x2160" in hdmi["line"], hdmi
    assert ["SCREEN", "RIG PANEL"] in hdmi["rows"], hdmi
    # jacks by their switch: not the lid's, and no "Mic" out of "Microsoft"
    jacks = {c["title"]: c["line"] for c in groups["audio"] if c["tag"] == "JACK"}
    assert sorted(jacks) == ["Rig HDMI/DP,pcm=3", "Rig Jack"], jacks
    assert jacks["Rig Jack"].endswith("headphones, a microphone."), jacks
    assert "HDMI or DisplayPort" in jacks["Rig HDMI/DP,pcm=3"], jacks
    # a radio off: once, on the adapter's card, and nothing amber for it
    net = groups["network"]
    assert [(c["title"], c["tag"], c["state"]) for c in net] == [("hci0", "BLUETOOTH", "idle"), ("wwan", "RADIO OFF", "idle")], net
    assert net[0]["line"] == "A Bluetooth adapter, switched off." and net[1]["line"].endswith("off by a switch."), net
    cards = groups["storage"]
    assert [c["title"] for c in cards] == ["RIGSD"] and cards[0]["line"] == "An SD card on the card reader, 31.9 GB.", cards
