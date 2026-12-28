// plugin/src/portleaders.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "portleaders.h"

#include <QStringList>

#include <algorithm>
#include <cmath>
#include <numeric>

namespace portmap {

namespace {

// Each of `want` (in rising order) as near to it as can be, `apart[k]` at
// least from the one before, all inside lo..hi: runs pushed up against each
// other stand at the mean of where they would like to be.
QList<double> settle(const QList<double> &want, const QList<double> &apart, double lo, double hi)
{
    struct Run {
        double sum;
        int size;
        double at() const { return sum / size; }
    };
    QList<double> off(want.size());
    for (qsizetype k = 1; k < want.size(); ++k)
        off[k] = off.at(k - 1) + apart.at(k);
    QList<Run> runs;
    for (qsizetype k = 0; k < want.size(); ++k) {
        runs << Run{want.at(k) - off.at(k), 1};
        while (runs.size() > 1 && runs.at(runs.size() - 2).at() >= runs.last().at()) {
            const Run last = runs.takeLast();
            runs.last().sum += last.sum;
            runs.last().size += last.size;
        }
    }
    QList<double> out;
    const double top = off.isEmpty() ? hi : hi - off.last();
    for (const Run &r : std::as_const(runs)) {
        const double base = std::clamp(r.at(), lo, std::max(lo, top));
        for (int i = 0; i < r.size; ++i)
            out << base + off.at(out.size());
    }
    return out;
}

} // namespace

double leaderHeight(int ports, int modules, double high, double gap, double heading)
{
    // (a row's odd one goes to the emptier side, so the two differ by one)
    return (ports + 1) / 2 * (high + gap) + modules * heading;
}

QList<Leader> leaders(const QList<QPointF> &ports, const QStringList &modules, const LeaderRoom &room)
{
    const qsizetype n = ports.size();
    QList<Leader> out(n);
    QList<qsizetype> order(n);
    std::iota(order.begin(), order.end(), 0);
    std::stable_sort(order.begin(), order.end(), [&](qsizetype a, qsizetype b) { return ports.at(a).y() < ports.at(b).y(); });

    // ---- the rows, and which way each port's line goes ----
    struct Line {
        qsizetype port;
        double lane; // the height it crosses the face at
        double aside; // and how far from the port it is at that height
    };
    struct Row {
        QList<qsizetype> ports;
        double top;
        double foot;
    };
    QList<Row> rows;
    for (const qsizetype i : std::as_const(order)) {
        const double y = ports.at(i).y();
        if (rows.isEmpty() || y - rows.last().top > room.row)
            rows << Row{{}, y, y};
        rows.last().ports << i;
        rows.last().foot = y;
    }
    // Of a row, the port nearest to the edge has its line straight out; those
    // farther in pass over and under it by turns, and never nearer to the
    // next row than half way: whatever the ports, the lines leave the face in
    // one order and none is on both sides of another.
    QList<Line> column[2];
    for (qsizetype r = 0; r < rows.size(); ++r) {
        QList<qsizetype> row = rows.at(r).ports;
        std::stable_sort(row.begin(), row.end(), [&](qsizetype a, qsizetype b) { return ports.at(a).x() < ports.at(b).x(); });
        qsizetype toLeft = row.size() / 2;
        if (row.size() % 2 == 1) {
            const double x = ports.at(row.at(toLeft)).x();
            const bool left = column[0].size() != column[1].size() ? column[0].size() < column[1].size() : x - room.left <= room.right - x;
            toLeft += left ? 1 : 0;
        }
        const double over = r == 0 ? 1e9 : (rows.at(r).top - rows.at(r - 1).foot) / 2;
        const double under = r + 1 == rows.size() ? 1e9 : (rows.at(r + 1).top - rows.at(r).foot) / 2;
        for (const int side : {0, 1}) {
            // the nearest to the edge first
            QList<qsizetype> here = side == 0 ? row.mid(0, toLeft) : row.mid(toLeft);
            if (side == 1)
                std::reverse(here.begin(), here.end());
            const double up = std::min(room.lane, over / double(here.size() / 2 + 1));
            const double down = std::min(room.lane, under / double((here.size() - 1) / 2 + 1));
            QList<Line> lanes;
            for (qsizetype k = 0; k < here.size(); ++k) {
                const QPointF p = ports.at(here.at(k));
                const qsizetype turn = (k + 1) / 2;
                // (back at its lane before the next port's line begins)
                const double way = k == 0 ? 0 : std::min(room.lane, std::abs(ports.at(here.at(k - 1)).x() - p.x()) * 0.8);
                if (k % 2 == 1)
                    lanes.prepend({here.at(k), rows.at(r).top - double(turn) * up, way});
                else
                    lanes.append({here.at(k), k == 0 ? p.y() : rows.at(r).foot + double(turn) * down, way});
            }
            column[side] << lanes;
        }
    }

    for (const int side : {0, 1}) {
        QList<qsizetype> here;
        QList<double> lane;
        for (const Line &l : std::as_const(column[side])) {
            here << l.port;
            lane << l.lane;
        }
        if (here.isEmpty())
            continue;

        int headings = 0;
        for (qsizetype k = 0; k < here.size(); ++k) {
            const bool heads = room.heading > 0 && (k == 0 || modules.value(here.at(k)) != modules.value(here.at(k - 1)));
            out[here.at(k)].heads = heads;
            headings += heads;
        }
        const double high = std::clamp((room.height - headings * room.heading) / double(here.size()) - room.gap, 1.0, room.labelHigh);
        QList<double> apart;
        for (const qsizetype i : here)
            apart << high + room.gap + (out.at(i).heads ? room.heading : 0);
        const double from = high / 2 + (out.at(here.first()).heads ? room.heading : 0);
        const QList<double> at = settle(lane, apart, from, std::max(from, room.height - high / 2));

        const double edge = side == 0 ? room.left : room.right;
        const double label = side == 0 ? room.labelWide : room.width - room.labelWide;
        const double way = side == 0 ? -1 : 1;
        const double stub = std::max(0.0, std::abs(edge - label)) * 0.25;
        for (qsizetype k = 0; k < here.size(); ++k) {
            const QPointF p = ports.at(here.at(k));
            Leader &l = out[here.at(k)];
            l.onLeft = side == 0;
            l.y = at.at(k);
            l.high = high;
            l.line = {p, {p.x() + way * column[side].at(k).aside, lane.at(k)}, {edge + way * stub, lane.at(k)}, {label - way * stub, l.y}, {label, l.y}};
        }
    }
    return out;
}

} // namespace portmap
