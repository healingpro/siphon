#!/bin/bash
# A successful Blood exit can mean every selected test skipped.
set -euo pipefail
# awk can still write its file after a signal ended this script, so remove the folder too.
folder=$(mktemp -d)
log=$folder/log
trap 'rm -rf "$folder"' EXIT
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
        # Blood leaves out "ok" when a test failed or was refused. Count a damaged summary too.
        /^[ \t]*(ok[ \t]+)?listed[ \t]*=/ { summaries++; verdict = $0 }
        /^[ \t]*skip cases=/ { skips++ }
        { print; fflush() }
        END {
            print (summaries == 1 && last == verdict && !skips ? verdict : "") > tracefile
            # A later successful click can displace the first failure before the final assertion.
            # 24 in all, because tests/ci.py reports no more.
            from = n > 24 ? n - 24 : 0
            if (first && at < from) { print first > tracefile; from++ }
            for (i = from; i < n; ++i) print history[i % 24] > tracefile
        }
    '
      status=$?; cat >/dev/null; exit "$status"; } |   # Blood keeps a reader if awk stops early
    # awk keeps a reader if ours stops early, which ends cat with SIGPIPE.
    { cat; status=$?; cat >/dev/null; [[ $status == 141 ]] || exit "$status"; }
codes=("${PIPESTATUS[@]}")
set -e
result=${codes[0]}
(( result )) || result=${codes[1]}
(( result )) || result=${codes[2]}
if (( !result )) && ! grep -Eq '^ok listed=[0-9]+ picked=([1-9][0-9]*) executed=\1 passed=\1 failed=0 skipped=0 refused=0$' "$log"; then
    echo "Expected the selected native tests to run without skips" >&2
    result=1
fi
if (( result )); then
    LC_ALL=C grep -a '^Transition ' "$log" >&2 || true
fi
exit "$result"
