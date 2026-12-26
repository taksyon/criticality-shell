// plugin/src/hovertidy.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "hovertidy.h"

#include <QList>
#include <QRegularExpression>
#include <QStringList>

namespace criticality {

namespace {

constexpr int MaxLetters = 16000;

struct Part
{
    bool code = false;
    QString lang;
    QString text;
};

// the text cut at its fences (one never closed runs to the end)
QList<Part> cut(const QString &md)
{
    static const QRegularExpression open(QStringLiteral(R"(^[ ]{0,3}(`{3,}|~{3,})\s*([^`\n]*)$)"));
    QList<Part> out;
    QStringList held;
    QString close, lang;
    const auto prose = [&] {
        const QString text = held.join(u'\n').trimmed();
        if (!text.isEmpty())
            out.append({false, QString(), text});
        held.clear();
    };
    const QStringList lines = md.split(u'\n');
    for (const QString &line : lines) {
        if (close.isEmpty()) {
            const auto m = open.match(line);
            if (m.hasMatch()) {
                prose();
                close = m.captured(1);
                lang = m.captured(2).trimmed();
                continue;
            }
        } else if (line.trimmed().startsWith(close) && line.trimmed().count(close.at(0)) == line.trimmed().size()) {
            out.append({true, lang, held.join(u'\n')});
            held.clear();
            close.clear();
            continue;
        }
        held << line;
    }
    if (close.isEmpty())
        prose();
    else
        out.append({true, lang, held.join(u'\n')});
    return out;
}

QString join(const QList<Part> &parts)
{
    QStringList out;
    for (const Part &p : parts) {
        if (p.code) {
            QString code = p.text;
            while (code.endsWith(u'\n') || code.endsWith(u' '))
                code.chop(1);
            while (code.startsWith(u'\n'))
                code.remove(0, 1);
            if (code.trimmed().isEmpty())
                continue;
            // (a fence longer than any in the code)
            QString mark = QStringLiteral("```");
            while (code.contains(mark))
                mark += u'`';
            out << mark + p.lang + u'\n' + code + u'\n' + mark;
        } else if (!p.text.trimmed().isEmpty()) {
            out << p.text;
        }
    }
    return out.join(QStringLiteral("\n\n"));
}

// TypeScript's marks, as deno passes them on (*@param* `name` — what it is;
// {@link name}), written as doxygen's
QString asDoxygen(QString s)
{
    static const QRegularExpression starred(QStringLiteral(R"(^[ \t]*\*@(\w+)\*[ \t]*(?:(`[^`\n]+`)[ \t]+— |— )?)"), QRegularExpression::MultilineOption);
    static const QRegularExpression curly(QStringLiteral(R"(\{@link(?:code|plain)?[ \t]+([^}\s|]+)[^}]*\})"));
    s.replace(starred, QStringLiteral("@\\1 \\2 "));
    s.replace(curly, QStringLiteral("`\\1`"));
    return s;
}

// doxygen's marks, as a server that does not read them passes them on
QString undoxygen(QString s)
{
    static const QRegularExpression dropped(
        QStringLiteral(R"(^[ \t]*[@\\](?:ingroup|headerfile|addtogroup|defgroup|file|internal|nosubgrouping|relates|relatesalso)\b.*$|^[ \t]*[@\\][{}][ \t]*$)"),
        QRegularExpression::MultilineOption);
    static const QRegularExpression link(QStringLiteral(R"(\\?<a\s[^>]*>([^<\\]*)\\?</a\\?>)"));
    static const QRegularExpression param(
        QStringLiteral(R"(^[ \t]*[@\\]t?param(?:\[[^\]]*\])?[ \t]+(\S+)[ \t]*(.*)$)"), QRegularExpression::MultilineOption);
    static const QRegularExpression returns(QStringLiteral(R"(^[ \t]*[@\\](?:return|returns|result)\b[ \t]*(.*)$)"),
                                            QRegularExpression::MultilineOption);
    static const QRegularExpression throws(QStringLiteral(R"(^[ \t]*[@\\](?:throws?|exception)[ \t]+(\S+)[ \t]*(.*)$)"),
                                           QRegularExpression::MultilineOption);
    static const QRegularExpression named(QStringLiteral(R"(^[ \t]*[@\\](note|warning|attention|deprecated|pre|post|since|see|sa|remark|remarks|bug|todo|example|default)\b[ \t]*)"),
                                          QRegularExpression::MultilineOption);
    static const QRegularExpression word(QStringLiteral(R"([@\\]([cpae]|em|ref)[ \t]+([^\s,;]+?)(?=[\s,;]|[.)](?:\s|$)|$))"),
                                         QRegularExpression::MultilineOption);
    static const QRegularExpression plain(QStringLiteral(R"([@\\](?:brief|short|details|par|li|arg)\b[ \t]*)"));
    static const QRegularExpression percent(QStringLiteral(R"((^|[\s(])%(?=[A-Za-z_]))"));
    s.remove(dropped);
    s.replace(link, QStringLiteral("\\1"));
    // (clangd ends a line of the source hard where it takes it for one of
    // a list: in the middle of a sentence it is not)
    static const QRegularExpression hard(QStringLiteral(R"((?<=[a-z,]) {2,}\n(?=[a-z]))"));
    s.replace(hard, QStringLiteral("\n"));
    // (a run of parameters is a list, apart from the words before it)
    const auto unescaped = [](QString name) { return name.remove(u'\\').remove(u'`'); };
    QStringList out;
    bool inList = false;
    const QStringList lines = s.split(u'\n');
    for (const QString &line : lines) {
        auto m = param.match(line);
        const bool thrown = !m.hasMatch() && (m = throws.match(line)).hasMatch();
        QString item;
        if (m.hasMatch()) {
            item = QStringLiteral("* %1`%2`: %3").arg(thrown ? QStringLiteral("throws ") : QString(), unescaped(m.captured(1)), m.captured(2));
        } else if ((m = returns.match(line)).hasMatch()) {
            item = QStringLiteral("* returns ") + m.captured(1);
        }
        if (!item.isEmpty()) {
            // (its blank lines go: a list closely set)
            while (inList && out.constLast().trimmed().isEmpty())
                out.removeLast();
            if (!inList)
                out << QString();
            inList = true;
            out << item;
            continue;
        }
        if (inList && !line.trimmed().isEmpty() && out.constLast().trimmed().isEmpty())
            inList = false;
        out << line;
    }
    s = out.join(u'\n');
    qsizetype at = 0;
    for (auto m = named.match(s, at); m.hasMatch(); m = named.match(s, at)) {
        const QString w = m.captured(1);
        const QString said = w == u"see" || w == u"sa" ? QStringLiteral("See ")
                             : w == u"since"           ? QStringLiteral("Since ")
                                                       : QStringLiteral("**%1:** ").arg(w.at(0).toUpper() + w.mid(1));
        s.replace(m.capturedStart(), m.capturedLength(), said);
        at = m.capturedStart() + said.size();
    }
    s.replace(word, QStringLiteral("`\\2`"));
    s.remove(plain);
    s.replace(percent, QStringLiteral("\\1"));
    return s;
}

// a Markdown heading is far too big for a card: a line in bold
QString smallHeadings(QString s)
{
    static const QRegularExpression heading(QStringLiteral(R"(^[ ]{0,3}#{1,6}[ \t]+(.+?)[ \t]*#*$)"), QRegularExpression::MultilineOption);
    static const QRegularExpression rule(QStringLiteral(R"(^[ ]{0,3}(?:-{3,}|\*{3,}|_{3,})[ \t]*$)"), QRegularExpression::MultilineOption);
    s.replace(rule, QString());
    s.replace(heading, QStringLiteral("\n**\\1**\n"));
    static const QRegularExpression gaps(QStringLiteral("\n{3,}"));
    s.replace(gaps, QStringLiteral("\n\n"));
    return s.trimmed();
}

// the words of a Markdown link or emphasis, alone
QString bare(QString s)
{
    static const QRegularExpression link(QStringLiteral(R"(\[([^\]]*)\]\([^)]*\))"));
    s.replace(link, QStringLiteral("\\1"));
    s.remove(u'*');
    s.remove(u'`');
    return s.simplified();
}

} // namespace

Hover tidyHover(const QString &given, bool markdown, const QString &languageId)
{
    Hover out;
    QString text = given;
    if (text.size() > MaxLetters) {
        qsizetype at = text.lastIndexOf(QLatin1String("\n\n"), MaxLetters);
        text.truncate(at > MaxLetters / 2 ? at : MaxLetters);
        text += QStringLiteral("\n\n…");
        // (cut inside a block of code: closed)
        if (markdown && text.count(QLatin1String("```")) % 2)
            text.insert(text.size() - 1, QStringLiteral("\n```\n\n"));
    }
    out.markdown = markdown;
    if (!markdown) {
        out.text = text.trimmed();
        return out;
    }
    QList<Part> parts = cut(text);

    // jdtls: "Source: *Java 25 (module: java.base)*"
    static const QRegularExpression from(QStringLiteral(R"((?:^|\n)Source:[ \t]*([^\n]+)\s*$)"));
    if (!parts.isEmpty() && !parts.last().code) {
        const auto m = from.match(parts.last().text);
        if (m.hasMatch()) {
            out.source = bare(m.captured(1));
            parts.last().text.truncate(m.capturedStart());
        }
    }
    // clangd: "### function `sort`", "provided by `<algorithm>`", the
    // result, the parameters, the words, and the signature last of all
    static const QRegularExpression provided(QStringLiteral(R"(^provided by `?([^`\n]+)`?[ \t]*$)"), QRegularExpression::MultilineOption);
    static const QRegularExpression title(QStringLiteral(R"(^### [^\n]*`[^\n]*$)"), QRegularExpression::MultilineOption);
    static const QRegularExpression result(QStringLiteral(R"(^→ [^\n]*$)"), QRegularExpression::MultilineOption);
    if (!parts.isEmpty() && !parts.first().code && parts.first().text.startsWith(QLatin1String("### "))) {
        const auto m = provided.match(parts.first().text);
        if (m.hasMatch()) {
            out.source = m.captured(1);
            parts.first().text.remove(m.capturedStart(), m.capturedLength());
        }
        if (parts.size() > 1 && parts.last().code) {
            parts.first().text.remove(title);
            parts.first().text.remove(result);
            parts.move(parts.size() - 1, 0);
        }
    }
    // rust-analyzer: the module alone in a block, then the signature
    static const QRegularExpression path(QStringLiteral(R"(^\s*[\w:<>]+\s*$)"));
    if (parts.size() > 1 && parts.at(0).code && parts.at(1).code && parts.at(0).lang == u"rust" && path.match(parts.at(0).text).hasMatch()) {
        out.source = parts.takeFirst().text.trimmed();
    }
    const bool cFamily = languageId == u"c" || languageId == u"cpp";
    const bool script = languageId.startsWith(QLatin1String("javascript")) || languageId.startsWith(QLatin1String("typescript"));
    for (Part &p : parts) {
        if (p.code)
            continue;
        if (cFamily)
            p.text = undoxygen(p.text);
        else if (script)
            p.text = undoxygen(asDoxygen(p.text));
        // (rustdoc's link to a name, which rust-analyzer could not follow)
        static const QRegularExpression unlinked(QStringLiteral(R"(\[(`[^`\]\n]+`)\](?![\[(:]))"));
        p.text.replace(unlinked, QStringLiteral("\\1"));
        p.text = smallHeadings(p.text);
    }
    out.text = join(parts);
    return out;
}

bool hoverLacks(const Hover &server)
{
    if (server.text.isEmpty())
        return true;
    if (!server.markdown)
        return false;
    bool prose = false, code = false;
    for (const Part &p : cut(server.text)) {
        prose = prose || !p.code;
        code = code || p.code;
    }
    return !prose || !code;
}

Hover mergeHover(const Hover &server, const WordDoc &words, const QString &languageId, bool constant)
{
    if (words.text.isEmpty())
        return server;
    const Hover own{words.text, true, words.source};
    if (server.text.isEmpty())
        return own;
    const QList<Part> said = cut(server.markdown ? server.text : QString());
    bool prose = !server.markdown, code = false;
    QString first;
    for (const Part &p : said) {
        prose = prose || !p.code;
        code = code || p.code;
        if (!p.code && first.isEmpty())
            first = p.text;
    }
    if (constant && !code)
        return own;
    if (languageId == u"qml") {
        if (!server.markdown || own.text.contains(first))
            return own;
        Hover both = own;
        both.text = own.text + QStringLiteral("\n\n") + server.text;
        return both;
    }
    if (prose)
        return server;
    // the bare signature, and the shell's words on it without theirs
    QList<Part> mine = cut(own.text);
    if (!mine.isEmpty() && mine.first().code)
        mine.removeFirst();
    Hover both = server;
    both.text = server.text + QStringLiteral("\n\n") + join(mine);
    if (both.source.isEmpty())
        both.source = own.source;
    return both;
}

} // namespace criticality
