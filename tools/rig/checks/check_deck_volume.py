# tools/rig/checks/check_deck_volume.py
"""The tape deck's volume (modules/dashboard/MediaPage.qml): grey with no
output; with one it moves the output's own level by a click and the wheel,
its icon mutes it, and it follows a level set elsewhere. The output is a
null sink of a PipeWire of the rig's own (no device, no session manager),
in the rig's runtime dir."""

import os
import shutil
import subprocess

from rig import Skip

RIG = {"group": "deckvolume", "timeout": 120}

# a PipeWire with nothing but a null sink and the metadata that names it
# the default: no ALSA, no portal, no real-time request
CONF = """
context.properties = { core.daemon = true core.name = pipewire-0 support.dbus = false }
context.spa-libs = { audio.convert.* = audioconvert/libspa-audioconvert support.* = support/libspa-support }
context.modules = [
  { name = libpipewire-module-protocol-native }
  { name = libpipewire-module-metadata }
  { name = libpipewire-module-spa-node-factory }
  { name = libpipewire-module-client-node }
  { name = libpipewire-module-access }
  { name = libpipewire-module-adapter }
]
context.objects = [
  { factory = metadata args = { metadata.name = default } }
  { factory = adapter args = { factory.name = support.null-audio-sink node.name = rigsink
      node.description = "Rig sink" media.class = Audio/Sink object.linger = true audio.position = [ FL FR ]
      monitor.channel-volumes = true } }
]
"""

ROW = "root.find(null, 'objectName', 'deckVolume')"


def _open(rig):
    rig.ipc("dashboard", "open", "media")
    rig.wait_probe("root.panel('dashboard', '').reveal", 1, 10)
    rig.wait_probe("!!%s" % ROW, True, 10)
    rig.settle(0.6)


def check_deck_volume(rig):
    for name in ("pipewire", "pw-metadata", "pw-cli"):
        if not shutil.which(name):
            raise Skip("no %s here" % name)
    try:
        _open(rig)
        assert rig.probe("[Audio.ready, %s.enabled]" % ROW) == [False, False]
        rig.ipc("dashboard", "close")
        conf = os.path.join(rig.dir, "pipewire.conf")
        with open(conf, "w") as f:
            f.write(CONF)
        server = rig.spawn([shutil.which("pipewire"), "-c", conf], "pipewire")
        rig.wait_for(lambda: os.path.exists(os.path.join(rig.run_dir, "pipewire-0")), 10, what="the rig's PipeWire", proc=server)

        def said(*args):
            return subprocess.run([shutil.which(args[0]), *args[1:]], env=rig.env(), stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=10)

        rig.wait_for(lambda: "rigsink" in said("pw-cli", "ls", "Node").stdout, 10, what="the null sink")
        said("pw-metadata", "0", "default.audio.sink", '{"name":"rigsink"}', "Spa:String:JSON")
        rig.restart_shell()
        rig.wait_probe("Audio.ready", True, 15)
        rig.probe("Audio.setVolume(0.5)")
        _open(rig)
        mark = rig.mark()
        if os.environ.get("RIG_KEEP_SHOTS") == "1":
            rig.shot("deck-volume")
        rig.wait_probe("[%s.enabled, %s.reading]" % (ROW, ROW), [True, "50%"], 5)
        # a click two thirds along the track is 100 %
        x, y, w, h = rig.probe("(b => { const p = b.mapToItem(null, 0, 0); return [p.x, p.y, b.width, b.height]; })(%s.children[1])" % ROW)
        rig.click(round(x + w * 2 / 3), round(y + h / 2))
        rig.wait_probe("Math.abs(Audio.volume - 1) < 0.02", True, 5)
        rig.wheel(1)
        rig.wait_probe("Audio.volume < 0.97 || Audio.volume > 1.03", True, 5)
        # the icon mutes, and mutes back
        ix, iy = rig.probe("root.spot(%s.children[0])" % ROW)
        rig.click(ix, iy)
        rig.wait_probe("[Audio.muted, %s.dormant]" % ROW, [True, True], 5)
        rig.click(ix, iy)
        rig.wait_probe("[Audio.muted, %s.dormant]" % ROW, [False, False], 5)
        # set elsewhere, it follows
        rig.probe("Audio.setVolume(0.3)")
        rig.wait_probe("%s.reading" % ROW, "30%", 5)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("dashboard", "close")
