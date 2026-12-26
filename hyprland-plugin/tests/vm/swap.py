# hyprland-plugin/tests/vm/swap.py
# Section swap of the test script (plugin-test.nix joins the parts; the
# helpers are helpers.py's, case(), send() and SHELL both.py's): a session
# that has the shell's plugin from before hyprshapes (plugin-test.nix's
# swapFrom: it had the shapes itself, as crit_shape) while the new files
# are written, as after a rebuild and before a new login. The new shell
# with the old plugin, the files new in either order, and the two new
# plugins in the old one's place, all without an error, a notification or
# a config read for ever. Once no session is that old any more, or the old
# plugin no longer builds, this section and swapFrom can go.

CONF = "/tmp/q/conf/criticality.lua"
OLD_LUA, NEW_LUA = "/etc/crit-old/criticality.lua", "/etc/hypr-crit/criticality.lua"


def lay(helper, *paths):
    # the two files as the config finds them on its next read
    machine.succeed(f"mkdir -p /tmp/q/conf; cp -L {helper} {CONF}.new; chmod 644 {CONF}.new; mv {CONF}.new {CONF}")
    note(*paths)


def old_status():
    lua('require("shapetest").w("/tmp/q/old.txt", hl.plugin.shape and hl.plugin.shape.status() or "NONE")')
    return readq("old.txt")


def swap_state(cid, want, old):
    # after a read of the config: what is loaded, and that nothing is said
    rest, errs = reload()
    names, said = plugins()
    api = lua("assert((hl.plugin.shape ~= nil) == %s and (hl.plugin.hyprshapes ~= nil) == %s)" % ("true" if old else "false", "true" if "hyprshapes" in want else "false"))
    rec(cid, rest and errs == "" and names == want and api == "ok" and not notes() and alive(),
        f"at rest {rest}; errors {errs[:300]!r}; {names} (wanted {want}); crit_shape there: {old} {api!r}; notifications {notes()}; {said[-4:]}")


def swap_old_session():
    lay(OLD_LUA, OLD)
    if not stop_hypr():
        log("the last Hyprland had to be killed")
    start_hypr("/etc/rig-swap.lua", loads=("criticality-scram",))
    rec("3.old.start", START["settled"] and START["errors"] == "", f"at rest {START['settled']}; errors {START['errors'][:300]!r}")
    foot = spawn(FOOT, "foot")
    S["foot"] = foot
    place(foot, 100, 100, 400, 300)
    # what the old shell had sent it, the hook on the hit test in
    said = lua('hl.config({ plugin = { crit_shape = { input = 1, on_tiled = 1 } } })')
    st = old_status()
    rec("3.old.shapes", said == "ok" and "crit_shape 1:" in st and "hook in" in st and '"rect cut:14" from rule shaped' in st, st.replace("\n", " | ")[:400])


def swap_new_shell():
    # the new shell over the old plugin: every eval guarded, none does a thing
    foot = S["foot"]
    said = [send("options"), send("set", foot, OUTLINE), send("clear", foot)]
    probe = send("probe")
    st = old_status()
    rec("3.new-shell.old-plugin", said == ["ok"] * 3 and "no shape" in probe and '"rect cut:14" from rule shaped' in st and not notes(),
        f"{said}; the probe {probe[:120]!r}; notifications {notes()}; the old plugin: " + st.replace("\n", " | ")[:300])


def swap_helper_first():
    # criticality.lua new, the note still the old one
    lay(NEW_LUA, OLD)
    swap_state("3.helper-first", ["criticality-scram"], True)
    # shaped_rule is hyprshapes' now: foot is a rectangle meanwhile
    st = old_status()
    rec("3.helper-first.rectangle", "no window has a shape" in st, st.replace("\n", " | ")[:300])


def swap_all_new():
    # with the old one's pass-through in as it goes
    lua('hl.config({ plugin = { crit_shape = { input = 1 } } })')
    lay(NEW_LUA, PLUGIN, SHAPES)
    swap_state("3.all-new", ["criticality-scram", "hyprshapes"], False)
    said = send("options")
    st = status()
    rec("3.all-new.shapes", said == "ok" and "hook in" in st and '"rect cut:14" from rule shaped' in st, f"{said!r}: " + st.replace("\n", " | ")[:300])
    ok, d = outline_ok("30-all-new", S["foot"])
    rec("3.all-new.outline", ok, d)
    cursor(105, 105)
    cursor(300, 250)
    rec("3.all-new.pointer", alive() and active() == S["foot"], f"active={active()}")


def swap_note_first():
    # and the other way round: back to the old session, then the note new
    # with the helper still the old one, which takes the note's first path
    lay(OLD_LUA, OLD)
    swap_state("3.back-to-old", ["criticality-scram"], True)
    lua('hl.config({ plugin = { crit_shape = { input = 1 } } })')
    lay(OLD_LUA, PLUGIN, SHAPES)
    swap_state("3.note-first", ["criticality-scram"], False)
    said = [send("options"), send("set", S["foot"], OUTLINE)]
    lay(NEW_LUA, PLUGIN, SHAPES)
    swap_state("3.note-first.then-helper", ["criticality-scram", "hyprshapes"], False)
    rec("3.note-first.evals", said == ["ok", "ok"], f"{said}")


def sec_swap():
    for name, fn in (("old", swap_old_session), ("new-shell", swap_new_shell), ("helper-first", swap_helper_first), ("all-new", swap_all_new), ("note-first", swap_note_first)):
        case(f"3.{name}", fn)
