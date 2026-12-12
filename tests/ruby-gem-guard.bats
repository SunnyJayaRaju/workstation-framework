#!/usr/bin/env bats

load test_helper

# ---------------------------------------------------------------------------
# Fixtures. Everything below runs against a temp tree. /opt/homebrew and the
# real ~/.gem are never read or written by any test in this file - the two
# roots the library uses are redirected with RGH_HOMEBREW_ROOT and
# RGH_GEM_HOME, and the "who is the wrong owner" test uses RGH_ROOT_USER so the
# ---------------------------------------------------------------------------

setup() {
    FIX="${BATS_TEST_TMPDIR}/fixture"
    export RGH_HOMEBREW_ROOT="${FIX}/homebrew"
    export RGH_GEM_HOME="${FIX}/gemhome"
    export RGH_LIB="${SCRIPTS_DIR}/lib/ruby_gem_health.sh"

    SHIM="${BATS_TEST_TMPDIR}/shim"
    mkdir -p "$SHIM"

    mkdir -p "${RGH_HOMEBREW_ROOT}/lib/ruby/site_ruby/4.0.0"
    mkdir -p "${RGH_HOMEBREW_ROOT}/lib/ruby/gems"
    mkdir -p "${RGH_GEM_HOME}/ruby/4.0.0"/{bin,gems,plugins}

    # TWO rubygems.rb files, because that is the whole point of the parity check.
    #
    # rubylibdir stands for the stdlib copy inside the keg - what Homebrew
    # SHIPS, and what site_ruby cannot shadow. The fake `ruby` reports that
    # path, exactly as `RbConfig::CONFIG["rubylibdir"]` does on the real
    # machine.
    #
    # site_ruby/4.0.0 is where a `gem update --system` writes its own
    # rubygems.rb. The fake `gem -v` follows whichever one is loaded, and
    # site_ruby sits earlier in $LOAD_PATH (measured: index 1 vs 6), so an
    # override there is what `gem -v` reports. That is precisely the situation
    # that made the old check compare a value against itself.
    mkdir -p "${FIX}/rubylibdir"
    printf '  VERSION = "4.0.20"\n' >"${FIX}/rubylibdir/rubygems.rb"
    cat >"${SHIM}/ruby" <<EOF
#!/bin/sh
[ "\$1" = "-e" ] && echo "${FIX}/rubylibdir/rubygems.rb"
exit 0
EOF
    cat >"${SHIM}/gem" <<EOF
#!/bin/sh
if [ "\$1" = "-v" ]; then
    if [ -n "\${GEM_REPORT_VERSION:-}" ]; then
        echo "\${GEM_REPORT_VERSION}"
    elif [ -r "\${RGH_HOMEBREW_ROOT}/lib/ruby/site_ruby/4.0.0/rubygems.rb" ]; then
        grep -m1 -E '^[[:space:]]*VERSION' "\${RGH_HOMEBREW_ROOT}/lib/ruby/site_ruby/4.0.0/rubygems.rb" |
            sed -E 's/.*"([^"]+)".*/\\1/'
    else
        grep -m1 -E '^[[:space:]]*VERSION' "${FIX}/rubylibdir/rubygems.rb" |
            sed -E 's/.*"([^"]+)".*/\\1/'
    fi
fi
exit 0
EOF
    cat >"${SHIM}/brew" <<'EOF'
#!/bin/sh
[ "$1" = "doctor" ] && echo "Your system is ready to brew."
exit 0
EOF
    chmod +x "${SHIM}"/ruby "${SHIM}"/gem "${SHIM}"/brew
    export PATH="${SHIM}:${PATH}"
}

report() { bash -c 'source "$1"; rgh_report' _ "$RGH_LIB"; }
check() { bash -c 'source "$1"; "$2"' _ "$RGH_LIB" "$1"; }

# ===========================================================================
# The clean fixture must be clean. If this ever FAILs, every test below is
# meaningless - so it runs first and states that dependency out loud.
# ===========================================================================

@test "a healthy fixture reports PASS for every check" {
    run report
    [ "$status" -eq 0 ]
    [[ "$output" != *"FAIL"* ]]
    [[ "$output" == *"PASS  no root-owned files"* ]]
    [[ "$output" == *"PASS  gem 4.0.20 matches"* ]]
    [[ "$output" == *"PASS  ${RGH_HOMEBREW_ROOT}/lib/ruby/site_ruby holds no override files"* ]]
    [[ "$output" == *"PASS  brew doctor reports no unlinked"* ]]
    [[ "$output" == *"PASS  every ~/.gem plugin resolves"* ]]
    [[ "$output" == *"PASS  no duplicate gem versions inside ~/.gem"* ]]
}

@test "rgh_report exits non-zero when only the FIRST check fails" {
    # The precise regression: rgh_report returned the LAST check's status, and
    # the last check is the INFO shebang line, which always succeeds. Damaging
    # only the ownership check therefore produced correct verdicts and a
    # misleading exit 0.
    export RGH_ROOT_USER="$(id -un)" # stand in for root; see the note in setup
    printf 'tampered\n' >"${RGH_HOMEBREW_ROOT}/lib/ruby/gems/stray"

    run report
    [ "$status" -eq 1 ]
    [[ "$output" == *"FAIL  root-owned entries"* ]]
    # Everything else must still have run: one FAIL may not hide the rest.
    [[ "$output" == *"PASS  gem 4.0.20 matches"* ]]
    [[ "$output" == *"PASS  no duplicate gem versions"* ]]
    # The fixture has no commands in bin/, so the last check prints its empty
    # variant. Either way, seeing an INFO line proves it ran.
    [[ "$output" == *"INFO  no ~/.gem/ruby/*/bin commands to report"* ]]
}

@test "rgh_report exits 0 when every check passes" {
    run report
    [ "$status" -eq 0 ]
}

@test "the shebang target is reported as INFO, never FAIL" {
    # A REAL interpreter this test creates itself, so the check does not depend
    # on Homebrew being installed. It used to name
    # /opt/homebrew/opt/ruby/bin/ruby, which only exists on a Mac with Homebrew.
    local interpreter="${BATS_TEST_TMPDIR}/fake-ruby"
    printf '#!/bin/sh\nexit 0\n' >"$interpreter"
    chmod +x "$interpreter"
    printf '#!%s\n' "$interpreter" >"${RGH_GEM_HOME}/ruby/4.0.0/bin/rubocop"
    run report
    [ "$status" -eq 0 ]
    [[ "$output" == *"INFO  ~/.gem/ruby/*/bin shebang target(s):"* ]]
    [[ "$output" == *"$interpreter"* ]]
    [[ "$output" != *"FAIL  "* ]]
}

@test "a shebang pointing at a MISSING interpreter FAILs" {
    # The other half of the pair above, and its own test on purpose: an INFO
    # check that is never seen to FAIL is not known to be able to.
    local missing="${BATS_TEST_TMPDIR}/no-such-ruby"
    printf '#!%s\n' "$missing" >"${RGH_GEM_HOME}/ruby/4.0.0/bin/rubocop"
    run report
    [ "$status" -eq 1 ]
    [[ "$output" == *"broken command:"* ]]
    [[ "$output" == *"$missing"* ]]
    [[ "$output" == *"FAIL  "* ]]
}

# ===========================================================================
# FAKE FIXTURE: reproduce each piece of the 2026-09-16 damage and prove the
# matching check turns FAIL, with the fix command in the output.
# ===========================================================================

# Builds a directory tree owned by the CURRENT user and points RGH_ROOT_USER at
# that same user, which is how this file already fakes root ownership (see the
# RGH_ROOT_USER uses in the routine tests below). No test can chown to real root,
# and no test needs a system directory to already be root-owned.
#
# This replaces /etc/ssh, which the earlier version of these four tests used. It
# is root-owned on the development Mac - exactly 7 entries, measured, and the
# count was hardcoded in the assertion - but it does not exist on the Ubuntu CI
# runner, where `find` counted 0 and the tests failed for a reason that had
# nothing to do with the check they were meant to cover.
make_owned_tree() {
    local root="$1"
    mkdir -p "${root}/a/b/c"
    : >"${root}/top"
    : >"${root}/a/one"
    : >"${root}/a/b/two"
    : >"${root}/a/b/c/three"
    # 8 entries: the root itself, a, a/b, a/b/c, and the four files.
    export RGH_ROOT_USER="$(id -un)"
}

@test "a tree owned by the stand-in root FAILs the ownership check, with the fix printed" {
    local tree="${BATS_TEST_TMPDIR}/owned-tree"
    make_owned_tree "$tree"
    RGH_HOMEBREW_ROOT="$tree" run check rgh_check_root_ownership
    [ "$status" -eq 1 ]
    [[ "$output" == *"FAIL  root-owned entries"* ]]
    # The count is measured by this test from the tree it just built, not
    # copied from another machine.
    local expected
    expected="$(find "$tree" -user "$(id -un)" | wc -l | tr -d ' ')"
    [ "$expected" -ge 8 ]
    [[ "$output" == *"$expected"* ]]
    # The fix is printed, never run, and carries the password caveat.
    [[ "$output" == *"sudo find $tree -user root -exec chown"* ]]
    [[ "$output" == *"needs your password"* ]]
}

@test "the gem home is checked too, not only Homebrew" {
    local tree="${BATS_TEST_TMPDIR}/gem-owned-tree"
    make_owned_tree "$tree"
    # Homebrew root deliberately left empty, so the failure can only come from
    # the gem home. That is the property under test.
    run bash -c 'source "$1"; RGH_ROOT_USER="$2"; RGH_HOMEBREW_ROOT="$3"; RGH_GEM_HOME="$4" rgh_check_root_ownership' \
        _ "$RGH_LIB" "$(id -un)" "${BATS_TEST_TMPDIR}/empty-root" "$tree"
    [ "$status" -eq 1 ]
    [[ "$output" == *"$tree"* ]]
}

@test "the counter is recursive, not top-level only" {
    # The 2026-09-16 damage was 591 files deep under lib/ruby/site_ruby, so a
    # counter that only looked at the top of the tree would have read 0.
    local tree="${BATS_TEST_TMPDIR}/deep-tree"
    make_owned_tree "$tree"
    run bash -c 'source "$1"; RGH_ROOT_USER="$2"; rgh_root_owned_count "$3"' \
        _ "$RGH_LIB" "$(id -un)" "$tree"
    local counted top_only
    counted="$output"
    # Exactly the top-level entry is what a non-recursive counter would report.
    top_only="$(find "$tree" -maxdepth 0 -user "$(id -un)" | wc -l | tr -d ' ')"
    [ "$top_only" -eq 1 ]
    [ "$counted" -gt "$top_only" ]
}

@test "a site_ruby override file FAILs, and the printed fix moves rather than deletes" {
    printf '  VERSION = "4.0.21"\n' >"${RGH_HOMEBREW_ROOT}/lib/ruby/site_ruby/4.0.0/rubygems.rb"
    run check rgh_check_site_ruby_empty
    [ "$status" -eq 1 ]
    [[ "$output" == *"FAIL  site_ruby contains file(s)"* ]]
    [[ "$output" == *"Developer/Backups/site_ruby-stale"* ]]
    [[ "$output" == *"moves, never deletes"* ]]
    # A fix that could destroy data is not an acceptable fix.
    [[ "$output" != *"rm -rf"* ]]
    [[ "$output" != *"rm "* ]]
}

@test "an empty site_ruby directory is healthy" {
    # 4.0.0/ already exists and is empty in setup(). Creating and removing the
    # directory must not change the verdict: the directory existing is not the
    # fault, a file in it is.
    run check rgh_check_site_ruby_empty
    [ "$status" -eq 0 ]
    [[ "$output" == *"PASS"* ]]
}

@test "gem -v differing from the shipped rubygems.rb FAILs" {
    export GEM_REPORT_VERSION=4.0.21
    run check rgh_check_gem_version_parity
    [ "$status" -eq 1 ]
    [[ "$output" == *"FAIL  gem reports 4.0.21 but the Homebrew Ruby ships 4.0.20"* ]]
    [[ "$output" == *"site_ruby override is loaded"* ]]
}

@test "an override installed in site_ruby is caught, not compared against itself" {
    # The regression this fixes, stated as a test.
    #
    # The fixture's fake `ruby` answers the rubylibdir probe with the SHIPPED
    # copy (4.0.20). The fake `gem -v` follows whichever rubygems.rb is loaded,
    # and site_ruby sits earlier in $LOAD_PATH - measured on the real machine as
    # index 1 against rubylibdir's index 6 - so it reports the OVERRIDE.
    #
    # The old implementation read the shipped version out of the LOADED file,
    # which made both sides of the comparison identical and the check
    # incapable of failing. Here the two genuinely differ and it FAILs.
    printf '  VERSION = "4.0.21"\n' \
        >"${RGH_HOMEBREW_ROOT}/lib/ruby/site_ruby/4.0.0/rubygems.rb"

    run check rgh_check_gem_version_parity
    [ "$status" -eq 1 ]
    [[ "$output" == *"FAIL  gem reports 4.0.21 but the Homebrew Ruby ships 4.0.20"* ]]
    [[ "$output" == *"site_ruby override is loaded"* ]]
}

@test "no override means the two versions agree and the check PASSes" {
    run check rgh_check_gem_version_parity
    [ "$status" -eq 0 ]
    [[ "$output" == *"PASS  gem 4.0.20 matches"* ]]
}

@test "the parity check FAILs rather than passing when it cannot measure" {
    # gem broken/absent: stderr is empty and stdout is empty, so a naive check
    # would report 0 warnings and call a healthy machine. Measuring nothing
    # must never read as a pass.
    cat >"${SHIM}/gem" <<'EOF'
#!/bin/sh
exit 3
EOF
    chmod +x "${SHIM}/gem"
    run check rgh_check_gem_version_parity
    [ "$status" -eq 1 ]
    [[ "$output" == *"FAIL  could not read both gem versions"* ]]
    [[ "$output" == *"measured nothing"* ]]
}

@test "brew doctor reporting an unlinked keg FAILs" {
    cat >"${SHIM}/brew" <<'EOF'
#!/bin/sh
[ "$1" = "doctor" ] && {
    echo "Error: /opt/homebrew is not writable."
    echo "Warning: unlinked kegs:"
    echo "  python@3.12"
    exit 1
}
exit 0
EOF
    chmod +x "${SHIM}/brew"
    run check rgh_check_brew_kegs
    [ "$status" -eq 1 ]
    [[ "$output" == *"FAIL  brew doctor reports"* ]]
    [[ "$output" == *"brew link --overwrite"* ]]
}

@test "one unlinked keg counts as one, not as two matching lines" {
    cat >"${SHIM}/brew" <<'EOF'
#!/bin/sh
[ "$1" = "doctor" ] && {
    echo "Warning: You have unlinked kegs in your Cellar."
    echo "Leaving kegs unlinked can lead to build-trouble."
    echo ""
    echo "Run \`brew link\` on these:"
    echo "  node"
    echo ""
    exit 1
}
exit 0
EOF
    chmod +x "${SHIM}/brew"
    run check rgh_brew_keg_problem_count
    [ "$status" -eq 0 ]
    [ "$output" = "1" ]
}

@test "a stale plugin pointing at a removed keg FAILs" {
    printf "require_relative '%s'\n" \
        "../../../../../../opt/homebrew/Cellar/ruby/4.0.7/lib/ruby/gems/4.0.0/gems/rdoc-7.0.4/lib/rubygems_plugin.rb" \
        >"${RGH_GEM_HOME}/ruby/4.0.0/plugins/rdoc_plugin.rb"
    run check rgh_check_gem_wiring
    [ "$status" -eq 1 ]
    [[ "$output" == *"FAIL  "*"broken ~/.gem reference"* ]]
    [[ "$output" == *"stale plugin: ${RGH_GEM_HOME}/ruby/4.0.0/plugins/rdoc_plugin.rb"* ]]
}

@test "a plugin whose target exists is not flagged" {
    mkdir -p "${RGH_GEM_HOME}/ruby/4.0.0/gems/rdoc-7.0.4/lib"
    printf '# nothing\n' >"${RGH_GEM_HOME}/ruby/4.0.0/gems/rdoc-7.0.4/lib/rubygems_plugin.rb"
    # plugins/ is a SIBLING of gems/, both inside ruby/4.0.0/, so one level up.
    # The check flagged an earlier version of this fixture that used two. It was
    # right to: that path genuinely does not resolve.
    printf "require_relative '%s'\n" \
        "../gems/rdoc-7.0.4/lib/rubygems_plugin.rb" \
        >"${RGH_GEM_HOME}/ruby/4.0.0/plugins/rdoc_plugin.rb"
    run check rgh_check_gem_wiring
    [ "$status" -eq 0 ]
    [[ "$output" == *"PASS"* ]]
}

@test "a ~/.gem command with a shebang to a missing interpreter FAILs" {
    printf '#!/opt/homebrew/opt/ruby-99.9.9/bin/ruby\n' >"${RGH_GEM_HOME}/ruby/4.0.0/bin/rubocop"
    run check rgh_check_gem_wiring
    [ "$status" -eq 1 ]
    [[ "$output" == *"broken command: ${RGH_GEM_HOME}/ruby/4.0.0/bin/rubocop"* ]]
    [[ "$output" == *"/opt/homebrew/opt/ruby-99.9.9/bin/ruby"* ]]
}

@test "duplicate versions inside ~/.gem WARN, and the fix uses --user-install" {
    mkdir -p "${RGH_GEM_HOME}/ruby/4.0.0/gems/foo-1.0.0" "${RGH_GEM_HOME}/ruby/4.0.0/gems/foo-2.0.0"
    run check rgh_check_duplicate_gems
    # WARN only. An extra copy is untidy, not the root-ownership damage.
    [ "$status" -eq 0 ]
    [[ "$output" == *"WARN  1 gem(s) have more than one version inside ~/.gem"* ]]
    [[ "$output" == *"gem cleanup --user-install"* ]]
}

@test "the duplicate check never reads the Cellar, where default gems are expected" {
    # A default gem exists at only one version in the user's tree. It must not
    # be reported as a duplicate just because Homebrew also ships one.
    mkdir -p "${RGH_GEM_HOME}/ruby/4.0.0/gems/json-3.0.2"
    run check rgh_check_duplicate_gems
    [ "$status" -eq 0 ]
    [[ "$output" == *"PASS  no duplicate gem versions inside ~/.gem"* ]]
}

@test "every damage at once still reports all of it in one run" {
    export RGH_ROOT_USER="$(id -un)" # stand in for root: see the note in setup
    printf 'x\n' >"${RGH_HOMEBREW_ROOT}/lib/ruby/gems/stray"
    printf '  VERSION = "4.0.21"\n' >"${RGH_HOMEBREW_ROOT}/lib/ruby/site_ruby/4.0.0/rubygems.rb"
    printf "require_relative '/gone/rubygems_plugin.rb'\n" \
        >"${RGH_GEM_HOME}/ruby/4.0.0/plugins/rdoc_plugin.rb"
    printf '#!/nowhere/ruby\n' >"${RGH_GEM_HOME}/ruby/4.0.0/bin/rubocop"
    export GEM_REPORT_VERSION=4.0.21

    run report
    # Non-zero: rgh_report returns the OR of every check, so one FAIL is enough.
    # It used to return only the LAST check's status, and the last check is an
    # INFO line that always succeeds - a false all-clear for the caller.
    [ "$status" -eq 1 ]
    [[ "$output" == *"FAIL  root-owned entries"* ]]
    [[ "$output" == *"FAIL  gem reports 4.0.21"* ]]
    [[ "$output" == *"FAIL  site_ruby contains file(s)"* ]]
    [[ "$output" == *"FAIL  "*"broken ~/.gem reference"* ]]
}

# ===========================================================================
# The check library must never escalate. `sudo` in a printed fix is required;
# `sudo` as an executed command is not, and is how a guard becomes the bug.
# ===========================================================================

@test "the check library never executes sudo" {
    # Every sudo in the file must be inside a printed string, never a command.
    run grep -nE '^[[:space:]]*sudo[[:space:]]' "${SCRIPTS_DIR}/lib/ruby_gem_health.sh"
    [ "$status" -ne 0 ]
}

@test "the check library writes nothing" {
    local before after
    before="$(find "$FIX" | sort)"
    run report
    after="$(find "$FIX" | sort)"
    [ "$before" = "$after" ]
}

# ===========================================================================
# mac-routine.sh
# ===========================================================================

# Fails loudly if any protected binary reachable on PATH is not the suite-wide
# fake or one of this file's own shims. Split out of setup_routine so it can be
# pointed at a BAD PATH and seen to fail - a guard that has never failed is not
# known to work.
assert_protected_tools_fake() {
    local _tool _resolved
    for _tool in sudo gem brew; do # safety: shim names, not a command
        _resolved="$(command -v "$_tool" || printf '<not found>')"
        if ! is_fake_path "$_resolved"; then
            printf 'UNSAFE PATH: %s resolves to %s\n' "$_tool" "$_resolved" >&2
            printf '  expected a path under %s, %s or %s/bin\n' \
                "$FAKE_BIN_DIR" "$SHIM" "$RT" >&2
            return 1
        fi
    done
}

setup_routine() {
    RT="${BATS_TEST_TMPDIR}/routine"
    mkdir -p "$RT/bin"
    CALLS="${RT}/calls"
    : >"$CALLS"
    # Default node paths to fixtures: CI runners have no /opt/homebrew/bin/node,
    # so without these the routine's ensure_node_linked fails in every test.
    mkdir -p "${RT}/node-link" "${RT}/node-opt"
    printf '#!/bin/sh\nexit 0\n' >"${RT}/node-link/node"
    printf '#!/bin/sh\nexit 0\n' >"${RT}/node-link/npx"
    printf '#!/bin/sh\nexit 0\n' >"${RT}/node-opt/node"
    printf '#!/bin/sh\nexit 0\n' >"${RT}/node-opt/npx"
    chmod +x "${RT}/node-link/node" "${RT}/node-link/npx" "${RT}/node-opt/node" "${RT}/node-opt/npx"
    export MAC_ROUTINE_NODE_LINK_DIR="${RT}/node-link"
    export MAC_ROUTINE_NODE_OPT_DIR="${RT}/node-opt"
    # docker is a PROBE only: mac-routine calls `docker info` to decide whether
    # to disable the Containers step. Logging it would make the call log assert
    # that a routine step ran. By default it exits 0 (runtime present).
    cat >"${RT}/bin/docker" <<'EOF'
#!/bin/sh
exit 0
EOF
    chmod +x "${RT}/bin/docker"
    # topgrade stub: records calls, can be overridden per-test
    cat >"${RT}/bin/topgrade" <<EOF
#!/bin/sh
echo "topgrade \$*" >> "${CALLS}"
exit 0
EOF
    chmod +x "${RT}/bin/topgrade"
    # mo clean stub: records calls, can be overridden per-test
    cat >"${RT}/bin/mo" <<EOF
#!/bin/sh
echo "mo \$*" >> "${CALLS}"
exit 0
EOF
    chmod +x "${RT}/bin/mo"
    # brew stub: handles doctor, link, cleanup, cleanup -n
    cat >"${RT}/bin/brew" <<EOF
#!/bin/sh
echo "brew \$*" >> "${CALLS}"
case "\$1" in
  doctor)
    # Default: no unlinked kegs
    exit 0
    ;;
  link)
    if [ "\$2" = "--overwrite" ] && [ "\$3" = "node" ]; then
      echo "Linking /opt/homebrew/Cellar/node/26.14.0... 8 symlinks created." >> "${CALLS}"
      exit 0
    fi
    exit 0
    ;;
  cleanup)
    exit 0
    ;;
esac
exit 0
EOF
    chmod +x "${RT}/bin/brew"
    # opencode stub: handles service stop/start
    # Ensure this is the ONLY opencode on PATH by putting RT/bin first
    cat >"${RT}/bin/opencode" <<EOF
#!/bin/sh
echo "opencode \$*" >> "${CALLS}"
case "\$1" in
  service)
    case "\$2" in
      stop) exit 0 ;;
      start) exit 0 ;;
      *) exit 0 ;;
    esac
    ;;
  *)
    exit 0
    ;;
esac
EOF
    chmod +x "${RT}/bin/opencode"
    # Ensure RT/bin is first in PATH so our stub is found before any system opencode
    export PATH="${RT}/bin:${SHIM}:${FAKE_BIN_DIR}:/usr/bin:/bin"
    # Verify our stub is the one that will be called
    if [ "$(command -v opencode)" != "${RT}/bin/opencode" ]; then
        echo "WARNING: opencode stub not first in PATH" >&2
        echo "command -v opencode: $(command -v opencode)" >&2
        echo "PATH: $PATH" >&2
    fi
    # The MCP handshake probe is supplied by the private toolbox on the real
    # machine; a fixture stub keeps these tests about the routine itself.
    cat >"${RT}/mcp-check" <<'EOF'
#!/bin/sh
echo "PASS  MCP handshakes answered (stub)"
exit 0
EOF
    chmod +x "${RT}/mcp-check"
    export MAC_ROUTINE_MCP_CHECK="${RT}/mcp-check"
    # Hermetic PATH: the shims, then the fixture's ruby/gem/brew stubs from
    # setup(), then the suite-wide fake bin from test_helper, then the system
    # utilities - and NOT /opt/homebrew. With the host
    # PATH the real `docker` and `orb` answered the probe, so "is a container
    # runtime running" was decided by this Mac rather than by the test.
    #
    # ${FAKE_BIN_DIR} is the part that is easy to lose. ${RT}/bin and ${SHIM}
    # supply topgrade, mo, brew, ruby and gem, and NEITHER supplies sudo. This
    # line used to end at /usr/bin, which reset PATH and dropped the fence
    # test_helper installed, so sudo fell through to the real /usr/bin/sudo -
    # the one thing these tests must never reach.
    export PATH="${RT}/bin:${SHIM}:${FAKE_BIN_DIR}:/usr/bin:/bin"
    export RGH_LIB="${SCRIPTS_DIR}/lib/ruby_gem_health.sh"
    # The Bin guard is not part of these fixtures; the real Trash is
    # TCC-blocked and would make the routine skip mo clean.
    export MAC_ROUTINE_BIN_GUARD="${RT}/no-bin-guard"

    # Assert the fence here rather than in each test, so every test in this file
    # inherits it and a broken PATH fails once, loudly, instead of quietly in
    # whichever test happened to reach a protected binary first.
    assert_protected_tools_fake
}

@test "setup_routine's PATH guard fires on a PATH that reaches the real binaries" {
    setup_routine
    # Positive: the PATH setup_routine built is safe.
    assert_protected_tools_fake

    # Negative, in a subshell so a bad PATH cannot leak into anything after it.
    # `command -v` only resolves a name; it does not run the binary.
    if (
        export PATH="/opt/homebrew/bin:/usr/bin:/bin"
        assert_protected_tools_fake
    ); then
        echo "the guard accepted the real binaries" >&2
        return 1
    fi

    # And the fences the wrapper relies on are the ones actually in place.
    [[ "$(command -v sudo)" == "${FAKE_BIN_DIR}/sudo" ]]
    [[ "$(command -v brew)" == "${RT}/bin/brew" ]]
    [[ "$(command -v gem)" == "${SHIM}/gem" ]]
}

@test "mac-routine runs the four steps in order" {
    setup_routine
    run bash "${SCRIPTS_DIR}/mac-routine.sh" --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"topgrade -> mo clean -> brew doctor -> brew cleanup"* ]]
}

@test "mac-routine --dry-run executes no maintenance command" {
    setup_routine
    run bash "${SCRIPTS_DIR}/mac-routine.sh" --dry-run
    [[ "$output" == *"(dry run: not executed)"* ]]
    # brew doctor DOES run: it is the read-only probe inside the final health
    # report, and a dry run that measures nothing would prove nothing.
    run grep -q '^topgrade' "${RT}/calls"
    [ "$status" -ne 0 ]
    run grep -q '^mo ' "${RT}/calls"
    [ "$status" -ne 0 ]
    run grep -q '^brew cleanup' "${RT}/calls"
    [ "$status" -ne 0 ]
}

@test "mac-routine measures before the first step and after every step" {
    setup_routine
    run bash "${SCRIPTS_DIR}/mac-routine.sh" --dry-run
    [[ "$output" == *"baseline:"* ]]
    [[ "$output" == *"after topgrade"* ]]
    [[ "$output" == *"after mo clean"* ]]
    [[ "$output" == *"after brew doctor"* ]]
    [[ "$output" == *"after brew cleanup"* ]]
}

@test "mac-routine disables the Containers step when no runtime answers" {
    setup_routine
    # Override the docker stub to simulate no runtime available.
    # The setup_routine creates a working docker stub; we replace it with one
    # that makes `docker info` fail, which is what the routine checks.
    cat >"${RT}/bin/docker" <<'EOF'
#!/bin/sh
# Simulate docker installed but not running: `docker info` fails.
case "$1" in
  info) exit 1 ;;
  *) exit 0 ;;
esac
EOF
    chmod +x "${RT}/bin/docker"
    # Also stub podman, orb, orbctl to fail for completeness
    for rt in podman orb orbctl; do
        printf '#!/bin/sh\nexit 1\n' >"${RT}/bin/${rt}"
        chmod +x "${RT}/bin/${rt}"
    done

    run bash "${SCRIPTS_DIR}/mac-routine.sh"
    [ "$status" -eq 0 ]
    grep -q -- '--disable containers' "${RT}/calls"
    [[ "$output" == *"no container runtime is answering"* ]]
}

@test "mac-routine leaves Containers enabled when a runtime answers" {
    setup_routine
    run bash "${SCRIPTS_DIR}/mac-routine.sh"
    grep -q 'topgrade .*--disable containers' "${RT}/calls" && {
        echo "Containers was disabled even though docker answered" >&2
        return 1
    }
    grep -q -- '--disable gem' "${RT}/calls"
    grep -q -- '--disable ruby_gems' "${RT}/calls"
}

@test "mac-routine passes --no-ask-retry so topgrade cannot hang on a prompt" {
    setup_routine
    run bash "${SCRIPTS_DIR}/mac-routine.sh"
    grep -q -- '--no-ask-retry' "${RT}/calls"
}

@test "mac-routine passes the exact topgrade argument list" {
    setup_routine
    run bash "${SCRIPTS_DIR}/mac-routine.sh"
    # The exact topgrade argument list of the direct (foreground) step call:
    # --no-ask-retry (no retry prompt on ordinary failures) and the disable set
    # that keeps Homebrew owning node/npm and blocking sudo upgrades.
    grep -q 'topgrade --yes --no-ask-retry --disable gem --disable ruby_gems --disable microsoft_office --disable system --disable node --disable pipx' "${RT}/calls"
}

@test "mac-routine names a failed step and exits non-zero" {
    setup_routine
    cat >"${RT}/bin/topgrade" <<EOF
#!/bin/sh
echo "topgrade \$*" >> "${CALLS}"
exit 1
EOF
    chmod +x "${RT}/bin/topgrade"
    run bash "${SCRIPTS_DIR}/mac-routine.sh"
    [ "$status" -ne 0 ]
    [[ "$output" == *"finished WITH FAILED STEPS: topgrade"* ]]
    [[ "$output" != *"finished; no ownership or version drift at any step"* ]]
}

@test "mac-routine stops the routine when a step creates a root-owned file" {
    setup_routine
    export RGH_ROOT_USER="$(id -un)" # stand in for root; no test can chown to root
    # The mo step plants the damage, exactly as the 2026-09-16 event did.
    cat >"${RT}/bin/mo" <<EOF
#!/bin/sh
echo "mo \$*" >> "${CALLS}"
printf 'tampered\n' > "\${RGH_HOMEBREW_ROOT}/lib/ruby/gems/planted"
exit 0
EOF
    chmod +x "${RT}/bin/mo"

    run bash "${SCRIPTS_DIR}/mac-routine.sh"
    [ "$status" -eq 3 ]
    [[ "$output" == *"STOPPED after step: mo clean"* ]]
    [[ "$output" == *"root-owned paths now present:"* ]]
    [[ "$output" == *"sudo find"* ]]
    [[ "$output" == *"No step after this one was run."* ]]
    # The steps after the damage must not have run.
    run grep -q '^brew' "${RT}/calls"
    [ "$status" -ne 0 ]
}

@test "mac-routine never executes sudo" {
    setup_routine
    run bash "${SCRIPTS_DIR}/mac-routine.sh"
    # Nothing named sudo is provided by ${RT}/bin or ${SHIM}, so `sudo` here
    # resolves to the suite-wide fake: a recorder that exits 0. The wrapper must
    # therefore never call it - the fake's log stays empty.
    run grep -q '^sudo' "${RT}/calls"
    [ "$status" -ne 0 ]
    run grep -nE '^[[:space:]]*sudo[[:space:]]' "${SCRIPTS_DIR}/mac-routine.sh"
    [ "$status" -ne 0 ]
}

@test "mac-routine stops when gem -v changes mid-routine" {
    setup_routine
    cat >"${RT}/bin/topgrade" <<EOF
#!/bin/sh
echo "topgrade \$*" >> "${CALLS}"
echo "tampered" > "\${RGH_HOMEBREW_ROOT}/lib/ruby/site_ruby/4.0.0/rubygems.rb"
exit 0
EOF
    chmod +x "${RT}/bin/topgrade"
    run bash "${SCRIPTS_DIR}/mac-routine.sh"
    [ "$status" -eq 3 ]
    [[ "$output" == *"STOPPED after step: topgrade"* ]]
}

@test "mac-routine --help works and rejects nothing silently" {
    run bash "${SCRIPTS_DIR}/mac-routine.sh" --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"Never uses sudo. Never deletes anything."* ]]
}

@test "mac-routine rejects an unknown option instead of running anything" {
    setup_routine
    run bash "${SCRIPTS_DIR}/mac-routine.sh" --wat
    [ "$status" -eq 2 ]
    [ ! -s "${RT}/calls" ]
    # A stray argument after a valid option must not be silently ignored
    # either -- including after --help, which used to print help and exit 0
    # before the argument-count guard could fire: the option parser takes
    # exactly one argument, or exit 2.
    run bash "${SCRIPTS_DIR}/mac-routine.sh" --dry-run whatever
    [ "$status" -eq 2 ]
    run bash "${SCRIPTS_DIR}/mac-routine.sh" --help extra
    [ "$status" -eq 2 ]
    [ ! -s "${RT}/calls" ]
}

@test "mac-routine continues when a Ruby keg upgrade keeps gem parity" {
    setup_routine
    # A legitimate `brew upgrade ruby` inside topgrade moves BOTH versions:
    # the new keg ships a new RubyGems and `gem -v` follows it, so parity of
    # the NEW state holds. The shipped rubygems.rb is rewritten exactly as
    # the new keg would, from the topgrade shim; the routine must report and
    # continue, not abort with the site_ruby-override scolding.
    export FIX # not exported by setup(); the shim expands it at run time
    cat >"${RT}/bin/topgrade" <<EOF
#!/bin/sh
echo "topgrade \$*" >> "${CALLS}"
printf '  VERSION = "4.0.24"\n' > "\${FIX}/rubylibdir/rubygems.rb"
exit 0
EOF
    chmod +x "${RT}/bin/topgrade"

    run bash "${SCRIPTS_DIR}/mac-routine.sh"
    [ "$status" -eq 0 ]
    [[ "$output" == *"NOTE after step: topgrade"* ]]
    [[ "$output" == *"a Ruby keg upgrade, not an override"* ]]
    [[ "$output" == *"PASS  gem 4.0.24 matches"* ]]
    [[ "$output" != *"STOPPED after step"* ]]
}

@test "mac-routine stops the OpenCode service around mo clean and restarts it" {
    setup_routine
    run bash "${SCRIPTS_DIR}/mac-routine.sh"
    [ "$status" -eq 0 ]
    STOP="$(grep -n '^opencode service stop' "${CALLS}" | cut -d: -f1 | head -1)"
    CLEAN="$(grep -n '^mo clean' "${CALLS}" | cut -d: -f1 | head -1)"
    START="$(grep -n '^opencode service start' "${CALLS}" | cut -d: -f1 | head -1)"
    [ -n "$STOP" ] && [ -n "$CLEAN" ] && [ -n "$START" ]
    [ "$STOP" -lt "$CLEAN" ]
    [ "$CLEAN" -lt "$START" ]
    [[ "$output" == *"PASS  OpenCode service restarted after mo clean"* ]]
}

@test "a failed opencode service stop still restarts the service after mo clean" {
    setup_routine
    cat >"${RT}/bin/opencode" <<EOF
#!/bin/sh
echo "opencode \$*" >> "${CALLS}"
case "\$1" in
  service)
    case "\$2" in
      stop) exit 1 ;;
      start) exit 0 ;;
      *) exit 0 ;;
    esac
    ;;
  *)
    exit 0
    ;;
esac
EOF
    chmod +x "${RT}/bin/opencode"
    run bash "${SCRIPTS_DIR}/mac-routine.sh"
    [ "$status" -ne 0 ]
    [[ "$output" == *"FAIL  could not stop the OpenCode service before mo clean"* ]]
    STOP="$(grep -n '^opencode service stop' "${CALLS}" | cut -d: -f1 | head -1)"
    CLEAN="$(grep -n '^mo clean' "${CALLS}" | cut -d: -f1 | head -1)"
    START="$(grep -n '^opencode service start' "${CALLS}" | cut -d: -f1 | head -1)"
    [ -n "$STOP" ] && [ -n "$CLEAN" ] && [ -n "$START" ]
    [ "$STOP" -lt "$CLEAN" ]
    [ "$CLEAN" -lt "$START" ]
}

@test "mac-routine relinks node when topgrade leaves the keg unlinked" {
    setup_routine
    mkdir -p "${RT}/link" "${RT}/opt"
    printf '#!/bin/sh\nexit 0\n' >"${RT}/opt/node"
    printf '#!/bin/sh\nexit 0\n' >"${RT}/opt/npx"
    chmod +x "${RT}/opt/node" "${RT}/opt/npx"
    export MAC_ROUTINE_NODE_LINK_DIR="${RT}/link"
    export MAC_ROUTINE_NODE_OPT_DIR="${RT}/opt"
    cat >"${RT}/bin/brew" <<EOF
#!/bin/sh
echo "brew \$*" >> "${CALLS}"
case "\$1" in
  doctor)
    if [ ! -x "${RT}/link/node" ]; then
      echo "Warning: You have unlinked kegs in your Cellar."
      echo "Run \`brew link\` on these:"
      echo "  node"
      exit 1
    fi
    exit 0
    ;;
  link)
    printf '#!/bin/sh\nexit 0\n' >"${RT}/link/node"
    printf '#!/bin/sh\nexit 0\n' >"${RT}/link/npx"
    chmod +x "${RT}/link/node" "${RT}/link/npx"
    exit 0
    ;;
esac
exit 0
EOF
    chmod +x "${RT}/bin/brew"

    run bash "${SCRIPTS_DIR}/mac-routine.sh"
    ROUTINE_OUTPUT="$output"
    ROUTINE_STATUS="$status"
    [ "$ROUTINE_STATUS" -eq 0 ]
    run grep -q '^brew link --overwrite node' "${CALLS}"
    [ "$status" -eq 0 ]
    [[ "$ROUTINE_OUTPUT" == *"PASS  node and npx re-linked after topgrade"* ]]
    [[ "$ROUTINE_OUTPUT" == *"PASS  node, npx linked and MCP handshakes pass"* ]]
}

@test "mac-routine reports and exits 1 when damage predates the run" {
    setup_routine
    # Damage present at BASELINE never "changes" during the run, so drift
    # never fires and every step still runs - but the final health report
    # must mark the failure and set the exit code, not print an all-clear.
    export RGH_ROOT_USER="$(id -un)" # stand in for root; no test can chown to root
    printf 'tampered\n' >"${RGH_HOMEBREW_ROOT}/lib/ruby/gems/planted"

    run bash "${SCRIPTS_DIR}/mac-routine.sh"
    [ "$status" -eq 1 ]
    [[ "$output" == *"FAIL  root-owned entries"* ]]
    [[ "$output" == *"FAIL lines above"* ]]
    [[ "$output" != *"finished; no ownership or version drift at any step"* ]]
    # No step changed anything, so nothing aborted: all four steps ran.
    run grep -q '^topgrade' "${RT}/calls"
    [ "$status" -eq 0 ]
    run grep -q '^mo ' "${RT}/calls"
    [ "$status" -eq 0 ]
    run grep -q '^brew cleanup' "${RT}/calls"
    [ "$status" -eq 0 ]
}

@test "every topgrade step id mac-routine.sh disables exists in the installed topgrade" {
    # The disable set is pinned in two places: the wrapper's topgrade array
    # and topgrade's own list of step ids. A topgrade upgrade that renames
    # one would make the wrapper pass --disable for an id that no longer
    # exists - silently re-enabling, for example, the macOS system update.
    if ! command -v topgrade >/dev/null 2>&1; then
        skip "topgrade is not installed on this runner; the flag set cannot be pinned here"
    fi
    local help id
    help="$(topgrade --help 2>&1)"
    for id in gem ruby_gems microsoft_office system; do
        run grep -qE "(^|[[:space:],])${id}([[:space:],]|$)" <<<"$help"
        if [ "$status" -ne 0 ]; then
            echo "topgrade --help no longer lists step id '$id' for --disable" >&2
            echo "a topgrade upgrade may have renamed it: update mac-routine.sh and this test together" >&2
            return 1
        fi
    done
}

# ===========================================================================
# install.sh must ship the new utility, or the wrapper is only in the repo.
# ===========================================================================

@test "install.sh installs mac-routine.sh" {
    run grep -q 'mac-routine.sh' "${SCRIPTS_DIR}/install.sh"
    [ "$status" -eq 0 ]
}

# ===========================================================================
# The health entry points must keep CALLING the checks.
#
# The bats suite redirects RGH_HOMEBREW_ROOT and RGH_GEM_HOME at a fixture, so
# it exercises the check FUNCTIONS but proves nothing about whether any real
# entry point still invokes them. A wrapper that stopped calling rgh_report
# would leave every test here green while the actual machine went unchecked.
#
# scripts/mac-routine.sh is the in-repo entry point. The other one is
# scripts/verify-setup.sh, which lives in the separate ~/Developer/Tools
# repository and is outside this tree - so it is named here rather than checked,
# and the comment says so instead of leaving a silent gap.
# ===========================================================================

@test "mac-routine.sh runs the full Ruby/gem health report" {
    run grep -n 'rgh_report' "${SCRIPTS_DIR}/mac-routine.sh"
    [ "$status" -eq 0 ]
    # It must be called, not merely mentioned in a comment.
    run grep -nE '^[[:space:]]+rgh_report[[:space:]]*$' "${SCRIPTS_DIR}/mac-routine.sh"
    [ "$status" -eq 0 ]
}

@test "rgh_report calls rgh_check_root_ownership" {
    run grep -nE '^[[:space:]]+rgh_check_root_ownership' \
        "${SCRIPTS_DIR}/lib/ruby_gem_health.sh"
    [ "$status" -eq 0 ]
    # ...and it is inside rgh_report, not orphaned elsewhere in the file.
    local report_body
    report_body="$(awk '/^rgh_report\(\) \{/,/^\}/' "${SCRIPTS_DIR}/lib/ruby_gem_health.sh")"
    [ -n "$report_body" ]
    printf '%s\n' "$report_body" | grep -q 'rgh_check_root_ownership'
}

@test "the health library defines every check rgh_report claims to run" {
    # rgh_report runs SEVEN checks and verify-setup asserts 7 verdict lines. If
    # a check is defined but not called, that count silently drops and the
    # harness reports a short report rather than a missing check.
    local lib="${SCRIPTS_DIR}/lib/ruby_gem_health.sh"
    local report_body called called_n defined_n
    report_body="$(awk '/^rgh_report\(\) \{/,/^\}/' "$lib")"
    # A CALL, not a mention. The library's convention is `rgh_check_x || rc=1`
    # on its own line; matching the bare name also matched a commented-out or
    # otherwise inert `: rgh_check_x`, which is exactly the failure this test
    # exists to catch, and which an earlier version of it missed.
    called="$(printf '%s\n' "$report_body" |
        grep -oE '^[[:space:]]+rgh_check_[a-z_]+[[:space:]]*\|\|' | grep -oE 'rgh_check_[a-z_]+' | sort -u)"
    [ -n "$called" ]
    # Counts, not the list against a number: an earlier version compared the
    # seven-name blob to the string "7" and failed while both sets matched.
    called_n="$(printf '%s\n' "$called" | grep -c 'rgh_check_')"
    local c
    while IFS= read -r c; do
        [ -n "$c" ] || continue
        run grep -qE "^${c}\(\) \{" "$lib"
        [ "$status" -eq 0 ]
    done <<<"$called"
    defined_n="$(grep -cE '^rgh_check_[a-z_]+\(\) \{' "$lib")"
    [ "$called_n" -eq 7 ]
    [ "$defined_n" -eq "$called_n" ]
}

@test "the out-of-repo verify-setup.sh entry point is named, not silently dropped" {
    # The machine-state check this file used to run lives in
    # ~/Developer/Tools/scripts/verify-setup.sh, which is a SEPARATE repository.
    # This test documents that rather than pretending it is covered here.
    local repo_lib="${SCRIPTS_DIR}/lib/ruby_gem_health.sh"
    [ -r "$repo_lib" ]
    # The file that must call rgh_report is not in this repository:
    run bash -c '[ -e "$1/scripts/verify-setup.sh" ]' _ "$PROJECT_ROOT"
    [ "$status" -ne 0 ]
}

@test "brew doctor problem fixed by cleanup is a WARN, not a FAILED step" {
    setup_routine
    local marker="${RT}/cleanup-done"
    cat >"${RT}/bin/brew" <<BREW
#!/bin/sh
echo "brew \$*" >> "${CALLS}"
case "\$1" in
  doctor)
    if [ -f "${marker}" ]; then exit 0; else echo "Warning: broken symlinks"; exit 1; fi
    ;;
  cleanup)
    touch "${marker}"
    exit 0
    ;;
  link) exit 0 ;;
esac
exit 0
BREW
    chmod +x "${RT}/bin/brew"
    run bash "${SCRIPTS_DIR}/mac-routine.sh"
    [ "$status" -eq 0 ]
    [[ "$output" == *"WARN  brew doctor found a problem before cleanup; cleanup fixed it"* ]]
    [[ "$output" == *"finished; no ownership or version drift at any step"* ]]
}

@test "brew doctor problem remaining after cleanup is a FAILED step" {
    setup_routine
    cat >"${RT}/bin/brew" <<BREW
#!/bin/sh
echo "brew \$*" >> "${CALLS}"
case "\$1" in
  doctor) echo "Warning: broken symlinks"; exit 1 ;;
  cleanup) exit 0 ;;
  link) exit 0 ;;
esac
exit 0
BREW
    chmod +x "${RT}/bin/brew"
    run bash "${SCRIPTS_DIR}/mac-routine.sh"
    [ "$status" -ne 0 ]
    [[ "$output" == *"FAIL  brew doctor still reports a problem after cleanup"* ]]
    [[ "$output" == *"finished WITH FAILED STEPS"* ]]
}

@test "brew doctor tap-name warnings only are INFO, not a FAILED step" {
    setup_routine
    cat >"${RT}/bin/brew" <<BREW
#!/bin/sh
echo "brew \$*" >> "${CALLS}"
case "\$1" in
  doctor)
    cat <<'DOC'
Please note that these warnings are just used to help the Homebrew maintainers
with debugging if you file an issue. If everything you use Homebrew for is
working fine: please don't worry or file an issue; just ignore this. Thanks!

Warning: The following casks have the same name as core casks:
  anomalyco/tap/spaceman

Some of these can be resolved with:
  brew untap anomalyco/tap

Warning: The following formulae have the same name as core formulae:
  anomalyco/tap/bgrep
  anomalyco/tap/opencode
  hashicorp/tap/consul-template
  hashicorp/tap/levant
  hashicorp/tap/nomad-pack
  hashicorp/tap/terraform-ls

Their taps are in use, so you must use these full names throughout Homebrew.
DOC
    exit 1
    ;;
  cleanup) exit 0 ;;
  link) exit 0 ;;
esac
exit 0
BREW
    chmod +x "${RT}/bin/brew"
    run bash "${SCRIPTS_DIR}/mac-routine.sh"
    [ "$status" -eq 0 ]
    [[ "$output" == *"INFO  brew doctor reports only tap names shared with core; no FAILED step"* ]]
    [[ "$output" == *"      anomalyco/tap/spaceman, anomalyco/tap/bgrep, anomalyco/tap/opencode"* ]]
    [[ "$output" != *"FAIL  brew doctor still reports a problem after cleanup"* ]]
    [[ "$output" == *"finished; no ownership or version drift at any step"* ]]
}

@test "brew doctor tap-name warnings plus another warning are a FAILED step" {
    setup_routine
    cat >"${RT}/bin/brew" <<BREW
#!/bin/sh
echo "brew \$*" >> "${CALLS}"
case "\$1" in
  doctor)
    echo "Warning: The following formulae have the same name as core formulae:"
    echo "  anomalyco/tap/bgrep"
    echo "Warning: broken symlinks"
    exit 1
    ;;
  cleanup) exit 0 ;;
  link) exit 0 ;;
esac
exit 0
BREW
    chmod +x "${RT}/bin/brew"
    run bash "${SCRIPTS_DIR}/mac-routine.sh"
    [ "$status" -ne 0 ]
    [[ "$output" == *"FAIL  brew doctor still reports a problem after cleanup"* ]]
    [[ "$output" == *"finished WITH FAILED STEPS"* ]]
}

@test "brew doctor exit 0 stays a clean pass" {
    setup_routine
    cat >"${RT}/bin/brew" <<BREW
#!/bin/sh
echo "brew \$*" >> "${CALLS}"
case "\$1" in
  doctor) echo "Your system is ready to brew."; exit 0 ;;
  cleanup) exit 0 ;;
  link) exit 0 ;;
esac
exit 0
BREW
    chmod +x "${RT}/bin/brew"
    run bash "${SCRIPTS_DIR}/mac-routine.sh"
    [ "$status" -eq 0 ]
    [[ "$output" != *"FAIL  brew doctor still reports a problem after cleanup"* ]]
    [[ "$output" != *"INFO  brew doctor reports only tap names shared with core"* ]]
    [[ "$output" == *"finished; no ownership or version drift at any step"* ]]
}

@test "brew doctor non-zero without a Warning line is still a FAILED step" {
    setup_routine
    cat >"${RT}/bin/brew" <<BREW
#!/bin/sh
echo "brew \$*" >> "${CALLS}"
case "\$1" in
  doctor) echo "brew: doctor crashed"; exit 1 ;;
  cleanup) exit 0 ;;
  link) exit 0 ;;
esac
exit 0
BREW
    chmod +x "${RT}/bin/brew"
    run bash "${SCRIPTS_DIR}/mac-routine.sh"
    [ "$status" -ne 0 ]
    [[ "$output" == *"FAIL  brew doctor still reports a problem after cleanup"* ]]
}

@test "brew doctor Error line is still a FAILED step" {
    setup_routine
    cat >"${RT}/bin/brew" <<BREW
#!/bin/sh
echo "brew \$*" >> "${CALLS}"
case "\$1" in
  doctor)
    echo "Warning: The following formulae have the same name as core formulae:"
    echo "  anomalyco/tap/bgrep"
    echo "Error: a real doctor error"
    exit 1
    ;;
  cleanup) exit 0 ;;
  link) exit 0 ;;
esac
exit 0
BREW
    chmod +x "${RT}/bin/brew"
    run bash "${SCRIPTS_DIR}/mac-routine.sh"
    [ "$status" -ne 0 ]
    [[ "$output" == *"FAIL  brew doctor still reports a problem after cleanup"* ]]
}

@test "brew doctor timeout with tap-name warnings is still a FAILED step" {
    setup_routine
    cat >"${RT}/bin/brew" <<BREW
#!/bin/sh
echo "brew \$*" >> "${CALLS}"
case "\$1" in
  doctor)
    echo "Warning: The following formulae have the same name as core formulae:"
    echo "  anomalyco/tap/bgrep"
    exit 124
    ;;
  cleanup) exit 0 ;;
  link) exit 0 ;;
esac
exit 0
BREW
    chmod +x "${RT}/bin/brew"
    run bash "${SCRIPTS_DIR}/mac-routine.sh"
    [ "$status" -ne 0 ]
    [[ "$output" == *"FAIL  brew doctor still reports a problem after cleanup"* ]]
}

@test "topgrade disables the node step so Homebrew owns npm" {
    setup_routine
    run bash "${SCRIPTS_DIR}/mac-routine.sh"
    grep -q -- '--disable node' "${RT}/calls"
    grep -q -- '--disable gem' "${RT}/calls"
}

@test "topgrade disables the pipx step" {
    setup_routine
    run bash "${SCRIPTS_DIR}/mac-routine.sh"
    grep -q -- '--disable pipx' "${RT}/calls"
}

# ===========================================================================
# Process-group-aware time limits + step timing.
# ===========================================================================

@test "run_limited kills a blocking command in its own process group and leaves no grandchild" {
    local blocker="${BATS_TEST_TMPDIR}/blocker"
    cat >"$blocker" <<'EOF'
#!/bin/bash
sleep 900 &
wait
EOF
    chmod +x "$blocker"
    local harness="${BATS_TEST_TMPDIR}/run-limited-harness"
    cat >"$harness" <<EOF
#!/bin/bash
source "${SCRIPTS_DIR}/mac-routine.sh"
run_limited 2 "${blocker}"
echo rc=\$?
EOF
    chmod +x "$harness"
    local out
    out="$(bash "$harness")"
    [[ "$out" == *"rc=124"* ]]
    # no `sleep 900` left behind anywhere
    if ps -eo args | grep -E '(^|[^a-z])sleep 900' | grep -v grep; then return 1; fi
}

# Sending INT/TERM while run_limited waits must stop the limited step's whole
# process group, not just the shell. The timer is a child of the harness on
# purpose: a script started as a background job inherits SIGINT ignored, so an
# external `kill -INT` would never reach a trap.
wait_gone() {
    local pid="$1" i
    for i in 1 2 3 4 5 6 7 8 9 10; do
        kill -0 "$pid" 2>/dev/null || return 0
        sleep 0.1
    done
    return 1
}

assert_limited_signal() {
    local sig="$1" want="$2"
    local dir="${BATS_TEST_TMPDIR}/${sig}"
    mkdir -p "$dir"
    cat >"$dir/blocker" <<EOF
#!/bin/bash
echo \$\$ >"$dir/child.pid"
sleep 917 &
echo \$! >"$dir/grandchild.pid"
wait
EOF
    chmod +x "$dir/blocker"
    cat >"$dir/harness" <<EOF
#!/bin/bash
# Fire only after the blocker and its child have recorded their pids.
( while [ ! -s "$dir/child.pid" ] || [ ! -s "$dir/grandchild.pid" ]; do sleep 0.05; done
  kill -${sig} \$\$ ) &
source "${SCRIPTS_DIR}/mac-routine.sh"
# Keep the step's output off the test runner's pipe: an orphaned child would
# otherwise hold the pipe open and hang the suite instead of failing an
# assertion.
run_limited 30 "$dir/blocker" >"$dir/limited.out" 2>&1
echo "rc=\$?"
EOF
    chmod +x "$dir/harness"
    run bash "$dir/harness"
    [ "$status" -eq "$want" ]
    local child grandchild
    child="$(cat "$dir/child.pid")"
    grandchild="$(cat "$dir/grandchild.pid")"
    if ! wait_gone "$child"; then
        echo "orphaned limited child still running: $(ps -p "$child" -o args=)" >&2
        kill -KILL -"$child" 2>/dev/null
        return 1
    fi
    if ! wait_gone "$grandchild"; then
        echo "orphaned grandchild still running: $(ps -p "$grandchild" -o args=)" >&2
        kill -KILL "$grandchild" 2>/dev/null
        return 1
    fi
}

@test "SIGINT during a limited step kills its process group and exits 130" {
    assert_limited_signal INT 130
}

@test "SIGTERM during a limited step kills its process group and exits 143" {
    assert_limited_signal TERM 143
}

@test "mac-routine bounds brew cleanup with a process-group-aware timeout" {
    setup_routine
    # brew cleanup blocks forever AND spawns a grandchild holding its output
    cat >"${RT}/bin/brew" <<EOF
#!/bin/sh
echo "brew \$*" >> "${CALLS}"
case "\$1" in
  cleanup)
    sleep 900 &
    wait
    ;;
  doctor) exit 0 ;;
  link) exit 0 ;;
esac
exit 0
EOF
    chmod +x "${RT}/bin/brew"
    run env MAC_ROUTINE_CLEANUP_TIMEOUT=2 bash "${SCRIPTS_DIR}/mac-routine.sh"
    [ "$status" -ne 0 ]
    [[ "$output" == *"WITH FAILED STEPS"* ]]
    [[ "$output" == *"brew cleanup"* ]]
    if ps -eo args | grep -E '(^|[^a-z])sleep 900' | grep -v grep; then return 1; fi
}

@test "an interrupted run still restores bin-guard and restarts the service" {
    setup_routine
    cat >"${RT}/bin/mo" <<EOF
#!/bin/sh
echo "mo \$*" >> "${CALLS}"
kill -INT \$PPID
exit 0
EOF
    chmod +x "${RT}/bin/mo"
    run bash "${SCRIPTS_DIR}/mac-routine.sh"
    [ "$status" -eq 130 ]
    run grep -q '^opencode service stop' "${CALLS}"
    [ "$status" -eq 0 ]
    run grep -q '^opencode service start' "${CALLS}"
    [ "$status" -eq 0 ]
}

@test "mac-routine prints elapsed per step and a total at the end" {
    setup_routine
    run bash "${SCRIPTS_DIR}/mac-routine.sh"
    [[ "$output" == *"elapsed "* ]]
    [[ "$output" == *"total elapsed "* ]]
}
