// plugin/src/hovertidy.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "hovertidy.h"

#include <QList>
#include <QRegularExpression>
#include <QStringList>

#include <algorithm>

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

// what Markdown would read as marks, as it is
QString plainWords(QString s)
{
    static const QRegularExpression marks(QStringLiteral(R"(([\\*_<\[\]#`]))"));
    return s.replace(marks, QStringLiteral("\\\\1"));
}

// Bash's own help, as bash-language-server sends it: one block of
// "export: export [-fn] [name]", then its words indented by four. The first
// line is how it is written, the options stay a table, the rest is prose.
QList<Part> fromHelp(const QString &help)
{
    static const QRegularExpression first(QStringLiteral(R"(^(\S+): (\1(?=\s|$)[^\n]*)\n)"));
    const auto m = first.match(help);
    if (!m.hasMatch())
        return {};
    QList<Part> out{{true, QStringLiteral("sh"), m.captured(2)}};
    static const QRegularExpression quoted(QStringLiteral(R"(`([^`'\n]+)')"));
    static const QRegularExpression gap(QStringLiteral(R"(\n\s*\n)"));
    const QStringList paragraphs = help.mid(m.capturedEnd()).split(gap, Qt::SkipEmptyParts);
    for (const QString &paragraph : paragraphs) {
        QStringList prose, lines;
        for (QString line : paragraph.split(u'\n')) {
            if (line.startsWith(QLatin1String("    ")))
                line.remove(0, 4);
            // (a line further in begins the table, which goes to the end)
            if (!lines.isEmpty() || line.startsWith(u' '))
                lines << line;
            else
                prose << line;
        }
        QString text, said = prose.join(u'\n');
        qsizetype at = 0;
        for (auto it = quoted.globalMatch(said); it.hasNext();) {
            const auto q = it.next();
            text += plainWords(said.mid(at, q.capturedStart() - at)) + u'`' + q.captured(1) + u'`';
            at = q.capturedEnd();
        }
        text += plainWords(said.mid(at));
        // "Options:", "Exit Status:"
        static const QRegularExpression title(QStringLiteral(R"(^([A-Z][\w ]{2,30}:)[ \t]*(\n|$))"));
        text.replace(title, QStringLiteral("**\\1** "));
        if (!text.trimmed().isEmpty())
            out.append({false, QString(), text.trimmed()});
        if (!lines.isEmpty())
            out.append({true, QStringLiteral("text"), lines.join(u'\n')});
    }
    return out;
}

// CMake's manual, as neocmakelsp sends it: reStructuredText. What is
// indented and not under a directive or a term is how a command is written.
QList<Part> fromManual(const QString &rst)
{
    static const QRegularExpression directive(QStringLiteral(R"(^\.\. ([\w-]+)::[ \t]*(.*)$)"));
    static const QRegularExpression option(QStringLiteral(R"(^:[\w-]+:)"));
    static const QRegularExpression underline(QStringLiteral(R"(^([\^\-"=~])\1{2,}$)"));
    static const QRegularExpression role(QStringLiteral(R"(:[a-z][\w:-]*:`((?:[^`<\\]|\\.)*?)[ \t]*(?:<[^`>]*>)?`)"));
    static const QRegularExpression literal(QStringLiteral("``([^`]+)``"));
    static const QRegularExpression term(QStringLiteral("^``[^`]+``[^.]*$"));
    static const QRegularExpression gap(QStringLiteral(R"(\n[ \t]*\n)"));
    const auto inlined = [](QString s) {
        // (one in a list's item, and the marks that announce an example)
        static const QRegularExpression since(QStringLiteral(R"(\.\. version(added|changed)::[ \t]*([\d.]+))"));
        static const QRegularExpression announced(QStringLiteral(R"(::(?=\s*$))"), QRegularExpression::MultilineOption);
        for (auto m = since.match(s); m.hasMatch(); m = since.match(s))
            s.replace(m.capturedStart(), m.capturedLength(),
                      (m.captured(1) == u"added" ? QStringLiteral("*Since CMake %1.*") : QStringLiteral("*Changed in CMake %1.*")).arg(m.captured(2)));
        for (auto m = role.match(s); m.hasMatch(); m = role.match(s))
            s.replace(m.capturedStart(), m.capturedLength(), u'`' + m.captured(1).remove(u'\\') + u'`');
        s.replace(literal, QStringLiteral("`\\1`"));
        s.replace(announced, QStringLiteral(":"));
        return s;
    };
    const auto indentOf = [](const QString &line) {
        qsizetype k = 0;
        while (k < line.size() && line.at(k) == u' ')
            ++k;
        return k;
    };
    QList<Part> out;
    const auto prose = [&](const QString &text) {
        if (!text.trimmed().isEmpty())
            out.append({false, QString(), inlined(text)});
    };
    const auto code = [&](QStringList lines) {
        qsizetype least = 1000;
        for (const QString &l : std::as_const(lines)) {
            if (!l.trimmed().isEmpty())
                least = std::min(least, indentOf(l));
        }
        for (QString &l : lines)
            l.remove(0, std::min(least, l.size()));
        const QString text = lines.join(u'\n');
        if (text.trimmed().isEmpty())
            return;
        // (a blank line in an example does not end it)
        if (!out.isEmpty() && out.last().code)
            out.last().text += QStringLiteral("\n\n") + text;
        else
            out.append({true, QStringLiteral("cmake"), text});
    };
    // how far in prose may stand, and whether an example was announced
    qsizetype inside = 0;
    bool example = false;
    const QStringList paragraphs = QString(rst).remove(u'\r').split(gap, Qt::SkipEmptyParts);
    for (const QString &paragraph : paragraphs) {
        QStringList lines = paragraph.split(u'\n');
        while (!lines.isEmpty() && lines.first().trimmed().isEmpty())
            lines.removeFirst();
        if (lines.isEmpty())
            continue;
        const qsizetype indent = indentOf(lines.first());
        const QString head = lines.first().trimmed();
        if (indent < inside || (indent == 0 && inside == 0)) {
            inside = indent;
            example = false;
        }
        if (const auto m = directive.match(head); m.hasMatch()) {
            const QString what = m.captured(1), given = m.captured(2);
            lines.removeFirst();
            inside = indent + 2;
            example = what == u"code-block" || what == u"parsed-literal";
            if (what == u"signature") {
                QStringList written{given};
                while (!lines.isEmpty() && !option.match(lines.first().trimmed()).hasMatch())
                    written << lines.takeFirst().trimmed();
                written.removeAll(QString());
                code(written);
                lines.clear();
            } else if (what == u"versionadded" || what == u"versionchanged") {
                for (QString &l : lines)
                    l = l.trimmed();
                prose((what == u"versionadded" ? QStringLiteral("*Since CMake %1.* ") : QStringLiteral("*Changed in CMake %1.* ")).arg(given)
                      + lines.join(u'\n'));
            } else if (what == u"note" || what == u"warning") {
                for (QString &l : lines)
                    l = l.trimmed();
                prose((what == u"note" ? QStringLiteral("**Note:** ") : QStringLiteral("**Warning:** ")) + given + u' ' + lines.join(u'\n'));
            } else if (example) {
                while (!lines.isEmpty() && option.match(lines.first().trimmed()).hasMatch())
                    lines.removeFirst();
                code(lines);
            }
            continue;
        }
        // (further in, a term or a list is still one)
        if (!example && indent > inside && (head.startsWith(QLatin1String("``")) || head.startsWith(QLatin1String("* "))))
            inside = indent;
        if (example || indent > inside) {
            code(lines);
            continue;
        }
        if (lines.size() > 1 && underline.match(lines.at(1).trimmed()).hasMatch()) {
            // (what stood under this one is the signature, at the top)
            if (head != u"Synopsis")
                prose(QStringLiteral("**%1**").arg(head));
            lines.remove(0, 2);
        } else if (lines.size() > 1 && indentOf(lines.at(1)) > indent && term.match(head).hasMatch()) {
            // a term and what it means
            inside = indentOf(lines.at(1));
            QStringList means;
            for (qsizetype k = 1; k < lines.size(); ++k) {
                const auto d = directive.match(lines.at(k).trimmed());
                if (!d.hasMatch())
                    means << lines.at(k).trimmed();
                else if (d.captured(1) == u"versionadded")
                    means << QStringLiteral("*Since CMake %1.*").arg(d.captured(2));
            }
            prose(QStringLiteral("%1: %2").arg(head, means.join(u' ')));
            continue;
        }
        for (QString &l : lines)
            l = l.trimmed();
        prose(lines.join(u'\n'));
    }
    // how it is written comes first
    for (qsizetype k = 1; k < out.size(); ++k) {
        if (out.at(k).code) {
            out.move(k, 0);
            break;
        }
    }
    return out;
}

// nil: "`builtins.map`", its type in a line of its own, then how it is
// called and its words, whose links are Nix's manual's own
QString fromNil(QString s)
{
    static const QRegularExpression head(QStringLiteral(R"(^`(builtins\.[^`\n]+)`\n`([^`\n]+)`\n\n(?:`(\1[^`\n]*)`\n)?)"));
    static const QRegularExpression link(QStringLiteral(R"(\]\(@docroot@/([^)\s#]+)\.md)"));
    const auto m = head.match(s);
    if (m.hasMatch()) {
        QString written = m.captured(3).isEmpty() ? m.captured(1) : m.captured(3);
        if (m.captured(2) != u"?")
            written += QStringLiteral("\n# ") + m.captured(2);
        s.replace(0, m.capturedLength(), QStringLiteral("```nix\n%1\n```\n\n").arg(written));
    }
    s.replace(link, QStringLiteral("](https://nix.dev/manual/nix/latest/\\1.html"));
    return s;
}

// rust-analyzer makes a link of the standard library's docs from where the
// item is written, not where it is documented, and resolves the docs' own
// relative links from there too. So a link out of core::macros::builtin to
// the Reference ("../../../reference/attributes/derive.html", written for
// core/prelude/v1) came out as .../core/macros/reference/attributes/
// derive.html: a page that is not there. One in six of its links were so
// (72 of 428 looked at, rust-analyzer 1.101). The ones put right here, each
// kind seen to be there afterwards (tools/check-hover-links.py):
//  - a book under a crate: .../core/macros/reference/... is /reference/...
//  - a crate under a crate: .../alloc/std/fmt/ is /std/fmt/, and
//    .../core/alloc/vec/ is the alloc crate's (core::alloc has no vec)
//  - a macro in the module it is written in: .../core/macros/builtin/
//    macro.concat.html is /core/macro.concat.html
//  - core::iter's private modules, where a relative link goes astray
QString rustLinks(QString s)
{
    static const QRegularExpression link(
        QStringLiteral(R"((https://doc\.rust-lang\.org/(?:(?:stable|beta|nightly|\d+\.\d+(?:\.\d+)?)/)?)([^\s)\]>"'`#]+))"));
    static const QRegularExpression book(QStringLiteral(
        R"(/((?:book|nomicon|reference|rust-by-example|cargo|rustc|rustdoc|edition-guide|unstable-book|error_codes|embedded-book|style-guide)/.*)$)"));
    static const QRegularExpression macro(QStringLiteral(R"(^(core|std|alloc)/macros/(?:builtin/)?(macro\.[^/]+)$)"));
    static const QRegularExpression local(QStringLiteral(R"(^std/thread/local/(macro\.[^/]+)$)"));
    static const QRegularExpression iter(QStringLiteral(R"(^core/iter/(?:adapters|traits|sources)/[^/]+/)"));
    static const QStringList ofAlloc{QStringLiteral("borrow"),      QStringLiteral("boxed"), QStringLiteral("rc"),    QStringLiteral("string"),
                                     QStringLiteral("vec"),         QStringLiteral("task"),  QStringLiteral("sync"),  QStringLiteral("collections"),
                                     QStringLiteral("fmt"),         QStringLiteral("slice"), QStringLiteral("str"),   QStringLiteral("ffi")};
    QString out;
    qsizetype from = 0;
    auto it = link.globalMatch(s);
    while (it.hasNext()) {
        const auto m = it.next();
        QString path = m.captured(2);
        const auto b = book.match(path);
        if (b.hasMatch()) {
            path = b.captured(1);
        } else {
            QStringList segs = path.split(u'/');
            qsizetype crate = 0;
            for (qsizetype i = segs.size() - 2; i > 0; --i) {
                if (segs.at(i) == u"std" || segs.at(i) == u"core") {
                    crate = i;
                    break;
                }
            }
            if (crate == 0 && segs.size() > 3 && (segs.at(0) == u"core" || segs.at(0) == u"std") && segs.at(1) == u"alloc"
                && ofAlloc.contains(segs.at(2)))
                crate = 1;
            path = segs.mid(crate).join(u'/');
            path.replace(macro, QStringLiteral("\\1/\\2"));
            path.replace(local, QStringLiteral("std/\\1"));
            path.replace(iter, QStringLiteral("core/iter/"));
        }
        out += QStringView(s).mid(from, m.capturedStart(2) - from) + path;
        from = m.capturedEnd(2);
    }
    if (from == 0)
        return s;
    return out + QStringView(s).mid(from);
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
    if (languageId == u"cmake" && !text.trimmed().isEmpty() && !text.contains(QLatin1String("```"))) {
        QList<Part> manual = fromManual(text);
        for (Part &p : manual) {
            if (!p.code)
                p.text = smallHeadings(p.text);
        }
        out.markdown = true;
        out.text = join(manual);
        return out;
    }
    out.markdown = markdown;
    if (languageId == u"rust")
        text = rustLinks(text);
    if (!markdown) {
        out.text = text.trimmed();
        return out;
    }
    if (languageId == u"nix")
        text = fromNil(text);
    // csharp-ls: ``System.Collections.Generic.List`1``, with how many types
    // it takes
    static const QRegularExpression arity(QStringLiteral(R"(``([\w.]+)`+\d+([\w.]*)``)"));
    if (languageId == u"csharp")
        text.replace(arity, QStringLiteral("`\\1\\2`"));
    QList<Part> parts = cut(text);
    if (languageId == u"shellscript" && parts.size() == 1 && parts.first().code) {
        const QList<Part> help = fromHelp(parts.first().text);
        if (!help.isEmpty())
            parts = help;
    }
    // gopls: a type written out, with no fence round it
    static const QRegularExpression goType(QStringLiteral(R"(^(?:(?:<-\s*)?chan|map|struct|interface|func)\b)"));
    if (languageId == u"go" && parts.size() == 1 && !parts.first().code && goType.match(parts.first().text).hasMatch())
        parts.first() = {true, QStringLiteral("go"), parts.first().text};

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
        // (clangd takes a header no build names for this)
        if (cFamily && p.code && p.lang == u"objective-cpp")
            p.lang = QStringLiteral("cpp");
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
