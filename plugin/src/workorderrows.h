// plugin/src/workorderrows.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QAbstractListModel>
#include <QList>
#include <QQmlParserStatus>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

// The shift log's work orders as the rows of its window's list
// (modules/shiftlog/ShiftLogPane.qml): searched, sorted, in groups and cut
// into rows of cards here, so that the view makes only the rows near what
// is on show and a change touches only the rows it changes.
//
// `orders` is ShiftLog.orders as it is (the file's objects), `priorities`
// ShiftLog.priorities, least pressing first. The orders are sorted as on
// the rack (ShiftLog.sortedOrders): the open ones first, the most pressing
// first and, among equals, the newest; then the cleared, the latest
// cleared first. `words` keeps the orders that hold every word (any case)
// in the title or the description, or that a word names by the id or its
// first four characters or more (ShiftLog.search, cleared orders kept).
//
// `view` "tags": the cards. `grouped`, a group a priority, the most
// pressing first, each a heading row (one with no orders too) and its
// cards; otherwise one group with no heading. "overview": a group a start
// of the title before its first ":" (or `groups`, the settings'
// shiftlog.groups, in their order), A to Z, then OTHER (ShiftLog.groupsOf);
// a group named in `folded` (by its name, true) is its heading alone.
// Either way a group's orders go `columns` to a row.
//
// Roles: `head` (a heading row), `group` (the priority's key, or the
// overview group's name), `name` (what the heading says), `size` (the
// orders in the group) and `hanging` (the open ones among them), `shut`
// (folded), `first` (the group's first row of cards) and `orders` (the
// row's orders, the file's objects). When anything changes the rows are
// made again and set against the old by group and place, so a row that is
// still there is changed in place and the view keeps its delegates.
// `found` is how many orders the words keep.
class WorkOrderRows : public QAbstractListModel, public QQmlParserStatus
{
    Q_OBJECT
    QML_ELEMENT
    Q_INTERFACES(QQmlParserStatus)

    Q_PROPERTY(QVariantList orders READ orders WRITE setOrders NOTIFY ordersChanged)
    Q_PROPERTY(QVariantList priorities READ priorities WRITE setPriorities NOTIFY prioritiesChanged)
    Q_PROPERTY(QString words READ words WRITE setWords NOTIFY wordsChanged)
    // "tags" | "overview"
    Q_PROPERTY(QString view READ view WRITE setView NOTIFY viewChanged)
    Q_PROPERTY(bool grouped READ grouped WRITE setGrouped NOTIFY groupedChanged)
    Q_PROPERTY(int columns READ columns WRITE setColumns NOTIFY columnsChanged)
    Q_PROPERTY(QStringList groups READ groups WRITE setGroups NOTIFY groupsChanged)
    Q_PROPERTY(QVariantMap folded READ folded WRITE setFolded NOTIFY foldedChanged)
    Q_PROPERTY(int found READ found NOTIFY foundChanged)
    Q_PROPERTY(int count READ count NOTIFY countChanged)

public:
    enum Roles {
        HeadRole = Qt::UserRole + 1,
        GroupRole,
        NameRole,
        SizeRole,
        HangingRole,
        ShutRole,
        FirstRole,
        OrdersRole,
    };

    explicit WorkOrderRows(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    void classBegin() override {}
    void componentComplete() override;

    QVariantList orders() const { return m_source; }
    void setOrders(const QVariantList &orders);
    QVariantList priorities() const { return m_priorities; }
    void setPriorities(const QVariantList &priorities);
    QString words() const { return m_words; }
    void setWords(const QString &words);
    QString view() const { return m_view; }
    void setView(const QString &view);
    bool grouped() const { return m_grouped; }
    void setGrouped(bool grouped);
    int columns() const { return m_columns; }
    void setColumns(int columns);
    QStringList groups() const { return m_groups; }
    void setGroups(const QStringList &groups);
    QVariantMap folded() const { return m_folded; }
    void setFolded(const QVariantMap &folded);
    int found() const { return m_found; }
    int count() const { return int(m_rows.size()); }

    // the row of cards that holds the order (-1: none on show)
    Q_INVOKABLE int rowOf(const QString &id);
    // the orders the words keep, as they are sorted (what the rack shows)
    Q_INVOKABLE QVariantList shown();
    // those in the overview's groups, folded or not: [{ name, orders }]
    Q_INVOKABLE QVariantList overview();

signals:
    void ordersChanged();
    void prioritiesChanged();
    void wordsChanged();
    void viewChanged();
    void groupedChanged();
    void columnsChanged();
    void groupsChanged();
    void foldedChanged();
    void foundChanged();
    void countChanged();

private:
    struct Order
    {
        QString id;
        QString idLower;
        QString hay;
        QString about;
        QString priority;
        int rank = -1;
        bool open = true;
        double created = 0;
        double closed = 0;
        QVariantMap map;
    };
    struct Row
    {
        QString key;
        bool head = false;
        QString group;
        QString name;
        int size = 0;
        int hanging = 0;
        bool shut = false;
        bool first = false;
        QVariantList orders;
        QStringList ids;

        bool same(const Row &o) const
        {
            return head == o.head && name == o.name && size == o.size && hanging == o.hanging && shut == o.shut
                && first == o.first && orders == o.orders;
        }
    };
    struct Group
    {
        QString key;
        QString name;
        QList<int> members;
    };

    void parse();
    QList<int> kept() const;
    QList<Group> overviewGroups(const QList<int> &kept) const;
    QList<Row> make(int *found) const;
    void apply(QList<Row> next);
    void later();
    void settle();

    QVariantList m_source;
    QVariantList m_priorities;
    QList<Order> m_orders;
    QString m_words;
    QString m_view = QStringLiteral("tags");
    bool m_grouped = false;
    int m_columns = 1;
    QStringList m_groups;
    QVariantMap m_folded;
    int m_found = 0;
    QList<Row> m_rows;
    bool m_complete = false;
    bool m_dirty = false;
    bool m_posted = false;
};
