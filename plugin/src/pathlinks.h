// plugin/src/pathlinks.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QHash>
#include <QList>
#include <QObject>
#include <QSet>
#include <QString>
#include <QTimer>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

// Paths in the words of a reply made links (components/Markdown.qml, with
// `paths`): an absolute path, a ~/ path, or one relative to the folder the
// conversation works in, with or without a line (src/foo.cpp:42), linked
// only once it is known to be there. Whether it is there is asked off the
// GUI thread (PathProbe, a pool of its own, so a mount that has stopped
// answering holds up one of its threads and nothing else) and kept a
// while, so a reply laid out again, or the same path said twice, asks
// nothing more. Until the answer comes the words stay words; the answer
// makes them a link where they are (MarkdownInk lays the paragraph out
// again only in its links).
//
// A link made here is a file: URL with the line as its fragment (#L42).
// PathLinks.target(href) says what one leads to: {path, line, dir, text},
// or {} for any other link, or a path not known to be there.
namespace pathlinks {

// a path found in some words: where, the absolute path, the line (0 none)
struct Found
{
    int start = 0;
    int length = 0;
    QString path;
    int line = 0;
};

// The paths in `text`. `whole`: only when the whole of it (trimmed) is one
// path (inline code, a block of code). Relative paths need `folder`.
QList<Found> find(const QString &text, const QString &folder, bool whole);
// a path written as a link's target ("src/a.cpp:3", "/x#L4", "file:///x")
Found fromHref(const QString &href, const QString &folder);
// the link for a path (and a line, unless it is a folder)
QString href(const QString &path, int line, bool dir);

} // namespace pathlinks

// Whether paths are there, asked on worker threads and kept: what
// MarkdownInk and PathLink ask, one for the whole shell.
class PathProbe : public QObject
{
    Q_OBJECT

public:
    enum State { Unknown, Missing, File, Text, Dir };

    static PathProbe *instance();
    // what is known of an absolute path now; asks (once) when it is not
    // known, or was known too long ago (the old answer stands meanwhile).
    // One not there is told again (known) once that answer runs out, so
    // whoever still waits on it asks again: a file made later is found
    State state(const QString &path);
    static bool there(State s) { return s == File || s == Text || s == Dir; }
    // how many paths were asked of the file system so far (for the rig)
    int asked() const { return m_asked; }

signals:
    // what is at `path` is known, or known again; or the miss told of it
    // (or the ask refused) has run out, and whoever still waits on it asks
    // again
    void known(const QString &path);

private:
    explicit PathProbe(QObject *parent = nullptr);
    State look(const QString &path);
    void arm(qint64 at, qint64 now);
    void again();

    struct Entry
    {
        State state = Unknown;
        qint64 at = 0;
    };
    QHash<QString, Entry> m_known;
    QSet<QString> m_asking;
    // the paths someone was told are not there (or not yet), and when each
    // is worth asking again (-1: its answer is still to come, and arms it):
    // a file made after it was first named is found when the miss runs
    // out. The timer is one shot, armed only while this holds a path
    QHash<QString, qint64> m_again;
    QTimer m_timer;
    int m_asked = 0;
};

// What a link made of a path leads to, for the QML that opens it.
class PathLinks : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    explicit PathLinks(QObject *parent = nullptr) : QObject(parent) {}

    // {path, line, dir, text} for a link made of a path that is there; {}
    // for anything else
    Q_INVOKABLE QVariantMap target(const QString &href) const;
    // how many paths were asked of the file system so far (for the rig:
    // one asked again from the cache is not counted)
    Q_INVOKABLE int asked() const;
};

// One block of code that is nothing but a path, as a link: `href` is ""
// until the path is known to be there (and when `active` is off).
class PathLink : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QString text READ text WRITE setText NOTIFY textChanged)
    Q_PROPERTY(QString folder READ folder WRITE setFolder NOTIFY folderChanged)
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
    Q_PROPERTY(QString href READ href NOTIFY hrefChanged)

public:
    explicit PathLink(QObject *parent = nullptr);

    QString text() const { return m_text; }
    void setText(const QString &t);
    QString folder() const { return m_folder; }
    void setFolder(const QString &f);
    bool active() const { return m_active; }
    void setActive(bool on);
    QString href() const { return m_href; }

signals:
    void textChanged();
    void folderChanged();
    void activeChanged();
    void hrefChanged();

private:
    void update();

    QString m_text;
    QString m_folder;
    bool m_active = false;
    QString m_href;
    // the path waited on
    QString m_waiting;
};
