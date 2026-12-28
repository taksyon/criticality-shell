// plugin/src/leadink.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "leadink.h"

#include <QSyntaxHighlighter>
#include <QTextBlock>
#include <QTextDocument>
#include <QTextLayout>

#include <utility>

// (its parent is the document, which can go before the LeadInk does)
class LeadInk::Ink : public QSyntaxHighlighter
{
public:
    Ink(QTextDocument *doc, LeadInk *of) : QSyntaxHighlighter(doc), m_of(of) {}

protected:
    void highlightBlock(const QString &text) override
    {
        if (!m_of || currentBlock().blockNumber() != 0 || m_of->m_length <= 0 || !m_of->m_colour.isValid())
            return;
        const int from = qBound(0, m_of->m_start, int(text.size()));
        setFormat(from, qMin(m_of->m_length, int(text.size()) - from), m_of->m_colour);
    }

private:
    QPointer<LeadInk> m_of;
};

LeadInk::~LeadInk()
{
    delete m_ink;
}

void LeadInk::setDocument(QQuickTextDocument *d)
{
    if (d == m_quick)
        return;
    delete m_ink;
    m_quick = d;
    if (d && d->textDocument())
        m_ink = new Ink(d->textDocument(), this);
    emit documentChanged();
}

void LeadInk::setStart(int n)
{
    if (n == m_start)
        return;
    m_start = n;
    again();
}

void LeadInk::setLength(int n)
{
    if (n == m_length)
        return;
    m_length = n;
    again();
}

void LeadInk::setColour(const QColor &c)
{
    if (c == m_colour)
        return;
    m_colour = c;
    again();
}

void LeadInk::again()
{
    emit changed();
    if (std::exchange(m_queued, true))
        return;
    QMetaObject::invokeMethod(this, [this] {
        m_queued = false;
        if (m_ink)
            m_ink->rehighlightBlock(m_ink->document()->firstBlock());
    }, Qt::QueuedConnection);
}

QVariantList LeadInk::inked() const
{
    QVariantList out;
    if (m_ink)
        for (const QTextLayout::FormatRange &r : m_ink->document()->firstBlock().layout()->formats())
            out.append(QVariant(QVariantList{r.start, r.length, r.format.foreground().color().name()}));
    return out;
}
