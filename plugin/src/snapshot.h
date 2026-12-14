// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QObject>
#include <QRectF>
#include <QSharedPointer>
#include <QSize>
#include <QString>
#include <QtQml/qqmlregistration.h>

class QQuickItem;
class QQuickItemGrabResult;

// Saves part of an item as a PNG: the screenshot tool grabs its frozen
// ScreencopyView with this. The grab renders the item at `size` (the
// capture's own buffer size, so the pixels come out 1:1), crops `rect`
// (in item coordinates) and writes the file off the GUI thread.
class Snapshot : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)

public:
    explicit Snapshot(QObject *parent = nullptr);

    bool busy() const { return m_busy; }

    // where screenshots go: `dir` with ~ expanded, or, if it's empty,
    // Screenshots/ in the XDG pictures directory
    Q_INVOKABLE static QString directory(const QString &dir);
    // a file in `dir` named for the current time
    Q_INVOKABLE static QString newPath(const QString &dir);

    // grab `item` at `size`, crop `rect` and save it to `path`; `grabbed`
    // fires as soon as the pixels are in hand (the item may go), then
    // `saved` or `failed`
    Q_INVOKABLE bool save(QQuickItem *item, const QSize &size, const QRectF &rect, const QString &path);

Q_SIGNALS:
    void busyChanged();
    void grabbed();
    void saved(const QString &path);
    void failed(const QString &error);

private:
    void setBusy(bool busy);

    bool m_busy = false;
    QSharedPointer<QQuickItemGrabResult> m_grab;
};
