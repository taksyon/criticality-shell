// plugin/src/portlayout.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include "portscan.h"

#include <QByteArray>
#include <QList>
#include <QString>
#include <QStringList>

#include <utility>

// A machine's port layout as a file: which sockets it has and where, a JSON
// file a model (assets/ports/README.md has the format). The shell's own are
// in assets/ports, the user's calibration in
// $XDG_CONFIG_HOME/criticality/ports. A file is matched to the machine by
// the DMI vendor, product and version written in it, never by its name.
// What is read is checked piece by piece: a file may be anyone's.
// (A desktop's is another kind of file, made of modules: portdesk.h.)
namespace portmap {

inline constexpr int SchemaVersion = 1;

// one socket of a layout. The ids say which kernel ports it is (portscan.h);
// one with none is a port put in by hand, with no live state.
struct SavedPort {
    QString label;
    QString type;
    QString side;
    double position = 0.5;
    QString usb2;
    QString usb3;
    QString typec;
    QString jack;
    QString video;
    QString net;
    QString sd;
    QString power;
    // on a desktop (portdesk.h) `side` is a face of the case, and the place
    // is in a module of it: across and down, before the module is turned
    QString module;
    double x = 0.5;
    double y = 0.5;
    int turn = 0; // the port's own, in degrees, on top of the module's

    QStringList ids() const;
    bool shares(const SavedPort &other) const;
    // no two ids of one kind: the two could be one socket
    bool fits(const SavedPort &other) const;
    // take over the ids `other` has and this one lacks
    void fill(const SavedPort &other);
};

struct Layout {
    bool found = false;
    QString file;
    QString error; // the machine's own file is there and can't be used
    QList<SavedPort> ports;
    // the whole machine was gone round: a "possible" port nobody used is none
    bool complete = false;
    // ids of what was still plugged in with every socket empty (a hub on
    // the board, a card reader): part of the machine
    QStringList internal;
    QStringList hidden;      // ports the user said are not real
    QStringList controllers; // the USB controllers there were then
};

// every id a port can have, by the name it has in a file
const QList<std::pair<QString, QString SavedPort::*>> &idFields();

const QStringList &portTypes();
// those a desktop has besides
const QStringList &deskTypes();
const QStringList &portSides();
// "" where the word is none of ours
QString knownType(const QString &s);

// the file's name for this machine: "unknown-machine.json" without DMI
QString layoutName(const Machine &m);
// the layout in `dir` that is this machine's
Layout loadLayout(const QString &dir, const Machine &m);
// `shared`: to be handed on: the labels made plain (they are the user's own
// words), and what only this machine's owner did left out
QByteArray layoutJson(const Layout &l, const Machine &m, bool shared);
// written to a temporary file and moved into place; "" or what went wrong
QString saveLayout(const QString &dir, const Layout &l, const Machine &m);

// "USB-C"
QString typeName(const QString &type);
// "Left USB-C", and "Left USB-C 2" where `taken` has that
QString plainLabel(const QString &type, const QString &side, const QStringList &taken = {});

} // namespace portmap
