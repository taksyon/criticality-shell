# hyprland-plugin/tests/tools/mutate.py
# Mutation testing of the Hyprland-free logic: each mutant is the code with
# one small fault put in, and the unit tests have to fail on it. A mutant
# that passes ("survived") is a fault the tests would not notice.
# Run through mutate.sh, which supplies the compiler:
#   mutate.py --plugin DIR --out DIR [--jobs N] [--timeout S] [--only NAME]
#             [--list] SET.py...
# A set (mutants/*.py) is plain Python that defines
#   TARGET   the file the faults go into, relative to the plugin directory
#   BUILD    what to compile and run against it: the test file(s) and any
#            sources they need (tests/check_main.cpp is added)
#   MUTANTS  {name: (text as it stands, text with the fault)}; the text has
#            to be in TARGET exactly once, so a mutant that no longer
#            matches the code says so instead of testing nothing
# For every mutant: a copy of the plugin's .cpp and .hpp files under
# --out/mutate/<set>/<name>/, the fault put in, BUILD compiled with ASan and
# UBSan and run. Killed: the run exits non-zero (a failed expectation, a
# sanitizer report) or does not end within the timeout.
# Exit status: 0 every mutant killed; 1 one survived; 2 a set cannot be
# used as it is (the tests fail without any fault, a mutant's text is not
# found once, or a mutant does not compile).
import argparse, os, resource, runpy, shutil, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ap = argparse.ArgumentParser()
ap.add_argument('--plugin', required=True)
ap.add_argument('--out', required=True)
ap.add_argument('--jobs', type=int, default=4)
ap.add_argument('--timeout', type=float, default=120.0, help='seconds one run of the tests may take')
ap.add_argument('--only', help='run this one mutant')
ap.add_argument('--list', action='store_true', help='print the mutants and stop')
ap.add_argument('sets', nargs='+')
a = ap.parse_args()
PLUGIN = Path(a.plugin).resolve()
CXX = ['g++', '-std=c++26', '-g', '-O1', '-fno-omit-frame-pointer', '-fsanitize=address,undefined', '-fno-sanitize-recover=undefined', '-Itests']
SKIP = {PLUGIN / 'tests' / 'vm', PLUGIN / 'tests' / 'tools'}


def copy_tree(dst):
    if dst.exists():
        shutil.rmtree(dst)
    for root, dirs, files in os.walk(PLUGIN):
        dirs[:] = [d for d in dirs if Path(root) / d not in SKIP]
        for f in files:
            if f.endswith(('.cpp', '.hpp', '.h')):
                rel = (Path(root) / f).relative_to(PLUGIN)
                (dst / rel).parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(PLUGIN / rel, dst / rel)


def no_core():
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))


def build_and_run(d, build):
    """-> (state, detail): 'nocompile' | 'timeout' | 'ran' with (rc, log)"""
    c = subprocess.run(CXX + build + ['tests/check_main.cpp', '-o', 't'], cwd=d, capture_output=True, text=True)
    (d / 'compile.log').write_text(c.stdout + c.stderr)
    if c.returncode != 0:
        return 'nocompile', None
    try:
        r = subprocess.run([str(d / 't')], cwd=d, capture_output=True, text=True, errors='replace', timeout=a.timeout, preexec_fn=no_core)
    except subprocess.TimeoutExpired:
        return 'timeout', None
    log = r.stdout + r.stderr
    (d / 'run.log').write_text(log)
    return 'ran', (r.returncode, log)


def one(set_dir, target, build, name, old, new):
    d = set_dir / name
    copy_tree(d)
    src = (d / target).read_text()
    (d / target).write_text(src.replace(old, new))
    state, res = build_and_run(d, build)
    if state == 'nocompile':
        return 'unusable', f'DOES NOT COMPILE ({d}/compile.log)'
    if state == 'timeout':
        return 'killed', f'killed: the tests did not end within {a.timeout:g} s'
    rc, log = res
    if rc == 0:
        return 'survived', 'SURVIVED: every test passes with this fault in'
    failed = [l.split()[1] for l in log.splitlines() if l.startswith('FAIL ') and len(l.split()) > 1]
    reports = sum('runtime error:' in l or 'ERROR: AddressSanitizer' in l for l in log.splitlines())
    how = ('by ' + ' '.join(failed)) if failed else 'by no expectation'
    if reports:
        how += f', {reports} sanitizer report(s)'
    return 'killed', f'killed {how}'


worst = 0
found = False
for path in a.sets:
    spec = runpy.run_path(path)
    set_name = Path(path).stem
    target, build, mutants = spec['TARGET'], list(spec['BUILD']), dict(spec['MUTANTS'])
    if a.list:
        print(f'{set_name}: {target}, tested by {" ".join(build)}')
        for name in mutants:
            print(f'  {name}')
        continue
    if a.only:
        if a.only not in mutants:
            continue
        found = True
        mutants = {a.only: mutants[a.only]}
    set_dir = Path(a.out).resolve() / 'mutate' / set_name
    print(f'== {set_name}: {len(mutants)} mutants of {target}, tested by {" ".join(build)}', flush=True)

    # the tests as they are have to pass, or a failing mutant says nothing
    copy_tree(set_dir / '_original')
    state, res = build_and_run(set_dir / '_original', build)
    if state != 'ran' or res[0] != 0:
        print(f'  UNUSABLE: the tests do not pass without any fault ({state}; {set_dir}/_original)')
        worst = max(worst, 2)
        continue
    print(f'  no fault: {res[1].strip().splitlines()[-1]}', flush=True)

    text = (PLUGIN / target).read_text()
    counts = {'killed': 0, 'survived': 0, 'unusable': 0}
    jobs = {}
    with ThreadPoolExecutor(max_workers=max(1, a.jobs)) as pool:
        for name, (old, new) in mutants.items():
            n = text.count(old)
            if n != 1 or old == new:
                jobs[name] = ('unusable', f'NOT APPLIED: its text is in {target} {n} times, not once' if n != 1 else 'NOT APPLIED: the fault changes nothing')
            else:
                jobs[name] = pool.submit(one, set_dir, target, build, name, old, new)
        for name, j in jobs.items():
            kind, line = j if isinstance(j, tuple) else j.result()
            counts[kind] += 1
            print(f'  {name}: {line}', flush=True)
    print(f'  {set_name}: {len(mutants)} mutants, {counts["killed"]} killed, {counts["survived"]} survived, {counts["unusable"]} unusable')
    worst = max(worst, 2 if counts['unusable'] else 1 if counts['survived'] else 0)
if a.only and not a.list and not found:
    print(f'no mutant named {a.only} in the sets given', file=sys.stderr)
    sys.exit(2)
sys.exit(worst)
