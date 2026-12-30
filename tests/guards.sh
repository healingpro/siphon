#!/bin/sh
# Exercise the real recipes without touching the desktop.
set -eu
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
cat >"$dir/gui" <<'EOF'
#!/bin/sh
case "$SIPHON_LIVE" in
    windows|action-windows) exit "$FIXTURE" ;;
    spaces|actions) exit "$OBSERVER" ;;
    *) exit 99 ;;
esac
EOF
chmod +x "$dir/gui"
reject() {
    if "$@" >"$dir/rejected" 2>&1; then
        echo "Unexpected success: $*" >&2
        exit 1
    fi
}
for target in test-spaces test-actions; do
    FIXTURE=0 OBSERVER=0 make -s "$target" GUI_TEST="$dir/gui"
    FIXTURE=37 OBSERVER=0 reject make -s "$target" GUI_TEST="$dir/gui"
    FIXTURE=0 OBSERVER=38 reject make -s "$target" GUI_TEST="$dir/gui"
done

log=$dir/test.log
echo 'Live coverage passed: frames' >"$log"
tests/require-live.sh "$log" frames
reject tests/require-live.sh "$log" frames missing
reject tests/require-live.sh "$log" frame
echo 'Live coverage skipped: frames (denied)' >>"$log"
reject tests/require-live.sh "$log" frames
printf 'Live coverage passed: frames\nskipped=1\n' >"$log"
reject tests/require-live.sh "$log" frames

# Discover the number of tests instead of freezing it at today's count.
unset SIPHON_GUI
BLOOD_NO_VERDICT_CACHE=1 blood test --engine native --show-output -k AppKit >"$log" 2>&1 || {
    cat "$log"
    exit 1
}
cat "$log"
grep -Eq '^ok .*picked=([1-9][0-9]*) executed=\1 passed=0 failed=0 skipped=\1 refused=0$' "$log"
reject tests/native.sh -k 'AppKit widgets'
grep -q 'Expected the selected native tests' "$dir/rejected"

# Only the latest observations for the failing process should survive.
cat >"$dir/blood" <<'EOF'
#!/bin/sh
if [ "${SLOW:-}" = 1 ]; then
    echo "Transition t=0 click-failed arrived=true continueJumpMs=779 limitMs=400"
fi
i=0
while [ "$i" -lt 32 ]; do echo "Transition t=$i"; i=$((i + 1)); done
exit 37
EOF
chmod +x "$dir/blood"
PATH="$dir:$PATH" reject tests/native.sh -k fixture
test "$(grep -c '^Transition ' "$dir/rejected")" -eq 24
grep -qx 'Transition t=8' "$dir/rejected"
grep -qx 'Transition t=31' "$dir/rejected"

# The first click missed its responsiveness limit even though focus arrived.
SLOW=1 PATH="$dir:$PATH" reject tests/native.sh -k fixture
test "$(grep -c '^Transition ' "$dir/rejected")" -eq 24
grep -q 'click-failed arrived=true continueJumpMs=779 limitMs=400' "$dir/rejected"
grep -qx 'Transition t=31' "$dir/rejected"
