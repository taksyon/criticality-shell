// plugin/src/textbox.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QColor>
#include <QFont>
#include <QRectF>
#include <QString>

#include <utility>

class QPainter;

// The darkroom's text box: how its text wraps inside it, where its caret
// is, and the box and its letters drawn. The retouching desk (retouch.h)
// keeps the mark; this only works out what is asked of it, always in the
// picture's own pixels, so that a box wraps the same on the screen, at any
// zoom, and in the file.
namespace TextBox {

struct Look {
    QString text;
    QString family;
    qreal height = 16; // the letters'
};

// the space kept between the box's edge and its text
qreal padding(qreal height);
// the narrowest a box can be: a letter and that space
qreal leastWidth(qreal height);
// how tall a box this wide has to be for all of its text
qreal heightFor(const Look &look, qreal width);

// `box` in the colour with the text on it in black or white, whichever
// reads (`fill`), or the text alone in the colour with a dark edge, as the
// text tool writes it. `caret` below 0 for none, else the place in the
// text it stands before. The letters between it and `anchor` (below 0 for
// none) are marked as selected.
void draw(QPainter &p, const Look &look, const QRectF &box, const QColor &colour, bool fill, int caret, int anchor = -1);

// the place in the text nearest a point of the picture
int placeAt(const Look &look, const QRectF &box, const QPointF &at);
// the place a letter back (-1) or on (1) from `caret`
int hop(const Look &look, int caret, int way);
// the word at a place in the text (or the space, or the one other sign):
// where it starts and ends
std::pair<int, int> wordAt(const Look &look, int at);
// the place a line up (-1) or down (1) from `caret`, or the start (-2) or
// the end (2) of its line
int step(const Look &look, const QRectF &box, int caret, int way);

}
