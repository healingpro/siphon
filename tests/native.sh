#!/bin/bash
# A successful Blood exit can mean every selected test skipped.
set -euo pipefail
log=$(mktemp)
trap 'rm -f "$log"' EXIT
BLOOD_NO_VERDICT_CACHE=1 blood test --engine native --show-output "$@" 2>&1 | tee "$log"
if ! grep -Eq '^ok .* executed=[1-9][0-9]* passed=[1-9][0-9]* failed=0 skipped=0 refused=0$' "$log"; then
    echo "Expected the selected native tests to run without skips" >&2
    exit 1
fi
