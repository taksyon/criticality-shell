// plugin/src/retouchlens.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "retouchlens.h"

#include <QBrush>
#include <QPainter>
#include <QTransform>
#include <QtMath>

#include <algorithm>

RetouchLens::RetouchLens(QQuickItem *parent)
    : LazyPaintedItem(parent)
{
    setAntialiasing(true);
}

void RetouchLens::setDesk(Retouch *desk)
{
    if (desk == m_desk)
        return;
    if (m_desk)
        m_desk->disconnect(this);
    m_desk = desk;
    if (desk) {
        connect(desk, &Retouch::pointerMoved, this, &RetouchLens::look);
        connect(desk, &Retouch::viewChanged, this, &RetouchLens::look);
        connect(desk, &Retouch::changed, this, &RetouchLens::look);
    }
    look();
    Q_EMIT deskChanged();
}

void RetouchLens::setCell(qreal cell)
{
    cell = std::max<qreal>(1, cell);
    if (qFuzzyCompare(cell, m_cell))
        return;
    m_cell = cell;
    refresh();
    Q_EMIT cellChanged();
}

void RetouchLens::look()
{
    refresh();
    const QColor colour = m_desk ? m_desk->colourUnder() : QColor();
    if (!colour.isValid() || colour == m_colour)
        return;
    m_colour = colour;
    Q_EMIT colourChanged();
}

void RetouchLens::paint(QPainter *painter)
{
    if (!m_desk || width() <= 0 || height() <= 0)
        return;
    const int reach = qCeil(std::max(width(), height()) / m_cell / 2) + 1;
    const QImage patch = m_desk->patchUnder(reach);
    if (patch.isNull())
        return;
    // the patch as the paint of a disc, not cut to one, for a smooth edge;
    // its middle pixel's middle at the lens's
    QBrush paint(patch);
    const qreal off = (reach + 0.5) * m_cell;
    paint.setTransform(QTransform::fromTranslate(width() / 2 - off, height() / 2 - off).scale(m_cell, m_cell));
    painter->setRenderHint(QPainter::Antialiasing);
    painter->setRenderHint(QPainter::SmoothPixmapTransform, false);
    painter->setPen(Qt::NoPen);
    painter->setBrush(paint);
    painter->drawEllipse(QRectF(0, 0, width(), height()));
}
