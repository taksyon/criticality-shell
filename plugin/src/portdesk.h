// plugin/src/portdesk.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include "portlayout.h"
#include "portresolve.h"
#include "portscan.h"

#include <QByteArray>
#include <QList>
#include <QRectF>
#include <QSizeF>
#include <QString>
#include <QStringList>

// The port map of a machine that is no laptop. A desktop is put together
// from parts, so its layout is a list of modules, each a rectangle on a face
// of the case with ports of its own: the motherboard's own sockets, a card
// in a slot, a panel of the case, the supply; or, for a small machine, the
// box itself. A module is known by what it is (the board by its DMI name, a
// card by its PCI ids), so its ports hold in any case it is put in.
//
// The user's file is one a machine, in <layouts>/desktop; what the shell or
// somebody else knows of one part is a file a module, in <layouts>/modules
// (assets/ports/README.md has both formats). A laptop's file is another kind
// (portlayout.h) and none of this ever writes to it.
//
// Ids in these files last over a change of cards, which deals the PCI bus
// numbers out anew: a device is named by the bridges it is behind, one on
// the module's own card by its function alone ("card.0"), and a graphics
// connector by its place among its card's own (toFile, fromFile).
namespace portmap {

inline constexpr int DeskSchemaVersion = 2;

// back, front, top, left, right
const QStringList &deskFaces();
// a face of the case in millimetres, for one that looks at it
QSizeF faceSize(const QString &view, const QString &face);

struct Module {
    QString id;   // its name within the layout: "board", "card-1"
    QString kind; // "board", "card", "panel", "supply", or "chassis"
    QString name;
    QString face = QStringLiteral("back");
    QRectF at;    // on its face, 0 to 1 each way, as it lies there
    int turn = 0; // how far it was turned to lie so: 0, 90, 180 or 270
    // what it is known by: a board's vendor and name, a machine's vendor,
    // product and version, a card's PCI ids ("10de:2786 1043:88b4")
    QStringList is;
    QString slot; // a card's place, by the bridges it is behind
    QList<SavedPort> ports;

    // worked out (fit)
    QString source;  // of its ports: "user", "shipped" or "" (none)
    QString state;   // "gone", "swapped" (another card is in its place), "new"
    QString there;   // swapped: which
    QString what;    // what it is, by name, where that is known
    QString address; // the card's slot today: "0000:01:00"

    bool in(const QString &view) const;
    // a card that is not in the machine now
    bool absent() const;
    // a point of the module, turned, on its face
    QPointF onFace(double x, double y) const;
    // and the other way
    QPointF inside(double fx, double fy) const;
};

struct Desk {
    bool found = false;
    QString file;
    QString error;
    QString view; // the one the user picked, "" for none
    bool complete = false;
    QList<Module> modules;
    QStringList hidden;
    QStringList internal; // hubs that are inside the machine
    // cards (Pci::slotPath) the user said are on the motherboard, and
    // devices taken for part of it that are cards
    QStringList onBoard;
    QStringList onCard;
    QString step; // a wizard's unfinished draft: where it was (DeskCalibration)

    bool placed() const;
    Module *module(const QString &id);
    const Module *module(const QString &id) const;
};

// "laptop", "tower" or "compact", by the kind of case the firmware says it
// has, else by a battery or a display of its own
QString guessView(const Machine &m);
// what the maker wrote, "" where it is the words of an empty form
QString realWords(const QString &s);

// the file's name for this machine
QString deskName(const Machine &m);
Desk loadDesk(const QString &dir, const Machine &m);
// from a file of the laptop's kind (an older shell's, or the machine was
// taken for a laptop): what was hidden stays so, and the ports that were
// placed are on a panel a side
Desk fromLaptop(const Layout &old, const QString &view);
// (what is written: ids as a file has them)
QByteArray deskJson(const Desk &d, const Scan &s);
QString saveDesk(const QString &dir, const Desk &d, const Scan &s);
// one module, for others with the same part
QByteArray moduleJson(const Module &m, const Scan &s, const QString &view);
QString moduleFile(const Module &m);
QList<Module> loadModules(const QString &dir);

QString toFile(const QString &id, const Scan &s, const QString &card = {});
QString fromFile(const QString &id, const Scan &s, const QString &card = {});

// the layout as it is on this machine now: its cards found where they are
// today or marked as gone, what it lacks put in at a usual place, ids as the
// scan has them
Desk fit(const Desk &saved, const Scan &s, const QString &view, const QList<Module> &known);
// the case's parts at their usual places, with nothing calibrated
QList<Module> usualModules(const Scan &s, const QString &view, const Desk &d);
// which module a port is on, by its device: "" where none is
QString moduleOf(const SavedPort &p, const Scan &s, const Desk &d, const QString &view);

Resolved resolveDesk(const Scan &s, const Desk &now, const QString &view);

QString deskLabel(const QString &type, const QStringList &taken = {});

} // namespace portmap
