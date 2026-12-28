// plugin/src/portleaders.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QList>
#include <QPointF>
#include <QString>

// Lines from ports anywhere on a face to labels in a column at either side
// of it (a desktop's port map). Ports in one row share it out, the left half
// to the left; every line leaves the face at a height of its own, and the
// labels are in the order of those, so no two lines cross and no two labels
// touch. Labels of one module stand together under its name.
namespace portmap {

struct LeaderRoom {
    // the drawn face, and the whole that the labels are in
    double left = 0;
    double right = 0;
    double width = 0;
    double height = 0;
    double labelWide = 0;
    double labelHigh = 0; // at most: lower ones where there are too many
    double gap = 0;
    double heading = 0; // a module's name over its labels (0: none)
    double row = 0;     // ports this near in height are one row
    double lane = 0;    // what lines keep from each other over the face
};

struct Leader {
    bool onLeft = true;
    double y = 0; // of the label's middle
    double high = 0;
    bool heads = false; // the first of its module's in the column
    QList<QPointF> line; // from the port to the label
};

// `modules`: which each port is on, for the headings
QList<Leader> leaders(const QList<QPointF> &ports, const QStringList &modules, const LeaderRoom &room);
// the height the labels of so many ports want at `high` each
double leaderHeight(int ports, int modules, double high, double gap, double heading);

} // namespace portmap
