// plugin/src/codegutter.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QColor>
#include <QFont>
#include <QMetaObject>
#include <QPointer>
#include <QtQml/qqmlregistration.h>
#include "codedocument.h"
#include "lazypainted.h"

class QAbstractTextDocumentLayout;

// The text editor's gutter: line numbers, the worst fault on each line (a
// lamp in the severity's colour) and a tint behind the current line, for the
// TextEdit a CodeDocument is attached to.
//
// It sits beside the editor's Flickable, top edge level with it, and reads
// where each line is from the document's own layout, so wrapped lines and
// any font line up. Give it the Flickable's contentY and the TextEdit's
// topPadding. Its implicitWidth fits the longest line number.
//
// A press reports lineClicked(line, modifiers), and with the button held on
// lineDragged(line) each line the pointer comes to: past the gutter's top or
// foot the ones it would be on there.
class CodeGutter : public LazyPaintedItem
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(CodeDocument *document READ document WRITE setDocument NOTIFY documentChanged)
    Q_PROPERTY(qreal contentY READ contentY WRITE setContentY NOTIFY contentYChanged)
    Q_PROPERTY(qreal topPadding READ topPadding WRITE setTopPadding NOTIFY styleChanged)
    Q_PROPERTY(QFont font READ font WRITE setFont NOTIFY styleChanged)
    // the numbers' size as a share of the font's, on the code's baseline
    Q_PROPERTY(qreal numberScale READ numberScale WRITE setNumberScale NOTIFY styleChanged)
    // 0-based; -1 for none
    Q_PROPERTY(int currentLine READ currentLine WRITE setCurrentLine NOTIFY currentLineChanged)
    // the current line's number, the others', the current line's tint
    Q_PROPERTY(QColor textColour READ textColour WRITE setTextColour NOTIFY styleChanged)
    Q_PROPERTY(QColor dimColour READ dimColour WRITE setDimColour NOTIFY styleChanged)
    Q_PROPERTY(QColor currentColour READ currentColour WRITE setCurrentColour NOTIFY styleChanged)
    Q_PROPERTY(QColor errorColour READ errorColour WRITE setErrorColour NOTIFY styleChanged)
    Q_PROPERTY(QColor warningColour READ warningColour WRITE setWarningColour NOTIFY styleChanged)
    Q_PROPERTY(QColor infoColour READ infoColour WRITE setInfoColour NOTIFY styleChanged)
    // numbers drawn; fault marks show either way
    Q_PROPERTY(bool numbers READ numbers WRITE setNumbers NOTIFY styleChanged)
    // the line whose fault mark is under the pointer, lit (a ring round the
    // lamp, the line tinted in its colour); -1 for none
    Q_PROPERTY(int hotLine READ hotLine WRITE setHotLine NOTIFY hotLineChanged)

public:
    explicit CodeGutter(QQuickItem *parent = nullptr);

    void paint(QPainter *painter) override;

    CodeDocument *document() const { return m_document; }
    void setDocument(CodeDocument *d);
    qreal contentY() const { return m_contentY; }
    void setContentY(qreal v);
    qreal topPadding() const { return m_topPadding; }
    void setTopPadding(qreal v);
    QFont font() const { return m_font; }
    void setFont(const QFont &f);
    qreal numberScale() const { return m_numberScale; }
    void setNumberScale(qreal v);
    int currentLine() const { return m_currentLine; }
    void setCurrentLine(int v);
    QColor textColour() const { return m_text; }
    void setTextColour(const QColor &c);
    QColor dimColour() const { return m_dim; }
    void setDimColour(const QColor &c);
    QColor currentColour() const { return m_current; }
    void setCurrentColour(const QColor &c);
    QColor errorColour() const { return m_error; }
    void setErrorColour(const QColor &c);
    QColor warningColour() const { return m_warning; }
    void setWarningColour(const QColor &c);
    QColor infoColour() const { return m_info; }
    void setInfoColour(const QColor &c);
    bool numbers() const { return m_numbers; }
    void setNumbers(bool v);
    int hotLine() const { return m_hotLine; }
    void setHotLine(int v);

    // the line at a y in the gutter (clamped to the document's lines)
    Q_INVOKABLE int lineAt(qreal y) const;

Q_SIGNALS:
    void documentChanged();
    void contentYChanged();
    void styleChanged();
    void currentLineChanged();
    void hotLineChanged();
    void lineClicked(int line, int modifiers);
    void lineDragged(int line);

protected:
    void mousePressEvent(QMouseEvent *event) override;
    void mouseMoveEvent(QMouseEvent *event) override;
    void mouseReleaseEvent(QMouseEvent *event) override;

private:
    void attach();
    void updateWidth();
    QFont numberFont() const;
    // index of the first block whose bottom is below document y
    int firstBlockBelow(qreal y) const;
    QTextDocument *textDocument() const;

    QPointer<CodeDocument> m_document;
    QPointer<QAbstractTextDocumentLayout> m_layout;
    QList<QMetaObject::Connection> m_links;
    qreal m_contentY = 0;
    qreal m_topPadding = 0;
    QFont m_font;
    qreal m_numberScale = 1;
    int m_currentLine = -1;
    QColor m_text{0xe0, 0xe0, 0xe0};
    QColor m_dim{0x80, 0x80, 0x80};
    QColor m_current{255, 255, 255, 20};
    QColor m_error{0xe0, 0x50, 0x40};
    QColor m_warning{0xe0, 0xb0, 0x40};
    QColor m_info{0x50, 0x90, 0xe0};
    bool m_numbers = true;
    int m_hotLine = -1;
    // the line last told of while a button is held
    int m_heldLine = -1;
};
