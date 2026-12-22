# tools/rig/checks/check_variants.py
"""A rig with other options: a HiDPI screen, a classic-syntax Hyprland, and
the shell as a normal session runs it, without CRITICALITY_RIG."""

RIG = {"size": (1280, 720), "scale": 2, "lua": False, "probe": False}


def check_probe_absent(rig):
    """Without CRITICALITY_RIG=1 the shell has no "rig" IPC target."""
    assert "CRITICALITY_RIG" not in rig.env()
    shown = rig.ipc_show()
    assert len(shown) > 20 and "rig" not in shown, sorted(shown)
    try:
        rig.ipc("rig", "probe", "1")
    except Exception as e:
        assert "Target not found" in str(e), e
    else:
        raise AssertionError("ipc call rig probe answered")
    assert not rig.log_errors(), rig.log_errors()


def check_probe_gate_is_exact(rig):
    """The probe is made for CRITICALITY_RIG=1 and nothing else: a shell
    started with CRITICALITY_RIG=true has no "rig" target either."""
    saved = dict(rig.extra_env)
    try:
        # (past Rig()'s own guard, which refuses the variable: this check
        # is about the shell's side of the gate)
        rig.extra_env = dict(saved, CRITICALITY_RIG="true")
        assert rig.env()["CRITICALITY_RIG"] == "true"
        rig.restart_shell()
        assert "rig" not in rig.ipc_show()
        assert "RigProbe" not in rig.log()
    finally:
        rig.extra_env = saved
        rig.restart_shell()
    assert "CRITICALITY_RIG" not in rig.env() and "rig" not in rig.ipc_show()


def check_scale_and_classic(rig):
    """Scale 2 doubles the picture, and a click sends a classic dispatch."""
    img = rig.image()
    assert (img.width, img.height) == (2560, 1440), (img.width, img.height)
    # logical pixels in, whatever the scale
    assert rig.image((0, 0, 100, 50)).width == 200
    n = len(rig.dispatches())
    rig.click(26, 165)
    sent = rig.wait_for(lambda: rig.dispatches(n), 5, what="a dispatch")
    assert sent == ["workspace 3"], sent
