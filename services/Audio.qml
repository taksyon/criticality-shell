// services/Audio.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

// The sound card through PipeWire: the default output and input with their
// volume and mute, every sink and source, and the apps playing (streams,
// grouped by app) for the mixer.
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
    // every playback stream; tracked, which fills in their properties
    readonly property list<PwNode> allStreams: Pipewire.nodes.values.filter(n => n.isStream && n.audio && n.type === PwNodeType.AudioOutStream)
    // apps playing sound, for the mixer. Not a filter chain's or a
    // loopback's own stream (an EQ, say): those are plumbing, not apps.
    // (Kept apart from allStreams: the tracker binding these would load
    // the properties this reads, round and round.)
    readonly property var streams: allStreams.filter(n => !n.properties["node.virtual"] && !n.properties["node.link-group"])
    // the streams by app and what it's playing: a browser tab can open
    // more than one, and they're set together. [{ key, nodes }]
    readonly property var streamGroups: {
        const groups = [];
        const byKey = {};
        for (const n of streams) {
            const key = (n.properties["application.process.id"] ?? n.id) + "|" + mediaOf(n);
            if (!byKey[key]) {
                byKey[key] = {
                    key: key,
                    nodes: []
                };
                groups.push(byKey[key]);
            }
            byKey[key].nodes.push(n);
        }
        return groups;
    }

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

    // Picking a device. WirePlumber only follows a choice it can play to:
    // an output with nothing plugged in (an empty HDMI port) is passed
    // over and the old one kept. So check it took; if not, mark it
    // `refused` for a moment and put the choice back, or audio would jump
    // to that port whenever something is plugged into it later.
    property PwNode pending: null
    property PwNode refused: null
    property PwNode fallback: null

    function choose(node: PwNode): void {
        if (!node || node === sink || node === source)
            return;
        refused = null;
        fallback = node.isSink ? sink : source;
        pending = node;
        if (node.isSink)
            Pipewire.preferredDefaultAudioSink = node;
        else
            Pipewire.preferredDefaultAudioSource = node;
        verify.restart();
    }

    Timer {
        id: verify

        interval: 1200
        onTriggered: {
            const node = root.pending;
            root.pending = null;
            if (!node || node === root.sink || node === root.source)
                return;
            root.refused = node;
            if (root.fallback) {
                if (node.isSink)
                    Pipewire.preferredDefaultAudioSink = root.fallback;
                else
                    Pipewire.preferredDefaultAudioSource = root.fallback;
            }
            forget.restart();
        }
    }

    Timer {
        id: forget

        interval: 3500
        onTriggered: root.refused = null
    }

    function nameOf(node: PwNode): string {
        return node?.description || node?.nickname || node?.name || "—";
    }

    // an app's stream: the app, and what it's playing
    function appOf(node: PwNode): string {
        const p = node?.properties ?? {};
        return p["application.name"] || node?.description || node?.name || "—";
    }
    function mediaOf(node: PwNode): string {
        const p = node?.properties ?? {};
        // (Firefox puts a left-to-right mark in front)
        const media = (p["media.name"] ?? "").replace(/^[\u200e\u200f]+/, "");
        return media === appOf(node) ? "" : media;
    }
    // the app's icon from its theme, or "" for a stock glyph
    function appIcon(node: PwNode): string {
        const p = node?.properties ?? {};
        const name = p["application.icon-name"] || DesktopEntries.heuristicLookup(p["application.process.binary"] || p["application.name"] || "")?.icon || "";
        return name ? Quickshell.iconPath(name, true) : "";
    }

    function setStreamVolume(node: PwNode, v: real): void {
        if (node?.ready && node.audio) {
            node.audio.muted = false;
            node.audio.volume = Math.max(0, Math.min(1.5, v));
        }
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
        objects: [root.sink, root.source, ...root.allStreams].filter(n => n)
    }
}
