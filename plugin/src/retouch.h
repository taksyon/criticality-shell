// plugin/src/retouch.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QColor>
#include <QImage>
#include <QList>
#include <QPair>
#include <QPointF>
#include <QQuickPaintedItem>
#include <QRect>
#include <QSize>
#include <QString>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

#include <algorithm>

// The darkroom's retouching desk: a picture (a screenshot) with marks drawn
// over it. The item shows the picture, fitted to its own size, and takes
// the pointer while a tool is in hand:
//
//   pen        a freehand line. With `smart`, held still at its end it
//              turns into what it was drawn as: a straight line, an
//              arrow (a line with a head scribbled at its end), a
//              rectangle or an ellipse (a closed loop). A line's end
//              then follows the pointer until it is let go
//   line       a straight one (Shift: in 15 degree steps)
//   measure    a line between two stops with its length on it, in the
//              picture's own pixels; its ends go to whole ones. A mark like
//              the line: the figure follows as an end is pulled
//   arrow      a line with a head at the end you drag to
//   rect       a rectangle (Shift: a square); filled with `fill`
//   ellipse    an ellipse (Shift: a circle); filled with `fill`
//   highlight  a see-through block of the colour
//   blur       what is under the rectangle, blurred beyond reading
//   pixelate   the same, in coarse blocks
//   spotlight  everything outside the rectangle dimmed (with more than
//              one, everything outside them all)
//   text       click, type, Enter (Shift+Enter: a new line; Esc: drop it)
//   textbox    drag out a box and type: the text wraps inside it, and the
//              box grows down to hold what is typed (up, at the foot of
//              the picture, while there is room). With `fill` the box
//              is the colour and its text black or white; else only the
//              text is drawn. A click makes a box of one line. Keys as
//              for text, and the arrows, Home, End and Delete too; its
//              handles resize it while it is typed in. Its text is
//              selected with a drag, a double click (a word), Shift and
//              those keys, or Ctrl+A, and copied, cut and pasted
//   marker     a numbered disc at each click: 1, 2, 3, ...
//   crop       drag out what to keep
//   select     click a mark to pick it up: drag moves it, the handles
//              round it resize it (Shift: in proportion; a line's ends
//              in 15 degree steps), remove() takes it off, and a new
//              colour, weight or fill is given to it (tint(), weigh()
//              and refill() give it the one in hand). Each is a change
//              for undo, and undo and redo leave it picked up
//              The mark picked up can also be duplicated, copied (to be
//              pasted on this shot or the next one), and straightened:
//              a pen stroke made the line, arrow or shape it looks like,
//              as one held still is
//   picker     the colour under the pointer, sent out as picked(); it
//              draws nothing, and has no pointer of its own: the lens
//              over it (retouchlens.h) shows where it is
//   eraser     takes off every mark the pointer passes over (not a crop,
//              and never the picture itself); one drag is one undo
//   pixeleraser  rubs out what was drawn where the pointer goes, as wide as
//              the weight says, and leaves the picture under it: a part of
//              a line, a corner of a blur. What is rubbed out of a mark
//              goes with it when it is moved, stretched or copied; a mark
//              with nothing left is gone. One drag is one undo. (Not a
//              crop, nor a spotlight's dimming, which is no ink.)
//   zoom       a click looks closer at the point clicked, a drag moves the
//              part on show; it draws nothing (a right click, which looks
//              from further off, is the preview's: see Preview.qml)
//
// It can be looked at closer while marks are drawn: zoomAt() shows a part
// of the picture larger (1 is the whole of it fitted to the item), about a
// point that stays where it is, and panBy() moves the part on show. The
// pointer goes through the same view, so a mark lands under it at any zoom.
//
// Marks are kept as a list, in the picture's own pixels, so undo and redo
// are exact and save() writes the picture at full size whatever size it is
// shown at. A crop is a mark like any other: it can be undone.
class Retouch : public QQuickPaintedItem
{
    Q_OBJECT
    QML_ELEMENT
    // the picture: a file's path ("" for none)
    Q_PROPERTY(QString source READ source WRITE setSource NOTIFY sourceChanged)
    // the tool in hand, by the names above; "" for none (the pointer is
    // then left alone)
    Q_PROPERTY(QString tool READ tool WRITE setTool NOTIFY toolChanged)
    Q_PROPERTY(QColor colour READ colour WRITE setColour NOTIFY colourChanged)
    // the line's weight, 1 (fine) to 3 (heavy); the text's size too
    Q_PROPERTY(int weight READ weight WRITE setWeight NOTIFY weightChanged)
    // rectangles and ellipses filled, not outlined; a text box filled too
    Q_PROPERTY(bool fill READ fill WRITE setFill NOTIFY fillChanged)
    // picture pixels to one logical pixel of the screen it was taken from,
    // so a line is as heavy on a 2x screen's shot as on a 1x one's
    Q_PROPERTY(qreal density READ density WRITE setDensity NOTIFY densityChanged)
    Q_PROPERTY(QString fontFamily READ fontFamily WRITE setFontFamily NOTIFY fontFamilyChanged)
    // a pen stroke held still at its end becomes a clean shape
    Q_PROPERTY(bool smart READ smart WRITE setSmart NOTIFY smartChanged)
    // the picture's size as it stands (after any crop); empty with none
    Q_PROPERTY(QSize imageSize READ imageSize NOTIFY imageSizeChanged)
    Q_PROPERTY(bool canUndo READ canUndo NOTIFY changed)
    Q_PROPERTY(bool canRedo READ canRedo NOTIFY changed)
    // marks on it (a picture with none is the file as it was)
    Q_PROPERTY(bool edited READ edited NOTIFY changed)
    // goes up with every change: to tell whether what was saved is still
    // what is shown
    Q_PROPERTY(int revision READ revision NOTIFY changed)
    // a text is being typed: keys belong to type()
    Q_PROPERTY(bool typing READ typing NOTIFY typingChanged)
    // a mark is picked up (the select tool)
    Q_PROPERTY(bool selected READ selected NOTIFY selectedChanged)
    // the colour is being turned (a wheel held): the colours it passes
    // through are one change to the mark picked up, not one each
    Q_PROPERTY(bool tinting READ tinting WRITE setTinting NOTIFY tintingChanged)
    // how much larger than fitted the picture is shown: 1 (all of it) up
    // to maxZoom. A crop, or a new picture, sets it back to 1
    Q_PROPERTY(qreal zoom READ zoom NOTIFY viewChanged)
    // the zoom at which one pixel of the picture is one of the screen
    Q_PROPERTY(qreal actualZoom READ actualZoom NOTIFY viewChanged)
    // the most: a pixel of the picture eight of the screen's across
    Q_PROPERTY(qreal maxZoom READ maxZoom NOTIFY viewChanged)
    // where the pointer was last over it or dragging from it, item
    // coordinates (a handler laid on it hears nothing of a drag)
    Q_PROPERTY(QPointF pointer READ pointer NOTIFY pointerMoved)
    // how wide the pixel eraser rubs, in item coordinates: for a ring round
    // the pointer
    Q_PROPERTY(qreal rubSize READ rubSize NOTIFY rubSizeChanged)
    // what of the picture is on show, in its pixels
    Q_PROPERTY(QRectF view READ view NOTIFY viewChanged)

public:
    explicit Retouch(QQuickItem *parent = nullptr);

    QString source() const { return m_source; }
    void setSource(const QString &source);
    QString tool() const { return m_tool; }
    void setTool(const QString &tool);
    QColor colour() const { return m_colour; }
    void setColour(const QColor &colour);
    int weight() const { return m_weight; }
    void setWeight(int weight);
    bool fill() const { return m_fill; }
    void setFill(bool fill);
    qreal density() const { return m_density; }
    void setDensity(qreal density);
    QString fontFamily() const { return m_fontFamily; }
    void setFontFamily(const QString &family);
    QSize imageSize() const { return m_crop.size(); }
    bool canUndo() const { return !m_past.isEmpty(); }
    bool canRedo() const { return !m_future.isEmpty(); }
    bool smart() const { return m_smart; }
    void setSmart(bool smart);
    bool edited() const { return !m_marks.isEmpty(); }
    bool selected() const { return m_selected >= 0; }
    int revision() const { return m_revision; }
    bool typing() const { return m_typing; }
    bool tinting() const { return m_tinting; }
    void setTinting(bool tinting);
    qreal zoom() const { return m_zoom; }
    qreal actualZoom() const;
    qreal maxZoom() const { return std::max<qreal>(1, actualZoom() * 8); }
    QRectF view() const;
    QPointF pointer() const { return m_pointer; }
    qreal rubSize() const;
    // for the picker's lens (retouchlens.h): the colour of the pixel under
    // the pointer (invalid off the picture), and the pixels `reach` either
    // side of it, dark where there is no picture
    QColor colourUnder() const { return colourAt(toImage(m_pointer.x(), m_pointer.y())); }
    QImage patchUnder(int reach) const;

    void paint(QPainter *painter) override;

    // the zoom set to `zoom` (held between 1 and maxZoom), the point of the
    // picture at (x, y) in item coordinates kept there
    Q_INVOKABLE void zoomAt(qreal zoom, qreal x, qreal y);
    // the part on show moved with the pointer: by (dx, dy) item pixels
    // the picture is pulled (held inside the picture)
    Q_INVOKABLE void panBy(qreal dx, qreal dy);

    // (while a text is typed, what was typed: redo() brings it back. In a
    // text box, selected letters cut, deleted, typed over or pasted on
    // come back first, one at a time)
    Q_INVOKABLE void undo();
    Q_INVOKABLE void redo();
    // every mark off
    Q_INVOKABLE void reset();
    // the picked-up mark off (undo puts it back, picked up)
    Q_INVOKABLE void remove();
    // the topmost mark at (x, y), item coordinates, picked up (the select
    // tool's press, without the drag); false, and none picked up, if there
    // is none there
    Q_INVOKABLE bool pickUp(qreal x, qreal y);
    // a copy of the picked-up mark beside it, picked up instead (a
    // number gets the next number): one change
    Q_INVOKABLE void duplicate();
    // the picked-up mark held for paste(): for this shot and any other
    // the shell holds up after it
    Q_INVOKABLE bool copyMark();
    Q_INVOKABLE bool canPaste() const { return s_holding; }
    // the mark held put on, picked up: its middle at (x, y) in item
    // coordinates, or (below 0) a little down and right of where it was
    // copied from
    Q_INVOKABLE bool paste(qreal x = -1, qreal y = -1);
    // the picked-up pen stroke as the line, arrow or shape it looks like
    // (the recogniser a stroke held still goes through): one change, kept
    // picked up. false if it is none of them, or not a pen stroke
    Q_INVOKABLE bool straighten();
    // whether straighten() would make anything of it (the recogniser is
    // asked, quietly)
    Q_INVOKABLE bool canStraighten();
    // the picked-up mark given the colour, the weight or the fill in hand,
    // as a change of that does by itself (for one chosen again that is in
    // hand already). Nothing for a mark it is no part of: a blur, a
    // pixelation and a spotlight have no colour or weight, and only a
    // rectangle, a polygon, an ellipse and a text box are filled (the box
    // being typed in too). A text being typed takes a colour only with the
    // select tool in hand: with a text tool it is the next text's
    Q_INVOKABLE void tint();
    Q_INVOKABLE void weigh();
    Q_INVOKABLE void refill();
    // the picked-up mark's own fill: 1 filled, 0 outlined, -1 for none
    // picked up or one that is never filled (so a fill key can flip the
    // mark's fill, not the one in hand, which may differ from it)
    Q_INVOKABLE int markFill() const;
    // a key for the text being typed; false if it isn't one
    Q_INVOKABLE bool type(int key, const QString &text, int held);
    // a placed text or text box opened again for typing: the topmost at
    // (x, y) in item coordinates, or the one picked up when x is below 0.
    // Typing then goes on from its end; Esc puts it back as it was, and
    // emptying it takes it off. false if there was no text there
    Q_INVOKABLE bool edit(qreal x = -1, qreal y = -1);
    // the text being typed as it stands, and the box it is in (a text
    // box's; picture pixels): for the rig to read
    Q_INVOKABLE QString typed() const { return m_typing ? m_live.text : QString(); }
    Q_INVOKABLE QRectF typedBox() const { return typingBox() ? coreOf(m_live) : QRectF(); }
    // what of it is selected (in a text box)
    Q_INVOKABLE QString typedSelection() const;
    // the figure on the measuring line being drawn, else the one picked up,
    // else the last one put on; "" for none (for the rig to read)
    Q_INVOKABLE QString measured() const;
    // the text being typed, kept (a mark) or dropped
    Q_INVOKABLE void commit();
    Q_INVOKABLE void cancel();
    // the picture with its marks, as a PNG, at full size; false if it
    // couldn't be written, or if `path` is there already and `replace` is
    // not set. What is there is only gone once the whole of the new one is
    // written
    Q_INVOKABLE bool save(const QString &path, bool replace = false);

    // the pointer, in item coordinates. The mouse handlers come through
    // these; they are also how a script draws.
    Q_INVOKABLE void press(qreal x, qreal y, bool constrain = false);
    Q_INVOKABLE void drag(qreal x, qreal y, bool constrain = false);
    Q_INVOKABLE void release(qreal x, qreal y, bool constrain = false);

Q_SIGNALS:
    void sourceChanged();
    void toolChanged();
    void colourChanged();
    void weightChanged();
    void fillChanged();
    void densityChanged();
    void fontFamilyChanged();
    void smartChanged();
    // a held pen stroke became a shape: "line", "arrow", "rect", "ellipse"
    void shapeSnapped(const QString &shape);
    void imageSizeChanged();
    void changed();
    void typingChanged();
    void selectedChanged();
    void tintingChanged();
    void viewChanged();
    void pointerMoved();
    void rubSizeChanged();
    // the picker: the colour under the pointer while it is down, and when
    // it is let go
    void picked(const QColor &colour);
    void pickEnded();

protected:
    void mousePressEvent(QMouseEvent *event) override;
    void mouseMoveEvent(QMouseEvent *event) override;
    void mouseReleaseEvent(QMouseEvent *event) override;
    // with the select tool, a double click on a text edits it; one in the
    // text box being typed in selects a word
    void mouseDoubleClickEvent(QMouseEvent *event) override;
    void hoverEnterEvent(QHoverEvent *event) override;
    void hoverMoveEvent(QHoverEvent *event) override;
    void geometryChange(const QRectF &now, const QRectF &before) override;

private:
    enum Kind { Pen, Line, Arrow, Rect, Ellipse, Highlight, Blur, Text, Marker, Crop, Select, Pixelate, Spotlight, Picker, Eraser, Box, Zoom, Rubber, None };
    // a handle of the mark picked up: the sides of its box it moves, or
    // an end of a line
    enum Handle { NoHandle = 0, Left = 1, Top = 2, Right = 4, Bottom = 8, First = 16, Last = 32 };

    struct Grip {
        QPointF at; // item coordinates
        int handle = NoHandle;
    };

    // a stroke of the pixel eraser through a mark
    struct Rub {
        QList<QPointF> points; // picture pixels
        qreal width = 1;
    };

    struct Mark {
        Kind kind = None;
        QList<QPointF> points; // picture pixels
        QColor colour;
        qreal width = 1; // picture pixels: a line's, or a text's height
                         // (a text box's points are two of its corners)
        bool fill = false;
        // a pen mark that is a closed figure with corners (a triangle, a
        // star): its points the corners, the first again at the end
        bool sharp = false;
        // a rect that is a regular polygon fitted to its box instead, one
        // corner up (3, 5 or 6); 0 for a plain rectangle
        int sides = 0;
        // a line's stroke: 0 solid, 1 dashed, 2 dotted
        int dash = 0;
        // a line with stops at its ends and its length on it, and the part
        // of the picture that figure keeps inside (the crop it was drawn in)
        bool measure = false;
        QRectF keep;
        QString text;
        int number = 0;
        QList<Rub> rubs;
    };

    // the marks before a change, or after one that was undone
    struct Step {
        QList<Mark> marks;
        int picked = -1; // picked up again when undo comes back to it
    };

    // a copied mark, for paste(): shared by every desk
    static Mark s_held;
    static bool s_holding;
    // the mark moved by `by` picture pixels
    static Mark shifted(Mark m, const QPointF &by);
    // the topmost mark at a point of the picture, with a little room round
    // it, else the picked-up one by anywhere in its box; -1 for none
    int markAt(const QPointF &at) const;
    void place(const Mark &m);

    static Kind kindOf(const QString &tool);
    QPointF toImage(qreal x, qreal y) const;
    qreal lineWidth() const;
    qreal textHeight() const;
    int nextNumber() const;
    // a measuring line's figure, how tall it is, the box it stands in (in
    // the line, or beside one too short for it) and half its stops' length
    static QString lengthOf(const Mark &m);
    qreal lengthHeight(const Mark &m) const;
    QRectF lengthBox(const Mark &m) const;
    qreal stopOf(const Mark &m) const { return m.width + 5 * m_density; }
    void draw(QPainter &p, const Mark &m, const QImage &under, bool live) const;
    void apply(const Mark &m);
    void rebuild();
    void add(const Mark &m);
    // the marks as they stand, kept for undo (before a change to them).
    // `picked`: the one to pick up when they come back (a mark taken off)
    void checkpoint(int picked = -1);
    QRectF boundsOf(const Mark &m) const;
    // the box its points span (a text's or a number's own box): what the
    // handles stretch
    QRectF coreOf(const Mark &m) const;
    bool hits(const Mark &m, const QPointF &at, qreal room) const;
    QPointF toItem(const QPointF &p) const;
    QList<Grip> gripsOf(const Mark &m) const;
    int handleAt(qreal x, qreal y) const;
    int handleOn(const Mark &m, qreal x, qreal y) const;
    // the dashed box round a mark in hand, and its handles
    void drawPicked(QPainter &p, const Mark &m, bool handles) const;
    // a text box widened and made tall enough for its text, away from the
    // side `handle` moves (down, for none), and moved to stay in the picture
    void grow(Mark &m, int handle) const;
    // the text box being typed in, as it was drawn or as tall as its text
    void fitLive();
    bool moveCaret(int key, bool shift);
    // Ctrl and a letter in a text box: select all, copy, cut, paste. false
    // for any other, and for a copy with nothing selected (the shot's)
    bool clip(int key);
    bool picked() const { return typingBox() && m_anchor >= 0 && m_anchor != m_caret; }
    // the selected letters (none: nothing) out and `text` in their place.
    // Letters taken out so come back with undo, before the typing is undone
    void replaceSelection(const QString &text);
    // the text as it stands kept for that, and one of those taken up
    void keepTyped();
    bool retype(QList<QPair<QString, int>> &from, QList<QPair<QString, int>> &to);
    // the caret to a point of the picture, in the text box typed in
    void caretTo(const QPointF &at);
    bool typingBox() const { return m_typing && m_live.kind == Box; }
    Mark resized(const Mark &from, const QRectF &box, int handle, const QPointF &by, const QPointF &at, bool constrain) const;
    QColor colourAt(const QPointF &at) const;
    void pickAt(const QPointF &at);
    // the eraser: the topmost mark under it off
    void eraseAt(const QPointF &at);
    // the pixel eraser: its width, its stroke on to a point, and let go
    // (what it took nothing visible from is as it was; marks with nothing
    // left are taken off; one change if there was any)
    qreal rubWidth() const;
    void rubAt(const QPointF &at);
    void endRub();
    static bool rubbedAt(const Mark &m, const QPointF &at);
    // all a mark can draw on, in whole pixels of the picture
    QRect reachOf(const Mark &m) const;
    // the mark by itself on nothing, less what was rubbed out of it: the
    // part `box` of the picture. `under` as for draw()
    QImage layerOf(const Mark &m, const QImage &under, const QRect &box) const;
    // where the pointer is, for pointer()
    void pointAt(qreal x, qreal y);
    void select(int index);
    // after undo or redo: the mark picked up left picked up if it is
    // still the one at its place (`before`: the marks as they were)
    void keepSelection(const QList<Mark> &before);
    void bump();
    // after the crop may have changed: the zoom back to all of it if so
    void reframe(const QRect &before);
    void setTyping(bool typing);
    // the topmost text or text box at a point in the picture; -1 for none
    int textAt(const QPointF &at) const;
    // a text mark taken off the picture into m_live, to be typed on
    bool reopen(int index);
    // the pen stroke being drawn, as the shape it looks like (false: none)
    // (`aloud`: shapeSnapped() is sent)
    bool recognise(bool aloud = true);
    // the picked-up pen stroke through the recogniser: the shape it makes
    // of it, false for none (or no pen stroke picked up)
    bool shapeOf(Mark &shape, bool aloud);
    // a closed stroke as a regular triangle or five-pointed star
    bool figure(Mark &shape, QString &name) const;

    QString m_source;
    QString m_tool;
    QColor m_colour = QColor(0xff, 0x47, 0x4c);
    int m_weight = 2;
    bool m_fill = false;
    qreal m_density = 1;
    QString m_fontFamily;

    QImage m_base;  // the file
    QImage m_flat;  // the file with every mark but a crop drawn on it
    QImage m_lit;   // the same without the spotlights' dimming, once there is one
    QRect m_crop;   // what of it is kept
    // what paint() shows of m_flat: the kept part at the size it is shown,
    // made again only when the picture has changed (m_flatRevision)
    QImage m_fit;
    QRectF m_fitView;
    quint64 m_fitRevision = 0;
    quint64 m_flatRevision = 1;
    QList<Mark> m_marks;
    QList<Step> m_past;   // the list before each change, for undo
    QList<Step> m_future; // and what undo took back, for redo
    int m_selected = -1;
    // the mark whose colour the last change was to, while tinting
    int m_tinted = -1;
    bool m_tinting = false;
    bool m_moving = false;
    bool m_moved = false;
    QPointF m_grip;
    int m_resizing = NoHandle; // the handle in hand
    Mark m_origin;             // the mark as it was when it was taken
    QRectF m_originBox;
    bool m_picking = false;
    bool m_erasing = false;
    bool m_erased = false; // this drag of the eraser has taken one off
    bool m_rubbing = false;   // the pixel eraser is down
    Rub m_rub;                // its stroke
    QList<Mark> m_rubFrom;    // the marks before it
    QPointF m_pointer;
    bool m_panning = false; // the zoom tool is down
    bool m_panned = false;  // and has been dragged: no click
    QPointF m_panAt;        // where it was last, item coordinates
    int m_cursor = -1;
    Mark m_live;    // the one being drawn or typed
    bool m_drawing = false;
    bool m_typing = false;
    int m_caret = 0; // where in the text typing goes (a plain text's: its end)
    int m_anchor = -1; // the other end of what is selected in a text box; -1: nothing
    bool m_marking = false; // the pointer is down in the text, selecting
    // the text and caret before each time selected letters were taken out
    // of the box being typed in, and what undo took back of that
    QList<QPair<QString, int>> m_typedPast;
    QList<QPair<QString, int>> m_typedFuture;
    QRectF m_boxDrawn; // the text box being typed in, as it was drawn
    // the text being typed was a placed one: where it stood in m_marks,
    // and how it was (for Esc); -1 for a new text
    int m_reopened = -1;
    Mark m_reopenedFrom;
    bool m_smart = true;
    bool m_snapped = false; // the live stroke has been made a shape
    QTimer m_hold;          // the pen held still this long: recognise()
    QPointF m_holdAt;       // where it has been resting
    int m_revision = 0;
    qreal m_zoom = 1;
    QPointF m_centre; // the middle of the view asked for, in picture pixels
};
