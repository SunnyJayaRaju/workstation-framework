#!/usr/bin/env bash
# check-tool-version.sh TOOL MIN_VERSION
#
# Floor check: the installed TOOL's version must be >= MIN_VERSION.
# Prints "TOOL <actual> >= MIN_VERSION" on success; on failure prints
# the actual version and the minimum to stderr and exits 1.
# Supported tools and how their version is read:
#   the shellcheck tool, via its version line; the shfmt tool, minus a
#   leading v; the bats tool, via its last version field.
# Uses awk for the comparison so it works on macOS (BSD awk) and Linux.
set -uo pipefail

if [ "$#" -ne 2 ]; then
    echo "Usage: $0 TOOL MIN_VERSION" >&2
    exit 2
fi

tool="$1"
min="$2"

case "$tool" in
    shellcheck)
        actual="$(shellcheck --version | awk '/version:/ {print $2}')"
        ;;
    shfmt)
        actual="$(shfmt --version | sed 's/^v//')"
        ;;
    bats)
        actual="$(bats --version | awk '{print $NF}')"
        ;;
    *)
        echo "check-tool-version.sh: unknown tool: $tool" >&2
        exit 2
        ;;
esac

# ver_cmp A B -> prints -1, 0 or 1 for A < B, A == B, A > B.
# Compares dotted numeric versions part by part; missing parts count as 0.
ver_cmp() {
    awk -v a="$1" -v b="$2" 'BEGIN {
        na = split(a, ax, ".")
        nb = split(b, bx, ".")
        n = na > nb ? na : nb
        for (i = 1; i <= n; i++) {
            av = i <= na ? ax[i] + 0 : 0
            bv = i <= nb ? bx[i] + 0 : 0
            if (av < bv) { print -1; exit }
            if (av > bv) { print 1; exit }
        }
        print 0
    }'
}

cmp="$(ver_cmp "$actual" "$min")"
if [ "$cmp" -lt 0 ]; then
    echo "check-tool-version.sh: $tool $actual < minimum $min" >&2
    exit 1
fi

echo "$tool $actual >= $min"
