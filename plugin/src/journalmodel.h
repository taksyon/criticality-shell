// plugin/src/journalmodel.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QAbstractListModel>
#include <QHash>
#include <QString>
#include <QStringList>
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
    Q_PROPERTY(int received READ received NOTIFY countChanged)
    // lines dropped from the front of the buffer since the last clear
    Q_PROPERTY(int dropped READ dropped NOTIFY countChanged)
    // lines that were not a journal entry
    Q_PROPERTY(int unreadable READ unreadable NOTIFY countChanged)
    // every unit seen since the last clear, sorted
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
    int received() const { return m_received; }
    int dropped() const { return m_dropped; }
    int unreadable() const { return m_unreadable; }
    QStringList units() const { return m_unitList; }
    QString cursor() const { return m_cursor; }

    // one line of `journalctl -o json`
    Q_INVOKABLE void feed(const QString &line);
    // forget everything (the window was shut)
    Q_INVOKABLE void clear();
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
    int m_received = 0;
    int m_dropped = 0;
    int m_unreadable = 0;
    QHash<QString, int> m_unitSeen;
    QStringList m_unitList;
    QString m_cursor;
};
