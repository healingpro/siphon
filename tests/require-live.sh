#!/bin/sh
if [ $# -lt 2 ] || [ ! -r "$1" ]; then
    echo "usage: $0 LOG NAME..." >&2
    exit 2
fi
log=$1
shift
missing=0
# One odd byte makes a log binary to grep, which then hides its lines without -a.
export LC_ALL=C
for name; do
    # A skip normally ends with its reason in parentheses. Reject one without a reason too.
    reason=$({ grep -aF "Live coverage skipped: $name (" "$log"; grep -axF "Live coverage skipped: $name" "$log"; } | tail -1)
    if [ -z "$reason" ] && grep -aqxF "Live coverage passed: $name" "$log"; then
        echo "Live coverage confirmed: $name"
        continue
    fi
    missing=1
    echo "Missing live coverage: $name. ${reason:-The check never reported a result.}" >&2
done
if grep -aE '(^[[:space:]]*skip cases=|skipped=[1-9]|(were|was) skipped)' "$log" >&2; then
    echo "The selected suite skipped checks" >&2
    exit 1
fi
exit $missing
