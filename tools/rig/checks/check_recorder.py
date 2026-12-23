# tools/rig/checks/check_recorder.py
"""Recording a region: slurp's picker shows, a drag picks the region, and
wf-recorder records it to a file. slurp read boxes from the shell's stdin
pipe, which never ends, so it never showed (it does with stdin from
/dev/null)."""

import os
import subprocess

RIG = {"group": "recorder", "renderer": "gles2"}


def slurps():
    return subprocess.run(["pgrep", "-x", "slurp"], stdout=subprocess.PIPE, text=True).stdout.split()


def check_record_region(rig):
    """The region key's recording: the picker over the screen, a drag, then
    the recording, saved to recording.directory when stopped."""
    out = os.path.join(rig.dir, "recordings")
    rig.write_config({"recording": {"directory": out, "hardware": False, "trimAfter": False}})
    rig.wait_probe("Config.recording.directory", out)
    try:
        rig.probe("(Recorder.region = true, Recorder.sound = false, Recorder.mic = false, Recorder.start(), true)")
        rig.wait_for(lambda: slurps(), 10, what="slurp")
        rig.settle(0.5)
        # (a slurp that never showed takes no drag: no recording starts)
        rig.drag((300, 300), (700, 600))
        rig.wait_probe("Recorder.recording", True, 15)
        assert not slurps(), "slurp still up after the region was picked"
        rig.settle(1.5)
        rig.probe("Recorder.stop()")
        rig.wait_probe("Recorder.running", False, 15)
        saved = rig.probe("Recorder.lastFile")
        assert saved.startswith(out) and os.path.getsize(saved) > 0, "no recording saved (%r)" % saved
    finally:
        rig.probe("(Recorder.stop(), Recorder.region = false, true)")
