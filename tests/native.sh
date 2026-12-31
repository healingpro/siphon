#!/bin/bash
# A successful Blood exit can mean every selected test skipped.
set -euo pipefail
log=$(mktemp)
trap 'rm -f "$log"' EXIT
# Keep each process's history separate, including concurrently running fixtures.
set +e
BLOOD_NO_VERDICT_CACHE=1 blood test --engine native --show-output "$@" 2>&1 |
    { LC_ALL=C awk -v tracefile="$log" '
        { last = $0 }
        /^Transition / {
            if (!first && / click-failed /) { first = $0; at = n + 0 }
            history[n++ % 24] = $0
            next
        }
        /^ok listed=/ { summaries++ }
        { print; fflush() }
        END {
            print (summaries == 1 ? last : "") > tracefile
            # A later successful click can displace the first failure before the final assertion.
            if (first && at < n - 24) print first > tracefile
            for (i = n > 24 ? n - 24 : 0; i < n; ++i) print history[i % 24] > tracefile
        }
    '
      status=$?; cat >/dev/null; exit "$status"; } |   # Blood keeps a reader if awk stops early
    { cat 2>/dev/null; cat >/dev/null; }                # awk keeps a reader if ours stops early
codes=("${PIPESTATUS[@]}")
set -e
result=${codes[0]}
(( result )) || result=${codes[1]}
if (( !result )) && ! grep -Eq '^ok listed=[0-9]+ picked=([1-9][0-9]*) executed=\1 passed=\1 failed=0 skipped=0 refused=0$' "$log"; then
    echo "Expected the selected native tests to run without skips" >&2
    result=1
fi
if (( result )); then
    LC_ALL=C grep '^Transition ' "$log" >&2 || true
fi
exit "$result"
