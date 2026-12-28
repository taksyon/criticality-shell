// plugin/src/codehighlighter.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "codehighlighter.h"

#include <QColor>
#include <QMetaEnum>
#include <algorithm>
#include <utility>
#include <KSyntaxHighlighting/Definition>
#include <KSyntaxHighlighting/Format>
#include <KSyntaxHighlighting/Theme>

namespace criticality {
KSyntaxHighlighting::Repository &syntaxRepository()
{
    static KSyntaxHighlighting::Repository repository;
    return repository;
}
} // namespace criticality

namespace {

QColor colourOf(const QVariant &v)
{
    if (v.metaType().id() == QMetaType::QColor)
        return v.value<QColor>();
    if (v.metaType().id() == QMetaType::QString)
        return QColor::fromString(v.toString());
    return QColor();
}

} // namespace

CodeHighlighter::CodeHighlighter(QTextDocument *document) : KSyntaxHighlighting::SyntaxHighlighter(document)
{
    setTheme(criticality::syntaxRepository().defaultTheme(KSyntaxHighlighting::Repository::DarkTheme));
}

void CodeHighlighter::setStyles(const QVariantMap &styles)
{
    if (styles == m_styleMap)
        return;
    m_styleMap = styles;
    m_styles.clear();
    const QMetaEnum names = QMetaEnum::fromType<KSyntaxHighlighting::Theme::TextStyle>();
    for (auto it = styles.cbegin(); it != styles.cend(); ++it) {
        bool ok = false;
        const int style = names.keyToValue(it.key().toLatin1().constData(), &ok);
        // lower-case keys are the marks' colours (CodeMarks), not styles
        if (!ok || style == KSyntaxHighlighting::Theme::Normal)
            continue;
        const QVariant &v = it.value();
        QTextCharFormat format;
        QColor colour;
        if (v.metaType().id() == QMetaType::QVariantMap) {
            const QVariantMap m = v.toMap();
            colour = colourOf(m.value(QStringLiteral("colour"), m.value(QStringLiteral("color"))));
            if (m.value(QStringLiteral("bold")).toBool())
                format.setFontWeight(QFont::Bold);
            if (m.value(QStringLiteral("italic")).toBool())
                format.setFontItalic(true);
        } else {
            colour = colourOf(v);
        }
        if (colour.isValid())
            format.setForeground(colour);
        if (format.propertyCount() > 0)
            m_styles.insert(style, format);
    }
    rehighlight();
}

void CodeHighlighter::setSyntax(const KSyntaxHighlighting::Definition &definition)
{
    m_functions.setLanguage(definition.isValid() ? definition.name() : QString());
    // the base re-highlights when the definition really changes
    setDefinition(definition);
}

void CodeHighlighter::highlightBlock(const QString &text)
{
    const auto function = m_styles.constFind(KSyntaxHighlighting::Theme::Function);
    if (!m_functions.active() || function == m_styles.cend()) {
        m_line.clear();
        KSyntaxHighlighting::SyntaxHighlighter::highlightBlock(text);
        return;
    }
    m_line.fill(0, text.size());
    KSyntaxHighlighting::SyntaxHighlighter::highlightBlock(text);
    m_names.clear();
    m_functions.find(text, m_line, m_names);
    for (const CodeFunctions::Span &name : std::as_const(m_names))
        setFormat(name.offset, name.length, function.value());
}

void CodeHighlighter::applyFormat(int offset, int length, const KSyntaxHighlighting::Format &format)
{
    if (length <= 0 || !format.isValid())
        return;
    int style = format.textStyle();
    if (m_functions.isMethodStyle(style)) {
        style = KSyntaxHighlighting::Theme::Function;
        // its dot comes with it
        if (length > 1 && currentBlock().text().at(offset) == u'.') {
            ++offset;
            --length;
        }
    }
    if (!m_line.isEmpty()) {
        quint8 mark = quint8(style);
        if (style == KSyntaxHighlighting::Theme::Normal && m_functions.isProse(format.name()))
            mark = CodeFunctions::Barred;
        const qsizetype end = qMin<qsizetype>(m_line.size(), qsizetype(offset) + length);
        std::fill(m_line.begin() + qMin<qsizetype>(offset, end), m_line.begin() + end, mark);
    }
    if (style == KSyntaxHighlighting::Theme::Normal)
        return;
    const auto it = m_styles.constFind(style);
    if (it == m_styles.cend())
        return;
    setFormat(offset, length, it.value());
}
