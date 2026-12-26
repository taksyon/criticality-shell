// plugin/src/sysreader.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QByteArray>
#include <QHash>
#include <QList>
#include <QSet>
#include <QString>
#include <QStringList>
#include <QVariantList>

#include <array>

// What the machine says of its own work, read from /proc and /sys for the
// parameter display (SystemMonitor): one Reader keeps the counters of the
// read before, so that the next can say a rate. Plain C++ with no signals,
// used by one job at a time on a worker thread.
//
// It is told a root directory, so that a check can hand it a /proc and a
// /sys of its own; with one, the clock is that tree's /proc/uptime, and a
// check says how long passed between two reads. What a machine does not
// have is a group with a `note` and no rows, never a row that says zero;
// a counter seen for the first time, or one that went back to nothing, has
// no rate until the read after.
namespace sysread {

// one line: a label and its value, or the cells of a table's row
struct Row {
    QString key{};
    QString label{};
    QString text{};
    int level = 0;    // 1 wants a look (amber), 2 is a fault (red)
    double fill = -1; // 0..1: a bar behind the row; -1 none
    QStringList cells{};

    bool operator==(const Row &) const = default;
};

struct Trace {
    QString key{}; // the point's, below
    QString name{};

    bool operator==(const Trace &) const = default;
};

// a plate of the display: what it is, its rows, and the traces it charts
struct Group {
    QString key{};
    QString title{};
    QString tag{};
    QString note{};      // a plain word for what is not there
    QString tab{};       // (the overview's) the tab that has the rest
    QString unit{};      // of the traces
    QStringList heads{}; // a table's columns
    QList<Row> rows{};
    QList<Trace> traces{};
    double top = 0;    // the chart's ceiling; 0 as high as it needs
    bool heat = false; // a band a trace, shaded, not a line

    void add(const QString &rowKey, const QString &label, const QString &text, int level = 0)
    {
        rows.append(Row{rowKey, label, text, level, -1, {}});
    }
};

struct Point {
    QString key;
    double value;
};

struct Report {
    double at = 0;                        // s, the reader's clock
    double cost = 0;                      // ms it took
    QHash<QString, QList<Group>> groups;  // by tab: only the one on show
    QList<Point> points;                  // for the histories
    QHash<QString, QString> drives;       // the disks tab's: which drive each device is
};

// What UDisks keeps of the drives' own records. Asked for by itself, as it
// can take seconds, and of no Reader: it may run beside one.
struct Smart {
    QHash<QString, QString> asked;   // the drives it was asked of, as Report's
    QHash<QString, QList<Row>> rows; // by device; none for one that gives none
    QString note;                    // why there is nothing at all
};
Smart askSmart(const QHash<QString, QString> &drives);

// a value in its unit: "%", "B", "B/s", "MHz", "°C", "W", "V", "A", "RPM",
// "ms", "/s", "J"
QString say(double value, const QString &unit);
QString sayTime(double seconds);
// "never", "once", "12 times"
QString sayTimes(double count);

class Reader
{
public:
    explicit Reader(const QString &root = {});

    static const QStringList &sections();

    // read these sections; `tab` is the one on show, read in full (the
    // others give only their points and their plate on the overview).
    // `helpers`: what Telemetry's programs say of each GPU.
    Report read(const QString &tab, const QStringList &due, const QVariantList &helpers);

private:
    struct Count {
        quint64 value = 0;
        double at = 0;
        QString section;
        quint64 round = 0;
    };
    struct Chip {
        QString dir;
        QString name;
        QString key;    // its name and its device's: stays when hwmonN moves
        QString device; // canonical, "" for none
        bool asleep = false;
        bool rests = false; // on a card left alone between two reads
    };
    struct Sensor {
        QString key;
        QString label;
        QString unit;
        double value = 0;
        double max = 0; // 0 for none given
        double crit = 0;
        bool alarm = false;
    };

    // ---- sysreader.cpp: files, counters and the overview
    QString path(const QString &p) const { return m_root + p; }
    static QByteArray slurp(const QString &path);
    static double number(const QString &path, bool *ok = nullptr);
    static QString word(const QString &path);
    static QStringList dirs(const QString &path, const QString &filter = {});
    static QHash<QByteArray, quint64> table(const QByteArray &text);
    static QHash<QString, QString> uevent(const QString &path);
    static QList<int> cpuList(const QString &list);
    double clock() const;
    // how far a counter came since the last read, and in what time; false
    // when that can't be said (first seen, or started again). `range`:
    // where this one comes round, and is followed; 0 for one of 64 bits,
    // which never does.
    static constexpr double Bits32 = 4294967296.0;
    bool delta(const QString &key, quint64 value, double &moved, double &seconds, double range = 0);
    // its rate, in words, and as a point of the same key
    QString rate(const QString &key, quint64 value, const QString &unit, double scale = 1);
    void point(const QString &key, double value) { m_report->points.append({key, value}); }
    void put(const Group &g);
    void head(const Group &g) { m_heads[m_section] = g; }
    Group pressure(const QString &what);

    // ---- sysreadcpu.cpp
    void cpu();
    void cpuDetail(const QList<int> &cores, const QHash<int, double> &load);
    void memory();

    // ---- sysreadio.cpp
    void gpu();
    void disks();
    void network();

    // ---- sysreadpower.cpp
    void power();
    void sensors();
    const QList<Chip> &chips();
    QList<Sensor> sense(const Chip &chip);
    static bool asleep(const QString &device);
    // a card that may sleep by itself is read only every RestSeconds, or
    // reading it would keep it up
    bool rests(const QString &device);
    bool due(const QString &device);

    QString m_root;
    double m_now = 0;
    QString m_tab;
    QString m_section;
    bool m_full = false;
    Report *m_report = nullptr;
    quint64 m_round = 0;

    QHash<QString, Count> m_counts;
    QSet<QString> m_keep; // prefixes of counters not read this round on purpose
    QHash<QString, Group> m_heads;
    QHash<int, std::array<quint64, 10>> m_ticks;

    QList<Chip> m_chips;
    double m_chipsAt = -1;
    QHash<QString, double> m_touched;        // a resting card, when read
    QHash<QString, QVariantMap> m_told; // m_helpers as each card's last read had it
    QHash<QString, QPair<QList<Group>, QString>> m_cards; // what it said then
    QHash<QString, QList<Sensor>> m_chipKept;
    QHash<QString, QPair<double, double>> m_seen; // a sensor's lowest and highest
    QHash<QString, QVariantMap> m_helpers;
};

} // namespace sysread
