// plugin/src/markdownhtml.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include "picturebudget.h"

#include <QString>

class QTextDocument;

// The common inline HTML of a Markdown file, for the document reader
// (internal to MarkdownInk): <b>, <i>, <code>, <kbd>, <sup>, <br>,
// <a href>, <img src>, <details>/<summary>, <p align>, <div align>,
// <h1>..<h6>, <table> and their kin, and comments hidden.
//
// Qt's parser is still told to take no HTML, so nothing it reads is ever
// handed to Qt's HTML importer (which fetches pictures and runs style
// sheets). Instead `mark` puts a sign that no file holds (a Unicode
// noncharacter) for the `<` of each tag this knows, the text is laid out
// as Markdown, and `apply` reads those tags back out of the document and
// gives their words the formats they ask for. What the parser made code
// (inline, or a block) keeps its `<` as written, since the parser, not a
// pattern, said it is code. A tag this does not know, or one left open
// where that means nothing, is shown as it was written.
//
// A picture is drawn only from a file on this machine (a path, from the
// Markdown file's folder unless it starts with /, or a file:// URL):
// read whole by this code, at most 16 MiB and 8192 pixels a side, PNG,
// JPEG, GIF, WebP or BMP, through a descriptor opened without blocking,
// so a pipe or a device at the path is never waited on. It is decoded
// at most 2048 pixels a side (no page is drawn wider), and only while the
// page's PictureBudget lasts: past it, the picture is its alt text. Anything else
// (http, a missing file, an SVG, which could name more files) is its alt
// text instead, as a link when its address is http or https, and the
// document never asks the TextEdit to fetch anything.
namespace MarkdownHtml {

// the Markdown with the `<` of each known tag given its sign
QString mark(const QString &md);

// the Markdown with each picture's `![` made a link's `[` and a sign,
// so that `apply` can tell which links were pictures (and any more `!`
// before it signs that are a `!` again once laid out: left as they are,
// `!![` would still be a picture)
QString unpicture(const QString &md);

// The document Qt's parser made of `mark`'s text, with its tags taken
// as tags; pictures from `folder` when relative, while `left` lasts (it
// is spent as they are read). Returns the pictures it drew.
int apply(QTextDocument *doc, const QString &folder, PictureBudget::Allowance &left);

} // namespace MarkdownHtml
