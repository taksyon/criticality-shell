// plugin/src/videoexport.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include "videoplan.h"

#include <QObject>
#include <QString>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

#include <memory>

class QProcess;
class QTemporaryDir;
class QTemporaryFile;

// One edit of TRIM VIDEO made into a file by ffmpeg, with its progress, a
// way to stop it, and nothing lost on any way out: it is written under a
// name of its own beside the video and takes its real one only when it is
// whole, a name nothing has. What was half made goes when it is cancelled,
// when it fails, and as the shell stops.
//
// `clips` is a list of {path, facts (VideoFacts), runs: [[from, to], ...] in
// milliseconds of the file, crop: {x, y, width, height} 0 to 1, speed,
// gain}, in the order they come out; `out` is {shorter, quality: "high" |
// "medium" | "low", megabytes, exact}. videoplan makes ffmpeg's arguments
// of them.
class VideoExport : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    // the first clip's file, while it is being made
    Q_PROPERTY(QString source READ source NOTIFY busyChanged)
    // the streams are only copied: it is over in a moment
    Q_PROPERTY(bool copying READ copying NOTIFY busyChanged)
    // 0 to 1 of the whole of it
    Q_PROPERTY(double progress READ progress NOTIFY progressChanged)

public:
    explicit VideoExport(QObject *parent = nullptr);
    ~VideoExport() override;

    bool busy() const { return m_job != nullptr; }
    QString source() const;
    bool copying() const;
    double progress() const { return m_progress; }

    // What would come of it, with nothing run: {why, copied, width, height,
    // rate, seconds, sound, videoKbit, soundKbit, notes, passes}. `why` says
    // why it can't be made ("" when it can); `passes` are ffmpeg's arguments.
    Q_INVOKABLE static QVariantMap plan(const QVariantList &clips, const QVariantMap &out);
    // Make it: beside the first clip, as <name>_trim (cut and nothing more)
    // or <name>_edit, with a number where that is taken. `over` puts it in
    // the one clip's own place, whose file goes to the trash first.
    Q_INVOKABLE void start(const QVariantList &clips, const QVariantMap &out, bool over);
    Q_INVOKABLE void cancel();

Q_SIGNALS:
    void busyChanged();
    void progressChanged();
    // `path` is whole. `over` whether it is in the source's place; `note`
    // says what went otherwise than asked ("" when nothing did)
    void done(const QString &source, const QString &path, bool over, const QString &note);
    void failed(const QString &source, const QString &why);
    void cancelled(const QString &source);

private:
    struct Job;

    void next();
    void ended(bool clean);
    void place();
    void fail(QString why);
    void drop();
    void setProgress(double v);

    std::unique_ptr<Job> m_job;
    double m_progress = 0;
};
