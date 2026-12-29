// plugin/src/markdownink.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include "picturebudget.h"

#include <QColor>
#include <QObject>
#include <QPointer>
#include <QQuickTextDocument>
#include <QSet>
#include <QTextCursor>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class QTextDocument;

// Markdown for a TextEdit (components/Markdown.qml), laid out safely and
// coloured by element.
//
// `markdown` is put into the TextEdit's document from here, not through
// the TextEdit's own `text`, because the text is not ours (a model's
// reply, a file): Qt's own parser is told to take no HTML, and a text
// that holds a picture has its pictures made links before it is laid out,
// so nothing is ever fetched from wherever the text says. Whether a text
// holds a picture is asked of the parser itself (a scratch document, the
// same flags), never guessed with a pattern: a pattern and the parser
// disagree about what is code, and what the pattern let by was fetched.
//
// Once the Markdown is laid out, each part of the document is given the
// colour QML names for what it is. Qt's MarkdownText has no style sheet,
// so this walks the blocks and fragments the importer made and sets
// their colour in the document itself.
//
// `colours` holds a colour (or "" for none) by element: heading1,
// heading2, heading3 (and every smaller heading), strong, emphasis, link,
// code (inline code), quote, bullet (an unordered list's markers), number
// (an ordered list's), table. What is not named keeps the TextEdit's own
// colour. Precedence inside a block: link, code, then the block's own
// (heading, quote, table), then strong and emphasis.
//
// `codeFace` is the font family inline code is set in ("" Qt's fixed one).
//
// `html` (the document reader's, for a file the user opened) takes the
// common inline HTML of a Markdown file as what it means, and draws
// pictures from files on this machine, from `folder` when relative
// (markdownhtml.h): still never through Qt's HTML importer, and never
// fetched from the web; only those `budget` (the page's PictureBudget)
// leaves room for, none without one.
//
// `paths` (the assistant's replies) makes the paths in the words links,
// once each is known to be there (pathlinks.h): absolute, ~/ and, from
// `folder`, relative ones, with a :line or without. In inline code only a
// path that is the whole of it; a link whose target is a path is made one
// to the same, so it opens too.
//
// `boxes` (components/Markdown.qml) leaves the boxes of a task list to be
// drawn by QML, to be pressed: `tasks` says where each is, {at, on}, the
// place of its item's first letter in the document (-1: laid out nowhere)
// and whether it is ticked, in the order MarkdownTasks counts them. The
// parser's own mark there is not drawn.
class MarkdownInk : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QQuickTextDocument *document READ document WRITE setDocument NOTIFY documentChanged)
    Q_PROPERTY(QVariantMap colours READ colours WRITE setColours NOTIFY coloursChanged)
    Q_PROPERTY(QString codeFace READ codeFace WRITE setCodeFace NOTIFY codeFaceChanged)
    Q_PROPERTY(QString markdown READ markdown WRITE setMarkdown NOTIFY markdownChanged)
    Q_PROPERTY(bool html READ html WRITE setHtml NOTIFY htmlChanged)
    Q_PROPERTY(QString folder READ folder WRITE setFolder NOTIFY folderChanged)
    Q_PROPERTY(bool paths READ paths WRITE setPaths NOTIFY pathsChanged)
    Q_PROPERTY(PictureBudget *budget READ budget WRITE setBudget NOTIFY budgetChanged)
    Q_PROPERTY(bool boxes READ boxes WRITE setBoxes NOTIFY boxesChanged)
    Q_PROPERTY(QVariantList tasks READ tasks NOTIFY tasksChanged)

public:
    explicit MarkdownInk(QObject *parent = nullptr) : QObject(parent) {}
    ~MarkdownInk() override;

    QQuickTextDocument *document() const { return m_quick; }
    void setDocument(QQuickTextDocument *d);
    QVariantMap colours() const { return m_colours; }
    void setColours(const QVariantMap &c);
    QString codeFace() const { return m_codeFace; }
    void setCodeFace(const QString &f);
    QString markdown() const { return m_markdown; }
    void setMarkdown(const QString &md);
    bool html() const { return m_html; }
    void setHtml(bool on);
    QString folder() const { return m_folder; }
    void setFolder(const QString &f);
    bool paths() const { return m_paths; }
    void setPaths(bool on);
    PictureBudget *budget() const { return m_budget; }
    void setBudget(PictureBudget *b);
    bool boxes() const { return m_boxes; }
    void setBoxes(bool on);
    QVariantList tasks() const { return m_tasks; }
    // how many pictures the document holds (none, ever, without `html`:
    // what the rig asks)
    Q_INVOKABLE int pictures() const;
    // each picture's size as decoded, [width, height], for the rig
    Q_INVOKABLE QVariantList pictureSizes() const;
    // the colour set at the first place `text` is found ("" for none, or
    // not found): what the rig reads to see an element was coloured
    Q_INVOKABLE QString colourOf(const QString &text) const;
    // what is made of the first place `text` is found: {found, bold,
    // italic, underline, strike, code, sup, sub, href, align, heading,
    // quote, table, rule}, for the rig
    Q_INVOKABLE QVariantMap look(const QString &text) const;
    // the inline code over a place in the document, {text, start}; empty
    // where there is none, and on a link (which has a use of its own)
    Q_INVOKABLE QVariantMap codeAt(int position) const;
    // how many paths were asked of the file system so far, in the whole
    // shell (a path asked again from what is kept is not counted): for the rig
    Q_INVOKABLE int pathsAsked() const;

signals:
    void documentChanged();
    void coloursChanged();
    void codeFaceChanged();
    void markdownChanged();
    void htmlChanged();
    void folderChanged();
    void pathsChanged();
    void budgetChanged();
    void boxesChanged();
    void tasksChanged();

private:
    void render();
    QList<QTextCursor> fill(const QList<int> &items);
    void schedule();
    void apply();
    void giveBack();
    void linkify();
    QColor colour(const char *key) const;

    QPointer<QQuickTextDocument> m_quick;
    QPointer<QTextDocument> m_doc;
    QVariantMap m_colours;
    QString m_codeFace;
    QString m_markdown;
    QString m_folder;
    QPointer<PictureBudget> m_budget;
    // what this paragraph's pictures took of the budget
    PictureBudget::Allowance m_spent;
    bool m_html = false;
    bool m_paths = false;
    bool m_boxes = false;
    QVariantList m_tasks;
    // the paths found in the words whose answer is not in yet
    QSet<QString> m_waiting;
    QMetaObject::Connection m_known;
    // `markdown` was given: the document is this object's to fill
    bool m_fills = false;
    bool m_busy = false;
    bool m_queued = false;
};
