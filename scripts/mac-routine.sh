#!/usr/bin/env bash

###############################################################################
# Script: mac-routine.sh
# Version: see VERSION file
#
# Purpose:
#   Run the weekly maintenance routine in a fixed order and PROVE, between
#   every step, that nothing has taken root ownership of Homebrew Ruby or
#   changed the gem version.
#
#   Order: topgrade -> mo clean -> brew doctor -> brew cleanup
#
# WHY THIS EXISTS
#   On 2026-09-16 a RubyGems 4.0.21 tree was written into
#   /opt/homebrew/lib/ruby/site_ruby/ as root (Homebrew ships 4.0.20). The
#   root-owned files then blocked `brew link` and `brew cleanup`, and the
#   routine could not finish. Which process issued it is still unproven, so
#   this wrapper does not guess: it measures before and after every step and
#   stops at the first step that changes the picture.
#
# NEVER
#   - calls sudo. The fix commands it prints are for the user to run.
#   - hangs on a prompt of its own. topgrade runs --no-ask-retry, and the
#     Containers step is disabled when no container runtime is running. The
#     flag set was read out of `topgrade --help` on 2026-10-10 (topgrade
#     17.12.3), re-verified against 17.16.0 on 2026-11-11, and pinned by a
#     test. One external prompt remains possible: a Homebrew cask upgrade
#     may ask for your password to remove an app's auto-update service
#     (measured live with the VS Code cask on 2026-11-11, where the wait
#     ran 45 minutes). The routine waits for you; run it when you can be
#     at the keyboard to type your password.
#   - deletes anything.
#   - upgrades the OS. `--disable system` keeps the macOS system-update step
#     out of a maintenance run: a recorded run had that step auto-consent
#     through --yes to downloading a full macOS upgrade and prompt for a
#     password mid-routine. An OS upgrade is a deliberate decision, not part
#     of this routine.
#
# Usage: mac-routine [--dry-run] [--help]
###############################################################################

set -uo pipefail

readonly PROGRAM_NAME="${0##*/}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RGH_LIB="${RGH_LIB:-${SCRIPT_DIR}/lib/ruby_gem_health.sh}"
if [ ! -r "$RGH_LIB" ]; then
    printf 'mac-routine: cannot read %s\n' "$RGH_LIB" >&2
    exit 2
fi
# shellcheck source=lib/ruby_gem_health.sh
source "$RGH_LIB"

usage() {
    cat <<EOF
Usage: ${PROGRAM_NAME} [OPTIONS]

Run topgrade, mo clean, brew doctor and brew cleanup in order, measuring
root-owned files and the gem version between every step. Stops at the first
step that changes either. Never uses sudo. Never deletes anything.

Options:
  --dry-run   Measure only. Run every check, run no maintenance command.
  -h, --help  Show this text.

Environment:
  RGH_HOMEBREW_ROOT   Override the Homebrew root (default /opt/homebrew)
  RGH_GEM_HOME        Override the user gem home (default ~/.gem)
  RGH_LIB             Override the path to lib/ruby_gem_health.sh

Exit codes:
  0   every step ran and the final health report has no FAIL line (a WARN is still 0)
  1   the final health report found damage, or a step exited non-zero - see its FAIL lines
  2   usage error, or the health library is unreadable
  3   a step changed ownership or broke gem parity; the routine aborted there
EOF
}

DRY_RUN=0
# Steps that exited non-zero. The routine keeps going (a failed step is not
# damage), but the final line must name them and the exit code must say so.
FAILED_STEPS=()
# Optional per-step timeout in seconds for steps that run through run_step and
# are known to be able to block (brew cleanup today). 0 = unbounded, which is
# the documented behaviour for interactive steps (topgrade, mo clean).
RUN_STEP_LIMIT=0
# PREV_* are forced empty here so an ambient exported variable of the same
# name cannot seed drift_check with garbage: measure() seeds them from the
# baseline on first use regardless.
PREV_HB='' PREV_GEM='' PREV_GEMV=''
# The parser takes exactly one argument. The guard sits before the case so
# even a valid option followed by a stray argument is rejected instead of
# being silently executed on the leading option.
[ "$#" -le 1 ] || {
    printf 'Unexpected argument: %s\nTry %s --help\n' "$2" "$PROGRAM_NAME" >&2
    exit 2
}
case "${1:-}" in
    --dry-run) DRY_RUN=1 ;;
    -h | --help)
        usage
        exit 0
        ;;
    '') ;;
    *)
        printf 'Unknown option: %s\nTry %s --help\n' "$1" "$PROGRAM_NAME" >&2
        exit 2
        ;;
esac

# ---- measurement ----------------------------------------------------------
#
# One snapshot = the two numbers that detect the 2026-09-16 damage. Taken
# before the first step and again after every step.

measure() {
    ROOT_HB="$(rgh_root_owned_count "$RGH_HOMEBREW_ROOT")"
    ROOT_GEM="$(rgh_root_owned_count "$RGH_GEM_HOME")"
    GEMV="$(rgh_active_gem_version)"
    [ -n "$GEMV" ] || GEMV='none'
    if [ -z "${PREV_HB:-}" ]; then
        PREV_HB="$ROOT_HB"
        PREV_GEM="$ROOT_GEM"
        PREV_GEMV="$GEMV"
    fi
}

show() {
    printf '    %-22s root-owned: %s=%s ~/.gem=%s   gem -v: %s\n' \
        "$1" "$RGH_HOMEBREW_ROOT" "$ROOT_HB" "$ROOT_GEM" "$GEMV"
}

accept() {
    PREV_HB="$ROOT_HB"
    PREV_GEM="$ROOT_GEM"
    PREV_GEMV="$GEMV"
}

# Stop the routine if this step changed ownership or the gem version. The two
# are reported separately because they have different causes: a new root-owned
# file is a privilege problem, a changed gem -v is a RubyGems override problem.
drift_check() {
    local where="$1" drifted=0 p

    if [ "$ROOT_HB" != "$PREV_HB" ] || [ "$ROOT_GEM" != "$PREV_GEM" ]; then
        drifted=1
        printf '\nSTOPPED after step: %s\n' "$where"
        printf '  root-owned entries changed: %s %s -> %s, ~/.gem %s -> %s\n' \
            "$RGH_HOMEBREW_ROOT" "$PREV_HB" "$ROOT_HB" "$PREV_GEM" "$ROOT_GEM"
        printf '  root-owned paths now present:\n'
        while IFS= read -r p; do
            [ -n "$p" ] && printf '    %s\n' "$p"
        done < <(rgh_root_owned_list "$RGH_HOMEBREW_ROOT" "$RGH_GEM_HOME" | head -10)
        printf '  fix (needs your password, run it yourself):\n'
        # shellcheck disable=SC2016  # $(whoami) is printed for the user to run, not expanded here
        printf '    sudo find %s -user root -exec chown -h "$(whoami)":admin {} +\n' "$RGH_HOMEBREW_ROOT"
    fi

    if [ "$GEMV" != "$PREV_GEMV" ]; then
        # Parity of the new state decides the verdict. Its PASS line is
        # printed by the final health report, so the NOTE only explains the
        # decision - the check's own output is discarded here either way.
        if rgh_check_gem_version_parity >/dev/null; then
            printf '\nNOTE after step: %s\n' "$where"
            printf '  gem -v changed: %s -> %s\n' "$PREV_GEMV" "$GEMV"
            printf '  the active version matches what the active Ruby ships:\n'
            printf '  a Ruby keg upgrade, not an override. Continuing; the PASS\n'
            printf '  line from this same check appears in the final health report.\n'
        else
            drifted=1
            printf '\nSTOPPED after step: %s\n' "$where"
            printf '  gem -v changed: %s -> %s\n' "$PREV_GEMV" "$GEMV"
            printf '  a site_ruby override was installed or removed\n'
            printf '  fix (moves, never deletes):\n'
            # shellcheck disable=SC2016  # $(date) is printed for the user to run
            printf '    TS=$(date +%%Y%%m%%d-%%H%%M%%S); mkdir -p ~/Developer/Backups/site_ruby-stale-$TS\n'
            # shellcheck disable=SC2016  # $TS is set by the line above
            printf '    mv %s/lib/ruby/site_ruby/* ~/Developer/Backups/site_ruby-stale-$TS/\n' \
                "$RGH_HOMEBREW_ROOT"
        fi
    fi

    [ "$drifted" = "0" ] && return 0
    printf '\nRoutine aborted. No step after this one was run.\n'
    exit 3
}

# ---- steps -----------------------------------------------------------------

# A container runtime that actually answers, not merely one installed: OrbStack
# present but stopped produces the same topgrade prompt as none at all.
containers_running() {
    command -v docker >/dev/null 2>&1 || command -v orb >/dev/null 2>&1 || return 1
    docker info >/dev/null 2>&1
}

# /opt/homebrew/bin/node and npx are links into the node keg. An interrupted
# upgrade or topgrade can leave the keg installed but unlinked, which breaks
# every node-based MCP server. Repair it at the steps that can unlink kegs.
NODE_LINK_DIR="${MAC_ROUTINE_NODE_LINK_DIR:-/opt/homebrew/bin}"
NODE_OPT_DIR="${MAC_ROUTINE_NODE_OPT_DIR:-/opt/homebrew/opt/node/bin}"

node_links_ok() {
    [ -x "$NODE_LINK_DIR/node" ] && [ -x "$NODE_LINK_DIR/npx" ]
}

ensure_node_linked() {
    local where="$1"
    if [ "$DRY_RUN" = "1" ]; then
        printf '(dry run: node link after %s not executed)\n' "$where"
        return 0
    fi
    # The links ARE the observable state brew doctor reports on: when the keg
    # is unlinked, /opt/homebrew/bin/node and npx do not exist. Checking them
    # first also keeps this repair from running a second brew doctor.
    if node_links_ok; then
        printf 'PASS  node and npx linked after %s\n' "$where"
        return 0
    fi
    printf 'node unlinked after %s; running brew link --overwrite node\n' "$where"
    if run_limited "${MAC_ROUTINE_LINK_TIMEOUT:-120}" brew link --overwrite node && node_links_ok; then
        printf 'PASS  node and npx re-linked after %s\n' "$where"
        return 0
    fi
    printf 'FAIL  node/npx still unlinked after %s\n' "$where"
    FAILED_STEPS+=("node link after $where")
    return 1
}

# The OpenCode service watches a T temp directory created at its startup.
# mo clean can delete that directory while the service still holds it, so
# the /reload endpoint then fails with DirectoryNotFoundError. Stopping the
# service for that step is the same pattern already used for uv cache clean.
OPENCODE_STOPPED_FOR_CLEAN=0

stop_opencode_for_clean() {
    if [ "$DRY_RUN" = "1" ]; then
        printf '(dry run: opencode service stop/start not executed)\n'
        return 0
    fi
    if ! command -v opencode >/dev/null 2>&1; then
        printf 'INFO  opencode CLI not on PATH; cannot stop the service for mo clean\n'
        return 0
    fi
    if opencode service stop; then
        OPENCODE_STOPPED_FOR_CLEAN=1
    else
        printf 'FAIL  could not stop the OpenCode service before mo clean\n'
        FAILED_STEPS+=("opencode service stop")
        # A stop that does not complete must not strand the routine: the service
        # is then expected to still be running, and the routine restarts it after
        # mo clean either way. The final health report keeps the FAIL.
        printf 'WARN  opencode service stop did not complete; routine continues and restarts the service after mo clean\n'
        OPENCODE_STOPPED_FOR_CLEAN=1
    fi
}

start_opencode_after_clean() {
    [ "$DRY_RUN" = "1" ] && return 0
    [ "$OPENCODE_STOPPED_FOR_CLEAN" = "1" ] || return 0
    if opencode service start; then
        printf 'PASS  OpenCode service restarted after mo clean\n'
    else
        printf 'FAIL  could not restart the OpenCode service after mo clean\n'
        FAILED_STEPS+=("opencode service start")
    fi
    OPENCODE_STOPPED_FOR_CLEAN=0
}

# Final proof, printed as one line so the routine's result is unambiguous.
check_node_and_mcp() {
    local bad=0
    local checker="${MAC_ROUTINE_MCP_CHECK:-$HOME/Developer/Workstation-Checks-And-Automation/scripts/mcp-handshake-check.py}"
    if [ ! -x "$NODE_OPT_DIR/node" ] || [ ! -x "$NODE_OPT_DIR/npx" ]; then
        printf 'FAIL  node, npx linked and MCP handshakes pass: opt binaries missing\n'
        FAILED_STEPS+=("node opt binaries")
        bad=1
    elif [ -x "$checker" ] || [ -f "$checker" ]; then
        if [ -x "$checker" ]; then
            "$checker" --timeout 90 || bad=1
        else
            python3 "$checker" --timeout 90 || bad=1
        fi
        [ "$bad" -eq 0 ] || FAILED_STEPS+=("MCP handshakes")
    else
        printf 'FAIL  MCP handshake checker missing: %s\n' "$checker"
        FAILED_STEPS+=("MCP handshake checker")
        bad=1
    fi
    if [ "$bad" -eq 0 ]; then
        printf 'PASS  node, npx linked and MCP handshakes pass\n'
    else
        printf 'FAIL  node, npx linked and MCP handshakes pass\n'
    fi
    return "$bad"
}

# A signal received while a limited step is running must stop that step's
# whole process group, not just the shell: the child runs in its own group.
# Reads run_limited's locals (bash dynamic scope), restores the caller's traps
# and exits with the conventional 128+signal status.
run_limited_interrupted() {
    local code="$1" grace=0
    trap - INT TERM
    if [ "${child:-0}" -gt 0 ] && kill -0 "$child" 2>/dev/null; then
        kill -TERM -"$child" 2>/dev/null
        while kill -0 "$child" 2>/dev/null && [ "$grace" -lt 5 ]; do
            sleep 1
            grace=$((grace + 1))
        done
        kill -KILL -"$child" 2>/dev/null
    fi
    wait "$child" 2>/dev/null
    if [ -n "${prev_int:-}" ]; then eval "$prev_int"; else trap - INT; fi
    if [ -n "${prev_term:-}" ]; then eval "$prev_term"; else trap - TERM; fi
    exit "$code"
}

# Run COMMAND under a process-group-aware timeout of TIMEOUT_S seconds.
# bash 3.2 has no `timeout(1)`: emulate with a background job in its own
# process group (`set -m`) and a group-scoped TERM -> KILL. Returns the
# command's exit status, or 124 on timeout; the group is always cleaned up so
# no grandchild is left behind. INT/TERM received while waiting are cleaned up
# the same way, then exit 130/143.
run_limited() {
    local timeout_s="$1"
    shift
    local child=0 rc=0
    local prev_int prev_term
    prev_int="$(trap -p INT)"
    prev_term="$(trap -p TERM)"
    set -m
    "$@" &
    child=$!
    trap 'run_limited_interrupted 130' INT
    trap 'run_limited_interrupted 143' TERM
    local waited=0
    while kill -0 "$child" 2>/dev/null; do
        sleep 1
        waited=$((waited + 1))
        [ "$waited" -ge "$timeout_s" ] && break
    done
    if kill -0 "$child" 2>/dev/null; then
        kill -TERM -"$child" 2>/dev/null
        local grace=0
        while kill -0 "$child" 2>/dev/null && [ "$grace" -lt 5 ]; do
            sleep 1
            grace=$((grace + 1))
        done
        if kill -0 "$child" 2>/dev/null; then
            kill -KILL -"$child" 2>/dev/null
        fi
        wait "$child"
        rc=124
    else
        wait "$child"
        rc=$?
    fi
    trap - INT TERM
    [ -n "$prev_int" ] && eval "$prev_int"
    [ -n "$prev_term" ] && eval "$prev_term"
    set +m
    return "$rc"
}

run_step() {
    local label="$1"
    shift
    printf '\n==> %s\n    $ %s\n' "$label" "$*"
    if [ "$DRY_RUN" = "1" ]; then
        printf '    (dry run: not executed)\n'
        return 0
    fi
    local rc=0 start
    start=$(date +%s)
    if [ "${RUN_STEP_LIMIT:-0}" -gt 0 ]; then
        run_limited "${RUN_STEP_LIMIT}" "$@"
    else
        "$@"
    fi
    rc=$?
    printf '    exit %d\n' "$rc"
    printf '    elapsed %ds\n' "$(($(date +%s) - start))"
    [ "$rc" -eq 0 ] || FAILED_STEPS+=("$label")
    return 0
}

main() {
    local started_at
    started_at=$(date +%s)
    printf '=== %s: topgrade -> mo clean -> brew doctor -> brew cleanup ===\n' "$PROGRAM_NAME"
    [ "$DRY_RUN" = "1" ] && printf '(dry run: measurement only)\n'

    measure
    printf 'baseline:\n'
    show 'before'

    # 1. topgrade. --no-ask-retry removes the interactive
    # "Retry? (y)es/(N)o/(s)hell/(q)uit" prompt. gem and ruby_gems are disabled
    # on purpose: ruby_gems runs `sudo gem update --system`, which is the exact
    # command that caused the 2026-09-16 damage. system is disabled on purpose:
    # a recorded run had the macOS system-update step auto-consent through
    # --yes to downloading a full macOS upgrade and prompt for a password
    # mid-routine; an OS upgrade is a policy decision, not part of maintenance.
    local tg=(topgrade --yes --no-ask-retry
        --disable gem --disable ruby_gems --disable microsoft_office
        --disable system --disable node --disable pipx)
    # npm is owned by the Homebrew node keg. topgrade's `node` step runs
    # `npm update --location=global`, which writes into Homebrew's lib tree and
    # produced broken man symlinks in the 2026-12-01 routine. Homebrew stays the
    # only manager of its own node/npm. The pipx step is disabled because pipx
    # manages no packages here; it would only start Homebrew's Python 3.15 and
    # contact package indexes for no benefit.
    if ! containers_running; then
        printf '\n(no container runtime is answering; Containers step disabled to avoid the retry prompt)\n'
        tg+=(--disable containers)
    fi
    # topgrade's Skills step runs /opt/homebrew/bin/npx, whose shebang is
    # "#!/usr/bin/env node". Homebrew node 26.15.1 fails HTTPS requests with
    # EBADF on this network, while node 24.12.0 in /usr/local/bin completes
    # the same registry request in ~110ms. Put /usr/local/bin first so that
    # step resolves the working node without changing any tool or version.
    export PATH="/usr/local/bin:$PATH"
    local node_linked_before
    if node_links_ok; then node_linked_before='linked'; else node_linked_before='unlinked'; fi
    printf 'node state before topgrade: %s\n' "$node_linked_before"
    run_step 'topgrade' "${tg[@]}"
    measure
    drift_check topgrade
    show 'after topgrade'
    accept
    ensure_node_linked 'topgrade'

    # 2. mo clean. Not time-boxed: it prompts, and this wrapper will not answer
    #    for the user. Mole refuses to run as root by itself.
    # Mole empties the whole Bin when its process has Full Disk Access and knows
    # nothing about REMOVE-AFTER-* labels. Stash unexpired labelled items out of
    # the Bin first; restore them afterwards, including when a step aborts.
    # MAC_ROUTINE_BIN_GUARD is a test seam: fixtures that stub mo clean
    # point it at a missing path so the guard is not exercised.
    local bin_guard="${MAC_ROUTINE_BIN_GUARD:-$HOME/.config/opencode/bin/bin-guard}"
    local stashed=0 skip_mo=0
    stop_opencode_for_clean
    if [ "$DRY_RUN" != "1" ] && [ -x "$bin_guard" ]; then
        if "$bin_guard" stash; then
            stashed=1
        else
            # The Bin could not be listed (e.g. macOS privacy denial). Never
            # empty it unprotected: skip this one step and say so once.
            printf 'bin-guard: Bin cannot be listed; skipping mo clean (unprotected Trash cleanup avoided)\n'
            skip_mo=1
        fi
    fi
    restore_bin_items() {
        [ "$stashed" = "1" ] || return 0
        "$bin_guard" restore || printf 'bin-guard: RESTORE FAILED - check ~/.local/state/opencode/bin-guard-hold\n' >&2
        stashed=0
    }
    # An aborted routine must not leave the service stopped either.
    trap 'restore_bin_items; start_opencode_after_clean' EXIT
    trap 'restore_bin_items; start_opencode_after_clean; exit 130' INT
    trap 'restore_bin_items; start_opencode_after_clean; exit 143' TERM
    if [ "$skip_mo" -eq 1 ]; then
        printf '    (mo clean skipped: Bin could not be listed)\n'
    else
        run_step 'mo clean' mo clean
    fi
    restore_bin_items
    trap - EXIT INT TERM
    start_opencode_after_clean
    measure
    drift_check 'mo clean'
    show 'after mo clean'
    accept

    # 3. brew doctor. Its first result is informational: brew cleanup often
    # fixes what it reports (e.g. broken symlinks). The final verdict is the
    # state after cleanup; the first finding is printed as a WARN.
    local doctor_first_rc=0
    local doctor_first_start
    doctor_first_start=$(date +%s)
    printf '\n==> brew doctor\n    $ env HOMEBREW_NO_AUTO_UPDATE=1 brew doctor\n'
    if [ "$DRY_RUN" = "1" ]; then
        printf '    (dry run: not executed)\n'
    else
        run_limited "${MAC_ROUTINE_DOCTOR_TIMEOUT:-120}" env HOMEBREW_NO_AUTO_UPDATE=1 brew doctor
        doctor_first_rc=$?
        printf '    exit %d\n' "$doctor_first_rc"
    fi
    printf '    elapsed %ds\n' "$(($(date +%s) - doctor_first_start))"
    measure
    drift_check 'brew doctor'
    show 'after brew doctor'
    accept

    # 4. brew cleanup
    RUN_STEP_LIMIT="${MAC_ROUTINE_CLEANUP_TIMEOUT:-300}"
    run_step 'brew cleanup' brew cleanup
    RUN_STEP_LIMIT=0
    measure
    drift_check 'brew cleanup'
    show 'after brew cleanup'
    ensure_node_linked 'brew cleanup'

    # Re-check after cleanup; this result decides PASS/FAIL.
    local doctor_final_rc=0
    local doctor_final_start
    doctor_final_start=$(date +%s)
    printf '\n==> brew doctor (after cleanup)\n    $ env HOMEBREW_NO_AUTO_UPDATE=1 brew doctor\n'
    local doctor_final_out=''
    if [ "$DRY_RUN" != "1" ]; then
        doctor_final_out="$(run_limited "${MAC_ROUTINE_DOCTOR_TIMEOUT:-120}" env HOMEBREW_NO_AUTO_UPDATE=1 brew doctor 2>&1)"
        doctor_final_rc=$?
        printf '%s\n' "$doctor_final_out"
        printf '    exit %d\n' "$doctor_final_rc"
    fi
    printf '    elapsed %ds\n' "$(($(date +%s) - doctor_final_start))"
    if [ "$doctor_first_rc" -ne 0 ] && [ "$doctor_final_rc" -eq 0 ]; then
        printf 'WARN  brew doctor found a problem before cleanup; cleanup fixed it\n'
    elif [ "$doctor_final_rc" -ne 0 ]; then
        # Homebrew 7.0.21 restored the duplicate-name doctor checks. A tap
        # formula or cask sharing a name with core is a maintainer debugging
        # notice, not a broken install. Excuse that one condition only: exit 1
        # (brew's findings code) with nothing but those two warning headers.
        # A timeout, another Warning/Error line, or no warning text still fails.
        local other_warning=0
        local allowed_seen=0
        local shadowed=''
        local line
        while IFS= read -r line; do
            case "$line" in
                'Warning: The following casks have the same name as core casks:' | \
                    'Warning: The following formulae have the same name as core formulae:')
                    allowed_seen=1
                    ;;
                'Warning:'* | 'Error:'*) other_warning=1 ;;
                '  '*/*)
                    case "$line" in
                        '  brew '*) ;;
                        *) shadowed="${shadowed:+$shadowed, }${line#  }" ;;
                    esac
                    ;;
            esac
        done <<EOF
$doctor_final_out
EOF
        if [ "$doctor_final_rc" -ne 1 ] || [ "$other_warning" -ne 0 ] || [ "$allowed_seen" -eq 0 ]; then
            printf 'FAIL  brew doctor still reports a problem after cleanup\n'
            FAILED_STEPS+=('brew doctor after cleanup')
        else
            printf 'INFO  brew doctor reports only tap names shared with core; no FAILED step\n'
            [ -n "$shadowed" ] && printf '      %s\n' "$shadowed"
        fi
    fi

    printf '\n==> final Ruby/gem health\n'
    rgh_report
    local health_rc=$?
    if [ "$DRY_RUN" != "1" ]; then
        check_node_and_mcp || health_rc=1
    fi
    local failed=''
    if [ "${#FAILED_STEPS[@]}" -gt 0 ]; then
        failed="$(printf '%s, ' "${FAILED_STEPS[@]}")"
        failed="${failed%, }"
    fi
    if [ -n "$failed" ]; then
        printf '\n=== %s finished WITH FAILED STEPS: %s ===\n' "$PROGRAM_NAME" "$failed"
        [ "$health_rc" -ne 0 ] || health_rc=1
    elif [ "$health_rc" -eq 0 ]; then
        printf '\n=== %s finished; no ownership or version drift at any step ===\n' "$PROGRAM_NAME"
    else
        printf '\n=== %s finished; FAIL lines above - no ownership or version drift during the routine, but health is not clean ===\n' "$PROGRAM_NAME"
    fi
    printf 'total elapsed %ds\n' "$(($(date +%s) - started_at))"
    exit "$health_rc"
}

# Only run when executed directly, not when sourced (e.g. to test run_limited).
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    main "$@"
fi
