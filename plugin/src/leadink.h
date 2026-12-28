// plugin/src/leadink.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QColor>
#include <QObject>
#include <QPointer>
#include <QQuickTextDocument>
#include <QtQml/qqmlregistration.h>

class QTextDocument;

// One run of letters on the first line of a plain text being typed, in a
// colour of its own: the slash command at the head of a message to Claude
// (modules/assistant/MessageBox.qml), which a TextEdit of plain text has no
// way to colour from QML.
//
// The colour is laid over the line's own layout (QSyntaxHighlighter), so
// neither the text nor what can be undone is touched, and only the first
// line is ever looked at. `length` 0 colours nothing.
class LeadInk : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QQuickTextDocument *document READ document WRITE setDocument NOTIFY documentChanged)
    // where the run begins on the first line, and how many letters it has
    Q_PROPERTY(int start READ start WRITE setStart NOTIFY changed)
    Q_PROPERTY(int length READ length WRITE setLength NOTIFY changed)
    Q_PROPERTY(QColor colour READ colour WRITE setColour NOTIFY changed)

public:
    explicit LeadInk(QObject *parent = nullptr) : QObject(parent) {}
    ~LeadInk() override;

    QQuickTextDocument *document() const { return m_quick; }
    void setDocument(QQuickTextDocument *d);
    int start() const { return m_start; }
    void setStart(int n);
    int length() const { return m_length; }
    void setLength(int n);
    QColor colour() const { return m_colour; }
    void setColour(const QColor &c);
    // the runs coloured on the first line as it is laid out now, each
    // [start, length, colour]: what the rig reads
    Q_INVOKABLE QVariantList inked() const;

signals:
    void documentChanged();
    void changed();

private:
    class Ink;
    // the line laid out again, once however many of them changed and never
    // inside the change: the TextEdit says its text changed when its layout
    // has, and these are bound to the text
    void again();

    QPointer<QQuickTextDocument> m_quick;
    QPointer<Ink> m_ink;
    int m_start = 0;
    int m_length = 0;
    QColor m_colour;
    bool m_queued = false;
};
