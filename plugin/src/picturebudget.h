// plugin/src/picturebudget.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QObject>
#include <QtQml/qqmlregistration.h>

// The pictures one document may draw, shared by the MarkdownInk of each
// of its paragraphs (components/Markdown.qml makes one per page): 64
// files read and 8192 x 8192 pixels decoded in all, at the size each file
// says. Each paragraph takes what it drew as it is laid out and gives it
// back when it is laid out again or goes; past the budget a picture is
// its alt text, so a file of a thousand pictures is laid out at once.
class PictureBudget : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(int pictures READ pictures NOTIFY changed)
    Q_PROPERTY(double pixels READ pixels NOTIFY changed)
    Q_PROPERTY(int refused READ refused NOTIFY changed)

public:
    // What a page may still draw, or, after MarkdownHtml::apply, what a
    // paragraph took: the pictures read (every file opened counts, drawn
    // or not, so a file of a thousand pictures is not read a thousand
    // times) and their pixels at the size the file says, since decoding
    // them is the cost; `refused` counts those not drawn for want of
    // either.
    struct Allowance {
        int pictures = 0;
        qint64 pixels = 0;
        int refused = 0;
    };

    static constexpr int kMostPictures = 64;
    static constexpr qint64 kMostPixels = qint64(8192) * 8192;

    explicit PictureBudget(QObject *parent = nullptr) : QObject(parent) {}

    // files read, pixels decoded, and pictures not drawn for want of
    // either, by every paragraph as it stands
    int pictures() const { return m_used.pictures; }
    double pixels() const { return double(m_used.pixels); }
    int refused() const { return m_used.refused; }

    // what is left, for a paragraph to spend
    Allowance left() const;
    // what a paragraph spent, and what it gives back
    void take(const Allowance &spent);
    void give(const Allowance &spent);

signals:
    void changed();

private:
    Allowance m_used;
};
