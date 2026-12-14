// SPDX-License-Identifier: MIT
#include "snapshot.h"

#include <QDateTime>
#include <QDir>
#include <QFileInfo>
#include <QImage>
#include <QPointer>
#include <QQuickItem>
#include <QQuickItemGrabResult>
#include <QStandardPaths>
#include <QThreadPool>
#include <QTimer>

#include <utility>

Snapshot::Snapshot(QObject *parent)
    : QObject(parent)
{
}

QString Snapshot::directory(const QString &dir)
{
    QString d = dir.trimmed();
    if (d == QLatin1String("~") || d.startsWith(QLatin1String("~/")))
        d = QDir::homePath() + d.mid(1);
    if (d.isEmpty())
        d = QStandardPaths::writableLocation(QStandardPaths::PicturesLocation) + QStringLiteral("/Screenshots");
    return QDir::cleanPath(d);
}

QString Snapshot::newPath(const QString &dir)
{
    const QString base = directory(dir) + QStringLiteral("/Screenshot_")
        + QDateTime::currentDateTime().toString(QStringLiteral("yyyy-MM-dd_HH-mm-ss"));
    QString path = base + QStringLiteral(".png");
    // two in the same second
    for (int i = 2; QFileInfo::exists(path); ++i)
        path = base + QLatin1Char('_') + QString::number(i) + QStringLiteral(".png");
    return path;
}

bool Snapshot::save(QQuickItem *item, const QSize &size, const QRectF &rect, const QString &path)
{
    if (m_busy || !item || item->width() <= 0 || item->height() <= 0 || size.isEmpty() || rect.isEmpty())
        return false;

    m_grab = item->grabToImage(size);
    if (!m_grab)
        return false;
    setBusy(true);

    // the item's size now, while it's sure to be there
    const qreal sx = size.width() / item->width();
    const qreal sy = size.height() / item->height();
    QPointer<Snapshot> self(this);
    // (the result lives in m_grab, not the lambda: a lambda holding it
    // would keep its own sender alive)
    connect(m_grab.data(), &QQuickItemGrabResult::ready, this, [self, sx, sy, rect, path] {
        if (!self)
            return;
        const QRect crop = QRectF(rect.x() * sx, rect.y() * sy, rect.width() * sx, rect.height() * sy).toAlignedRect();
        const QImage image = self->m_grab->image().copy(crop);
        // let it go once its signal has returned, not from inside it
        QTimer::singleShot(0, [done = std::exchange(self->m_grab, {})] {});
        Q_EMIT self->grabbed();
        if (image.isNull()) {
            self->setBusy(false);
            Q_EMIT self->failed(QStringLiteral("the grab came back empty"));
            return;
        }
        QThreadPool::globalInstance()->start([self, image, path] {
            QString error;
            if (!QDir().mkpath(QFileInfo(path).absolutePath()))
                error = QStringLiteral("couldn't make ") + QFileInfo(path).absolutePath();
            else if (!image.save(path, "PNG"))
                error = QStringLiteral("couldn't write ") + path;
            QMetaObject::invokeMethod(
                self.data(),
                [self, error, path] {
                    if (!self)
                        return;
                    self->setBusy(false);
                    if (error.isEmpty())
                        Q_EMIT self->saved(path);
                    else
                        Q_EMIT self->failed(error);
                },
                Qt::QueuedConnection);
        });
    });
    return true;
}

void Snapshot::setBusy(bool busy)
{
    if (m_busy == busy)
        return;
    m_busy = busy;
    Q_EMIT busyChanged();
}
