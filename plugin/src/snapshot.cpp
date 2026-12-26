// plugin/src/snapshot.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "snapshot.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QPointer>
#include <QQuickItem>
#include <QQuickItemGrabResult>
#include <QQuickWindow>
#include <QSaveFile>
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

static QString scratchDir()
{
    QString runtime = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
    if (runtime.isEmpty())
        runtime = QDir::tempPath();
    return QDir::cleanPath(runtime + QStringLiteral("/criticality-shots"));
}

QString Snapshot::ensureDirectory(const QString &dir)
{
    const QString d = directory(dir);
    return QDir().mkpath(d) ? d : QString();
}

QString Snapshot::scratchPath()
{
    return newPath(scratchDir());
}

QString Snapshot::keep(const QString &from, const QString &dir)
{
    if (!QFileInfo::exists(from))
        return {};
    const QString to = newPath(dir);
    if (!QDir().mkpath(QFileInfo(to).absolutePath()) || !QFile::copy(from, to))
        return {};
    return to;
}

QString Snapshot::keepAs(const QString &from, const QString &to, bool replace)
{
    const QFileInfo there(to);
    if (!QFileInfo::exists(from) || to.isEmpty() || there.isDir() || (there.exists() && !replace))
        return {};
    const QString path = there.absoluteFilePath();
    // (over itself: it is there already)
    if (there.exists() && there.canonicalFilePath() == QFileInfo(from).canonicalFilePath())
        return path;
    if (!QDir().mkpath(there.absolutePath()))
        return {};
    QFile in(from);
    QSaveFile out(path);
    if (!in.open(QIODevice::ReadOnly) || !out.open(QIODevice::WriteOnly))
        return {};
    const QByteArray bytes = in.readAll();
    // (a shot read only in part is not put in the place of a whole file)
    if (in.error() != QFileDevice::NoError || out.write(bytes) != bytes.size() || !out.commit())
        return {};
    return path;
}

bool Snapshot::discard(const QString &path)
{
    const QFileInfo info(path);
    if (QDir::cleanPath(info.absolutePath()) != scratchDir())
        return false;
    return QFile::remove(info.absoluteFilePath());
}

bool Snapshot::save(QQuickItem *item, const QSize &size, const QRectF &rect, const QString &path)
{
    if (m_busy || !item || item->width() <= 0 || item->height() <= 0 || size.isEmpty() || rect.isEmpty())
        return false;

    // grabToImage renders at the size asked for times the window's device
    // pixel ratio (1.6 on a 1.6x output), so ask for `size` divided by it
    // to come out at the capture's own pixels, not scaled up from them
    const qreal dpr = item->window() ? item->window()->effectiveDevicePixelRatio() : 1.0;
    m_grab = item->grabToImage(QSize(qRound(size.width() / dpr), qRound(size.height() / dpr)));
    if (!m_grab)
        return false;
    setBusy(true);

    // the item's size now, while it's sure to be there
    const QSizeF itemSize(item->width(), item->height());
    QPointer<Snapshot> self(this);
    // (the result lives in m_grab, not the lambda: a lambda holding it
    // would keep its own sender alive)
    connect(m_grab.data(), &QQuickItemGrabResult::ready, this, [self, itemSize, rect, path] {
        if (!self)
            return;
        // item coordinates to the image's pixels, from the image Qt actually
        // made rather than the size asked for
        const QImage full = self->m_grab->image();
        const qreal sx = full.width() / itemSize.width();
        const qreal sy = full.height() / itemSize.height();
        const QRect crop = QRectF(rect.x() * sx, rect.y() * sy, rect.width() * sx, rect.height() * sy).toAlignedRect() & full.rect();
        QImage image = full.copy(crop);
        image.setDevicePixelRatio(1);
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
