#!/bin/sh
# Fail unless LOG shows that every named live capture check ran and passed.
# Usage: tests/require-live.sh LOG NAME...
if [ $# -lt 2 ] || [ ! -r "$1" ]; then
    echo "usage: $0 LOG NAME..." >&2
    exit 2
fi
log=$1
shift
missing=0
for name; do
    if grep -qxF "Live coverage passed: $name" "$log"; then
        echo "Live coverage confirmed: $name"
        continue
    fi
    missing=1
    # Match the name as plain text, since names may contain any character.
    reason=$(grep -F "Live coverage skipped: $name (" "$log" | tail -1)
    echo "Missing live coverage: $name. ${reason:-The check never reported a result.}" >&2
done
exit $missing
