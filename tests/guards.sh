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

# An app that couldn't be signed must not count as built the next time.
mkdir "$dir/bin"
printf '#!/bin/sh\necho built >"$3"\n' >"$dir/bin/blood"
printf '#!/bin/sh\nexit "$SIGN"\n' >"$dir/bin/codesign"
chmod +x "$dir/bin/blood" "$dir/bin/codesign"
reject env SIGN=1 PATH="$dir/bin:$PATH" make -s app APP="$dir/siphon.app"
reject env SIGN=1 PATH="$dir/bin:$PATH" make -s app APP="$dir/siphon.app"
SIGN=0 PATH="$dir/bin:$PATH" make -s app APP="$dir/siphon.app"
test -s "$dir/siphon.app/Contents/MacOS/siphon"

log=$dir/test.log
echo 'Live coverage passed: frames' >"$log"
tests/require-live.sh "$log" frames
reject tests/require-live.sh "$log" frames missing
reject tests/require-live.sh "$log" frame
echo 'Live coverage skipped: frames (denied)' >>"$log"
reject tests/require-live.sh "$log" frames
printf 'Live coverage passed: frames\nLive coverage skipped: frames\n' >"$log"
reject tests/require-live.sh "$log" frames
# A local run may skip checks it didn't ask for.
printf 'Live coverage passed: frames\nLive coverage skipped: other (denied)\n' >"$log"
tests/require-live.sh "$log" frames
for skip in 'skip cases=1' '  skip cases=1: run make test' '2 checks were skipped' '1 check was skipped'; do
    printf 'Live coverage passed: frames\n%s\n' "$skip" >"$log"
    reject tests/require-live.sh "$log" frames
done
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
# An older first failure is printed in addition to the last 24.
test "$(grep -c '^Transition ' "$dir/rejected")" -eq 25
grep -qx 'Transition t=8' "$dir/rejected"
grep -q 'click-failed arrived=true continueJumpMs=779 limitMs=400' "$dir/rejected"
grep -qx 'Transition t=31' "$dir/rejected"

# A pass needs one final summary whose counts agree.
good='ok listed=0 picked=2 executed=2 passed=2 failed=0 skipped=0 refused=0'
printf '#!/bin/sh\ncat "%s"\nexit "${STATUS:-0}"\n' "$dir/out" >"$dir/blood"
echo "$good" >"$dir/out"
PATH="$dir:$PATH" tests/native.sh >/dev/null
printf '%s\n' "$good" "$good" >"$dir/out"
PATH="$dir:$PATH" reject tests/native.sh
printf '%s\n' "$good" trailing >"$dir/out"
PATH="$dir:$PATH" reject tests/native.sh
echo "$good" | sed 's/picked=2/picked=3/' >"$dir/out"
PATH="$dir:$PATH" reject tests/native.sh

# Blood's exit code survives a reader that stops early.
awk 'BEGIN { for (i = 0; i < 20000; i++) print "output line " i }' >"$dir/out"
{ status=0; STATUS=37 PATH="$dir:$PATH" tests/native.sh 2>&1 || status=$?; echo "$status" >"$dir/status"; } | head -n 1 >/dev/null
test "$(cat "$dir/status")" -eq 37
