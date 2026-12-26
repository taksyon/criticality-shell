// components/PulseReader.qml
import QtQuick
import qs.services

// Keeps the shared ambient tick (services/Pulse.qml) going while `on`: put
// one in whatever steps on Pulse.time, `on` while it shows. With no reader
// on, the tick stops.
QtObject {
    id: root

    property bool on: false
    property bool counted: false

    function count(): void {
        if (counted === on)
            return;
        counted = on;
        Pulse.users += on ? 1 : -1;
    }

    onOnChanged: count()
    Component.onCompleted: count()
    Component.onDestruction: if (counted)
        Pulse.users--
}
