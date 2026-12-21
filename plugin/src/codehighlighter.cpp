// plugin/src/codehighlighter.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "codehighlighter.h"

#include <QColor>
#include <QMetaEnum>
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
    // the base re-highlights when the definition really changes
    setDefinition(definition);
}

void CodeHighlighter::applyFormat(int offset, int length, const KSyntaxHighlighting::Format &format)
{
    if (length <= 0 || !format.isValid() || format.textStyle() == KSyntaxHighlighting::Theme::Normal)
        return;
    const auto it = m_styles.constFind(format.textStyle());
    if (it == m_styles.cend())
        return;
    setFormat(offset, length, it.value());
}
