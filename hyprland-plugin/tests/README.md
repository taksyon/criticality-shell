<!-- hyprland-plugin/tests/README.md -->
# Testing a feature of the plugin

A Hyprland plugin runs inside the compositor: a fault in it takes the
whole session down. So a feature is tested from the outside in, cheapest
first, and the plugin is loaded into a Hyprland only at the very end, in a
virtual machine. This is the order, with the tool for each step. All of it
was first used for `crit_shape` (window shapes), which is the worked
example throughout.

- `*_test.cpp`, `check.hpp`, `check_main.cpp`: the unit tests and their
  small harness.
- `tools/`: the build, the checks, mutation testing and fuzzing.
- `vm/`: the suite that runs a real Hyprland with the plugin, in a VM
  ([vm/README.md](vm/README.md)).

None of it is part of the plugin's build or the shell's package.

## What never happens

- Nothing here starts a compositor on your machine. The only Hyprland
  that runs is the one inside the VM of `vm/run.sh` (QEMU, in the Nix
  build sandbox).
- Nothing here talks to the Hyprland you are sitting in: no `hyprctl`, no
  socket, and the plugin is never loaded, unloaded or reloaded there.
  `symcheck.sh` reads the path of its binary from `/proc` and then only
  reads that file.
- Nothing dumps core. The test binaries run under sanitizers that print
  and exit; an `abort()` in the code under test is taken by ASan the same
  way (`tools/env.sh`).
- Nothing is written into the source tree, and no `result` link is made.
  Build output goes to `--out DIR`, or `$PLUGIN_TEST_OUT`, or
  `${XDG_CACHE_HOME:-~/.cache}/criticality-shell/plugin-tests`.

Keep it that way when adding to this: a new check that needs a live
compositor belongs in the VM suite.

## Which Hyprland

The plugin only loads into the Hyprland it was built against, so every
tool that compiles something takes the same two arguments as `vm/run.sh`:

```sh
--flake <flake> --host <host>
```

the flake whose `nixosConfigurations.<host>.pkgs` has that Hyprland: your
system's flake and host name (`--flake /etc/nixos --host "$(hostname)"`,
or `--flake 'git+file:///path/to/repo?dir=nix&submodules=1'` for a flake
in a subdirectory of a repository with submodules). The compiler and every
program the tools use come from the same pkgs. `PLUGIN_FLAKE` and
`PLUGIN_HOST` in the environment stand in for the two arguments, so they
can be set once for a session of work. There is no default: without them a
tool stops with one line saying so (exit status 64).

In the commands below, `$T` is `hyprland-plugin/tests/tools`, they are run
from `hyprland-plugin/`, and `F` stands for `--flake <flake> --host
<host>`. The times are from a laptop with 8 cores; each includes about 2 s
of Nix finding the build environment.

## The steps, for a new feature

### 1. The logic in a header without Hyprland, and unit tests

Whatever the feature decides (sizes, states, what is drawn when, a parser,
geometry) goes into a header or a source file that includes nothing of
Hyprland, and the files that do include Hyprland only act on its answers.
`shape/DrawLogic.hpp`, `shape/HitLogic.hpp`, `shape/ShapeGeom.cpp` and
`shape/ShapeSpec.cpp` are that for `crit_shape`; `HitLogic.hpp` shows how
to keep Hyprland's types out of a hook's decision with template
parameters. Then the tests: `tests/<name>_test.cpp` with `TEST(name) {
EXPECT(...); EXPECT_NEAR(a, b, eps); }` from `check.hpp`.

```sh
$T/unit.sh tests/draw_logic_test.cpp tests/hit_logic_test.cpp tests/shape_geom_test.cpp \
    tests/shape_spec_test.cpp shape/ShapeSpec.cpp shape/ShapeGeom.cpp F
```

Compiled with the plugin's g++ under ASan and UBSan and run; 79 tests,
about 35 s for all of them, 5 s for one small file. Exit status 0 all
passed, 1 a failed expectation or a sanitizer report, 3 it did not
compile.

Does not prove: anything about the code that touches Hyprland, or that
the header is used the way the tests use it.

### 2. A build with warnings

```sh
$T/build.sh dev F       # out of the tree, incremental, -Wall -Wextra
$T/build.sh real F      # the plugin's own derivation
$T/build.sh both F
```

`dev` lists every warning once and ends with `warnings: N  errors: N`;
keep both at 0. About 15 s from nothing, 3 s after a change to one file.
`real` builds `nix/hyprland-plugin.nix` as a rebuild of the system would,
under a minute when it has to build and 3 s when Nix has it. A new source
file has to be in `SOURCES` of the `Makefile` (and a header in `HEADERS`):
`dev` reads the list from there.

Does not prove: that it loads (step 5) or that it does anything right.

### 3. Shaders: checked, rendered, compared

A shader that does not compile is only found by Hyprland at the first
frame that uses it. So, without a compositor:

```sh
$T/glsl.sh header shape/shaders.hpp SHAPE_VERT /tmp/shape.vert F   # the R"#(...)#" constant, as a file
$T/glsl.sh header shape/shaders.hpp SHAPE_FRAG /tmp/shape.frag F
$T/glsl.sh check /tmp/shape.vert /tmp/shape.frag F
```

`check` is glslangValidator for GLSL ES 3.00, a link check of the pair,
and two rules of Hyprland's that glslang cannot know (`#version 300 es` on
line 1, no `#include`). 2 s.

Then what it draws, against a picture made from the geometry alone:

```sh
$T/glsl.sh render VERT FRAG OUT.png --size W H --scale S --u name=v,v,.. ...   # headless EGL
$T/glsl.sh reference SPEC.json REF.png                                          # exact coverage, supersampled
$T/glsl.sh compare OUT.png.npy REF.png.npy --diff DIFF.png --max-tol 0.3 --mean-tol 0.002
```

`tools/example/run.sh F` is all three on a small case, and a test of the
tools themselves: a cross drawn the right way has to pass and the same
cross drawn with the usual wrong shortcut (a `min()` of box distances,
which strokes the seams inside it) has to fail. 15 s. Start a new shader
from that script.

`tools/scram_shader.sh F` is the same for the SCRAM close's shader
(`shader.hpp`, or `--shader FILE.hpp`): it renders it at fixed `t` over a
premultiplied snapshot it makes (see-through rounded corners, a translucent
strip, an offset shadow) and fails on anything drawn but the window's own
picture and the glow: a backdrop, opaque corners, rgb above alpha, a glow
cut off at the box's edge, anything left after the dot; and a snapshot
whose shadow has rgb above alpha, as Hyprland's own `shadow.glsl` draws it
with colour management, must come through unchanged; with
`backdrop_alpha` set, the dead screen must show (a positive control of the
no-backdrop check). Its header lists the checks. 40 s.

What the renderer assumes: attributes `pos` and `texcoord`, both 0..1, a
triangle strip over the whole target; `res` (target px), `scale` and `tex`
(unit 0) are filled in when the shader declares them; row 0 of the PNG is
`v_uv.y` 0, the top. A `uniform mat3 proj` gets a stand-in taking 0..1 to
clip space, not Hyprland's own matrix. Vectors, matrices (column-major)
and arrays are given as flat comma lists; a uniform not given stays 0 and
is named on stderr. In zsh, keep a list of `--u` arguments in an array.

Tolerances: an edge antialiased as a ramp one device px wide differs from
exact coverage by up to about 0.26 at edges and concave corners. Judge by
the mean (under 0.002) and by looking at the diff picture.

Does not prove: that the plugin sets the uniforms the way the test did,
that Hyprland's projection, blending and colour management give the same
on screen, or anything about another GPU driver. The VM suite measures
the real frames.

### 4. Static checks

```sh
$T/static.sh cppcheck FILE.cpp... F    # 1 s
$T/static.sh tidy FILE.cpp... F        # clang-tidy, about 10 s a file
$T/static.sh analyzer FILE.cpp... F    # g++ -fanalyzer, about 15 s a file
```

On the files of the feature. They print what they find; read it, the exit
status says little. Some of it is noise to decide about once: a hook has
to take its arguments as Hyprland's function does, whatever
`performance-unnecessary-value-param` says.

Does not prove: much. It finds the obvious, and is cheap.

### 5. Would it load: the symbol check

```sh
$T/symcheck.sh F
```

Hyprland opens a plugin with `dlopen`. A symbol the plugin needs and the
running binary does not have means a refused load at best and a dead
compositor at worst. This builds the real derivation and checks with `nm`
and `readelf`, without loading anything: every library and every
undefined symbol resolves in that Hyprland's process, at the version
asked for; the entry points are there; the plugin was built against the
commit the binary is; and every function the plugin hooks by name
(`findFunctionsByName`) is exported by the binary. It ends with `RESULT:
PASS` or `RESULT: FAIL` (exit status 0 or 1). 12 s.

By default the Hyprland is the one running in your session, so after a
system update without a new login it says, correctly, that the plugin
built for the new Hyprland does not fit the old one still running.
`--hyprland flake` checks against the one of the flake instead; that one
is also taken when no Hyprland is running.

Does not prove: that `pluginInit` succeeds, or that a hooked function
still has the arguments the hook assumes. A hook's name is read from the
sources when it is a string or a constant made of strings; give any other
with `--hook NAME`.

### 6. Mutation: would the tests notice

```sh
$T/mutate.sh F                  # every set in tools/mutants/
$T/mutate.sh draw_logic F
$T/mutate.sh draw_logic --only fade-never-ends F
```

Each mutant is the logic with one small fault put in (a `>=` for a `>`, a
forgotten term, a check left out); the unit tests are built against it and
have to fail. `SURVIVED` means the tests pass with the fault in: write the
test that catches it. 21 mutants of `shape/DrawLogic.hpp` in 22 s. Exit
status 0 all killed, 1 one survived, 2 a mutant could not be used.

For a new logic file: a new set, `tools/mutants/<name>.py`, with the file,
what to compile to test it, and the faults as pairs of text (as it stands,
with the fault). `mutants/draw_logic.py` is the model; `mutate.py` has the
rules. Write the faults you would be afraid of, one for each thing a test
is there to hold. When the code changes under a mutant it is reported as
`NOT APPLIED` rather than passed over: bring its text up to date.

Does not prove: more than the faults listed. A set with every mutant
killed says those faults are caught, not that the tests are complete.

### 7. Fuzzing

```sh
$T/fuzz.sh F                    # 20 s
$T/fuzz.sh --seconds 300 F
$T/fuzz.sh --seconds 60 F -- -fno-wrapv
```

Random and hostile inputs (NaN, infinities, the ends of each type) into
the logic, under ASan and UBSan, with properties that have to hold for all
of them: a value stays in its range, a size that reaches an allocation is
a size. `fuzz/draw_logic_fuzz.cpp` is the model, `fuzz/fuzz.hpp` the
harness (`FUZZ(name, share) { ... fuzz::bad("what", "x %g", x); }`). A new
logic header gets a new `fuzz/<name>_fuzz.cpp`; `fuzz.sh` runs every one,
the time shared between them. It ends with the violations and `sanitizer
reports: N`. Exit status 0 neither, 1 either, 3 a harness did not compile.

First it tries the sanitizers themselves and prints which kinds of fault
this compiler reports. One is not reported by default: signed integer
overflow, because nixpkgs' compiler wrapper builds everything with
`-fno-strict-overflow`, the plugin's derivation included, so it wraps.
`-- -fno-wrapv` has UBSan report it, which is what a build outside Nix
would be exposed to.

Where a property mirrors code that needs Hyprland (the order of the size
checks in `ShapeDecoration.cpp`, say), the harness has a copy of that
order: keep the two in step.

Does not prove: anything for inputs it did not happen to make, or for
properties nobody wrote down. 20 s is a smoke test; run minutes before a
first load.

### 8. In a real Hyprland: the VM suite

```sh
tests/vm/run.sh --flake <flake> --host <host> --sections <the feature's> --jobs 2
tests/vm/run.sh --flake <flake> --host <host> --jobs 2          # all of it, 25 minutes
```

[vm/README.md](vm/README.md) has what it proves and what it leaves. One
at a time: two VMs on one machine starve each other, and so does a long
compile beside one.

A section for a new feature is a file of its own in `vm/`
([vm/README.md](vm/README.md#adding-a-section) has the steps and every
helper by name):

1. `vm/<name>.py` with `def sec_<name>():`, its name in `scriptParts` of
   `vm/shapes-test.nix` and a `run("<name>", sec_<name>)` line in
   `vm/main.py`. `vm/fadelife.py` is one to copy from.
2. Drive Hyprland with the helpers the other sections use (`lua()` for
   `hyprctl eval`, `cfg()` for config values, `dsp()` for dispatchers,
   `spawn()` for windows), measure (`shot()` and `pix.py` for what is on
   screen, `frames_in()` and `wait_idle()` for whether anything is still
   being drawn, `plugin_errs()` for the log), and record every check
   with `rec("<number>.<case>", ok, "what was measured")`. A check that
   could not be made is recorded with `"NOT TESTED"` in place of `ok` and
   the reason, never left out; something measured but not judged, a
   stated limit say, with `"NOTE"`.
3. Leave the session as the next section expects it: windows closed,
   config values put back.
4. A new pixel check goes into `vm/pix.py` with a case in
   `vm/pix_selftest.py` that passes a right picture and fails the fault it
   is there to find, so the check itself is tested without a VM (`python3
   pix_selftest.py`).
5. A case that may bring Hyprland down asks `death()` after each step and
   says which it was: `crashed()`, or `provoked()` when the same thing
   kills a Hyprland without the plugin and no frame of the plugin's is on
   the stack (`vm/hostile.py` does both). A provoked death is a NOTE with
   the stack in it, never a silent pass.
6. `git add` new files before a run (the suite takes the checkout's
   tracked files), run with `--sections <name>` until it holds, then the
   whole suite once.

What belongs here and nowhere else: the lifecycle (load, unload and
reload with the feature in use, a client killed mid-way, a config reload;
section `fadelife` does these to a window in the middle of an animation),
hostile config values through Hyprland's own parser (section `hostile`),
and anything on screen.

Does not prove: a real GPU (the VM renders in software), HDR, several
monitors, or timing under load.

## The tools

| tool | what it does | time | does not prove |
|---|---|---|---|
| `unit.sh FILE.cpp... F [-- flags]` | plain C++ under ASan and UBSan, tests from `check.hpp` | 35 s all, 5 s one small file | the code that touches Hyprland |
| `build.sh dev [PLUGIN_DIR] F` | out-of-tree incremental build, `-Wall -Wextra`, warnings listed and counted | 15 s cold, 3 s one file | that it loads or works |
| `build.sh real [CHECKOUT] F` | the plugin's derivation, no `result` link; prints the `.so` | under 1 min, 3 s cached | the same |
| `build.sh both [CHECKOUT] F` | `dev`, then `real` | | |
| `glsl.sh check VERT FRAG F` | glslangValidator (GLSL ES 3.00), link check, Hyprland's rules for plugin shaders | 2 s | what it draws |
| `glsl.sh header FILE.hpp NAME OUT F` | a `R"#(...)#"` shader constant of a header, as a file | 2 s | |
| `glsl.sh render VERT FRAG OUT.png --size W H ... F` | headless EGL render: `OUT.png` and `OUT.png.npy` (float, premultiplied) | 2 s | the uniforms and matrix Hyprland really gives; another driver |
| `glsl.sh reference SPEC.json OUT.png [--ss N] F` | fill and stroke of polygons and unions of rectangles from the geometry, N x N supersampled (`refraster.py` has the format) | 4 s | curves: polygons and rectangles only |
| `glsl.sh compare A B [--diff D.png] [--max-tol T] [--mean-tol T] F` | error per channel, the worst px, a diff picture; exit 0 within tolerance, 1 outside, 2 sizes differ | 2 s | |
| `example/run.sh F` | the three above on a cross: the right shader passes, the wrong one is caught | 15 s | |
| `static.sh tidy\|cppcheck\|analyzer FILE.cpp... F` | clang-tidy, cppcheck, `g++ -fanalyzer` in the plugin's build environment | 1 to 15 s a file | little: the obvious |
| `symcheck.sh [--hyprland running\|flake\|PATH] [--so FILE] [--hook NAME] F` | every symbol, library, version and hook target of the built `.so` against a Hyprland binary, read only | 12 s | that `pluginInit` succeeds; a hooked function's arguments |
| `mutate.sh [SET...] [--only NAME] [--list] F` | one fault at a time into the logic; the unit tests have to fail | 22 s for 21 | faults not listed |
| `fuzz.sh [HARNESS.cpp...] [--seconds N] [--seed N] F [-- flags]` | hostile inputs under ASan and UBSan, properties checked | 20 s by default | inputs not made, properties not written |
| `vm/run.sh --flake .. --host .. [--sections LIST]` | the plugin in a real Hyprland in a VM, screenshots measured | 25 min all, 3 to 6 min a section | a real GPU, HDR, several monitors |

`env.sh` (sourced by all of them) has the arguments they share, where
output goes and how a test binary is run; `env.nix` what they take from
Nix; `plugin.mk` is the makefile of `build.sh dev`. The Python files
(`render.py`, `refraster.py`, `compare.py`, `mutate.py`) are run through
the scripts, which supply a Python with numpy, Pillow and moderngl.

For another plugin: the tools find the sources, the tests and the
derivation from where they are (four lines at the top of `env.sh`, and the
`plugin` line of `env.nix`). Everything else is the same.
