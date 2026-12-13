pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

Singleton {
    id: root

    readonly property PwNode sink: Pipewire.defaultAudioSink
    readonly property PwNode source: Pipewire.defaultAudioSource

    readonly property bool ready: !!sink?.ready
    readonly property real volume: sink?.audio?.volume ?? 0
    readonly property bool muted: !!sink?.audio?.muted
    readonly property real sourceVolume: source?.audio?.volume ?? 0
    readonly property bool sourceMuted: !!source?.audio?.muted

    readonly property list<PwNode> sinks: Pipewire.nodes.values.filter(n => n.isSink && !n.isStream && n.audio)
    readonly property list<PwNode> sources: Pipewire.nodes.values.filter(n => !n.isSink && !n.isStream && n.audio)

    readonly property real step: 0.05

    function setVolume(v: real): void {
        if (sink?.ready && sink.audio) {
            sink.audio.muted = false;
            sink.audio.volume = Math.max(0, Math.min(1.5, v));
        }
    }

    function setSourceVolume(v: real): void {
        if (source?.ready && source.audio) {
            source.audio.muted = false;
            source.audio.volume = Math.max(0, Math.min(1.5, v));
        }
    }

    function increment(): void {
        setVolume(Math.min(1, volume + step));
    }

    function decrement(): void {
        setVolume(volume - step);
    }

    function toggleMute(): void {
        if (sink?.audio)
            sink.audio.muted = !sink.audio.muted;
    }

    function toggleSourceMute(): void {
        if (source?.audio)
            source.audio.muted = !source.audio.muted;
    }

    function nameOf(node: PwNode): string {
        return node?.description || node?.nickname || node?.name || "—";
    }

    function volumeIcon(v: real, m: bool): string {
        if (m)
            return "volume_off";
        if (v <= 0)
            return "volume_mute";
        if (v < 0.5)
            return "volume_down";
        return "volume_up";
    }

    // binds the default devices so their audio properties are live
    PwObjectTracker {
        objects: [root.sink, root.source]
    }
}
