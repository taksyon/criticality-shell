// plugin/src/transcript.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QAbstractListModel>
#include <QString>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

#include <vector>

// What has been said in one of the assistant's conversations: a channel's
// log (services/Assistant.qml), a row a message, a tool's call or a note,
// each {role, body, tag, outcome, ref, at, why, pics}. It keeps the calls
// of the ListModel it took over from (count, get, setProperty, append,
// remove, clear), so the service and the rig use it as they did; what is
// new is that a change to one field of one row says only that (the
// field's role in dataChanged), so a reply being written, whose body
// changes ten times a second, changes one row of the view and nothing
// else, and a row read with get() is a copy, made in C++.
class Transcript : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(int count READ count NOTIFY countChanged)

public:
    enum Roles {
        RoleRole = Qt::UserRole + 1,
        BodyRole,
        TagRole,
        OutcomeRole,
        RefRole,
        AtRole,
        WhyRole,
        PicsRole,
    };

    explicit Transcript(QObject *parent = nullptr) : QAbstractListModel(parent) {}

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    int count() const { return int(m_rows.size()); }

    // the row as an object of its fields (an empty one past the end)
    Q_INVOKABLE QVariantMap get(int i) const;
    // one field of a row; a name that is no field changes nothing
    Q_INVOKABLE void setProperty(int i, const QString &key, const QVariant &value);
    // a row at the end, from an object of its fields (those not named are
    // empty, `at` 0)
    Q_INVOKABLE void append(const QVariantMap &row);
    // `n` rows from `i` on
    Q_INVOKABLE void remove(int i, int n = 1);
    Q_INVOKABLE void clear();

signals:
    void countChanged();

private:
    struct Row {
        QString role, body, tag, outcome, ref, why, pics;
        double at = 0;
    };
    static int roleOf(const QString &key);
    static QVariant field(const Row &r, int role);

    std::vector<Row> m_rows;
};
