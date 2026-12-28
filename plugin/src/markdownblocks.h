// plugin/src/markdownblocks.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include "picturebudget.h"

#include <QAbstractListModel>
#include <QPointer>
#include <QString>
#include <QtQml/qqmlregistration.h>

#include <vector>

// Markdown cut into the parts components/Markdown.qml lays out one by one,
// a row each {code, text, lang, long}: each paragraph (prose), and each
// block of code fenced with ``` or ~~~ (or more of them, closed by as many)
// with the language its fence names (a fence not yet
// closed runs to the end, as a reply being written has it). `long`: the
// paragraph holds a run of 1,000 letters with no space, to be wrapped
// anywhere (Qt's word wrap looks for a word's edge across the whole run).
//
// A new `text` is compared with the last: only the parts from the one
// before the first change are cut again, and only the rows that differ
// are changed (dataChanged, with the roles that did), added or removed;
// a part that turns from prose to code or back is a row removed and one
// added. So a reply being written, which grows at its end ten times a
// second, cuts again and changes only its last part or two, however long
// it is, and the parts above keep what was made of them.
//
// With `html` (the document reader: a file the user opened) paragraphs a
// <div>, <p>, <center> or <table> is open at run on into the next, and one
// of only comments and the tags round a block is none (a count of tags,
// never a guard: what is code is still the parser's to say). Such a text
// is cut whole each time, and a paragraph about to change or go is emptied
// first, so it gives back what it drew of `budget` before any other
// takes; once some were refused, every paragraph from the first change on
// is laid out again, so the room goes to the first ones.
class MarkdownBlocks : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QString text READ text WRITE setText NOTIFY textChanged)
    Q_PROPERTY(bool html READ html WRITE setHtml NOTIFY htmlChanged)
    Q_PROPERTY(PictureBudget *budget READ budget WRITE setBudget NOTIFY budgetChanged)
    Q_PROPERTY(int count READ count NOTIFY countChanged)
    // for the rig: the letters cut again by the last change of `text`,
    // and the rows it changed, added and removed
    Q_PROPERTY(int recut READ recut NOTIFY textChanged)
    Q_PROPERTY(int touched READ touched NOTIFY textChanged)

public:
    enum Roles {
        CodeRole = Qt::UserRole + 1,
        TextRole,
        LangRole,
        LongRole,
    };

    explicit MarkdownBlocks(QObject *parent = nullptr) : QAbstractListModel(parent) {}

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    QString text() const { return m_text; }
    void setText(const QString &t);
    bool html() const { return m_html; }
    void setHtml(bool on);
    PictureBudget *budget() const { return m_budget; }
    void setBudget(PictureBudget *b);
    int count() const { return int(m_parts.size()); }
    int recut() const { return m_recut; }
    int touched() const { return m_touched; }

    struct Part {
        bool code = false;
        QString text;
        QString lang;
        bool long_ = false;
        // where it begins in the text: a place to cut again from
        qsizetype start = 0;
    };
    // the parts of `md` from `from` on (a place a part begins), in order
    static std::vector<Part> cut(const QString &md, qsizetype from, bool html);
    // `md` with a line's end one letter, as it is cut (a file written on
    // Windows has two, and no paragraph or fence of it would be found)
    static QString plain(QString md);

signals:
    void textChanged();
    void htmlChanged();
    void budgetChanged();
    void countChanged();

private:
    // cut whole again (html, or `html` changed)
    void refresh();
    // the rows from `at` on made `now` (rows before `at` are left be)
    void fill(int at, const std::vector<Part> &now);
    void empty(int from, const std::vector<Part> &now, bool all);

    QString m_text;
    bool m_html = false;
    QPointer<PictureBudget> m_budget;
    std::vector<Part> m_parts;
    int m_recut = 0;
    int m_touched = 0;
};
