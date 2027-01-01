// plugin/src/itemnamer.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QHash>
#include <QList>
#include <QObject>
#include <QPointF>
#include <QPointer>
#include <QRectF>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>
#include <QtQuick/QQuickItem>
#include <QtQuick/QQuickWindow>

// What an item on the screen is called in the code, for the pick mode
// (services/PickMode.qml): its QML type, the file and line it is written
// at, its id and objectName, and the named things it lies in.
//
// While `watching` it also stands between the pointer and every window of
// this process but the ones it was told to `spare`: a move, a press, a
// wheel or a touch on one of them is taken here and never reaches what is
// under it. `under` is then what the pointer is on, looked for once a frame
// at the most, however fast the moves come in. Escape pressed in one of
// those windows is taken too (`keyed`); every other key goes where it was
// going, unless `allKeys` has them all taken. Not watching, it has no filter in and looks at nothing.
//
// What counts as being under the pointer: the topmost item there that
// draws something itself (a rectangle with a colour or a rim, words, a
// picture, a shape, a painted part). What only lays others out or takes the
// pointer (an Item, a Row, a MouseArea, a Loader) draws nothing and is
// looked through, so a key's legend is found under the area that takes its
// press. A rectangle that is only a rim counts on its rim, a shape inside
// its outline. Where nothing draws at all (the bare ground of an app's
// window) it is the topmost thing there that has a name and holds other
// things.
//
// Where the names come from:
//   type      the class name Qt gives a QML type, less what it adds
//             ("ChecklistPlate_QMLTYPE_12" is ChecklistPlate,
//             "QQuickRectangle" is Rectangle)
//   file      the base URL of the context the object was made in: the file
//             it is written in, not the one its type is. Given from the
//             shell's root, wherever that is installed
//   line      Qt keeps it for its debugger, in a private part: read only
//             where this was built with the private headers and runs on
//             the same Qt as it was built for, else 0
//   id        as that file's context names the object
//   typeFile  for a type of the shell's own: the file of that name under
//             `tree` (no two directories there have a type by one name)
class ItemNamer : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    // the shell's own directory on disk: files are named from here
    Q_PROPERTY(QString tree READ tree WRITE setTree NOTIFY treeChanged)
    // the pointer is taken from the windows, and `under` follows it
    Q_PROPERTY(bool watching READ watching WRITE setWatching NOTIFY watchingChanged)
    // every key pressed in those windows is taken, not Escape alone
    Q_PROPERTY(bool allKeys MEMBER m_allKeys NOTIFY allKeysChanged)
    // what the pointer is on (null: nothing that draws, or no window of ours)
    Q_PROPERTY(QQuickItem *under READ under NOTIFY underChanged)
    // the window the pointer was last in
    Q_PROPERTY(QQuickWindow *window READ window NOTIFY windowChanged)

public:
    explicit ItemNamer(QObject *parent = nullptr);
    ~ItemNamer() override;

    QString tree() const { return m_root; }
    void setTree(const QString &tree);
    bool watching() const { return m_watching; }
    void setWatching(bool on);
    QQuickItem *under() const { return m_under; }
    QQuickWindow *window() const { return m_window; }

    // the window an item is in is left alone: the picker's own
    Q_INVOKABLE void spare(QQuickItem *inIt);
    // what draws at a point of a window (its own coordinates), or null
    Q_INVOKABLE QQuickItem *at(QQuickWindow *window, qreal x, qreal y) const;
    // the names of an object: type, typeFile, file, line, id, objectName,
    // text (what it says, if it says anything), and for an item x, y,
    // width, height in its window, fills (that window covers its screen,
    // so those are the screen's coordinates too) and screen (its name)
    Q_INVOKABLE QVariantMap describe(QObject *object) const;
    // The sounds an object is written to make, by their names in
    // assets/sounds: what its own `sound…` properties hold now, what the
    // lines it is written in name (Sounds.play("tick"), soundOut:
    // "panel-out"), and for a type of the shell's own what that type's
    // file names. Read from the files under `tree`, so a sound a handler
    // somewhere else plays for it is not among them. One that is not
    // plainly played says how in brackets: "servo (move)".
    Q_INVOKABLE QStringList sounds(QObject *object) const;
    // the items it lies in that have a name of their own (a type of the
    // shell's, an id or an objectName), from the nearest out
    Q_INVOKABLE QList<QQuickItem *> within(QQuickItem *item) const;
    // where an item is in its window
    Q_INVOKABLE QRectF placeOf(QQuickItem *item) const;
    // its window, and the item at the top of that, which every other is in
    Q_INVOKABLE QQuickWindow *windowOf(QQuickItem *item) const;
    Q_INVOKABLE QQuickItem *topOf(QQuickItem *item) const;
    // A window of this process that is up, by its title, or by the type at
    // its root ("ContentWindow": named after the file its first item is
    // written in); of several, the one on `screen`. Null for none.
    Q_INVOKABLE QQuickWindow *windowNamed(const QString &name, const QString &screen) const;
    // the type at a window's root, as above, or its title where it has one
    Q_INVOKABLE QString windowName(QQuickWindow *window) const;

    bool eventFilter(QObject *watched, QEvent *event) override;

signals:
    void treeChanged();
    void watchingChanged();
    void underChanged();
    void windowChanged();
    // the pointer moved (once a frame at the most): what is held may have
    void moved();
    // a press landed on `item` (null: on nothing that draws). `button` is
    // Qt's, and a finger's touch is the left one.
    void pressed(QQuickItem *item, int button);
    void allKeysChanged();
    // a key taken from a window that is not spared (Qt's number for it):
    // Escape, or any key with `allKeys`
    void keyed(int key);

private:
    void look();
    void setUnder(QQuickItem *item, QQuickWindow *window);
    bool spared(const QQuickWindow *window) const;
    QString relative(const QUrl &url) const;
    QString typeFile(const QString &type) const;

    QString m_root;
    bool m_watching = false;
    bool m_allKeys = false;
    QPointer<QQuickItem> m_under;
    QPointer<QQuickWindow> m_window;
    QList<QPointer<QQuickWindow>> m_spared;
    // the last move not yet looked at
    QPointer<QQuickWindow> m_at;
    QPointF m_point;
    QTimer m_soon;
    // windows that were told nothing of the pointer leaving them
    QList<QPointer<QQuickWindow>> m_left;
    // the shell's types by name, read from `tree` the first time one is asked
    mutable QHash<QString, QString> m_types;
    mutable bool m_typesRead = false;
};
