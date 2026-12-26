// plugin/src/systemmonitor.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "systemmonitor.h"

#include "fileutil.h"

#include <QElapsedTimer>
#include <QPointer>
#include <QThreadPool>

#include <algorithm>
#include <cmath>

using namespace sysread;

// how often a tab that is not on show is read, for its history
static constexpr int RestMs = 10000;
// power and the sensors on the overview, at the most
static constexpr int SlowMs = 3000;
// how often the drives' SMART records are asked for
static constexpr double SmartSeconds = 300;

static qint64 nowMs()
{
    static QElapsedTimer t = [] {
        QElapsedTimer e;
        e.start();
        return e;
    }();
    return t.elapsed();
}

// ---- rows and plates ----------------------------------------------------------

QHash<int, QByteArray> SystemRows::roleNames() const
{
    return {{Key, "key"}, {Label, "label"}, {Value, "value"}, {Level, "level"}, {Fill, "fill"}, {Cells, "cells"}};
}

QVariant SystemRows::data(const QModelIndex &index, int role) const
{
    if (index.row() < 0 || index.row() >= m_rows.size())
        return {};
    const Row &r = m_rows[index.row()];
    switch (role) {
    case Key:
        return r.key;
    case Label:
        return r.label;
    case Value:
        return r.text;
    case Level:
        return r.level;
    case Fill:
        return r.fill;
    case Cells:
        return r.cells;
    default:
        return {};
    }
}

void SystemRows::update(const QList<Row> &rows)
{
    const auto before = m_rows.size();
    const auto has = [](const QList<Row> &in, const QString &key) {
        return std::any_of(in.cbegin(), in.cend(), [&](const Row &r) { return r.key == key; });
    };
    // those gone, then those come, each at its place
    for (qsizetype i = m_rows.size() - 1; i >= 0; --i) {
        if (has(rows, m_rows[i].key))
            continue;
        beginRemoveRows({}, int(i), int(i));
        m_rows.removeAt(i);
        endRemoveRows();
    }
    for (qsizetype i = 0; i < rows.size(); ++i) {
        if (i < m_rows.size() && m_rows[i].key == rows[i].key)
            continue;
        if (has(m_rows, rows[i].key)) {
            // the same rows in another order: all of them anew
            beginResetModel();
            m_rows = rows;
            endResetModel();
            break;
        }
        beginInsertRows({}, int(i), int(i));
        m_rows.insert(i, rows[i]);
        endInsertRows();
    }
    for (qsizetype i = 0; i < rows.size(); ++i) {
        if (m_rows[i] == rows[i])
            continue;
        m_rows[i] = rows[i];
        Q_EMIT dataChanged(index(int(i)), index(int(i)));
    }
    if (m_rows.size() != before)
        Q_EMIT countChanged();
}

SystemPlate::SystemPlate(const QString &key, QObject *parent)
    : QObject(parent)
    , m_key(key)
{
}

QStringList SystemPlate::traceKeys() const
{
    QStringList out;
    for (const Trace &t : m_group.traces)
        out.append(t.key);
    return out;
}

QStringList SystemPlate::traceNames() const
{
    QStringList out;
    for (const Trace &t : m_group.traces)
        out.append(t.name);
    return out;
}

void SystemPlate::update(const Group &group)
{
    m_rows.update(group.rows);
    Group g = group;
    g.rows.clear();
    QList<int> shares = m_shares;
    shares.resize(g.heads.size());
    for (qsizetype i = 0; i < shares.size(); ++i) {
        shares[i] = std::max(shares[i], int(g.heads[i].size()) + 1);
        for (const Row &r : group.rows)
            if (i < r.cells.size())
                shares[i] = std::max(shares[i], std::min(24, int(r.cells[i].size()) + 1));
    }
    const Group &w = m_group;
    if (shares == m_shares && g.title == w.title && g.tag == w.tag && g.note == w.note && g.tab == w.tab && g.unit == w.unit && g.heads == w.heads && g.traces == w.traces && g.top == w.top && g.heat == w.heat)
        return;
    m_group = g;
    m_shares = shares;
    Q_EMIT changed();
}

// ---- the monitor --------------------------------------------------------------

SystemMonitor::SystemMonitor(QObject *parent)
    : QObject(parent)
{
    m_timer.setInterval(1000);
    connect(&m_timer, &QTimer::timeout, this, [this] { tick(false); });
    m_soon.setSingleShot(true);
    connect(&m_soon, &QTimer::timeout, this, [this] {
        if (m_timer.isActive() || wanting())
            refresh();
    });
}

void SystemMonitor::setRunning(bool running)
{
    if (running == m_running)
        return;
    m_running = running;
    apply();
}

void SystemMonitor::setPaused(bool paused)
{
    if (paused == m_paused)
        return;
    m_paused = paused;
    apply();
}

void SystemMonitor::apply()
{
    const bool go = m_running && !m_paused;
    if (go && !m_timer.isActive()) {
        ++m_run; // the traces break here
        m_readAt.clear();
        m_timer.start();
        tick(true);
        m_soon.start(std::min(400, m_timer.interval()));
    } else if (!go) {
        m_timer.stop();
        m_again = false;
        // (paused before the tab had its second read, no timer brings it)
        if (wanting())
            m_soon.start(std::min(400, m_timer.interval()));
        else
            m_soon.stop();
    }
    Q_EMIT runningChanged();
}

void SystemMonitor::setInterval(int ms)
{
    ms = std::clamp(ms, 250, 60000);
    if (ms == m_timer.interval())
        return;
    m_timer.setInterval(ms);
    Q_EMIT intervalChanged();
}

void SystemMonitor::setSpan(int seconds)
{
    seconds = std::clamp(seconds, 10, 3600);
    if (seconds == m_span)
        return;
    m_span = seconds;
    Q_EMIT spanChanged();
}

void SystemMonitor::setTab(const QString &tab)
{
    if (tab == m_tab || (tab != QLatin1String("overview") && !Reader::sections().contains(tab)))
        return;
    m_tab = tab;
    Q_EMIT tabChanged();
    Q_EMIT platesChanged();
    // at once, and once more for the rates; paused, only where there would
    // be nothing on it, or no rates (take() sees to the second)
    if (m_running && (!m_paused || wanting()))
        refresh();
    if (m_timer.isActive())
        m_soon.start(std::min(400, m_timer.interval()));
}

void SystemMonitor::setTree(const QString &tree)
{
    if (tree == m_tree)
        return;
    m_tree = tree;
    clear();
    Q_EMIT treeChanged();
}

void SystemMonitor::setHelpers(const QVariantList &helpers)
{
    m_helpers = helpers;
    Q_EMIT helpersChanged();
}

void SystemMonitor::clear()
{
    m_reader.reset();
    ++m_life;
    m_again = false;
    m_readAt.clear();
    m_shown.clear();
    m_history.clear();
    m_everAsked = false;
    m_smart = {};
    m_disks.clear();
    m_drives.clear();
    m_at = 0;
    const auto old = std::exchange(m_plates, {});
    Q_EMIT platesChanged();
    for (const auto &list : old)
        for (QObject *p : list)
            p->deleteLater();
}

void SystemMonitor::refresh()
{
    if (m_busy) {
        m_again = true;
        return;
    }
    if (m_tab == QLatin1String("overview"))
        m_readAt.clear();
    else
        m_readAt.remove(m_tab);
    tick(false);
}

void SystemMonitor::tick(bool all)
{
    // one at a time: a read held up (a disk that does not answer) holds up
    // the next, and never the shell
    if (m_busy)
        return;
    const qint64 now = nowMs();
    const int every = m_timer.interval();
    const bool over = m_tab == QLatin1String("overview");
    QStringList due;
    for (const QString &s : Reader::sections()) {
        const bool slow = s == QLatin1String("power") || s == QLatin1String("sensors");
        const int period = over ? (slow ? std::max(SlowMs, every) : every) : s == m_tab ? every : std::max(RestMs, every);
        const auto last = m_readAt.constFind(s);
        // (a quarter of a tick early is on time: timers jitter)
        if (all || last == m_readAt.constEnd() || now - *last >= period - every / 4) {
            due.append(s);
            m_readAt.insert(s, now);
        }
    }
    if (due.isEmpty())
        return;
    if (!m_reader)
        m_reader = std::make_shared<Reader>(m_tree);
    m_busy = true;
    const QPointer<SystemMonitor> self(this);
    fileutil::pool()->start([self, reader = m_reader, life = m_life, tab = m_tab, due, helpers = m_helpers] {
        const Report report = reader->read(tab, due, helpers);
        fileutil::post([self, life, report] {
            if (!self)
                return;
            self->m_busy = false;
            if (life == self->m_life)
                self->take(report);
            if (std::exchange(self->m_again, false))
                self->refresh();
        });
    });
}

void SystemMonitor::take(const Report &report)
{
    m_at = report.at;
    m_cost = report.cost;
    ++m_reads;
    keep(report);

    for (auto it = report.groups.cbegin(); it != report.groups.cend(); ++it) {
        ++m_shown[it.key()];
        if (it.key() == QLatin1String("disks")) {
            m_disks = it.value();
            m_drives = report.drives;
            // a drive that went is asked of anew when one is back
            m_smart.asked.removeIf([this](QHash<QString, QString>::iterator d) { return m_drives.value(d.key()) != d.value(); });
            askForSmart();
            show(it.key(), disksWithSmart());
        } else {
            show(it.key(), it.value());
        }
    }
    // (paused, no timer brings the second read)
    if (m_paused && wanting() && m_shown.contains(m_tab))
        m_soon.start(std::min(400, m_timer.interval()));
    Q_EMIT sampled();
}

void SystemMonitor::show(const QString &tab, const QList<Group> &groups)
{
    QList<QObject *> &held = m_plates[tab];
    QHash<QString, SystemPlate *> by;
    for (QObject *o : std::as_const(held)) {
        auto *p = static_cast<SystemPlate *>(o);
        by.insert(p->key(), p);
    }
    QList<QObject *> next;
    for (const Group &g : groups) {
        SystemPlate *p = by.take(g.key);
        if (!p)
            p = new SystemPlate(g.key, this);
        p->update(g);
        next.append(p);
    }
    if (next == held)
        return;
    held = next;
    if (tab == m_tab)
        Q_EMIT platesChanged();
    for (SystemPlate *p : std::as_const(by))
        p->deleteLater();
}

void SystemMonitor::askForSmart()
{
    if (m_asking || m_drives.isEmpty())
        return;
    // now and then, and at once for a drive it was not asked of; and then
    // soon again, as UDisks takes a moment to read a drive that came
    const bool fresh = m_smart.asked.size() != m_drives.size();
    if (m_everAsked && m_at - m_askedAt < SmartSeconds && !fresh)
        return;
    m_asking = true;
    m_askedAt = m_everAsked && fresh ? m_at - SmartSeconds + 10 : m_at;
    m_everAsked = true;
    const QPointer<SystemMonitor> self(this);
    fileutil::pool()->start([self, life = m_life, drives = m_drives] {
        const Smart smart = askSmart(drives);
        fileutil::post([self, life, smart] {
            if (!self)
                return;
            self->m_asking = false;
            if (life == self->m_life) {
                self->m_smart = smart;
                self->m_smart.asked.removeIf([&](QHash<QString, QString>::iterator d) { return self->m_drives.value(d.key()) != d.value(); });
                self->show(QStringLiteral("disks"), self->disksWithSmart());
            }
            // (a drive that came meanwhile, or another tree's)
            self->askForSmart();
        });
    });
}

QList<Group> SystemMonitor::disksWithSmart() const
{
    QList<Group> out = m_disks;
    for (Group &g : out) {
        if (!g.key.endsWith(QLatin1String(".facts")))
            continue;
        const QString dev = g.key.chopped(6);
        const auto rows = m_smart.rows.constFind(dev);
        const bool asked = m_smart.asked.contains(dev);
        if (asked && rows != m_smart.rows.constEnd())
            g.rows.append(*rows);
        else
            g.add(QStringLiteral("smart"), QStringLiteral("SMART"), !asked ? QStringLiteral("…") : m_smart.note.isEmpty() ? QStringLiteral("not given") : m_smart.note);
    }
    return out;
}

void SystemMonitor::keep(const Report &report)
{
    const double oldest = report.at - m_span;
    for (const Point &p : report.points) {
        History &h = m_history[p.key];
        if (!h.points.isEmpty()) {
            const double last = h.points.last().x();
            if (last >= report.at)
                continue;
            // a stretch with nothing read is a gap, not a line across it
            if (h.run != m_run || report.at - last > 2.5 * std::max(RestMs, m_timer.interval()) / 1000)
                h.points.append({report.at, qQNaN()});
        }
        h.run = m_run;
        h.points.append({report.at, p.value});
        // (one point past the edge stays, for the line to come in from)
        qsizetype drop = 0;
        while (drop + 1 < h.points.size() && h.points[drop + 1].x() < oldest)
            ++drop;
        if (drop > 0)
            h.points.remove(0, drop);
    }
    m_history.removeIf([oldest](QHash<QString, History>::iterator it) { return it->points.isEmpty() || it->points.last().x() < oldest; });
}

const QList<QPointF> &SystemMonitor::history(const QString &key) const
{
    static const QList<QPointF> none;
    const auto it = m_history.constFind(key);
    return it == m_history.constEnd() ? none : it->points;
}

QVariantList SystemMonitor::values(const QString &key) const
{
    QVariantList out;
    for (const QPointF &p : history(key))
        out.append(std::isnan(p.y()) ? QVariant::fromValue(nullptr) : QVariant(p.y()));
    return out;
}

QString SystemMonitor::asText() const
{
    QString out;
    for (QObject *o : plates()) {
        auto *p = static_cast<SystemPlate *>(o);
        out += p->title() + (p->tag().isEmpty() ? QString() : QStringLiteral("\t") + p->tag()) + QLatin1Char('\n');
        if (!p->note().isEmpty())
            out += p->note() + QLatin1Char('\n');
        if (!p->heads().isEmpty() && p->rows()->rowCount() > 0)
            out += p->heads().join(QLatin1Char('\t')) + QLatin1Char('\n');
        for (const Row &r : p->rows()->rows())
            out += (r.cells.isEmpty() ? r.label + QLatin1Char('\t') + r.text : r.cells.join(QLatin1Char('\t'))) + QLatin1Char('\n');
        out += QLatin1Char('\n');
    }
    return out;
}
