// plugin/src/videofacts.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QObject>
#include <QSet>
#include <QString>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class QProcess;

// What a video file is, as ffprobe reads it (videoplan::readFacts): its
// length, its size as shown, its frame rate, whether it has sound, is HDR
// or has frames at no steady rate. TRIM VIDEO asks before a file is a clip.
//
// got(path, facts): always comes, once for each read() not yet answered;
// `facts.why` says why the file can't be used ("" when it can).
class VideoFacts : public QObject
{
    Q_OBJECT
    QML_ELEMENT

public:
    explicit VideoFacts(QObject *parent = nullptr);
    ~VideoFacts() override;

    Q_INVOKABLE void read(const QString &path);

Q_SIGNALS:
    void got(const QString &path, const QVariantMap &facts);

private:
    void fail(const QString &path, const QString &why);

    QSet<QProcess *> m_running;
};
