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
    skip="Live coverage skipped: $name"
    grep -aqF "$skip (" "$log"
    explained=$?
    grep -aqxF "$skip" "$log"
    # 1 means that grep read the log and found nothing. Any other answer is no proof.
    if [ "$explained $?" = "1 1" ] && grep -aqxF "Live coverage passed: $name" "$log"; then
        echo "Live coverage confirmed: $name"
        continue
    fi
    missing=1
    reason=$({ grep -aF "$skip (" "$log"; grep -axF "$skip" "$log"; } | tail -1)
    echo "Missing live coverage: $name. ${reason:-The check never reported a result.}" >&2
done
grep -aE '(^[[:space:]]*skip cases=|skipped=[1-9]|(were|was) skipped)' "$log" >&2
if [ $? -ne 1 ]; then
    echo "The selected suite skipped checks" >&2
    exit 1
fi
exit $missing
