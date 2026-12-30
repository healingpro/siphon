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
