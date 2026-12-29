// plugin/src/deskcalibration.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include "laptopports.h"
#include "portdesk.h"

#include <QElapsedTimer>
#include <QObject>
#include <QSet>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

#include <algorithm>

// Finding where a desktop's sockets are (modules/hardware/PortDeskWizard.qml
// asks). A laptop's way (PortCalibration) starts with everything unplugged;
// here that would take the keyboard, the mouse and the screen away, so it
// starts from what is plugged in, and nothing that is needed is ever asked
// to be pulled out.
//
// The steps, each of which can be gone back to: "shape" (the parts of the
// case and where they are); "draw" (the ports on each part); "occupied"
// (which port is each thing that is plugged in now in?); "empty" (something
// is plugged into each other port in turn, by its number, with nobody at
// the screen); "review". Before them "resume" where there is a draft, and
// "idle". What is plugged in is asked for before the empty ports are done,
// so that the numbers are of ports that are empty.
//
// The layout is written by save() alone. What there is of it before that is
// kept as a draft beside the layouts (desktop/drafts), a moment after each
// change, and is offered the next time.
class DeskCalibration : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(LaptopPorts *ports READ ports WRITE setPorts NOTIFY portsChanged)
    Q_PROPERTY(QString step READ step NOTIFY changed)
    Q_PROPERTY(QString view READ view NOTIFY changed)
    // the parts, as LaptopPorts.modules, each with `knows`: what the kernel
    // has on it that is not drawn, { type: how many }, and `front`: how many
    // sound jacks are at the front of a case that has no panel drawn there
    Q_PROPERTY(QVariantList modules READ modules NOTIFY changed)
    // devices taken for part of the motherboard that could be cards:
    // { slot, name }
    Q_PROPERTY(QVariantList onBoard READ onBoard NOTIFY changed)
    // the ports drawn, as LaptopPorts' rows, each with `key`, `linked`,
    // `number` (its turn among the empty ones, 0 for none) and `heard` (what
    // was found in it)
    Q_PROPERTY(QVariantList placed READ placed NOTIFY changed)

    // at "occupied": what is plugged in, { key, name, port (its label, or
    // ""), hub, screen (the connector it is on, for a screen), later,
    // traces, why, warn, among }, and the one asked about. `traces`: it may
    // be pulled out to see which port it was in; `why` it may not; `among`:
    // no port is told for it, and one of the empty ones may be its own. (At
    // "empty" and "review" too.)
    Q_PROPERTY(QVariantList things READ things NOTIFY changed)
    Q_PROPERTY(QString asking READ asking NOTIFY changed)
    // of the one that is being unplugged to find it: "", "looking" (whether
    // it still may), "out" (wanted out), "gone" (it went), "back"
    Q_PROPERTY(QString tracing READ tracing NOTIFY changed)
    // what was said to be inside the machine and is on now: { id, name }
    Q_PROPERTY(QVariantList inside READ inside NOTIFY changed)

    // at "empty": "" (not listening), "waiting", "settling", "several"
    Q_PROPERTY(QString listening READ listening NOTIFY changed)
    // nobody has come back to it for a long time: it listens on, but the
    // reminders have stopped and the machine may lock itself again
    Q_PROPERTY(bool quiet READ quiet NOTIFY changed)
    // the number whose turn it is (0: none is left)
    Q_PROPERTY(int next READ next NOTIFY changed)
    // the last that was heard: { what, name, number, label }; what: "linked",
    // "already", "nothing", "several", "skipped", "odd", "done"
    Q_PROPERTY(QVariantMap heard READ lastHeard NOTIFY changed)
    // each numbered port and what was found in it: { key, number, label,
    // module, heard, passed }
    Q_PROPERTY(QVariantList sequence READ sequence NOTIFY changed)

    // at "review": the kernel's ports that are on no port drawn and have
    // nothing in them: sockets on the board, for the most part
    Q_PROPERTY(QStringList rest READ rest NOTIFY changed)

    Q_PROPERTY(QString error READ error NOTIFY changed)
    // only worth changing for tests
    Q_PROPERTY(int settleMs MEMBER m_settleMs)
    Q_PROPERTY(int remindMs MEMBER m_remindMs)

public:
    explicit DeskCalibration(QObject *parent = nullptr);
    ~DeskCalibration() override;

    LaptopPorts *ports() const { return m_ports; }
    void setPorts(LaptopPorts *p);
    QString step() const { return m_step; }
    QString view() const { return m_view; }
    QVariantList modules() const;
    QVariantList onBoard() const;
    QVariantList placed() const;
    QVariantList things() const;
    QString asking() const;
    QString tracing() const { return m_tracing; }
    QVariantList inside() const;
    QString listening() const { return m_listening; }
    bool quiet() const;
    int next() const;
    QVariantMap lastHeard() const { return m_said; }
    QVariantList sequence() const;
    QStringList rest() const;
    QString error() const { return m_error; }

    Q_INVOKABLE void begin();
    // from "resume"
    Q_INVOKABLE void resume();
    Q_INVOKABLE void startOver();
    // straight to drawing, for a port of a layout that is there
    Q_INVOKABLE void change();
    Q_INVOKABLE void go(const QString &step);
    Q_INVOKABLE bool save();
    // leave it: the layout is as it was, the draft stays
    Q_INVOKABLE void cancel();

    // ---- the shape ----
    Q_INVOKABLE void setView(const QString &view);
    Q_INVOKABLE void moveModule(const QString &id, double x, double y);
    Q_INVOKABLE void sizeModule(const QString &id, double w, double h);
    Q_INVOKABLE void turnModule(const QString &id);
    Q_INVOKABLE void nameModule(const QString &id, const QString &name);
    Q_INVOKABLE QString addPanel(const QString &face);
    // a panel, a card that is gone
    Q_INVOKABLE void removeModule(const QString &id);
    Q_INVOKABLE void flipSupply();
    Q_INVOKABLE void toBoard(const QString &id);
    Q_INVOKABLE void toCard(const QString &slot);

    // ---- the ports ---- (places on the face, 0 to 1)
    Q_INVOKABLE int addPort(const QString &module, const QString &type, double fx, double fy);
    // the ones the kernel names one by one: network, sound, screens
    Q_INVOKABLE void drawKnown(const QString &module);
    Q_INVOKABLE void movePort(int key, double fx, double fy);
    Q_INVOKABLE void setPort(int key, const QString &type, const QString &label);
    Q_INVOKABLE void turnPort(int key);
    Q_INVOKABLE void removePort(int key);
    Q_INVOKABLE void unlink(int key);

    // ---- what is plugged in ----
    Q_INVOKABLE void ask(const QString &thing);
    Q_INVOKABLE void answer(int port);
    Q_INVOKABLE void isInside();
    Q_INVOKABLE void notInside(const QString &id);
    Q_INVOKABLE void later();
    Q_INVOKABLE void trace();

    // ---- the empty ones ----
    Q_INVOKABLE void listen();
    Q_INVOKABLE void stop();
    Q_INVOKABLE void skip();
    // a port left out of the numbers, or taken in again
    Q_INVOKABLE void leaveOut(int key);
    // what was found in one port was in another: what is in the way moves on
    Q_INVOKABLE void moveHeard(int from, int to);

    // `rest` is inside the machine: off the map with it
    Q_INVOKABLE void hideRest();

Q_SIGNALS:
    void portsChanged();
    void changed();
    // for what answers with a sound: `heard.what`, "remind", "traced", and
    // "stays" (it was to be pulled out, and must not be any more)
    void said(const QString &what);
    void saved();

private:
    struct Drawn {
        portmap::SavedPort port;
        int key = 0;
        bool passed = false; // left out, or skipped
        QString heard;
    };
    struct Thing {
        QString key;
        portmap::SavedPort ids;
        QString name;
        bool hub = false;
        bool screen = false;
        QString connector; // of a screen: "DP-2"
        QString link;      // the network interface, of a cable of it
        QString typec;     // the USB-C connector it is in, also one that was
                           // said to be inside the machine (not in `ids` then)
        QStringList devs;

        // the USB device by that name is this, or is on it
        bool holds(const QString &dev) const
        {
            return std::any_of(devs.begin(), devs.end(), [&](const QString &d) { return dev == d || dev.startsWith(d + QLatin1Char('.')); });
        }
    };

    QString draftDir() const;
    void take(const portmap::Desk &d);
    portmap::Desk together() const;
    void touched(); // something of the draft changed
    void keepDraft();
    void dropDraft();
    void reset();
    void heardScan();

    Drawn *drawn(int key);
    const Drawn *drawn(int key) const;
    const Drawn *holder(const portmap::SavedPort &ids) const;
    QStringList labels(int but = 0) const;
    // whether a port is told to be where the front of the case is
    QString partOf(const portmap::Row &r) const;
    QList<portmap::Row> undrawn() const;
    QSet<QString> on() const;
    // of that, what a hand behind the machine could have put in
    QSet<QString> onByHand() const;
    QList<Thing> allThings() const;
    Thing asked() const;
    // Why a thing must not be pulled out ("": it may). It may only where all
    // of it is known, and known to do no harm by going: what it is needed for
    // comes first, then what can't be told of it. A wrong "it stays" costs a
    // look at a cable, a wrong "it may go" somebody's work.
    QString mustStay(const Thing &t) const;
    QString needed(const Thing &t) const;
    QString unsure(const Thing &t) const;
    // whether every screen that is on is known to be on a cable that isn't
    // USB-C (none at all to be seen is not that)
    bool screensTold() const;
    // the one being unplugged, as it is now
    Thing traced() const;
    bool takes(const Drawn &d, const portmap::SavedPort &ids) const;
    void link(Drawn &d, portmap::SavedPort ids);
    void deduce();

    bool numberable(const Drawn &d) const;
    QList<int> numbers() const;
    int nextKey() const;
    void hearkens();
    void settled();
    void say(const QString &what, const QString &name = {}, int key = 0);

    LaptopPorts *m_ports = nullptr;
    QString m_step = QStringLiteral("idle");
    QString m_view;
    QString m_error;
    portmap::Desk m_desk; // its modules' ports are in m_drawn
    QList<Drawn> m_drawn;
    int m_lastKey = 0;
    bool m_dirty = false;
    QTimer m_keep;

    QSet<QString> m_later;
    QString m_asked;
    QString m_tracing;
    portmap::SavedPort m_traced;
    QTimer m_watch;      // reads the machine again while it is wanted out
    qint64 m_doubt = -1; // since when it can't be told of it that it may go

    QString m_listening;
    QList<int> m_order; // the numbered ports, as they were at listen()
    int m_at = 0;       // whose turn it is, in m_order
    QVariantMap m_said;
    QSet<QString> m_base; // what is on and accounted for
    // what was on at listen() and is no plug when it comes anew: what is
    // inside the machine, and what is needed and has no port told
    QSet<QString> m_inside;
    int m_last = 0;       // the port linked last, and its ids
    QSet<QString> m_lastIds;
    bool m_lastOut = false;
    bool m_again = false; // settling on the same port put in once more
    QList<qint64> m_replugs;
    int m_reminders = 0;
    QElapsedTimer m_clock;
    int m_settleMs = 2000;
    int m_remindMs = 20000;
    QTimer m_settle;
    QTimer m_remind;
};
