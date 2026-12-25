// plugin/src/appcatalogue.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QHash>
#include <QList>
#include <QObject>
#include <QPointer>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

// The launcher's search over the installed applications
// (services/Apps.qml owns the one there is; LauncherModel reads it).
//
// `source` is Quickshell's DesktopEntry objects as it lists them
// (DesktopEntries.applications.values), and `entries` the same by name.
// A scan that brings many in changes `source` once for each: they are
// put in order once, as the event loop comes round (or at once, for a
// query), and `entries` changes once. What is searched in each (its
// name, generic name, keywords, id and comment, lowered and split into
// words) is read once and read again only when that entry says it
// changed. `counts` and `last` are launches and the last launch (ms) by
// desktop id, and `sort` the order with nothing typed: "used", "recent",
// "az" or "za".
//
// query(text) gives the entries for a line, best first: every word has to
// match somewhere (name, then generic name and keywords, the id, then the
// description), and a word that starts the name or a word in it beats one
// found inside; a subsequence of the name (gimp in "GNU Image
// Manipulation Program") counts above the description. Apps launched more
// often win ties and near-ties (a bonus that grows with the log of the
// count and stops at a few hundred). With no words, the order picked;
// what was never launched comes after what was, by name.
class AppCatalogue : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QList<QObject *> source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(QList<QObject *> entries READ entries NOTIFY entriesChanged)
    Q_PROPERTY(QVariantMap counts READ counts WRITE setCounts NOTIFY countsChanged)
    Q_PROPERTY(QVariantMap last READ last WRITE setLast NOTIFY lastChanged)
    Q_PROPERTY(QString sort READ sort WRITE setSort NOTIFY sortChanged)

public:
    explicit AppCatalogue(QObject *parent = nullptr);

    QList<QObject *> source() const { return m_source; }
    void setSource(const QList<QObject *> &source);
    QList<QObject *> entries() const;
    QVariantMap counts() const { return m_counts; }
    void setCounts(const QVariantMap &counts);
    QVariantMap last() const { return m_last; }
    void setLast(const QVariantMap &last);
    QString sort() const { return m_sort; }
    void setSort(const QString &sort);

    // the entries for `text`, best first (above)
    Q_INVOKABLE QVariantList query(const QString &text);

    // the same as entry objects, at most `limit` (-1: all)
    QList<QObject *> ranked(const QString &text, int limit = -1);

signals:
    void sourceChanged();
    void entriesChanged();
    void countsChanged();
    void lastChanged();
    void sortChanged();

private slots:
    void entryChanged();

private:
    struct Entry
    {
        QPointer<QObject> obj;
        QString id;
        QString name;
        QStringList nameWords;
        QString generic;
        QStringList genericWords;
        QStringList keywords;
        QString idLow;
        QString comment;
        bool stale = true;
    };

    void settle();
    void announce();
    void read(Entry &e);
    double scoreWord(const Entry &e, const QString &w) const;
    double usage(const Entry &e) const;
    QList<int> order(const QString &text);

    QList<QObject *> m_source;
    // the source changed and is not in order yet; in order, not yet said
    bool m_unsorted = false;
    bool m_unsaid = false;
    QList<Entry> m_entries;
    QHash<QObject *, int> m_at;
    QVariantMap m_counts;
    QVariantMap m_last;
    QHash<QString, double> m_countBy;
    QHash<QString, double> m_lastBy;
    QString m_sort = QStringLiteral("used");
    QTimer m_later;
};
