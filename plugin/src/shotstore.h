// plugin/src/shotstore.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QObject>
#include <QSet>
#include <QString>
#include <QStringList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

#include <atomic>
#include <memory>

// The files of the pictures on the shift log's work orders
// (services/ShiftShots.qml): stored as WebP, carried into the folder the
// machines share, and thrown away long after nothing names them.
//
// An order names a picture by the name it was put on with ("shot-….png")
// and keeps that name for good, since changing it would be an edit of the
// order, which could win over a real one made on another machine. The file
// is under that name, or under the same one ending in .webp: find() looks
// for both.
//
// tidy() goes over the named pictures on a worker thread, a run at a time:
//
//  1. Each still lying in `dir`, this machine's own folder, is stored: made
//     a WebP if it is not one yet, and, with a shared `folder`, moved into
//     folder/shots. The new file is written under a temporary name in the
//     top of the folder (".shiftlog-sync.*", which Syncthing is told to
//     leave alone), read back, and given its name only if nothing has it;
//     the original goes after that. Ended at any point, the next run takes
//     up what is left: at no moment is a picture in no file.
//  2. Each let go of (`going`: taken off its order here, by hand) is
//     thrown away once nothing has named it for `grace` ms.
//
// WebP is written without loss, which for a screenshot is the smaller way
// too (a shift log at 4608 x 2880: 374 kB as PNG, 166 without loss, 225 at
// quality 80, which also smears small coloured text). Only where quality 80
// comes to less than half of that, on a photograph, is it used. A picture
// that has already lost something (JPEG) must come to half its size to be
// worth another loss; a GIF or a WebP may move, and is left as it is, as is
// what a WebP can't hold whole (a PNG of 16 bits a colour, or animated), and
// any picture where Qt has no WebP plugin.
//
// What is in the shared folder is on every machine, and so is a deletion
// there. So one is made only of a file this machine put there itself
// (`mine`), only when every machine's log in the folder could be read, says
// what its archive holds too ("pictures", which an older shell does not
// write), names it nowhere and was written after it was let go, and none of
// the logs seen then has gone since. Anything in doubt leaves the file where it is. And it
// goes to the desktop's trash, not away.
class ShotStore : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)

public:
    explicit ShotStore(QObject *parent = nullptr);
    ~ShotStore() override;

    bool busy() const { return m_busy; }

    // a path for a new picture in `dir` ("png"): its name says when, and
    // ends in 48 random bits, so that no two machines ever make the same
    Q_INVOKABLE static QString newPath(const QString &dir, const QString &ending);
    // the picture an order calls `name`, in the first of `dirs` that has
    // it; "" when none has
    Q_INVOKABLE static QString find(const QString &name, const QStringList &dirs);
    // the names its file may have, the likeliest last
    Q_INVOKABLE static QStringList fileNames(const QString &name);

    // One run; false while one is under way. What it is given:
    //   dir      this machine's own folder of pictures
    //   folder   the shared folder, or ""
    //   earlier  shared folders of before: a named picture that is only
    //            there is copied out of them
    //   log, archive    the files of this machine's orders and archive
    //   scrapped        the log knows of orders scrapped (so an archive that
    //                   is not there is a lost one)
    //   named    the pictures of the orders in the log
    //   mine     the files in folder/shots that this machine put there
    //   going    { name: { at, logs } }: let go of; `at` 0 until a run has
    //            seen it named nowhere, then when that was
    //   now, grace      ms
    //   plain    no WebP, as on a machine without it
    // surveyed() comes first, with the names the archive holds (null: it
    // can't be read, or is lost), then done() with { stored, mine (added), going (as it
    // stands now, for those given), gone, faults }.
    Q_INVOKABLE bool tidy(const QVariantMap &job);

Q_SIGNALS:
    void busyChanged();
    void surveyed(const QVariant &archived);
    void done(const QVariantMap &result);

private:
    bool m_busy = false;
    // files no run can do more for (not to be made smaller, or their name
    // taken in the folder), by path, time and size: not tried each time
    QSet<QString> m_settled;
    std::shared_ptr<std::atomic<bool>> m_stop;
};
