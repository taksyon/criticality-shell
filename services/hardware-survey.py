# services/hardware-survey.py
"""The penetrations survey: every port and adapter of this machine, read
without root from sysfs (and lspci for the PCI names), printed once as JSON.

The shell's hardware window (services/Hardware.qml) runs it when the window
opens, on REFRESH and after a hotplug; it never runs on a timer. Each group
is a list of cards: a title, a short tag, a state (live, idle or warn), one
plain-English line on what the port or device can do, and label/value rows.

    python3 hardware-survey.py [--root DIR]

--root reads a copy of /sys (and /proc) under DIR instead, for the rig.
"""

import json
import os
import subprocess
import sys
import time

ROOT = ""


def p(*parts):
    return ROOT + os.path.join(*parts)


def read(*parts, default=""):
    try:
        with open(p(*parts), "rb") as f:
            return f.read().decode("utf-8", "replace").strip()
    except OSError:
        return default


def ls(*parts):
    try:
        return sorted(os.listdir(p(*parts)))
    except OSError:
        return []


def link(*parts):
    try:
        return os.path.basename(os.readlink(p(*parts)))
    except OSError:
        return ""


def parent(*parts):
    """The name of the device a sysfs device hangs off (a root hub's PCI
    controller). The path is a link, so its ".." is not one to read."""
    try:
        return os.path.basename(os.path.dirname(os.path.realpath(p(*parts))))
    except OSError:
        return ""


def side(words):
    """Where the firmware says a socket is ("left", "front centre"), from
    the physical_location words; "" when it does not say."""
    return " ".join(w for w in words if w and w != "unknown").replace("center", "centre")


def bracketed(s):
    """The chosen word of a sysfs list such as "source [sink]"."""
    for w in s.split():
        if w.startswith("[") and w.endswith("]"):
            return w[1:-1]
    return s


def card(title, tag="", state="idle", line="", rows=None):
    return {"title": title, "tag": tag, "state": state, "line": line,
            "rows": [[k, str(v)] for k, v in (rows or []) if v not in ("", None)]}


# ---- USB ---------------------------------------------------------------

USB_CLASSES = {
    "01": "audio", "02": "communications", "03": "input (HID)", "05": "physical",
    "06": "imaging", "07": "printer", "08": "mass storage", "09": "hub",
    "0a": "CDC data", "0b": "smart card", "0d": "security", "0e": "video",
    "0f": "health", "10": "audio/video", "11": "billboard", "12": "USB-C bridge",
    "dc": "diagnostic", "e0": "wireless", "ef": "miscellaneous",
    "fe": "application", "ff": "vendor specific",
}
USB_SPEEDS = {
    "1.5": "USB 1 low speed, 1.5 Mb/s", "12": "USB 1 full speed, 12 Mb/s",
    "480": "USB 2 high speed, 480 Mb/s", "5000": "USB 3 SuperSpeed, 5 Gb/s",
    "10000": "USB 3 SuperSpeed+, 10 Gb/s", "20000": "USB 3 SuperSpeed+ 2x2, 20 Gb/s",
}


def usb_classes(dev):
    seen = []
    for i in ls("sys/bus/usb/devices", dev):
        if ":" in i:
            c = USB_CLASSES.get(read("sys/bus/usb/devices", dev, i, "bInterfaceClass").lower())
            if c and c not in seen:
                seen.append(c)
    if not seen:
        c = USB_CLASSES.get(read("sys/bus/usb/devices", dev, "bDeviceClass").lower())
        if c:
            seen.append(c)
    return seen


def usb_device_card(dev):
    d = ("sys/bus/usb/devices", dev)
    name = read(*d, "product") or "USB device"
    maker = read(*d, "manufacturer")
    speed = read(*d, "speed")
    classes = usb_classes(dev)
    power = read(*d, "bMaxPower")
    line = f"{name}: {', '.join(classes) or 'device'}, at {USB_SPEEDS.get(speed, speed + ' Mb/s')}."
    rows = [("MAKER", maker), ("ID", f"{read(*d, 'idVendor')}:{read(*d, 'idProduct')}"),
            ("SPEED", USB_SPEEDS.get(speed, speed)), ("USB", read(*d, "version")),
            ("CLASS", ", ".join(classes)), ("DRAWS UP TO", power),
            ("PORTS", read(*d, "maxchild") if read(*d, "maxchild") not in ("", "0") else ""),
            ("FITTED", "inside the machine" if read(*d, "removable") == "fixed" else ""),
            ("BUS", f"{read(*d, 'busnum')}-{read(*d, 'devnum')}")]
    return card(name, dev, "live", line, rows)


def usb_group():
    cards = []
    hubs = [h for h in ls("sys/bus/usb/devices") if h.startswith("usb")]
    # the root ports, a USB 2 and a USB 3 twin to each socket
    sockets = {}
    for hub in hubs:
        bus = hub[3:]
        hi = read("sys/bus/usb/devices", hub, "speed")
        for port in ls("sys/bus/usb/devices", hub, f"{bus}-0:1.0"):
            if not port.startswith(hub + "-port"):
                continue
            base = ("sys/bus/usb/devices", hub, f"{bus}-0:1.0", port)
            ctype = read(*base, "connect_type")
            if ctype == "not used":
                continue
            n = port.split("-port")[1]
            child = f"{bus}-{n}"
            plugged = os.path.isdir(p("sys/bus/usb/devices", child))
            peer = link(*base, "peer")
            key = min(port, peer) if peer else port
            s = sockets.setdefault(key, {"names": [], "speeds": [], "dev": [], "ctype": ctype,
                                         "where": [], "oc": 0})
            s["names"].append(port)
            s["speeds"].append(hi)
            if plugged:
                s["dev"].append(child)
            s["oc"] += int(read(*base, "over_current_count", default="0") or 0)
            loc = [read(*base, "physical_location", f) for f in ("panel", "horizontal_position")]
            if any(x and x != "unknown" for x in loc):
                s["where"] = loc
    for key, s in sorted(sockets.items()):
        fastest = max((float(x or 0) for x in s["speeds"]), default=0)
        cap = "USB 3 (" + USB_SPEEDS.get(f"{fastest:g}", f"{fastest:g} Mb/s").split(", ")[-1] + ")" if fastest >= 5000 else "USB 2 (480 Mb/s)"
        kind = {"hotplug": "a socket you can plug into", "hardwired": "wired inside to a built-in device"}.get(s["ctype"], "a port")
        where = side(s["where"])
        devs = [read("sys/bus/usb/devices", d, "product") or d for d in s["dev"]]
        line = f"{cap}, {kind}" + (f", on the {where}" if where else "") + "."
        state = "warn" if s["oc"] else "live" if s["dev"] else "idle"
        cards.append(card(" + ".join(s["names"]), "PORT", state, line,
                          [("HOLDS", ", ".join(devs) or "nothing"), ("KIND", s["ctype"]),
                           ("OVERCURRENT", str(s["oc"]) if s["oc"] else "")]))
    for dev in ls("sys/bus/usb/devices"):
        if ":" in dev or dev.startswith("usb"):
            continue
        cards.append(usb_device_card(dev))
    for hub in hubs:
        d = ("sys/bus/usb/devices", hub)
        cards.append(card(read(*d, "product") or "USB host controller", hub, "idle",
                          f"A root hub with {read(*d, 'maxchild')} port{'' if read(*d, 'maxchild') == '1' else 's'} at {USB_SPEEDS.get(read(*d, 'speed'), read(*d, 'speed'))}.",
                          [("DRIVER", read(*d, "manufacturer")), ("PCI", parent(*d)),
                           ("SPEED", USB_SPEEDS.get(read(*d, "speed"), ""))]))
    return cards


# ---- USB-C, power delivery, Thunderbolt ---------------------------------

SVIDS = {"ff01": "DisplayPort", "8087": "Thunderbolt", "17ef": "Lenovo",
         "05ac": "Apple", "1d5c": "Fresco", "04e8": "Samsung"}


TB_GENERATIONS = {"1": "Thunderbolt 1", "2": "Thunderbolt 2", "3": "Thunderbolt 3", "4": "USB4"}


def typec_group():
    cards = []
    for port in ls("sys/class/typec"):
        if "-" in port:
            continue
        d = ("sys/class/typec", port)
        modes = []
        for m in ls(*d):
            if m.startswith(port + "."):
                svid = read(*d, m, "svid").lower()
                modes.append(SVIDS.get(svid, "vendor " + svid) + (" (on)" if read(*d, m, "active") == "yes" else ""))
        partner = port + "-partner"
        has = os.path.isdir(p("sys/class/typec", partner))
        usb = bracketed(read(*d, "usb_capability")) or read(*d, "usb_capability")
        pd = read(*d, "usb_power_delivery_revision")
        alt = [m.split(" (")[0] for m in modes]
        can = [usb.upper().replace("USB", "USB ") if usb else "USB"]
        if pd and pd != "0.0":
            can.append(f"power delivery {pd}")
        for a in ("DisplayPort", "Thunderbolt"):
            if a in alt:
                can.append(a + " out" if a == "DisplayPort" else a)
        roles = read(*d, "power_role")
        line = "USB-C: " + ", ".join(can) + "; it can " + (
            "charge the machine or power a device" if "source" in roles and "sink" in roles
            else "power a device" if "source" in roles else "charge the machine") + "."
        rows = [("POWER ROLE", bracketed(roles)), ("DATA ROLE", bracketed(read(*d, "data_role"))),
                ("POWER MODE", read(*d, "power_operation_mode").replace("_", " ")),
                ("TYPE-C", read(*d, "usb_typec_revision")), ("PD", pd),
                ("ALT MODES", ", ".join(modes)),
                ("ACCESSORIES", read(*d, "supported_accessory_modes")),
                ("SIDE", side([read(*d, "physical_location", "panel"),
                               read(*d, "physical_location", "horizontal_position")]))]
        if has:
            pp = ("sys/class/typec", partner)
            rows += [("PARTNER", read(*pp, "type") or "connected"),
                     ("PARTNER PD", "yes" + (", " + read(*pp, "usb_power_delivery_revision") if read(*pp, "usb_power_delivery_revision") not in ("", "0.0") else "")
                      if read(*pp, "supports_usb_power_delivery") == "yes" else "no"),
                     ("PARTNER MODES", read(*pp, "number_of_alternate_modes"))]
        cards.append(card(port.upper().replace("PORT", "PORT "), "USB-C", "live" if has else "idle", line, rows))
    for dev in ls("sys/bus/thunderbolt/devices"):
        d = ("sys/bus/thunderbolt/devices", dev)
        if dev.startswith("domain"):
            cards.append(card("Thunderbolt / USB4 domain " + dev[6:], dev, "idle",
                              "A Thunderbolt or USB4 controller; security says what may connect without asking.",
                              [("SECURITY", read(*d, "security")), ("DMA GUARD", read(*d, "iommu_dma_protection"))]))
        elif read(*d, "device_name") or read(*d, "vendor_name"):
            gen = TB_GENERATIONS.get(read(*d, "generation"), "Thunderbolt")
            rx = read(*d, "rx_speed")
            name = " ".join(x for x in (read(*d, "vendor_name"), read(*d, "device_name")) if x)
            rows = [("MAKER", read(*d, "vendor_name")),
                    ("AUTHORISED", {"0": "no", "1": "yes", "2": "yes, by key"}.get(read(*d, "authorized"), "")),
                    ("SPEED", rx), ("LANES", read(*d, "rx_lanes")), ("FIRMWARE", read(*d, "nvm_version"))]
            if dev.endswith("-0"):
                # route 0 of a domain is the machine's own end of it, not
                # something plugged in
                n = len([x for x in ls(*d) if x.startswith("usb4_port")])
                cards.append(card(name, dev, "idle",
                                  f"The machine's own {gen} controller" + (f", with {n} port{'' if n == 1 else 's'}" if n else "") +
                                  "; what is plugged into them shows as a card of its own.", rows))
            else:
                cards.append(card(name, dev, "live", f"A {gen} device plugged in{', at ' + rx + ' a lane' if rx else ''}.", rows))
    return cards


# ---- displays -------------------------------------------------------------

def edid_name(raw):
    name = ""
    if len(raw) >= 128:
        for off in (54, 72, 90, 108):
            b = raw[off:off + 18]
            if b[0:3] == b"\0\0\0" and b[3] == 0xFC:
                name = b[5:18].split(b"\n")[0].decode("ascii", "replace").strip()
        if not name:
            v = (raw[8] << 8) | raw[9]
            name = "".join(chr(((v >> s) & 31) + 64) for s in (10, 5, 0))
    return name


def drm_group():
    cards = []
    for c in ls("sys/class/drm"):
        if not c.startswith("card") or "-" not in c:
            continue
        d = ("sys/class/drm", c)
        conn = c.split("-", 1)[1]
        status = read(*d, "status")
        modes = read(*d, "modes").split()
        try:
            with open(p(*d, "edid"), "rb") as f:
                edid = f.read()
        except OSError:
            edid = b""
        kind = conn.rsplit("-", 1)[0]
        what = {"eDP": "the built-in panel", "DP": "a DisplayPort output (often through USB-C)",
                "HDMI-A": "an HDMI output", "DVI-D": "a DVI output", "VGA": "a VGA output",
                "Writeback": "a writeback output (no socket)"}.get(kind, "a display output")
        line = f"{conn} is {what}; " + ("a screen is on it" + (f", best mode {modes[0]}." if modes else ".") if status == "connected"
                                        else "nothing is plugged in.")
        cards.append(card(conn, c.split("-")[0], "live" if status == "connected" else "idle", line,
                          [("STATUS", status), ("ENABLED", read(*d, "enabled")),
                           ("SCREEN", edid_name(edid)), ("MODES", ", ".join(dict.fromkeys(modes[:6]))),
                           ("DPMS", read(*d, "dpms"))]))
    return cards


# ---- audio ---------------------------------------------------------------

# the plug switches of an input device (SW_* in the kernel's input codes)
JACK_SWITCHES = [(2, "headphones"), (4, "a microphone"), (6, "line out"), (13, "line in")]
# (SW_VIDEOOUT_INSERT: the sound that goes out with a screen)
JACK_SCREEN = 8


def audio_group():
    cards = []
    for c in ls("sys/class/sound"):
        if not (c.startswith("card") and c[4:].isdigit()):
            continue
        n = c[4:]
        d = ("proc/asound", c)
        name = read(*d, "id") or c
        pcms = []
        for pc in ls("sys/class/sound"):
            if pc.startswith(f"pcmC{n}D"):
                pcms.append(pc)
        play = sum(1 for x in pcms if x.endswith("p"))
        cap = sum(1 for x in pcms if x.endswith("c"))
        codecs = [f"{read('sys/class/sound', h, 'vendor_name')} {read('sys/class/sound', h, 'chip_name')}".strip()
                  for h in ls("sys/class/sound") if h.startswith(f"hwC{n}D")]
        cards.append(card(name, c, "live", f"A sound card with {play} playback and {cap} capture devices.",
                          [("DRIVER", link("sys/class/sound", c, "device", "driver")),
                           ("CODECS", ", ".join(codecs)), ("PLAYBACK", play), ("CAPTURE", cap)]))
    # the jacks the kernel can sense: input devices with a plug switch (by
    # the switch, not the name, or a "Microsoft" keyboard is a "Mic")
    block = {}
    for ln in read("proc/bus/input/devices").splitlines() + [""]:
        if ln.startswith("N: Name="):
            block["name"] = ln[8:].strip('"')
        elif ln.startswith("B: SW="):
            try:
                block["sw"] = int(ln[6:].strip(), 16)
            except ValueError:
                pass
        elif not ln.strip():
            sw = block.get("sw", 0)
            senses = [what for bit, what in JACK_SWITCHES if sw >> bit & 1]
            screen = sw >> JACK_SCREEN & 1 and not sw & (1 << 2 | 1 << 4)
            if block.get("name") and (senses or screen):
                if screen:
                    line = "Sound sent out with a screen on HDMI or DisplayPort; the machine can tell when one is plugged in."
                else:
                    line = "An audio jack; the machine can tell when these are plugged in: " + ", ".join(senses) + "."
                cards.append(card(block["name"], "JACK", "idle", line, []))
            block = {}
    return cards


# ---- storage, PCI, cameras, network ---------------------------------------

def size_of(sectors):
    try:
        n = int(sectors) * 512
    except ValueError:
        return ""
    for u in ("B", "KB", "MB", "GB", "TB"):
        if n < 1000 or u == "TB":
            return f"{n:.0f} {u}" if u == "B" else f"{n:.1f} {u}"
        n /= 1000


def storage_group():
    cards = []
    for b in ls("sys/class/block"):
        d = ("sys/class/block", b)
        if not os.path.exists(p(*d, "device")) or os.path.exists(p(*d, "partition")):
            continue
        rot = read(*d, "queue", "rotational") == "1"
        rem = read(*d, "removable") == "1"
        if b.startswith("mmcblk"):
            # (its boot and rpmb areas are block devices of their own)
            if not b[6:].isdigit():
                continue
            model, bus, fw = read(*d, "device", "name"), "the card reader", read(*d, "device", "fwrev")
        elif b.startswith("nvme"):
            ctl = ("sys/class/nvme", b.rsplit("n", 1)[0])
            model, bus = read(*ctl, "model") or read(*d, "device", "model"), "NVMe over " + (read(*ctl, "transport") or "PCIe").upper()
            fw = read(*ctl, "firmware_rev")
        else:
            model, bus, fw = read(*d, "device", "model"), ("USB" if "/usb" in os.path.realpath(p(*d)) else "SATA/SCSI"), read(*d, "device", "rev")
        kind = "a spinning disk" if rot else "a removable drive" if rem else f"an {read(*d, 'device', 'type') or 'MMC'} card" if b.startswith("mmcblk") else "a solid-state drive"
        parts = [x for x in ls(*d) if x.startswith(b)]
        cards.append(card(model or b, b, "live", f"{kind[:1].upper() + kind[1:]} on {bus}, {size_of(read(*d, 'size'))}.",
                          [("SIZE", size_of(read(*d, "size"))), ("BUS", bus), ("FIRMWARE", fw),
                           ("PARTITIONS", len(parts)), ("SCHEDULER", bracketed(read(*d, "queue", "scheduler"))),
                           ("LOGICAL BLOCK", read(*d, "queue", "logical_block_size"))]))
    return cards


def lspci():
    names = {}
    try:
        out = subprocess.run(["lspci", "-D", "-mm"], capture_output=True, text=True, timeout=5).stdout
    except (OSError, subprocess.SubprocessError):
        return names
    import shlex
    for ln in out.splitlines():
        try:
            f = shlex.split(ln)
        except ValueError:
            continue
        if len(f) >= 4:
            names[f[0]] = (f[1], f[2], f[3])
    return names


PCI_CLASSES = {"01": "storage controller", "02": "network controller", "03": "display controller",
               "04": "multimedia controller", "05": "memory controller", "06": "bridge",
               "07": "communication controller", "08": "system peripheral", "09": "input controller",
               "0c": "serial bus controller", "0d": "wireless controller", "10": "encryption controller",
               "11": "signal processing controller", "12": "processing accelerator"}


def pci_group():
    cards = []
    names = {} if ROOT != "/" else lspci()
    for dev in ls("sys/bus/pci/devices"):
        d = ("sys/bus/pci/devices", dev)
        cls = read(*d, "class")[2:4]
        short = dev.split(":", 1)[1] if dev.count(":") == 2 else dev
        kind, vendor, name = names.get(dev, (PCI_CLASSES.get(cls, "device"), read(*d, "vendor"), read(*d, "device")))
        cur, top = read(*d, "current_link_speed"), read(*d, "max_link_speed")
        w, tw = read(*d, "current_link_width"), read(*d, "max_link_width")
        line = f"{kind[:1].upper() + kind[1:]}" + (f", on a PCIe link of {cur} x{w}" if cur and "Unknown" not in cur and w != "0" else "") + \
            (f" (it can do {top} x{tw})" if top and (top != cur or tw != w) and "Unknown" not in top and w != "0" else "") + "."
        cards.append(card(name, short, "live" if link(*d, "driver") else "idle", line,
                          [("MAKER", vendor), ("DRIVER", link(*d, "driver") or "none"),
                           ("ID", f"{read(*d, 'vendor')[2:]}:{read(*d, 'device')[2:]}"),
                           ("POWER", read(*d, "power_state"))]))
    return cards


def camera_group():
    cards = []
    for v in ls("sys/class/video4linux"):
        d = ("sys/class/video4linux", v)
        name = read(*d, "name")
        # a camera shows as several nodes: the picture, and its metadata
        meta = read(*d, "index") not in ("", "0")
        cards.append(card(name or v, v, "idle" if meta else "live",
                          "Metadata of the camera above (no picture)." if meta else "A camera: /dev/" + v + " gives its picture.",
                          [("DEVICE", "/dev/" + v), ("DRIVER", link(*d, "device", "driver"))]))
    return cards


def net_group():
    cards = []
    # radios switched off (rfkill): by the adapter's own switch ("phy0",
    # "hci0") or by one of the machine's for the whole kind ("ideapad_wlan")
    off = {}
    for r in ls("sys/class/rfkill"):
        d = ("sys/class/rfkill", r)
        hard = read(*d, "hard") == "1"
        if hard or read(*d, "soft") == "1":
            name, kind = read(*d, "name") or r, read(*d, "type")
            own = name.startswith(("phy", "hci"))
            for k in ([name] if own else [kind]):
                off[k] = off.get(k) or hard
    said = set()

    def radio(name, kind):
        """None when it is on, else how it was switched off."""
        hit = [k for k in (name, kind) if k in off]
        said.update(hit)
        said.add(kind) if hit else None
        return None if not hit else " by a switch" if any(off[k] for k in hit) else ""

    for n in ls("sys/class/net"):
        d = ("sys/class/net", n)
        if not os.path.exists(p(*d, "device")):
            continue
        wifi = os.path.isdir(p(*d, "wireless")) or os.path.isdir(p(*d, "phy80211"))
        speed = read(*d, "speed")
        speed = "" if not speed or speed.startswith("-") else speed + " Mb/s"
        up = read(*d, "operstate")
        how = radio(link(*d, "phy80211"), "wlan") if wifi else None
        line = ("Wi-Fi" if wifi else "Wired Ethernet") + (f", switched off{how}" if how is not None else ", connected" if up == "up" else ", not connected") + \
            (f" at {speed}" if speed else "") + "."
        cards.append(card(n, "WI-FI" if wifi else "ETHERNET", "live" if up == "up" else "idle", line,
                          [("STATE", up), ("RADIO", "off" if how is not None else ""), ("ADDRESS", read(*d, "address")), ("SPEED", speed),
                           ("DRIVER", link(*d, "device", "driver")), ("MTU", read(*d, "mtu"))]))
    for h in ls("sys/class/bluetooth"):
        if ":" in h:
            continue
        d = ("sys/class/bluetooth", h)
        how = radio(h, "bluetooth")
        cards.append(card(h, "BLUETOOTH", "idle" if how is not None else "live",
                          "A Bluetooth adapter" + (f", switched off{how}." if how is not None else "."),
                          [("RADIO", "off" if how is not None else "on"), ("DRIVER", link(*d, "device", "driver"))]))
    # a kind switched off with no adapter to say it on (a modem, or an
    # adapter that goes away while it is off)
    for k in sorted(off):
        if k not in said and not k.startswith(("phy", "hci")):
            cards.append(card(k, "RADIO OFF", "idle", f"The {k} radio is switched off" + (" by a switch" if off[k] else "") + ".", []))
    return cards


def power_group():
    cards = []
    for s in ls("sys/class/power_supply"):
        d = ("sys/class/power_supply", s)
        ev = {}
        for ln in read(*d, "uevent").splitlines():
            if "=" in ln:
                k, v = ln.split("=", 1)
                ev[k.replace("POWER_SUPPLY_", "")] = v
        t = ev.get("TYPE", "")
        if t == "Battery":
            full, design = int(ev.get("ENERGY_FULL", ev.get("CHARGE_FULL", "0")) or 0), int(ev.get("ENERGY_FULL_DESIGN", ev.get("CHARGE_FULL_DESIGN", "0")) or 0)
            health = f"{round(full * 100 / design)}%" if design else ""
            warn = design and full * 100 / design < 70
            cards.append(card(ev.get("MODEL_NAME") or s, s, "warn" if warn else "live",
                              ("A device's battery" if ev.get("SCOPE") == "Device" else "The battery") +
                              f": {ev.get('CAPACITY', '?')}% charged, {ev.get('STATUS', 'state unknown').lower()}" +
                              (f"; it holds {health} of what it did new." if health else "."),
                              [("MAKER", ev.get("MANUFACTURER", "").strip()), ("CHEMISTRY", ev.get("TECHNOLOGY")),
                               ("CHARGE", ev.get("CAPACITY", "") + "%"), ("HEALTH", health),
                               ("CYCLES", ev.get("CYCLE_COUNT")),
                               ("DESIGN", f"{design / 1e6:.1f} Wh" if design and "ENERGY_FULL_DESIGN" in ev else ""),
                               ("NOW", f"{int(ev.get('POWER_NOW', 0) or 0) / 1e6:.1f} W" if ev.get("POWER_NOW") else ""),
                               ("CHARGE TYPE", bracketed(ev.get("CHARGE_TYPES", ev.get("CHARGE_TYPE", ""))).replace("_", " "))]))
        else:
            on = ev.get("ONLINE") == "1"
            vmax, imax = int(ev.get("VOLTAGE_MAX", 0) or 0), int(ev.get("CURRENT_MAX", 0) or 0)
            watts = f"{vmax * imax / 1e12:.0f} W" if vmax and imax else ""
            usbc = "ucsi" in s or t == "USB"
            what = "A USB-C charging port" if usbc else "The mains adapter"
            # (the kernel's name for a USB-C one ends in its socket's number)
            n = s.rsplit(":", 1)[-1].lstrip("0") if usbc and ":" in s else ""
            types = ev.get("USB_TYPE", "")
            now_v, now_i = int(ev.get("VOLTAGE_NOW", 0) or 0), int(ev.get("CURRENT_NOW", 0) or 0)
            cards.append(card(f"USB-C supply {n}" if n.isdigit() else s, "USB-C" if usbc else t.upper() or "SUPPLY", "live" if on else "idle",
                              f"{what}, " + ("giving power" + (f", up to {watts}" if watts else "") if on else "nothing charging from it") + ".",
                              [("ONLINE", "yes" if on else "no"),
                               ("USB TYPE", bracketed(types).replace("_", " ") if "[" in types else ""),
                               ("CAN BE", ", ".join(w.strip("[]").replace("_", " ") for w in types.split())),
                               ("VOLTAGE NOW", f"{now_v / 1e6:.1f} V" if now_v else ""),
                               ("CURRENT NOW", f"{now_i / 1e6:.2f} A" if now_i else ""),
                               ("KERNEL NAME", s if n.isdigit() else ""),
                               ("VOLTAGE", f"{vmax / 1e6:.1f} V" if vmax else ""),
                               ("CURRENT", f"{imax / 1e6:.2f} A" if imax else ""), ("UP TO", watts)]))
    return cards


def board_group():
    d = ("sys/class/dmi/id",)
    chassis = {"3": "desktop", "8": "portable", "9": "laptop", "10": "notebook", "13": "all in one",
               "30": "tablet", "31": "convertible", "32": "detachable"}.get(read(*d, "chassis_type"), "")
    cpu = ""
    for ln in read("proc/cpuinfo").splitlines():
        if ln.startswith("model name"):
            cpu = ln.split(":", 1)[1].strip()
            break
    mem = ""
    for ln in read("proc/meminfo").splitlines():
        if ln.startswith("MemTotal:"):
            mem = f"{int(ln.split()[1]) / 1048576:.1f} GiB"
    name = " ".join(x for x in (read(*d, "sys_vendor"), read(*d, "product_version"), read(*d, "product_name")) if x)
    return [
        card(name or "This machine", chassis.upper() or "SYSTEM", "live",
             f"A {chassis or 'computer'} from {read(*d, 'sys_vendor') or 'an unknown maker'}.",
             [("PRODUCT", read(*d, "product_name")), ("FAMILY", read(*d, "product_family")),
              ("SKU", read(*d, "product_sku")), ("PROCESSOR", cpu), ("MEMORY", mem),
              ("CPUS", len([x for x in ls("sys/devices/system/cpu") if x[3:].isdigit() and x.startswith("cpu")]))]),
        card("Board and firmware", "DMI", "idle", "The mainboard and the firmware it starts from.",
             [("BOARD", f"{read(*d, 'board_vendor')} {read(*d, 'board_name')}".strip()),
              ("BOARD VERSION", read(*d, "board_version")),
              ("FIRMWARE", f"{read(*d, 'bios_vendor')} {read(*d, 'bios_version')}".strip()),
              ("FIRMWARE DATE", read(*d, "bios_date")), ("EC", read(*d, "ec_firmware_release")),
              ("BOOT", "UEFI" if os.path.isdir(p("sys/firmware/efi")) else "legacy BIOS"),
              ("KERNEL", read("proc/sys/kernel/osrelease"))]),
    ]


GROUPS = [
    ("usb", "USB", usb_group), ("typec", "USB-C", typec_group), ("display", "DISPLAY", drm_group),
    ("audio", "AUDIO", audio_group), ("storage", "STORAGE", storage_group),
    ("camera", "CAMERA", camera_group), ("network", "NETWORK", net_group),
    ("power", "POWER", power_group), ("pci", "PCI", pci_group), ("board", "BOARD", board_group),
]


def main(argv):
    global ROOT
    if "--root" in argv:
        ROOT = argv[argv.index("--root") + 1].rstrip("/") + "/"
    else:
        ROOT = "/"
    out = []
    for key, title, fn in GROUPS:
        try:
            cards = fn()
        except Exception as e:  # one bad group must not cost the others
            cards = [card("Could not read", "ERROR", "warn", f"{type(e).__name__}: {e}", [])]
        out.append({"key": key, "title": title, "cards": cards})
    json.dump({"read": time.strftime("%H:%M:%S"), "groups": out}, sys.stdout)


if __name__ == "__main__":
    main(sys.argv[1:])
