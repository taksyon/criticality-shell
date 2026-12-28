// plugin/src/portcalibration.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include "laptopports.h"
#include "portlayout.h"

#include <QObject>
#include <QSet>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

// Going round the machine to find where its sockets are: something is
// plugged into each in turn, the kernel says which port that was, and the
// user where it is (modules/hardware/PortWizard.qml asks). It holds the
// steps and what has been placed; the saved layout is written by save()
// alone, whole, so that left at any step it is as it was.
//
// The steps: "idle"; "start" (everything out); "plug" (waiting for
// something to come); "settle" (it came: a moment for its other half);
// "several" (more than one thing came: out again); "known" (a port that is
// placed already); "place" (where is it?); "unplug" (waiting for it to go);
// "review".
class PortCalibration : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(LaptopPorts *ports READ ports WRITE setPorts NOTIFY portsChanged)
    Q_PROPERTY(QString step READ step NOTIFY changed)
    // one port alone, placed anew without plugging anything in
    Q_PROPERTY(bool single READ single NOTIFY changed)
    // at "start": what is still plugged in, by name
    Q_PROPERTY(QStringList stillPlugged READ stillPlugged NOTIFY changed)
    // at "place", "known" and "unplug": { name, speed, type, label, side,
    // position, source, manual, halfUnknown, added, hint }; side "" where
    // nothing suggests one
    Q_PROPERTY(QVariantMap found READ found NOTIFY changed)
    // the ports placed, as LaptopPorts' rows are, each with `fresh` (done
    // in this round)
    Q_PROPERTY(QVariantList placed READ placed NOTIFY changed)
    Q_PROPERTY(int done READ done NOTIFY changed)
    // how many the shipped layout has (0: nothing says)
    Q_PROPERTY(int expected READ expected NOTIFY changed)
    // at "plug": nothing has come for a while
    Q_PROPERTY(bool stuck READ stuck NOTIFY changed)
    // at "place": the port already at that spot which this could be the
    // other half of (its place in `placed`), or -1
    Q_PROPERTY(int mergeWith READ mergeWith NOTIFY changed)
    // the types of port the machine seems to have, for what to try
    Q_PROPERTY(QStringList kinds READ kinds NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    // only worth changing for tests
    Q_PROPERTY(int settleMs MEMBER m_settleMs)
    Q_PROPERTY(int stuckMs MEMBER m_stuckMs)

public:
    explicit PortCalibration(QObject *parent = nullptr);

    LaptopPorts *ports() const { return m_ports; }
    void setPorts(LaptopPorts *p);
    QString step() const { return m_step; }
    bool single() const { return m_single; }
    QStringList stillPlugged() const;
    QVariantMap found() const;
    QVariantList placed() const;
    int done() const;
    int expected() const;
    bool stuck() const { return m_stuck; }
    int mergeWith() const { return m_mergeWith; }
    QStringList kinds() const;
    QString error() const { return m_error; }

    Q_INVOKABLE void begin();
    // place one of LaptopPorts' rows alone
    Q_INVOKABLE void only(const QString &id);
    // from "start": everything is out (what is left is the machine's own)
    Q_INVOKABLE void next();
    // from "plug": a port to be placed with nothing plugged into it
    Q_INVOKABLE void manual();
    // from "place"
    Q_INVOKABLE void place(const QString &type, const QString &label, const QString &side, double position);
    Q_INVOKABLE void merge();
    Q_INVOKABLE void separate();
    // from "place" or "known": leave this one as it is
    Q_INVOKABLE void skip();
    // from "known": place it anew
    Q_INVOKABLE void replace();
    Q_INVOKABLE void finish();
    // from "review"
    Q_INVOKABLE void more();
    Q_INVOKABLE void redo(int index);
    Q_INVOKABLE void remove(int index);
    Q_INVOKABLE bool save();
    Q_INVOKABLE void cancel();
    Q_INVOKABLE QString suggestLabel(const QString &type, const QString &side) const;

Q_SIGNALS:
    void portsChanged();
    void changed();
    // something was found, a port was placed, the layout was written: for
    // what answers with a sound
    void detected();
    void placedOne();
    void saved();

private:
    struct Draft {
        portmap::SavedPort port;
        bool fresh = false;
    };
    struct New {
        portmap::SavedPort ids;
        bool any = false;
        bool several = false;
    };
    void go(const QString &step);
    void heard();
    void settled();
    QSet<QString> occupied(const QStringList &internal) const;
    New whatCame() const;
    void look(const New &n);
    void store(portmap::SavedPort p);
    void after();
    int holder(const portmap::SavedPort &p) const;
    void reset();

    LaptopPorts *m_ports = nullptr;
    QString m_step = QStringLiteral("idle");
    bool m_single = false;
    bool m_stuck = false;
    bool m_manual = false;
    bool m_added = false;
    bool m_fromReview = false;
    int m_known = -1;
    int m_replace = -1;
    int m_mergeWith = -1;
    QString m_error;
    QList<Draft> m_draft;
    portmap::SavedPort m_found;   // its ids, and where it is suggested to be
    QString m_source;             // of the suggestion ("": there is none)
    QString m_name;
    QString m_speed;
    portmap::SavedPort m_pending; // placed, waiting for merge() or separate()

    // with every socket empty: what was on, the machine's own of it, and
    // the controllers there were
    QSet<QString> m_base;
    QStringList m_internal;
    QStringList m_controllers;

    int m_settleMs = 2000;
    int m_stuckMs = 15000;
    QTimer m_settle;
    QTimer m_stuckAfter;
};
