// plugin/src/markdownink.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "markdownink.h"

#include <QTextBlock>
#include <QTextCursor>
#include <QTextDocument>
#include <QTextList>
#include <QTextTable>

void MarkdownInk::setDocument(QQuickTextDocument *d)
{
    if (d == m_quick)
        return;
    if (m_doc)
        disconnect(m_doc, nullptr, this, nullptr);
    m_quick = d;
    m_doc = d ? d->textDocument() : nullptr;
    if (m_doc)
        connect(m_doc, &QTextDocument::contentsChanged, this, &MarkdownInk::schedule);
    emit documentChanged();
    schedule();
}

void MarkdownInk::setColours(const QVariantMap &c)
{
    if (c == m_colours)
        return;
    m_colours = c;
    emit coloursChanged();
    schedule();
}

// After the change is done (a new text sets the document in several
// steps), once; and not for the change this makes itself.
void MarkdownInk::schedule()
{
    if (m_busy || m_queued)
        return;
    m_queued = true;
    QMetaObject::invokeMethod(this, [this] {
        m_queued = false;
        apply();
    }, Qt::QueuedConnection);
}

QColor MarkdownInk::colour(const char *key) const
{
    const QVariant v = m_colours.value(QString::fromLatin1(key));
    if (v.metaType().id() == QMetaType::QColor)
        return v.value<QColor>();
    const QString s = v.toString();
    return s.isEmpty() ? QColor() : QColor::fromString(s);
}

void MarkdownInk::apply()
{
    if (!m_doc || m_colours.isEmpty())
        return;
    m_busy = true;
    const QColor heading[3] = {colour("heading1"), colour("heading2"), colour("heading3")};
    const QColor strong = colour("strong"), emphasis = colour("emphasis"), link = colour("link"), code = colour("code"),
                 quote = colour("quote"), bullet = colour("bullet"), number = colour("number"), table = colour("table");
    QTextCursor cursor(m_doc);
    cursor.beginEditBlock();
    for (QTextBlock block = m_doc->begin(); block.isValid(); block = block.next()) {
        const QTextBlockFormat bf = block.blockFormat();
        QColor own;
        if (bf.headingLevel() > 0)
            own = heading[qMin(bf.headingLevel(), 3) - 1];
        else if (bf.intProperty(QTextFormat::BlockQuoteLevel) > 0)
            own = quote;
        else if (QTextCursor(block).currentTable())
            own = table;
        // the list's marker is drawn in the block's character colour
        if (QTextList *list = block.textList()) {
            const QColor marker = list->format().style() <= QTextListFormat::ListDisc && list->format().style() >= QTextListFormat::ListSquare
                                      ? bullet
                                      : number;
            if (marker.isValid()) {
                QTextCursor c(block);
                QTextCharFormat f;
                f.setForeground(marker);
                c.mergeBlockCharFormat(f);
            }
        }
        for (auto it = block.begin(); !it.atEnd(); ++it) {
            const QTextFragment frag = it.fragment();
            if (!frag.isValid())
                continue;
            const QTextCharFormat cf = frag.charFormat();
            QColor ink;
            if (cf.isAnchor() && link.isValid())
                ink = link;
            else if (cf.fontFixedPitch() && code.isValid())
                ink = code;
            else if (own.isValid())
                ink = own;
            else if (cf.fontWeight() >= QFont::Bold && strong.isValid())
                ink = strong;
            else if (cf.fontItalic() && emphasis.isValid())
                ink = emphasis;
            if (!ink.isValid() || cf.foreground().color() == ink)
                continue;
            cursor.setPosition(frag.position());
            cursor.setPosition(frag.position() + frag.length(), QTextCursor::KeepAnchor);
            QTextCharFormat f;
            f.setForeground(ink);
            cursor.mergeCharFormat(f);
        }
    }
    cursor.endEditBlock();
    m_busy = false;
}

QString MarkdownInk::colourOf(const QString &text) const
{
    if (!m_doc)
        return {};
    const QTextCursor found = m_doc->find(text);
    if (found.isNull())
        return {};
    QTextCursor at(m_doc);
    // (the format after the first letter of what was found)
    at.setPosition(found.selectionStart() + 1);
    const QBrush b = at.charFormat().foreground();
    return b.style() == Qt::NoBrush ? QString() : b.color().name();
}
