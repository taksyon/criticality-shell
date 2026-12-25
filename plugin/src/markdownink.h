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

// Colours by Markdown element for a TextEdit laid out as MarkdownText
// (components/Markdown.qml): once Qt has laid the Markdown out, each part
// of the document is given the colour QML names for what it is. Qt's
// MarkdownText has no style sheet, so this walks the blocks and fragments
// the importer made and sets their colour in the document itself.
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

public:
    explicit MarkdownInk(QObject *parent = nullptr) : QObject(parent) {}

    QQuickTextDocument *document() const { return m_quick; }
    void setDocument(QQuickTextDocument *d);
    QVariantMap colours() const { return m_colours; }
    void setColours(const QVariantMap &c);
    // the colour set at the first place `text` is found ("" for none, or
    // not found): what the rig reads to see an element was coloured
    Q_INVOKABLE QString colourOf(const QString &text) const;

signals:
    void documentChanged();
    void coloursChanged();

private:
    void schedule();
    void apply();
    QColor colour(const char *key) const;

    QPointer<QQuickTextDocument> m_quick;
    QPointer<QTextDocument> m_doc;
    QVariantMap m_colours;
    bool m_busy = false;
    bool m_queued = false;
};
