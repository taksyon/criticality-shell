// plugin/src/systemmonitor.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include "sysreader.h"

#include <QAbstractListModel>
#include <QObject>
#include <QPointF>
#include <QTimer>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

#include <memory>

// A plate's rows, changed in place: a read that finds the same rows only
// says which of them read differently, so nothing is made again.
class SystemRows : public QAbstractListModel
{
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(int count READ rowCount NOTIFY countChanged)

public:
    enum Role { Key = Qt::UserRole + 1, Label, Value, Level, Fill, Cells };

    using QAbstractListModel::QAbstractListModel;

    int rowCount(const QModelIndex &parent = {}) const override { return parent.isValid() ? 0 : int(m_rows.size()); }
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    void update(const QList<sysread::Row> &rows);
    const QList<sysread::Row> &rows() const { return m_rows; }

Q_SIGNALS:
    void countChanged();

private:
    QList<sysread::Row> m_rows;
};

// One plate of the parameter display: its name, its table and what it
// charts. It lives as long as the machine has what it is of.
class SystemPlate : public QObject
{
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(QString key READ key CONSTANT)
    Q_PROPERTY(QString title READ title NOTIFY changed)
    Q_PROPERTY(QString tag READ tag NOTIFY changed)
    Q_PROPERTY(QString note READ note NOTIFY changed)
    Q_PROPERTY(QString tab READ tab NOTIFY changed)
    Q_PROPERTY(QString unit READ unit NOTIFY changed)
    Q_PROPERTY(QStringList heads READ heads NOTIFY changed)
    // a table's columns against each other: the longest text each has held
    // (they only grow, or they would shift at every read)
    Q_PROPERTY(QList<int> shares READ shares NOTIFY changed)
    Q_PROPERTY(QStringList traceKeys READ traceKeys NOTIFY changed)
    Q_PROPERTY(QStringList traceNames READ traceNames NOTIFY changed)
    Q_PROPERTY(double top READ top NOTIFY changed)
    Q_PROPERTY(bool heat READ heat NOTIFY changed)
    Q_PROPERTY(SystemRows *rows READ rows CONSTANT)

public:
    explicit SystemPlate(const QString &key, QObject *parent = nullptr);

    QString key() const { return m_key; }
    QString title() const { return m_group.title; }
    QString tag() const { return m_group.tag; }
    QString note() const { return m_group.note; }
    QString tab() const { return m_group.tab; }
    QString unit() const { return m_group.unit; }
    QStringList heads() const { return m_group.heads; }
    QList<int> shares() const { return m_shares; }
    QStringList traceKeys() const;
    QStringList traceNames() const;
    double top() const { return m_group.top; }
    bool heat() const { return m_group.heat; }
    SystemRows *rows() { return &m_rows; }

    void update(const sysread::Group &group);

Q_SIGNALS:
    void changed();

private:
    QString m_key;
    sysread::Group m_group; // (its rows are in m_rows)
    QList<int> m_shares;
    SystemRows m_rows;
};

// The machine's own measurements for the parameter display
// (services/Sysmon.qml): /proc and /sys read by a
// sysread::Reader on a worker thread, a job at a time, while `running`.
//
//   tab      what is on show: "overview", "cpu", "memory", "gpu", "disks",
//            "network", "power" or "sensors". It is read every `interval`
//            ms, and in full; the others every ten seconds, for their
//            histories alone. The overview reads them all as often, power
//            and the sensors every three seconds at most (a battery's and a
//            fan's readings go through the machine's slow controller).
//   paused   nothing is read and the charts stand still (but the tab on show
//            is until it was read twice, for its rates)
//   plates   the tab's SystemPlates; the list changes only when a plate
//            comes or goes
//   history  the points of a trace, kept for `span` seconds, NaN where the
//            reading stopped for a while
//   reads    how many reads have come back, `cost` how long the last took
//            on its thread, in ms
//   helpers  what Telemetry's programs say of each GPU (its `gpus`)
//   tree     a directory holding a /proc and a /sys to read in place of the
//            machine's (sysreader.h)
//   clear()  lets go of all of it: the window is shut
class SystemMonitor : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool running READ running WRITE setRunning NOTIFY runningChanged)
    Q_PROPERTY(bool paused READ paused WRITE setPaused NOTIFY runningChanged)
    Q_PROPERTY(bool ticking READ ticking NOTIFY runningChanged)
    Q_PROPERTY(int interval READ interval WRITE setInterval NOTIFY intervalChanged)
    Q_PROPERTY(int span READ span WRITE setSpan NOTIFY spanChanged)
    Q_PROPERTY(QString tab READ tab WRITE setTab NOTIFY tabChanged)
    Q_PROPERTY(QString tree READ tree WRITE setTree NOTIFY treeChanged)
    Q_PROPERTY(QVariantList helpers READ helpers WRITE setHelpers NOTIFY helpersChanged)
    Q_PROPERTY(QList<QObject *> plates READ plates NOTIFY platesChanged)
    Q_PROPERTY(int reads READ reads NOTIFY sampled)
    Q_PROPERTY(double cost READ cost NOTIFY sampled)

public:
    explicit SystemMonitor(QObject *parent = nullptr);

    bool running() const { return m_running; }
    void setRunning(bool running);
    bool paused() const { return m_paused; }
    void setPaused(bool paused);
    bool ticking() const { return m_timer.isActive(); }
    int interval() const { return m_timer.interval(); }
    void setInterval(int ms);
    int span() const { return m_span; }
    void setSpan(int seconds);
    QString tab() const { return m_tab; }
    void setTab(const QString &tab);
    QString tree() const { return m_tree; }
    void setTree(const QString &tree);
    QVariantList helpers() const { return m_helpers; }
    void setHelpers(const QVariantList &helpers);
    QList<QObject *> plates() const { return m_plates.value(m_tab); }
    int reads() const { return m_reads; }
    double cost() const { return m_cost; }

    // one read of the tab now, whatever the timer says (paused too)
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void clear();
    // the tab as text: a plate's name, then its rows, tabs between cells
    Q_INVOKABLE QString asText() const;
    // for the rig: a trace's values, oldest first, null where it breaks
    Q_INVOKABLE QVariantList values(const QString &key) const;

    // when the last read was, on the reader's clock
    double at() const { return m_at; }
    const QList<QPointF> &history(const QString &key) const;

Q_SIGNALS:
    void runningChanged();
    void intervalChanged();
    void spanChanged();
    void tabChanged();
    void treeChanged();
    void helpersChanged();
    void platesChanged();
    void sampled();

private:
    struct History {
        QList<QPointF> points; // time, value
        int run = 0;           // the unbroken stretch the last one was in
    };

    void apply();
    void tick(bool all);
    void take(const sysread::Report &report);
    void show(const QString &tab, const QList<sysread::Group> &groups);
    void askForSmart();
    QList<sysread::Group> disksWithSmart() const;
    void keep(const sysread::Report &report);

    QTimer m_timer;
    QTimer m_soon; // a second read shortly after a first, for the rates
    // the tab on show wants a read though paused: it had fewer than two
    bool wanting() const { return m_running && m_shown.value(m_tab) < 2; }
    bool m_running = false;
    bool m_paused = false;
    int m_span = 120;
    QString m_tab = QStringLiteral("overview");
    QString m_tree;
    QVariantList m_helpers;

    std::shared_ptr<sysread::Reader> m_reader;
    int m_life = 0; // of the reader: a late answer of an old one is dropped
    bool m_busy = false;
    bool m_again = false; // asked for while one was going
    QHash<QString, qint64> m_readAt;
    QHash<QString, int> m_shown; // how often each tab was read in full

    // The drives' SMART records: asked for beside the reads, never holding
    // one up, one asking at a time, and put with the disks' plates here. A
    // record is the drive's it was asked of, not the device name's.
    bool m_asking = false;
    bool m_everAsked = false;
    double m_askedAt = 0; // on the reader's clock; below 0 soon after a boot
    sysread::Smart m_smart;
    QList<sysread::Group> m_disks;    // the last read of them, without it
    QHash<QString, QString> m_drives; // and which drives they were

    QHash<QString, QList<QObject *>> m_plates;
    QHash<QString, History> m_history;
    int m_run = 0;
    double m_at = 0;
    int m_reads = 0;
    double m_cost = 0;
};
