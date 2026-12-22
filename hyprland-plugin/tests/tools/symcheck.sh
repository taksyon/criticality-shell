#!/usr/bin/env bash
# hyprland-plugin/tests/tools/symcheck.sh
#
# Would the plugin load into this exact Hyprland? Answered without loading it.
#
# Builds the plugin of this checkout (nix build, no result link) and
# checks, with nm -D and readelf only, that
#   1. every library the .so names (DT_NEEDED) is one Hyprland already has
#      loaded or one the .so's own RUNPATH finds;
#   2. every undefined symbol of the .so is defined by the Hyprland binary,
#      by a library Hyprland loads at start (its DT_NEEDED closure), or by
#      the plugin's own libraries, at the symbol version asked for;
#   3. every symbol version the .so requires (.gnu.version_r) is defined by
#      the library that will really be in the process;
#   4. the entry points the loader looks up are exported (pluginAPIVersion,
#      pluginInit; src/plugins/PluginSystem.cpp:88-89), and the Hyprland
#      commit the plugin was compiled against is the binary's;
#   5. every name the plugin hands to HyprlandAPI::findFunctionsByName (found
#      in the sources, or given with --hook) matches an exported function of
#      the binary, by the loader's own rule (the mangled name contains the
#      string; src/plugins/PluginAPI.cpp:328).
#
# Why it matters: Hyprland opens plugins with dlopen(path, RTLD_LAZY)
# (PluginSystem.cpp:77). In a .so without BIND_NOW a missing *function* is
# found only at its first call, and that kills the compositor. The script
# says which kind of .so it is looking at.
#
# It never runs or dlopens the plugin or Hyprland, talks to no compositor,
# touches no socket, and writes only to its own temporary directory (and
# Nix's log under --out).
#
#   symcheck.sh --flake REF --host NAME   build this checkout's plugin, check it
#     --so FILE          check a .so that is already built
#     --worktree DIR     the plugin of another checkout
#     --hyprland WHICH   the Hyprland to check against:
#                          running  the binary of the Hyprland running in this
#                                   session (found by reading /proc/PID/exe;
#                                   nothing is sent to it)
#                          flake    the one the plugin is built against
#                                   (nixosConfigurations.NAME.pkgs.hyprland)
#                          PATH     a bin/Hyprland or the ELF itself
#                        Default: running when one is, flake when none is.
#     --hook NAME ...    also check hook targets not yet in the sources
#     --list             also print every symbol and what defines it
#     --objects          also print every object of the process, in lookup order
#     --out DIR          as every tool here (env.sh)
#
# Exit: 0 everything resolves, 1 something does not, 2 usage or build
# error, 64 no flake or host when one is needed (it is not with --so FILE
# and a Hyprland that is running or given by path).
set -u
export LC_ALL=C
. "$(dirname "${BASH_SOURCE[0]}")/env.sh"
take_args "$@"; set -- "${ARGS[@]}"

WORKTREE=$CHECKOUT
HYPRLAND=
SO=
LIST=0
OBJECTS=0
HOOKS=()
HOOKS_UNREAD=()

die() { printf 'symcheck: %s\n' "$*" >&2; exit 2; }

while (($#)); do
    case $1 in
        --so) SO=${2:?}; shift 2 ;;
        --worktree) WORKTREE=${2:?}; shift 2 ;;
        --hyprland) HYPRLAND=${2:?}; shift 2 ;;
        --hook) HOOKS+=("${2:?}"); shift 2 ;;
        --list) LIST=1; shift ;;
        --objects) OBJECTS=1; shift ;;
        *) die "unknown argument: $1 (the usage is at the top of the script)" ;;
    esac
done

for tool in nm readelf awk sort realpath strings; do
    command -v "$tool" >/dev/null 2>&1 || die "$tool is not in PATH"
done

T=$(mktemp -d "${TMPDIR:-/tmp}/symcheck.XXXXXX") || die "no temporary directory"
trap 'rm -rf "$T"' EXIT

# ---- the plugin ------------------------------------------------------------

if [[ -z $SO ]]; then
    command -v nix >/dev/null 2>&1 || die "nix is not in PATH (or give --so FILE)"
    need_flake; need_out
    WORKTREE=$(realpath "$WORKTREE") || die "cannot find $WORKTREE"
    [[ -f $WORKTREE/nix/hyprland-plugin.nix ]] || die "$WORKTREE/nix/hyprland-plugin.nix is missing"
    printf 'building the plugin of %s (no result link)\n' "$WORKTREE"
    BUILT=$(nix_path plugin "$WORKTREE") || die "nix build failed"
    SO=$(find "$BUILT/lib" -maxdepth 1 -name '*.so' -print -quit 2>/dev/null)
    [[ -n $SO ]] || die "no .so under $BUILT/lib"
fi
[[ -r $SO ]] || die "cannot read $SO"
SO=$(realpath "$SO")

# ---- the Hyprland ELF ------------------------------------------------------

# The running one: the executable of a process of this user that is a
# Hyprland (nixpkgs' wrapped binary shows as .Hyprland-wrapped), read from
# /proc. Nothing is asked of the compositor itself.
running_hyprland() {
    local pid exe
    for pid in $(pgrep -u "$(id -u)" -i hyprland 2>/dev/null); do
        exe=$(readlink "/proc/$pid/exe" 2>/dev/null) || continue
        case ${exe##*/} in
            Hyprland | .Hyprland-wrapped) [[ -f $exe ]] && { printf '%s\n' "$exe"; return 0; } ;;
        esac
    done
    return 1
}
RUNNING=$(running_hyprland) || RUNNING=
WHICH="given with --hyprland"
case $HYPRLAND in
    '') if [[ -n $RUNNING ]]; then HYPRLAND=running; else HYPRLAND=flake; fi ;;
    running) [[ -n $RUNNING ]] || die "no Hyprland of this user is running (give --hyprland flake or a path)" ;;
esac
if [[ $HYPRLAND == running ]]; then
    HYPRLAND=$RUNNING
    WHICH="the one running in this session"
elif [[ $HYPRLAND == flake ]]; then
    need_flake; need_out
    BUILT=$(nix_path hyprland) || die "could not build the flake's Hyprland"
    HYPRLAND=$BUILT/bin/Hyprland
    WHICH="the one of --flake and --host"
    [[ -n $RUNNING ]] || WHICH="$WHICH; none is running"
fi

# nixpkgs wraps the binary: bin/Hyprland is a small launcher that execs
# bin/.Hyprland-wrapped, and that one holds the symbols.
EXE=$(realpath "$HYPRLAND") || die "cannot find $HYPRLAND"
WRAPPED=$(dirname "$EXE")/.$(basename "$EXE")-wrapped
[[ -f $WRAPPED ]] && EXE=$WRAPPED
readelf -h "$EXE" >/dev/null 2>&1 || die "$EXE is not an ELF file"

printf 'plugin:   %s\nHyprland: %s (%s)\n' "$SO" "$EXE" "$WHICH"
if [[ -n $RUNNING ]]; then
    R=$(realpath "$RUNNING"); RW=$(dirname "$R")/.$(basename "$R")-wrapped
    [[ -f $RW ]] && R=$RW
    [[ $R == "$EXE" ]] || printf 'note:     the Hyprland running in this session is another binary: %s\n' "$R"
fi

# ---- what would be in the process: DT_NEEDED closures ----------------------

dyn_needed() { readelf -dW "$1" 2>/dev/null | sed -n 's/.*(NEEDED).*\[\(.*\)\]$/\1/p'; }
dyn_soname() { readelf -dW "$1" 2>/dev/null | sed -n 's/.*(SONAME).*\[\(.*\)\]$/\1/p'; }
dyn_paths() { # RUNPATH (or RPATH) of $1, one directory a line, $ORIGIN expanded
    local origin
    origin=$(dirname "$1")
    readelf -dW "$1" 2>/dev/null | sed -n 's/.*(\(RUNPATH\|RPATH\)).*\[\(.*\)\]$/\2/p' |
        tr ':' '\n' | sed "s|\${ORIGIN}|$origin|g; s|\$ORIGIN|$origin|g"
}

# The dynamic linker's own directory stands in for its built-in search path.
INTERP=$(readelf -lW "$EXE" | sed -n 's/.*Requesting program interpreter: \(.*\)\]$/\1/p')
DEFAULT_DIRS=()
[[ -n $INTERP ]] && DEFAULT_DIRS+=("$(dirname "$INTERP")")

declare -A BY_SONAME=() BY_PATH=()
ORDER=()   # objects in lookup order: Hyprland, its libraries, the plugin, its libraries
ROLE=()    # exe | exe-lib | plugin | plugin-lib
MISSING=() # libraries that could not be found

add_object() { # path role
    ORDER+=("$1")
    ROLE+=("$2")
    BY_PATH[$1]=$((${#ORDER[@]} - 1))
}

closure() { # root-index role-of-dependencies
    local queue=("$1") qi=0 obj name dir found sn
    local -a dirs
    while ((qi < ${#queue[@]})); do
        obj=${ORDER[${queue[qi]}]}
        qi=$((qi + 1))
        mapfile -t dirs < <(dyn_paths "$obj")
        while IFS= read -r name; do
            [[ -z $name || -n ${BY_SONAME[$name]:-} ]] && continue
            found=
            if [[ $name == */* ]]; then
                [[ -e $name ]] && found=$name
            else
                for dir in "${dirs[@]}" "${DEFAULT_DIRS[@]}"; do
                    [[ -n $dir && -e $dir/$name ]] && { found=$dir/$name; break; }
                done
            fi
            if [[ -z $found ]]; then
                MISSING+=("$name, needed by $obj")
                BY_SONAME[$name]=missing
                continue
            fi
            found=$(realpath "$found")
            if [[ -n ${BY_PATH[$found]:-} ]]; then
                BY_SONAME[$name]=$found
                continue
            fi
            add_object "$found" "$2"
            BY_SONAME[$name]=$found
            sn=$(dyn_soname "$found")
            [[ -n $sn && -z ${BY_SONAME[$sn]:-} ]] && BY_SONAME[$sn]=$found
            queue+=("${BY_PATH[$found]}")
        done < <(dyn_needed "$obj")
    done
}

add_object "$EXE" exe
closure 0 exe-lib
N_EXE_OBJECTS=${#ORDER[@]}
add_object "$SO" plugin
PLUGIN_INDEX=${BY_PATH[$SO]}
closure "$PLUGIN_INDEX" plugin-lib

printf 'objects:  Hyprland and %d libraries it loads at start; the plugin brings %d more\n' \
    $((N_EXE_OBJECTS - 1)) $((${#ORDER[@]} - N_EXE_OBJECTS - 1))

# ---- symbol tables ---------------------------------------------------------

: >"$T/defs"
for i in "${!ORDER[@]}"; do
    nm -D --defined-only -P "${ORDER[i]}" 2>/dev/null | awk -v o="$i" '{ print $1 "\t" $2 "\t" o }' >>"$T/defs"
    printf '%s\t%s\t%s\n' "$i" "${ROLE[i]}" "${ORDER[i]}" >>"$T/objects"
done
nm -D --undefined-only -P "$SO" | awk '{ print $1 "\t" $2 }' >"$T/undef"
awk -F'\t' -v p="$PLUGIN_INDEX" '$3 == p' "$T/defs" >"$T/plugin-defs"

# A reference "name@VER" is met by a definition "name@@VER" or "name@VER";
# a reference without a version by "name" or the default "name@@VER".
# Definitions are read in lookup order, so the first match is the one used.
awk -F'\t' '
    function parse(full) {
        P_name = full; P_ver = ""; P_default = 1
        at = index(full, "@")
        if (!at) return
        P_name = substr(full, 1, at - 1)
        P_ver = substr(full, at + 1)
        if (substr(P_ver, 1, 1) == "@") P_ver = substr(P_ver, 2)
        else P_default = 0
    }
    FILENAME == ARGV[1] {
        parse($1)
        kind[$1] = $2; refname[$1] = P_name; refver[$1] = P_ver
        refs[P_name] = refs[P_name] "\n" $1
        next
    }
    {
        parse($1)
        if (!(P_name in refs)) next
        n = split(refs[P_name], list, "\n")
        for (k = 2; k <= n; k++) {
            r = list[k]
            if (r in hit) continue
            if (refver[r] == "" ? (P_ver == "" || P_default) : (P_ver == refver[r])) {
                hit[r] = $3; how[r] = $1 "\t" $2
            } else if (!(r in near))
                near[r] = $3 "\t" $1
        }
    }
    END {
        for (r in kind) {
            weak = (kind[r] == "w" || kind[r] == "v")
            if (r in hit) print "ok\t" r "\t" hit[r] "\t" how[r]
            else if (weak) print "weak\t" r "\t-\t-\t-"
            else if (r in near) print "version\t" r "\t" near[r] "\t-"
            else print "missing\t" r "\t-\t-\t-"
        }
    }
' "$T/undef" "$T/defs" | sort >"$T/result"

demangle() { if command -v c++filt >/dev/null 2>&1; then c++filt; else cat; fi; }
count() { awk -F'\t' -v s="$1" '$1 == s' "$T/result" | wc -l; }
object_name() { awk -F'\t' -v o="$1" '$1 == o { print $3 }' "$T/objects"; }

FAIL=0
N_UNDEF=$(wc -l <"$T/undef")
N_OK=$(count ok)
N_WEAK=$(count weak)
N_VERSION=$(count version)
N_MISSING=$(count missing)

echo
echo "== libraries"
if ((${#MISSING[@]})); then
    FAIL=1
    printf 'NOT FOUND  %s\n' "${MISSING[@]}"
else
    echo "ok: every DT_NEEDED name resolves to a file"
fi
for name in $(dyn_needed "$SO"); do
    path=${BY_SONAME[$name]:-missing}
    [[ $path == missing ]] && continue
    i=${BY_PATH[$path]}
    if ((i < N_EXE_OBJECTS)); then
        printf '  %-28s already in Hyprland: %s\n' "$name" "$path"
    else
        printf '  %-28s loaded for the plugin: %s\n' "$name" "$path"
    fi
done
if ((OBJECTS)); then
    echo "  -- every object, in lookup order"
    awk -F'\t' '{ printf "    %-10s %s\n", $2, $3 }' "$T/objects"
fi

echo
echo "== undefined symbols of the plugin: $N_UNDEF"
awk -F'\t' '
    FILENAME == ARGV[1] { role[$1] = $2; path[$1] = $3; next }
    $1 == "ok" { n[$3]++ }
    END {
        for (o in n) {
            base = path[o]; sub(/.*\//, "", base)
            printf "%7d  from %-10s %s\n", n[o], role[o], base
        }
    }
' "$T/objects" "$T/result" | sort -k1,1nr
echo "  resolved: $N_OK"
echo "  weak and absent (allowed, they read as null): $N_WEAK"
if ((N_WEAK)); then awk -F'\t' '$1 == "weak" { print "    " $2 }' "$T/result"; fi
if ((N_VERSION)); then
    FAIL=1
    echo "  DEFINED ONLY AT ANOTHER VERSION: $N_VERSION"
    awk -F'\t' '$1 == "version" { print $2 "\t" $4 "\t" $3 }' "$T/result" |
        while IFS=$'\t' read -r ref def obj; do
            printf '    %s   (nearest: %s in %s)\n' "$ref" "$def" "$(object_name "$obj")"
        done
fi
if ((N_MISSING)); then
    FAIL=1
    echo "  UNRESOLVED: $N_MISSING"
    awk -F'\t' '$1 == "missing" { print $2 }' "$T/result" | while IFS= read -r ref; do
        printf '    %s\n      %s\n' "$ref" "$(printf '%s\n' "$ref" | demangle)"
    done
fi
if ((LIST)); then
    echo "  -- every symbol and what defines it"
    awk -F'\t' '
        FILENAME == ARGV[1] { path[$1] = $3; next }
        $1 == "ok" { base = path[$3]; sub(/.*\//, "", base); print "    " $2 "  <-  " base }
    ' "$T/objects" "$T/result"
fi

echo
echo "== symbol versions the plugin requires (.gnu.version_r)"
readelf -VW "$SO" 2>/dev/null | awk '
    /^Version needs section/ { on = 1; next }
    /^Version (definition|symbols) section/ { on = 0 }
    on && / File: / { for (i = 1; i <= NF; i++) if ($i == "File:") file = $(i + 1) }
    on && / Name: / {
        weak = ($0 ~ /Flags:.*WEAK/) ? "weak" : "strong"
        for (i = 1; i <= NF; i++) if ($i == "Name:") print file "\t" $(i + 1) "\t" weak
    }
' >"$T/verneed"
VERSIONS_BAD=0
while IFS=$'\t' read -r file version strength; do
    path=${BY_SONAME[$file]:-missing}
    if [[ $path == missing ]]; then
        echo "  NO LIBRARY for $file (wanted for $version)"
        VERSIONS_BAD=1
        continue
    fi
    if readelf -VW "$path" 2>/dev/null | awk -v want="$version" '
        /^Version definition section/ { on = 1; next }
        /^Version (needs|symbols) section/ { on = 0 }
        on && / Name: / { for (i = 1; i <= NF; i++) if ($i == "Name:" && $(i + 1) == want) found = 1 }
        END { exit !found }'; then
        :
    elif [[ $strength == weak ]]; then
        echo "  weak requirement not met (allowed): $version of $file"
    else
        echo "  NOT DEFINED: $version, required of $file, loaded as $path"
        VERSIONS_BAD=1
    fi
done <"$T/verneed"
if ((VERSIONS_BAD)); then
    FAIL=1
else
    printf '  ok: %d required versions, each defined by the library that would be loaded\n' "$(wc -l <"$T/verneed")"
fi

echo
echo "== how the plugin loads"
for entry in pluginAPIVersion pluginInit; do
    if awk -F'\t' -v s="$entry" '$1 == s && $2 == "T" { found = 1 } END { exit !found }' "$T/plugin-defs"; then
        echo "  ok: exports $entry"
    else
        echo "  MISSING ENTRY POINT: $entry (the loader refuses the plugin)"
        FAIL=1
    fi
done
if awk -F'\t' '$1 == "pluginExit" && $2 == "T" { found = 1 } END { exit !found }' "$T/plugin-defs"; then
    echo "  ok: exports pluginExit"
else
    echo "  note: no pluginExit (optional; nothing of the plugin runs at unload)"
fi
if readelf -dW "$SO" | awk '/\((FLAGS|FLAGS_1|BIND_NOW)\)/ && /NOW/ { found = 1 } END { exit !found }'; then
    echo "  binding: BIND_NOW. The dynamic linker resolves every symbol inside dlopen, so a"
    echo "           missing one makes the load fail with an error instead of a later crash."
else
    echo "  binding: LAZY. Hyprland opens plugins with RTLD_LAZY, so a missing function"
    echo "           would only be found at its first call, inside the compositor."
fi
if readelf -dW "$SO" | awk '/\(FLAGS_1\)/ && /NODELETE/ { found = 1 } END { exit !found }'; then
    echo "  unload:  NODELETE is set: dlclose keeps the code mapped, a reload gets the old code"
fi
N_UNIQUE=$(awk -F'\t' '$2 == "u"' "$T/plugin-defs" | wc -l)
if ((N_UNIQUE)); then
    echo "  unload:  $N_UNIQUE GNU-unique symbols: glibc never unmaps such a library (build with -fno-gnu-unique)"
else
    echo "  unload:  no GNU-unique symbols, dlclose can unmap it"
fi
# A strong definition the plugin shares with the process is taken from the
# process (the plugin is not linked -Bsymbolic): its own copy would not run.
awk -F'\t' -v p="$PLUGIN_INDEX" -v nexe="$N_EXE_OBJECTS" '
    $3 == p { if ($2 ~ /^[TDBR]$/) { name = $1; sub(/@.*/, "", name); mine[name] = 1 }; next }
    $3 < nexe { name = $1; sub(/@.*/, "", name); if (name in mine) theirs[name] = $3 }
    END { for (name in theirs) if (name !~ /^(_init|_fini|_end|_edata|__bss_start)$/) print name "\t" theirs[name] }
' "$T/plugin-defs" "$T/defs" | sort >"$T/shadowed"
if [[ -s $T/shadowed ]]; then
    echo "  WARNING: strong symbols the plugin defines that the process already has (the process's win):"
    while IFS=$'\t' read -r name obj; do
        printf '    %s   (in %s)\n' "$(printf '%s\n' "$name" | demangle)" "$(basename "$(object_name "$obj")")"
    done <"$T/shadowed"
else
    echo "  ok: no strong symbol of the plugin is also defined by Hyprland or its libraries"
fi

# The commit the plugin was compiled against (GIT_COMMIT_HASH, a 40-digit
# literal used by __hyprland_api_get_client_hash) has to be in the binary.
strings -a "$SO" | grep -oE '\b[0-9a-f]{40}\b' | sort -u >"$T/plugin-commits"
if [[ -s $T/plugin-commits ]]; then
    strings -a "$EXE" | grep -oE '\b[0-9a-f]{40}\b' | sort -u >"$T/exe-commits"
    if grep -qxFf "$T/plugin-commits" "$T/exe-commits"; then
        printf '  ok: built against Hyprland commit %s, which is this binary\n' "$(grep -xFf "$T/plugin-commits" "$T/exe-commits" | head -1)"
    else
        printf '  BUILT FOR ANOTHER HYPRLAND: the plugin carries %s, the binary does not\n' "$(paste -sd' ' "$T/plugin-commits")"
        FAIL=1
    fi
else
    echo "  note: no commit hash found in the plugin, the build could not be matched to the binary"
fi

# ---- hook targets ----------------------------------------------------------

# from the plugin's sources, its tests left out
SOURCES_DIR=$WORKTREE/$(basename "$PLUGIN")
if [[ -d $SOURCES_DIR ]]; then
    find "$SOURCES_DIR" -path "$SOURCES_DIR/tests" -prune -o \( -name '*.cpp' -o -name '*.hpp' \) -print0 2>/dev/null |
        xargs -0 -r cat | tr '\n' ' ' >"$T/sources"
    # the name is the call's second argument: string literals (adjacent ones
    # are one string), or a constant defined as such somewhere in the sources
    literals() { grep -oE '"[^"]*"' | tr -d '"\n'; }
    while IFS= read -r arg; do
        if [[ $arg == \"* ]]; then
            name=$(printf '%s' "$arg" | literals)
        elif [[ $arg =~ ^[A-Za-z_][A-Za-z_0-9:]*$ ]]; then
            name=$(grep -oE "\\b${arg##*:}[[:space:]]*=[[:space:]]*(\"[^\"]*\"[[:space:]]*)+;" "$T/sources" | head -n 1 | literals)
            [[ -n $name ]] || HOOKS_UNREAD+=("$arg")
        else
            name=
            HOOKS_UNREAD+=("$arg")
        fi
        [[ -n $name ]] && HOOKS+=("$name")
    done < <(grep -oE 'findFunctionsByName\([^;]*;' "$T/sources" |
        sed -E 's/^findFunctionsByName\([^,]*,[[:space:]]*//; s/[[:space:]]*\)[[:space:]]*;$//' | sort -u)
fi
echo
echo "== hook targets (HyprlandAPI::findFunctionsByName)"
if ((${#HOOKS[@]} == 0)); then
    echo "  none in the sources and none given with --hook"
else
    # Hyprland runs `nm -D -j` on itself and keeps each line that contains the
    # name; lines it cannot dlsym are dropped, so only its own definitions and
    # those of its libraries count. Here: the binary's own definitions.
    nm -D --defined-only -j "$EXE" >"$T/exe-names"
    for name in $(printf '%s\n' "${HOOKS[@]}" | sort -u); do
        grep -F -- "$name" "$T/exe-names" >"$T/hook-matches"
        n=$(wc -l <"$T/hook-matches")
        if ((n == 0)); then
            echo "  NO MATCH for \"$name\": no exported symbol of the binary contains it"
            FAIL=1
        else
            echo "  \"$name\": $n exported symbols contain it, $(grep -cxF -- "$name" "$T/hook-matches") of them exactly this name (with more than one the plugin has to pick)"
            head -8 "$T/hook-matches" | demangle | sed 's/^/      /'
            ((n > 8)) && echo "      ... and $((n - 8)) more"
        fi
    done
fi

if ((${#HOOKS_UNREAD[@]})); then
    echo "  NOT CHECKED: a findFunctionsByName call whose name could not be read from the sources: ${HOOKS_UNREAD[*]} (give the name with --hook)"
fi

echo
if ((FAIL)); then
    echo "RESULT: FAIL. This plugin would not load cleanly into this Hyprland (see the lines in capitals)."
    exit 1
fi
echo "RESULT: PASS. Every undefined symbol of the plugin is defined in this Hyprland's process."
exit 0
