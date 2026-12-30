#!/bin/bash
# A successful Blood exit can mean every selected test skipped.
set -euo pipefail
log=$(mktemp)
trap 'rm -f "$log"' EXIT
# Keep each process's history separate, including concurrently running fixtures.
result=0
BLOOD_NO_VERDICT_CACHE=1 blood test --engine native --show-output "$@" 2>&1 |
    awk -v tracefile="$log" '
        /^Transition / { history[n++ % 24] = $0; next }
        /^ok listed=/ { summary = $0 }
        { print; fflush() }
        END {
            print summary > tracefile
            for (i = n > 24 ? n - 24 : 0; i < n; ++i) print history[i % 24] > tracefile
        }
    ' || result=$?
if (( !result )) && ! grep -Eq '^ok .* executed=[1-9][0-9]* passed=[1-9][0-9]* failed=0 skipped=0 refused=0$' "$log"; then
    echo "Expected the selected native tests to run without skips" >&2
    result=1
fi
if (( result )); then
    grep '^Transition ' "$log" >&2 || true
fi
exit "$result"
