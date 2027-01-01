# tools/rig/checks/check_bluetooth_battery.py
"""A Bluetooth device's battery on its row of the Bluetooth panel
(services/Radios.qml `battery`, modules/popouts/BluetoothRow.qml): the
charge of a connected device in percent, from BlueZ where it reports one,
else from UPower's entry for the same address; nothing where neither does,
and nothing for a device that is not connected. The row shows it at its
right with a battery glyph, amber when low and in the alarm colour when
nearly out, and follows the device as its level changes with nothing asked
again. The rig has no Bluetooth and no UPower: the devices here are objects
shaped like Quickshell's, so what BlueZ and UPower really send goes
untested."""

import json

RIG = {"group": "bluetooth-battery", "config": {"appearance": {"fontScale": 1.35}}}

ADDRESS = "AA:BB:CC:11:22:33"

# a device as Quickshell.Bluetooth gives one, with properties that notify
DEVICE = ("import QtQml\nQtObject {\nproperty bool connected: true\nproperty bool paired: true\nproperty bool pairing: false\n"
          "property bool batteryAvailable: true\nproperty real battery: 0.87\nproperty string name: \"Rig Buds\"\n"
          "property string address: \"%s\"\nproperty string icon: \"audio-headset\"\n}\n" % ADDRESS)
# its row, drawn on the frame so that it is laid out as on the panel
ROW = ("import QtQuick\nimport qs.config\nimport qs.modules.popouts\nBluetoothRow {\nobjectName: \"rigBluetoothRow\"\n"
       "width: Tokens.s(320)\nz: 1000\ndevice: null\n}\n")
R = "root.made.find(o => o && o.objectName === 'rigBluetoothRow')"
D = R + ".device"
SHOWN = ("(r => [r.charge, r.trailing, r.trailingIcon, Qt.colorEqual(r.trailingColour, Colours.blue), Qt.colorEqual(r.trailingColour, Colours.hazard),"
         " Qt.colorEqual(r.trailingColour, Colours.accent)])(%s)" % R)


def _among(rig, device, supplies):
    return rig.probe("Radios.batteryAmong(%s, %s)" % (json.dumps(device), json.dumps(supplies)))


def check_charge_from_bluez_then_upower(rig):
    """BlueZ's level where the device has one; else UPower's for the same
    address, by BlueZ's path or the kernel's name; else nothing."""
    dev = {"connected": True, "batteryAvailable": True, "battery": 0.634, "address": ADDRESS}
    other = {"ready": True, "isLaptopBattery": False, "nativePath": "/org/bluez/hci0/dev_AA_BB_CC_11_22_33", "percentage": 0.2}
    assert _among(rig, dev, [other]) == 63, "BlueZ's own level comes first"
    assert _among(rig, dict(dev, battery=1.7), []) == 100
    bare = dict(dev, batteryAvailable=False, battery=0)
    assert _among(rig, bare, []) == -1, "a device that reports nothing has no charge"
    assert _among(rig, bare, [other]) == 20, "UPower's entry by BlueZ's path"
    kernel = {"ready": True, "isLaptopBattery": False, "nativePath": "hid-aa:bb:cc:11:22:33-battery", "percentage": 0.55}
    assert _among(rig, bare, [kernel]) == 55, "UPower's entry by the kernel's name"
    # not another device's, not the laptop's own, not one UPower has not read yet
    laptop = {"ready": True, "isLaptopBattery": True, "nativePath": "BAT0", "percentage": 0.9}
    stranger = dict(kernel, nativePath="hid-aa:bb:cc:11:22:34-battery")
    unread = dict(kernel, ready=False)
    assert _among(rig, bare, [laptop, stranger, unread]) == -1
    assert _among(rig, dict(bare, address=""), [dict(kernel, nativePath="")]) == -1, "no address matches nothing"
    # a level is a connected device's: BlueZ drops it as the link goes
    assert _among(rig, dict(dev, connected=False), [other]) == -1
    assert rig.probe("Radios.battery(null)") == -1
    assert rig.probe("Radios.battery(%s)" % json.dumps(dev)) == 63


def check_row_shows_the_charge_and_follows_it(rig):
    """The row ends in the charge and a battery glyph, in the panel's blue;
    amber at 20% and under, the alarm colour at 10% and under; it follows
    the device's own signals; with no level it ends bare."""
    mark = rig.mark()
    # (made by the probe's own `make`: what an expression makes itself
    # loses its bindings as the expression goes)
    rig.probe("(() => { const d = root.make(%s); const r = root.make(%s); r.parent = root.frame('').contentItem;"
              " r.device = d; r.x = 200; r.y = 200; return true; })()" % (json.dumps(DEVICE), json.dumps(ROW)))
    try:
        assert rig.probe(SHOWN) == [87, "87%", "battery_full", True, False, False]
        assert rig.probe("[%s.text, %s.detail, %s.icon, %s.active]" % (R, R, R, R)) == ["Rig Buds", "CONNECTED", "headphones", True]
        # drawn: the words are on the row, inside it, at the user's text size
        at = rig.wait_for(lambda: rig.spot("text", "87%"), 5, what="the charge drawn on the row")
        left, width = rig.probe("[%s.mapToItem(null, 0, 0).x, %s.width]" % (R, R))
        assert left + width / 2 < at[0] < left + width, "the charge is not at the right of its row: %r" % (at,)
        name = rig.spot("text", "Rig Buds")
        assert name and name[0] < at[0]
        # the level moves: nothing is asked, the row follows the device's signal
        rig.probe("%s.battery = 0.2" % D)
        assert rig.probe(SHOWN) == [20, "20%", "battery_alert", False, True, False]
        rig.probe("%s.battery = 0.21" % D)
        assert rig.probe(SHOWN) == [21, "21%", "battery_full", True, False, False]
        rig.probe("%s.battery = 0.1" % D)
        assert rig.probe(SHOWN) == [10, "10%", "battery_alert", False, False, True]
        rig.probe("%s.battery = 0" % D)
        assert rig.probe(SHOWN)[:3] == [0, "0%", "battery_alert"], "an empty battery is a level, not an unknown one"
        # the device stops reporting, or goes: the row ends bare
        rig.probe("%s.batteryAvailable = false" % D)
        assert rig.probe(SHOWN)[:3] == [-1, "", ""]
        assert rig.spot("text", "0%") is None
        # still connected: the busy dots, drawn in this colour, keep the panel's blue
        assert rig.probe(SHOWN)[3:] == [True, False, False], "a connected row with no charge lost its blue"
        rig.probe("(d => { d.batteryAvailable = true; d.battery = 0.5; })(%s)" % D)
        assert rig.probe(SHOWN)[:3] == [50, "50%", "battery_full"]
        rig.probe("%s.connected = false" % D)
        assert rig.probe(SHOWN)[:3] == [-1, "", ""]
        assert rig.probe("[%s.detail, %s.active]" % (R, R)) == ["PAIRED", False]
        assert rig.probe("Qt.colorEqual(%s.trailingColour, Colours.engraving)" % R) is True
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("(r => { if (r) { const d = r.device; root.made = root.made.filter(o => o !== r && o !== d); r.destroy(); if (d) d.destroy(); } return true; })(%s)" % R)


def check_panel_comes_out_without_a_word(rig):
    """The Bluetooth panel still comes out and goes back without a word in
    the log. With no adapter here it has no rows, so the panel's own
    delegate (a BluetoothRow given `device: modelData`) is never made in
    the rig: that wiring goes untested."""
    mark = rig.mark()
    rig.ipc("bar", "open", "bluetooth")
    try:
        rig.wait_plate("popouts", True, 5)
        assert rig.spot("text", "Bluetooth settings…") is not None
    finally:
        rig.ipc("bar", "close")
        rig.wait_plate("popouts", False, 5)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
