// plugin/src/portscan.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QHash>
#include <QList>
#include <QString>
#include <QStringList>

// What the kernel says of a machine's sockets, read once from sysfs into
// plain data (LaptopPorts' first step). It only reads: which of these is a
// socket a person can reach, and where, is portresolve's to say. Every
// source is optional; one that is missing leaves its list empty.
//
// Names here last over a reboot. A USB port is its controller's PCI
// address (or its device path, on a machine without PCI), its speed side
// and the chain of port numbers: "pci-0000:00:14.0/usb2/3" or, behind a
// hub, "pci-0000:00:14.0/usb2/3.1". Never "usb3-port2": the bus numbers
// are dealt out anew at each start.
namespace portmap {

// where the firmware says a port is (ACPI _PLD, physical_location/)
struct Place {
    bool there = false;
    QString panel;
    QString horizontal;
    QString vertical;
    bool lid = false;
    bool dock = false;

    bool operator==(const Place &) const = default;
};

// one half of a socket: a USB 2 or a USB 3 port of a hub
struct Half {
    QString id;
    QString kernel; // "usb3-port2", for the dump alone
    int side = 2;   // 2 or 3
    QString connect; // connect_type, "" when there is none
    Place place;
    QString peer;  // the other half's id, as the kernel pairs them
    QString typec; // the USB-C connector's id, where the kernel links it
    QString hub;   // the port that the hub it is on is plugged into ("": a root hub)
    QString controller;
    bool dock = false; // on a controller that came with a Thunderbolt dock

    // what is plugged into it
    bool occupied = false;
    QString dev; // "3-2", the kernel's name of it
    bool holdsHub = false;
    bool fixed = false; // the kernel calls the device part of the machine
    QString device;
    QStringList behind; // what is on the hub, by name
    double mbps = 0;
};

struct TypeC {
    QString id;
    QString kernel;
    bool partner = false;
    bool charging = false; // power comes in through it
    bool display = false;  // DisplayPort is on over it
    // A partner known to be no more than USB: it takes its power from this
    // machine, and has no other mode (a picture, Thunderbolt) to its name.
    bool plain = false;
};

struct Jack {
    QString id;
    QString name;
    bool on = false;
    QString side; // the codec's word for it: a hint, never drawn
    QString pci;  // the sound card's PCI address, where it has one
};

struct Video {
    QString id;
    QString name;
    QString type; // "hdmi", "displayport" or "other"
    QString shape; // the same, with "dvi" and "vga" told apart
    QString typec; // the USB-C connector it is behind, where the kernel says
    bool on = false;
    QString screen;
};

struct Net {
    QString id;
    QString name;
    bool on = false;
    int mbps = 0;
    QString busy; // why its cable must stay in (readNeeds)
};

struct CardSlot {
    QString id;
    bool on = false;
    QString card;
};

struct Mains {
    QString id;
    bool on = false;
};

// a Thunderbolt or USB4 device plugged straight into the machine
struct Dock {
    QString name;
    QString typec;
};

// a PCI device that some socket here is of, and which card it is on: what
// tells an expansion card from the parts of the motherboard (portdesk.h)
struct Pci {
    QString address; // "0000:01:00.0": the numbers after the first can
                     // change when a card is put in or taken out
    QString path;    // "0000:00:01.0/00.0": by the bridges it is behind,
                     // which a card elsewhere doesn't change
    // the card's own: of its first function, four hex digits each
    QString vendor;
    QString device;
    QString subVendor;
    QString subDevice;
    QString name;         // from the system's list of devices, if it is there
    int kind = 0;         // the class of its first function (0x03 is graphics)
    bool onBoard = false; // most likely soldered to the motherboard
    bool dock = false;    // it came with a dock

    QString slot() const { return address.section(QLatin1Char('.'), 0, 0); }
    QString slotPath() const { return path.section(QLatin1Char('.'), 0, -2); }
};

// What something on USB is needed for, so that nobody is asked to pull it
// out from under themselves (deskcalibration.h). By the halves' `dev`; one
// for every USB device there is.
struct Need {
    bool keyboard = false;
    bool pointer = false;
    bool input = false; // something is typed or pointed with it, or may be
    bool radio = false; // Bluetooth: what sleeps at its other end isn't seen
    bool drive = false;
    bool link = false; // a network that is up comes in by it
    bool printer = false;
    QString busy;      // it must stay in, whatever else there is: why, in words
    // Every part of it (its USB interfaces) is something the kernel names and
    // that can go without harm, but for what is said above. What isn't said
    // to be so is not known to be.
    bool known = false;
    QStringList parts; // the interfaces an input, a drive or a network is on
};

struct Machine {
    QString vendor;
    QString product;
    QString version;
    QString boardVendor;
    QString boardName;
    int chassis = 0;
    bool battery = false;
    bool screen = false; // it has a built-in display

    bool known() const { return !vendor.isEmpty() || !product.isEmpty() || !version.isEmpty(); }
    bool laptop() const;
};

struct Scan {
    Machine machine;
    QList<Half> halves;
    QList<TypeC> typecs;
    QList<Jack> jacks;
    QList<Video> videos;
    QList<Net> nets;
    QList<CardSlot> cards;
    QList<Mains> mains;
    QList<Dock> docks;
    QList<Pci> pci;

    // for a desktop alone (readNeeds)
    QHash<QString, Need> needs;
    // keyboards and pointers, each by the USB device it is ("" for one that
    // is on something else), only those that are sure to be there when
    // another is taken out
    QStringList keyboards;
    QStringList pointers;
    QStringList routes; // the network interfaces the way out goes by, and
                        // what those are made of (a bridge's cable)

    const Half *half(const QString &id) const;
    const TypeC *typec(const QString &id) const;
    const Pci *pciAt(const QString &address) const;
};

// a jack control as ALSA has it (JackWatch), or as a made-up machine's
// `jacks` file says it
struct RawJack {
    QString card;
    QString name;
    bool on = false;
};

// `root` is "" for the machine itself, or a directory that holds a sys/
// and a proc/ of a made-up one (and then a `jacks` file, "card<tab>name
// <tab>0|1" a line, in the place of `raw`)
Scan scan(const QString &root, QList<RawJack> raw);

// what the things on USB are needed for: drives in use, the keyboards and
// the pointers there are, the network, a screen. And names for those that
// don't say their own.
void readNeeds(Scan &s, const QString &root);

// text from a device, made fit to show: one line, no control characters
QString plainName(const QString &s, int most = 80);

} // namespace portmap
