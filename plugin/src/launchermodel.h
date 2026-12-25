// plugin/src/launchermodel.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QAbstractListModel>
#include <QList>
#include <QPointer>
#include <QString>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class AppCatalogue;

// The launcher's rows (modules/launcher/Launcher.qml), in the order shown:
// what QML works out first (a sum or a conversion), the apps the line
// finds in `catalogue` (an AppCatalogue), then what QML adds after them
// (windows, files, the web search).
//
// show(text, head, tail, apps) puts up the rows for a line: `head` and
// `tail` are lists of rows as maps, each with a `key` unique among the
// rows and a `kind`, and the fields its delegate shows (`title`,
// `detail`, `icon`, `copy`, and anything else it keeps for Enter); the
// apps come between, at most `apps` of them (-1: all), as rows of kind
// "app" keyed "app:<id>" with their DesktopEntry in `entry`.
//
// The rows change in place: a row whose key stays is kept (moved if it
// must, its fields changed if they did), the rest are taken out or put
// in, so a view keeps the delegates of the rows a keystroke keeps. Only
// a big reorder (another order of a long list) resets the rows.
//
// Roles: kind, key, entry, title, detail, icon, copy. get(i) is row i as
// a map (every field, and `kind`, `key`, `entry`), or an empty one;
// list() every row so; keyAt(i), kindAt(i) and indexOf(key) look one up.
// `hits` counts the rows that are not the web search; `revision` goes up
// with every change of the rows, for a binding over one of them.
class LauncherModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(AppCatalogue *catalogue READ catalogue WRITE setCatalogue NOTIFY catalogueChanged)
    Q_PROPERTY(int count READ count NOTIFY changed)
    Q_PROPERTY(int hits READ hits NOTIFY changed)
    Q_PROPERTY(int revision READ revision NOTIFY changed)

public:
    enum Role { KindRole = Qt::UserRole + 1, KeyRole, EntryRole, TitleRole, DetailRole, IconRole, CopyRole };

    explicit LauncherModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    AppCatalogue *catalogue() const { return m_catalogue; }
    void setCatalogue(AppCatalogue *catalogue);
    int count() const { return int(m_rows.size()); }
    int hits() const;
    int revision() const { return m_revision; }

    Q_INVOKABLE void show(const QString &text, const QVariantList &head, const QVariantList &tail, int apps);
    Q_INVOKABLE void clear();
    Q_INVOKABLE QVariantMap get(int row) const;
    Q_INVOKABLE QVariantList list() const;
    Q_INVOKABLE QString keyAt(int row) const;
    Q_INVOKABLE QString kindAt(int row) const;
    Q_INVOKABLE int indexOf(const QString &key) const;

signals:
    void catalogueChanged();
    void changed();

private:
    struct Row
    {
        QString key;
        QString kind;
        QPointer<QObject> entry;
        QVariantMap fields;

        bool same(const Row &o) const { return kind == o.kind && entry == o.entry && fields == o.fields; }
    };

    static Row fromMap(const QVariantMap &m);
    static Row fromEntry(QObject *entry);
    void apply(QList<Row> next);

    QList<Row> m_rows;
    QPointer<AppCatalogue> m_catalogue;
    int m_revision = 0;
};
