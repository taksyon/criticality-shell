// components/SecondsReader.qml
import QtQuick
import qs.services

// Has the shell's clock (services/Time.qml) go by the second while `on`:
// put one beside whatever shows Time.seconds, `on` while it can be seen.
// With no reader on, the clock goes by the minute.
QtObject {
    id: root

    property bool on: false
    property bool counted: false

    function count(): void {
        if (counted === on)
            return;
        counted = on;
        Time.readers += on ? 1 : -1;
    }

    onOnChanged: count()
    Component.onCompleted: count()
    Component.onDestruction: if (counted)
        Time.readers--
}
