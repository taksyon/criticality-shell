// plugin/src/markdowntasks.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QList>
#include <QObject>
#include <QString>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

// The boxes of a Markdown text's task lists ("- [ ] rods in"): which there
// are on the page laid out from it, and the text with one of them ticked or
// cleared. Boxes are counted from 0 down the whole text, as
// components/Markdown.qml draws them and says which was pressed.
//
// What is a box is not guessed with a pattern: what looks like one is given
// a sign, the text is cut and laid out as the page is (MarkdownBlocks, Qt's
// parser), and the signs at the head of a list's items are the boxes. So one
// in a block of code is none, and the box pressed is the one that changes.
class MarkdownTasks : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    explicit MarkdownTasks(QObject *parent = nullptr) : QObject(parent) {}

    // `text` with box `box` ticked or cleared: one letter between two
    // brackets, all else as it was (its line ends too). `text` itself when it
    // has no such box, or the box is so already. `html`: as the page took it.
    Q_INVOKABLE static QString toggled(const QString &text, int box, bool on, bool html = false);
    // whether each box of `text` is ticked, in order
    Q_INVOKABLE static QVariantList states(const QString &text, bool html = false);

    struct Box
    {
        // the block of the document laid out from the part
        int block;
        bool on;
    };
    // the boxes of one part of a page (a paragraph of MarkdownBlocks)
    static QList<Box> inPart(const QString &part, bool html);
};
