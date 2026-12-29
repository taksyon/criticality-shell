// plugin/src/portresolve.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include "portlayout.h"
#include "portscan.h"

#include <QList>
#include <QSet>
#include <QString>
#include <QStringList>

// From what the kernel says (portscan.h) and the layouts (portlayout.h) to
// the sockets a person sees on the machine, one row each. No file is read
// here and nothing is kept: the same input always gives the same rows.
//
// Where a socket is comes from the first of these that knows: the user's
// calibration, the shipped layout, the firmware's _PLD if it stands the
// checks (spotsFromFirmware), nothing. What is plugged in comes from the
// kernel alone.
namespace portmap {

struct Row {
    SavedPort port; // (side "" where nothing says it)
    QString id;     // the row's own name: its first kernel id
    QString source = QStringLiteral("none"); // user, shipped, firmware, none
    bool mapped = false;
    bool possible = false;     // the kernel doesn't say it is a real socket
    bool orderKnown = true;    // false: which of its neighbours it is isn't known
    QString hint;              // a side something names, too weak to draw

    bool connected = false;
    QString device;
    QString speed;

    // on a desktop (portdesk.h): the module it is on by its device, even
    // where its place isn't known; and where it is on its face, 0 to 1 each
    // way, and how far turned
    QString owner;
    double fx = 0.5;
    double fy = 0.5;
    int turn = 0;
};

// something the kernel has that can't be told to be, or be part of, a socket
struct Loose {
    QString id;
    QString kind; // "usb2", "usb3" or "typec"
    QString what;
    bool connected = false;
    QString device;
};

struct Resolved {
    QList<Row> rows;
    QList<Loose> loose;
    QStringList viaDock; // devices on a dock whose socket isn't known
};

// Where the firmware puts ports, or not at all. Only external ones are
// given to it, their two halves merged.
struct Told {
    QList<Place> places; // each half's, those that have one
};
struct Spot {
    bool good = false;
    QString side;
    double position = 0.5;
    bool orderKnown = true;
};
QList<Spot> spotsFromFirmware(const QList<Told> &ports);
// a desktop's: a face, and one of nine parts of it
struct FaceSpot {
    bool good = false;
    QString face;
    double x = 0.5;
    double y = 0.5;
    bool orderKnown = true;
};
QList<FaceSpot> faceSpotsFromFirmware(const QList<Told> &ports);

// Whether a hub is part of the machine: soldered in by the firmware's or
// the kernel's word, or there with every socket empty.
bool insideHub(const Half &h, const QStringList &internal);
// whether a port is on the machine itself, not on a hub plugged into it
bool onMachine(const Scan &s, const Half &h, const QStringList &internal);
// whether a half came with a Thunderbolt dock
bool onDock(const Scan &s, const Half &h, const Layout &user);

// `desk`: no laptop: no USB-C of its own is taken to explain a screen's
// socket, and one no screen was ever on may not be real
Resolved resolve(const Scan &s, const Layout &user, const Layout &shipped, bool desk = false);

// The ids of all that is on now, on the machine's own ports: a hub plugged
// in is one thing on one port, whatever is on it.
QSet<QString> occupied(const Scan &s, const QStringList &internal, const Layout &user);
// what of it one plug would be: a port's ids
struct Plug {
    SavedPort ids;
    bool any = false;
    bool several = false; // more than one plug's
};
Plug onePlug(const Scan &s, const QSet<QString> &ids);
// the kind of port it says it is
QString typeOfPlug(const SavedPort &ids, const Scan &s, bool desk = false);

// which half of a USB port isn't known, so that what is on it won't show
// here: "usb2", "usb3", "both", or "" (all known, or no USB port)
QString missingHalf(const SavedPort &p);

// What is on a port now: its state, by whichever of its ids are there.
// `desk`: a desktop has sound jacks of several kinds.
void bringToLife(Row &r, const Scan &s, bool desk = false);

QString speedWords(double mbps);

} // namespace portmap
