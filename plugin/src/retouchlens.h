// plugin/src/retouchlens.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include "lazypainted.h"
#include "retouch.h"

#include <QColor>
#include <QPointer>

// The darkroom's colour picker, looked at closer: a round patch of the
// retouching desk's picture, marks and all, with the pixel under the
// pointer in its middle and each pixel a square `cell` across. It shows the
// picture's own pixels, not the desk's drawing of them, so a shot shown
// fitted is still seen (and picked from) one pixel at a time. Past the
// picture's edge it is dark.
class RetouchLens : public LazyPaintedItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(Retouch *desk READ desk WRITE setDesk NOTIFY deskChanged)
    Q_PROPERTY(qreal cell READ cell WRITE setCell NOTIFY cellChanged)
    // the pixel in the middle: what a click would pick. Past the picture's
    // edge, the last one there was
    Q_PROPERTY(QColor colour READ colour NOTIFY colourChanged)

public:
    explicit RetouchLens(QQuickItem *parent = nullptr);

    Retouch *desk() const { return m_desk; }
    void setDesk(Retouch *desk);
    qreal cell() const { return m_cell; }
    void setCell(qreal cell);
    QColor colour() const { return m_colour; }

    void paint(QPainter *painter) override;

Q_SIGNALS:
    void deskChanged();
    void cellChanged();
    void colourChanged();

private:
    void look();

    QPointer<Retouch> m_desk;
    qreal m_cell = 8;
    QColor m_colour = Qt::black;
};
