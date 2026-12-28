// plugin/src/portscan.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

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
};

struct Jack {
    QString id;
    QString name;
    bool on = false;
    QString side; // the codec's word for it: a hint, never drawn
};

struct Video {
    QString id;
    QString name;
    QString type; // "hdmi", "displayport" or "other"
    QString typec; // the USB-C connector it is behind, where the kernel says
    bool on = false;
    QString screen;
};

struct Net {
    QString id;
    QString name;
    bool on = false;
    int mbps = 0;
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

struct Machine {
    QString vendor;
    QString product;
    QString version;
    int chassis = 0;
    bool battery = false;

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

    const Half *half(const QString &id) const;
    const TypeC *typec(const QString &id) const;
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

// text from a device, made fit to show: one line, no control characters
QString plainName(const QString &s, int most = 80);

} // namespace portmap
