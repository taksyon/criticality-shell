// plugin/src/codemarks.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QList>
#include <QMetaObject>
#include <QPointer>
#include <QtQml/qqmlregistration.h>
#include "codedocument.h"
#include "lazypainted.h"

class QAbstractTextDocumentLayout;
class QTextBlock;

// The marks laid under the editor's text: find matches as a filled box and
// faults (a language server's diagnostics) as a wavy line in the severity's
// colour, both from the CodeDocument (its matches, diagnostics, and the
// "match", "error", "warning", "info", "hint" colours in its styles).
//
// Put it under the Flickable that holds the TextEdit, over the same area
// (the TextEdit is transparent, so the marks show through), and give it the
// Flickable's contentX/contentY and the TextEdit's padding. It paints only
// the lines in view, from the document's own line layout, so wrapping and
// any font line up, and changing marks never touches the text or its
// layout. With no marks it paints nothing and ignores scrolling.
//
// Not formats on the text: a format change on a block makes the document
// layout redo every block after it, and the TextEdit draws a wavy underline
// straight (both measured, stage A of the editor).
class CodeMarks : public LazyPaintedItem
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(CodeDocument *document READ document WRITE setDocument NOTIFY documentChanged)
    Q_PROPERTY(qreal contentX READ contentX WRITE setContentX NOTIFY viewChanged)
    Q_PROPERTY(qreal contentY READ contentY WRITE setContentY NOTIFY viewChanged)
    // the TextEdit's padding (its document margin is read from the document)
    Q_PROPERTY(qreal leftPadding READ leftPadding WRITE setLeftPadding NOTIFY viewChanged)
    Q_PROPERTY(qreal topPadding READ topPadding WRITE setTopPadding NOTIFY viewChanged)
    // the wavy line's stroke, px
    Q_PROPERTY(qreal thickness READ thickness WRITE setThickness NOTIFY viewChanged)
    // the fault under the pointer (its place in the document's diagnostics),
    // lit: its range tinted in its colour under the wave; -1 for none
    Q_PROPERTY(int hot READ hot WRITE setHot NOTIFY hotChanged)

public:
    explicit CodeMarks(QQuickItem *parent = nullptr);

    void paint(QPainter *painter) override;

    CodeDocument *document() const { return m_document; }
    void setDocument(CodeDocument *d);
    qreal contentX() const { return m_contentX; }
    void setContentX(qreal v);
    qreal contentY() const { return m_contentY; }
    void setContentY(qreal v);
    qreal leftPadding() const { return m_leftPadding; }
    void setLeftPadding(qreal v);
    qreal topPadding() const { return m_topPadding; }
    void setTopPadding(qreal v);
    qreal thickness() const { return m_thickness; }
    void setThickness(qreal v);
    int hot() const { return m_hot; }
    void setHot(int v);

Q_SIGNALS:
    void documentChanged();
    void viewChanged();
    void hotChanged();

private:
    void attach();
    bool hasMarks() const;
    // repaint if there is anything to draw, or something drawn to clear
    void repaint();
    void paintRange(QPainter *p, const QTextBlock &block, int from, int to, bool wave, const QColor &colour,
                    bool pastEnd);

    QPointer<CodeDocument> m_document;
    QPointer<QAbstractTextDocumentLayout> m_layout;
    QList<QMetaObject::Connection> m_links;
    qreal m_contentX = 0;
    qreal m_contentY = 0;
    qreal m_leftPadding = 0;
    qreal m_topPadding = 0;
    qreal m_thickness = 1.5;
    int m_hot = -1;
    bool m_drawn = false;
};
