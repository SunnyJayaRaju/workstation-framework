#!/usr/bin/env bats

load test_helper

@test "mac-routine puts /usr/local/bin first in PATH before topgrade" {
    local line path_line
    path_line="$(grep -n 'export PATH="/usr/local/bin:\$PATH"' "${SCRIPTS_DIR}/mac-routine.sh" | head -1 | cut -d: -f1)"
    [ -n "$path_line" ]
    line="$(grep -n "run_step 'topgrade'" "${SCRIPTS_DIR}/mac-routine.sh" | head -1 | cut -d: -f1)"
    [ -n "$line" ]
    [ "$path_line" -lt "$line" ]
}

@test "mac-routine passes shellcheck and bash -n" {
    run bash "${SCRIPTS_DIR}/shell-quality.sh" "${SCRIPTS_DIR}/mac-routine.sh"
    [ "$status" -eq 0 ]
}
