// modules/editor/DocLinks.js
.pragma library

// The web addresses in what the hover card shows that is no Markdown: a
// block of code (a docstring sent as plain text is one) and a fault's words.
// Markdown's own are found by its parser (MarkdownInk).
//
//   split(text)       {text, links}: the text with a mark, letters nothing
//                     else uses, where each address was, for a highlighter
//                     that would cut an address up at its "//"
//   join(html, links, colour)   the addresses back in rich text, as links
//   styled(text, colour)        plain text as rich text, its addresses
//                     links; "" when it holds none
//   coded(markdown)   Markdown with each `address` in code made a link too
//
// Only http and https are ever made links.

const ADDRESS = /https?:\/\/[^\s<>"'`\\^{}|\u0000-\u001f]+/gi;
const OPEN = "\uE0F0", SHUT = "\uE0F1", DIGIT = 0xE0F2;

// what follows an address in a sentence is not of it: a full stop, a
// bracket that closes one before it
function trim(url) {
    for (;;) {
        const last = url[url.length - 1];
        if (/[.,;:!?*]/.test(last))
            url = url.slice(0, -1);
        else if (last === ")" && url.split("(").length < url.split(")").length || last === "]" && url.split("[").length < url.split("]").length)
            url = url.slice(0, -1);
        else
            return url;
    }
}
function esc(s) {
    return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
}
function mark(i) {
    return OPEN + String(i).split("").map(d => String.fromCharCode(DIGIT + Number(d))).join("") + SHUT;
}
function split(text) {
    const links = [];
    if (!/https?:/i.test(text))
        return {
            text: text,
            links: links
        };
    // (marks already in the text would be taken for ours)
    return {
        text: text.replace(/[\uE0F0-\uE0FB]/g, "").replace(ADDRESS, found => {
            const url = trim(found);
            links.push(url);
            return mark(links.length - 1) + found.slice(url.length);
        }),
        links: links
    };
}
function join(html, links, colour) {
    if (links.length === 0)
        return html;
    return html.replace(/\uE0F0([\uE0F2-\uE0FB]+)\uE0F1/g, (all, digits) => {
        const url = links[Number(digits.split("").map(c => c.charCodeAt(0) - DIGIT).join(""))] ?? "";
        return "<a href=\"" + esc(url) + "\"><span style=\"color:" + colour + "\">" + esc(url) + "</span></a>";
    });
}
function styled(text, colour) {
    const cut = split(text);
    if (cut.links.length === 0)
        return "";
    return "<div style=\"white-space:pre-wrap\">" + join(esc(cut.text), cut.links, colour) + "</div>";
}
function coded(markdown) {
    return markdown.replace(/(^|[^`\[])`(https?:\/\/[^`\s<>]+)`(?!`)/gi, (all, before, url) => before + "[`" + url + "`](<" + url + ">)");
}
