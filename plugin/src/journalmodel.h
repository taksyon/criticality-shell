// plugin/src/journalmodel.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QAbstractListModel>
#include <QHash>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

#include <deque>

// The sequence of events: the journal's lines as `journalctl -o json` says
// them, one JSON object a line fed in by QML (services/Journal.qml runs
// the command), held in a bounded buffer and shown through a filter.
// The buffer keeps `capacity` lines and drops the oldest; the rows are the
// held lines that pass the unit, priority and text filters. Paused, lines
// still come in but wait aside (as many again at most) so that the rows
// do not move under the reader; following again lets them in.
// Journal text is untrusted: a message is made plain here (terminal
// escapes and control characters out, a length cap) and is never rich
// text in QML.
// The unit list holds only units with a line held (in the buffer or
// waiting), at most UnitCap of them: past that the ones with the most
// lines held, so that a program writing a new identifier on every line
// cannot make the list, or the work done per line, grow without end.
class JournalModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT
    // lines held at most (the oldest go first)
    Q_PROPERTY(int capacity READ capacity WRITE setCapacity NOTIFY capacityChanged)
    // the unit shown ("": every unit)
    Q_PROPERTY(QString unit READ unit WRITE setUnit NOTIFY filterChanged)
    // the least urgent priority shown, 0 (emerg) to 7 (debug)
    Q_PROPERTY(int priority READ priority WRITE setPriority NOTIFY filterChanged)
    // text the message or unit must hold (any case; "": no filter)
    Q_PROPERTY(QString text READ text WRITE setText NOTIFY filterChanged)
    Q_PROPERTY(bool paused READ paused WRITE setPaused NOTIFY pausedChanged)
    // rows shown, lines held, lines waiting while paused
    Q_PROPERTY(int count READ count NOTIFY countChanged)
    Q_PROPERTY(int total READ total NOTIFY countChanged)
    Q_PROPERTY(int held READ held NOTIFY countChanged)
    // lines read since the last clear (taken in, dropped or not)
    Q_PROPERTY(qint64 received READ received NOTIFY countChanged)
    // lines dropped from the front of the buffer since the last clear
    Q_PROPERTY(qint64 dropped READ dropped NOTIFY countChanged)
    // lines that were not a journal entry
    Q_PROPERTY(int unreadable READ unreadable NOTIFY countChanged)
    // the units of the lines held (the unit shown always among them),
    // sorted; at most UnitCap, the ones with the most lines
    Q_PROPERTY(QStringList units READ units NOTIFY unitsChanged)
    // the journal cursor of the last line read: where to go on from
    Q_PROPERTY(QString cursor READ cursor NOTIFY countChanged)

public:
    enum Roles {
        TimeRole = Qt::UserRole + 1,
        DateRole,
        UnitRole,
        PriorityRole,
        MessageRole,
        PidRole,
        HostRole,
        SeqRole,
    };
    Q_ENUM(Roles)

    // the most units listed
    static constexpr int UnitCap = 500;

    explicit JournalModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    int capacity() const { return m_capacity; }
    void setCapacity(int n);
    QString unit() const { return m_unit; }
    void setUnit(const QString &u);
    int priority() const { return m_priority; }
    void setPriority(int p);
    QString text() const { return m_text; }
    void setText(const QString &t);
    bool paused() const { return m_paused; }
    void setPaused(bool p);
    int count() const { return int(m_rows.size()); }
    int total() const { return int(m_all.size()); }
    int held() const { return int(m_held.size()); }
    qint64 received() const { return m_received; }
    qint64 dropped() const { return m_dropped; }
    int unreadable() const { return m_unreadable; }
    QStringList units() const;
    QString cursor() const { return m_cursor; }

    // one line of `journalctl -o json`
    Q_INVOKABLE void feed(const QString &line);
    // forget everything (the window was shut)
    Q_INVOKABLE void clear();
    // Hold what `other` holds instead (its newest `capacity` lines, the ones
    // it has waiting too) and go on from its cursor: a second view of a
    // follow that is already running. The filter and the pause stay this
    // one's own.
    Q_INVOKABLE void takeFrom(const JournalModel *other);
    // a row's whole entry, for a copy: "time unit[pid]: message"
    Q_INVOKABLE QString lineAt(int row) const;
    // a message made plain (public for the checks)
    Q_INVOKABLE static QString plain(const QString &s);

Q_SIGNALS:
    void capacityChanged();
    void filterChanged();
    void pausedChanged();
    void countChanged();
    void unitsChanged();

private:
    struct Entry {
        quint64 seq = 0;
        qint64 usec = 0;
        int priority = 6;
        QString unit;
        QString message;
        QString pid;
        QString host;
    };
    bool passes(const Entry &e) const;
    void take(Entry &&e);
    void trim();
    void rebuild();
    // a line of this unit held, or let go
    void count(const QString &unit, int by);
    void dropFront();
    void dropHeld();
    const Entry &bySeq(quint64 seq) const { return m_all[seq - m_all.front().seq]; }

    int m_capacity = 5000;
    QString m_unit;
    int m_priority = 7;
    QString m_text;
    bool m_paused = false;
    std::deque<Entry> m_all;
    std::deque<Entry> m_held;
    // the seq of each row shown
    std::deque<quint64> m_rows;
    quint64 m_next = 0;
    // (64 bits: a follow left open for weeks passes 2^31 lines)
    qint64 m_received = 0;
    qint64 m_dropped = 0;
    int m_unreadable = 0;
    // lines held (buffer and waiting) of each unit; a unit at none is gone
    QHash<QString, int> m_unitLines;
    // the list, made again when asked for after a change
    mutable QStringList m_unitList;
    mutable bool m_unitsStale = false;
    // unitsChanged once for a batch of lines, not once a line
    QTimer m_unitsSoon;
    QString m_cursor;
};
