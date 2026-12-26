// plugin/src/lazypainted.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QQuickPaintedItem>
#include <QtQml/qqmlregistration.h>

// A painted item that only paints while it can be seen.
//
// Qt repaints a QQuickPaintedItem that asks for it even under a hidden
// parent, and these paint on the CPU (with a blurred glow), so a closed
// drawer full of charts cost a long frame at every sample. refresh() takes
// update()'s place: hidden, it only notes that the picture is stale, and
// the item repaints once when it is next shown.
//
// It paints again too when it is given another textureSize (a magnified
// window's: Zoom.texture), which Qt alone would only take at the next
// change.
class LazyPaintedItem : public QQuickPaintedItem
{
    Q_OBJECT
    QML_ANONYMOUS

public:
    explicit LazyPaintedItem(QQuickItem *parent = nullptr)
        : QQuickPaintedItem(parent)
    {
        connect(this, &QQuickPaintedItem::textureSizeChanged, this, &LazyPaintedItem::refresh);
    }

protected:
    void refresh()
    {
        if (isVisible())
            update();
        else
            m_stale = true;
    }

    void itemChange(ItemChange change, const ItemChangeData &value) override
    {
        QQuickPaintedItem::itemChange(change, value);
        if (change == ItemVisibleHasChanged && value.boolValue && m_stale) {
            m_stale = false;
            update();
        }
    }

private:
    bool m_stale = false;
};
