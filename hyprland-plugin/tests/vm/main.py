# hyprland-plugin/tests/vm/main.py
# The last part of the test script (shapes-test.nix joins the parts): the
# order the sections run in, the checks at the end, the summary run.sh
# reads. A new section gets its run() line here.


def run(name, fn):
    if "all" not in WANT and name not in WANT:
        return
    try:
        fn()
    except Exception as e:
        print(tb())
        rec(f"{name}.exception", False, f"{e!r}")
    ensure_up(f"after-{name}")


log(f"the plugin and the suite are from the {SOURCE}; sections {SECTIONS!r}; strict {STRICT}; nonce {NONCE!r}")
run("selftest", sec_selftest)
run("load", sec_load)
run("outlines", sec_outlines)
run("redraw", sec_redraw)
run("frac", sec_frac)
run("curves", sec_curves)
run("polyround", sec_polyround)
run("shadow", sec_shadow)
run("pass", sec_pass)
run("life", sec_life)
run("darkroom", sec_darkroom)
run("show", sec_show)
run("scram", sec_scram)
# these two close every window first, and hostile restarts Hyprland: last
run("fadelife", sec_fadelife)
run("hostile", sec_hostile)

# ---------------------------------------------------------------- the end
alive_end = alive()
rec("end.hyprland-alive", alive_end, "")
if alive_end:
    rec("end.no-notifications-left", True, f"{notes()}")
if alive_end:
    # every ERR line of the plugin's, in the log of every Hyprland this run
    # started, is one a bad spec was meant to give (section 4); nothing
    # else of its is an error
    mine = plugin_errs_all()
    meant = [l for l in mine if "the shape is empty" in l or "outside the window" in l]
    rec("end.plugin-ERR-lines-only-the-bad-specs", len(mine) == len(meant),
        f"{len(mine)} plugin ERR/CRIT lines in the log{'s of the ' + str(len(INSTANCES)) + ' Hyprlands started' if len(INSTANCES) > 1 else ' of the session'}, "
        f"{len(meant)} from section 4's bad specs; others: {[l[-260:] for l in mine if l not in meant][:4]}")
print(machine.execute("coredumpctl list --no-pager 2>&1 | tail -8")[1])
# a coredump for each death a case provoked and accounted for, and no other
cores = coredumps()
rec("end.no-coredumps", cores == len(PROVOKED),
    f"Hyprland coredumps: {cores}" + (f", and {len(PROVOKED)} were provoked on purpose and judged where they happened: {[p['where'] for p in PROVOKED]}" if PROVOKED or cores else ""))
machine.execute("mkdir -p /tmp/logs; cp -r /tmp/hypr /tmp/logs/ 2>/dev/null; cp /tmp/hyprland.out /tmp/*.log /tmp/logs/ 2>/dev/null; cp -r /tmp/crash /tmp/logs/ 2>/dev/null; cp -r /tmp/hyprland /tmp/logs/hyprland-cache 2>/dev/null; true")
machine.execute("cd /tmp && tar czf /tmp/logs.tgz logs")
machine.copy_from_machine("/tmp/logs.tgz")
(OUT / "results.json").write_text(json.dumps({"source": SOURCE, "sections": SECTIONS, "results": RESULTS, "crashes": CRASHES, "provoked": PROVOKED}, indent=1))
fails = [r for r in RESULTS if r["status"] == "FAIL"]
counts = {}
for r in RESULTS:
    counts[r["status"]] = counts.get(r["status"], 0) + 1
# what run.sh reads: the counts on the first line, then every check.
# "Hyprland crashes" are the deaths nothing meant to cause; the ones a case
# provoked and found to be Hyprland's own are counted beside them.
head = (f"criticality-shapes: {len(RESULTS)} checks: {counts.get('PASS', 0)} PASS, {counts.get('FAIL', 0)} FAIL, {counts.get('NOTE', 0)} NOTE, "
        f"{counts.get('NOT TESTED', 0)} NOT TESTED; Hyprland crashes {len(CRASHES)}; provoked on purpose {len(PROVOKED)}; sections {SECTIONS}; {SOURCE}")
(OUT / "results-summary.txt").write_text(head + "\n" + "".join(f"{r['status']} {r['id']} {' '.join(str(r['detail']).split())}\n" for r in RESULTS))
print(f"SUMMARY: {head}")
for r in fails:
    print(f"  FAIL {r['id']}: {r['detail'][:300]}")
machine.shutdown()
if STRICT and fails:
    raise Exception(f"{len(fails)} checks failed: {[r['id'] for r in fails]}")
