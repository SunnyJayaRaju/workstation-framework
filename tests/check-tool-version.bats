#!/usr/bin/env bats

load test_helper

@test "check-tool-version.sh requires exactly two arguments" {
    run bash "${SCRIPTS_DIR}/check-tool-version.sh"
    [ "$status" -ne 0 ]
    [[ "$output" == *"Usage:"* ]]
}

@test "check-tool-version.sh rejects an unknown tool" {
    run bash "${SCRIPTS_DIR}/check-tool-version.sh" frobnicator 1.0.0
    [ "$status" -eq 2 ]
}

@test "check-tool-version.sh passes with the tool's own version as floor" {
    ver="$(shellcheck --version | awk '/version:/ {print $2}')"
    run bash "${SCRIPTS_DIR}/check-tool-version.sh" shellcheck "$ver"
    [ "$status" -eq 0 ]
    [[ "$output" == *">= $ver"* ]]
}

@test "check-tool-version.sh passes when the floor is below the installed version" {
    run bash "${SCRIPTS_DIR}/check-tool-version.sh" shfmt 0.0.0
    [ "$status" -eq 0 ]
    [[ "$output" == *">= 0.0.0"* ]]
}

@test "check-tool-version.sh fails when the floor is newer than the installed version" {
    run bash "${SCRIPTS_DIR}/check-tool-version.sh" shfmt 9.9.9
    [ "$status" -ne 0 ]
    [[ "$output" == *"9.9.9"* ]]
}
