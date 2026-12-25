// plugin/src/markdownink.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QColor>
#include <QObject>
#include <QPointer>
#include <QQuickTextDocument>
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
class MarkdownInk : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QQuickTextDocument *document READ document WRITE setDocument NOTIFY documentChanged)
    Q_PROPERTY(QVariantMap colours READ colours WRITE setColours NOTIFY coloursChanged)
    Q_PROPERTY(QString markdown READ markdown WRITE setMarkdown NOTIFY markdownChanged)

public:
    explicit MarkdownInk(QObject *parent = nullptr) : QObject(parent) {}

    QQuickTextDocument *document() const { return m_quick; }
    void setDocument(QQuickTextDocument *d);
    QVariantMap colours() const { return m_colours; }
    void setColours(const QVariantMap &c);
    QString markdown() const { return m_markdown; }
    void setMarkdown(const QString &md);
    // how many pictures the document holds (none, ever: what the rig asks)
    Q_INVOKABLE int pictures() const;
    // the colour set at the first place `text` is found ("" for none, or
    // not found): what the rig reads to see an element was coloured
    Q_INVOKABLE QString colourOf(const QString &text) const;

signals:
    void documentChanged();
    void coloursChanged();
    void markdownChanged();

private:
    void render();
    void schedule();
    void apply();
    QColor colour(const char *key) const;

    QPointer<QQuickTextDocument> m_quick;
    QPointer<QTextDocument> m_doc;
    QVariantMap m_colours;
    QString m_markdown;
    // `markdown` was given: the document is this object's to fill
    bool m_fills = false;
    bool m_busy = false;
    bool m_queued = false;
};
