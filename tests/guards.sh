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
# An odd byte must not hide the line above it.
printf 'Live coverage passed: frames\nLive coverage skipped: frames (denied \377)\n\0\n' >"$log"
reject tests/require-live.sh "$log" frames
# The reason stays readable.
tests/require-live.sh "$log" frames 2>&1 | grep -aqF 'skipped: frames (denied'
# A tool that fails must not turn a skip into a pass.
mkdir "$dir/broken"
for tool in tail grep; do
    printf '#!/bin/sh\nexit 2\n' >"$dir/broken/$tool"
    chmod +x "$dir/broken/$tool"
    PATH="$dir/broken:$PATH" reject tests/require-live.sh "$log" frames
    rm "$dir/broken/$tool"
done
# Each of its searches counts.
for call in 1 2 3 4; do
    printf 'Live coverage passed: frames\n' >"$log"
    echo 0 >"$dir/calls"
    printf '#!/bin/sh\nn=$(($(cat "%s") + 1)); echo $n >"%s"\n[ $n -ne %s ] || exit 2\nexec /usr/bin/grep "$@"\n' \
        "$dir/calls" "$dir/calls" "$call" >"$dir/broken/grep"
    chmod +x "$dir/broken/grep"
    PATH="$dir/broken:$PATH" reject tests/require-live.sh "$log" frames
done
# A local run may skip checks it didn't ask for.
printf 'Live coverage passed: frames\nLive coverage skipped: other (denied)\n' >"$log"
tests/require-live.sh "$log" frames
for skip in 'skip cases=1' '  skip cases=1: run make test' 'skipped=2' '2 checks were skipped' '1 check was skipped'; do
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
grep -Eq '^ok listed=0 picked=([1-9][0-9]*) executed=\1 passed=0 failed=0 skipped=\1 refused=0$' "$log"
reject tests/native.sh -k 'AppKit widgets'
grep -q 'Expected the selected native tests' "$dir/rejected"

# Only the latest observations for the failing process should survive.
cat >"$dir/blood" <<'EOF'
#!/bin/sh
if [ "${SLOW:-}" = 1 ]; then
    echo "Transition t=0 click-failed arrived=true continueJumpMs=779 limitMs=400"
fi
i=0
while [ "$i" -lt "${COUNT:-32}" ]; do echo "Transition t=$i"; i=$((i + 1)); done
if [ "${SLOW:-}" = 1 ]; then echo "Transition t=99 click-failed arrived=true continueJumpMs=512 limitMs=400"; fi
exit 37
EOF
chmod +x "$dir/blood"
PATH="$dir:$PATH" reject tests/native.sh -k fixture
test "$(grep -c '^Transition ' "$dir/rejected")" -eq 24
grep -qx 'Transition t=8' "$dir/rejected"
grep -qx 'Transition t=31' "$dir/rejected"

# The first click missed its responsiveness limit even though focus arrived.
SLOW=1 PATH="$dir:$PATH" reject tests/native.sh -k fixture
# The older first failure takes the place of one of the last 24, as many as tests/ci.py reports.
first='click-failed arrived=true continueJumpMs=779 limitMs=400'
test "$(grep -c '^Transition ' "$dir/rejected")" -eq 24
test "$(grep -c "$first" "$dir/rejected")" -eq 1
grep -qx 'Transition t=10' "$dir/rejected"
grep -qx 'Transition t=31' "$dir/rejected"
# With two click failures, 22 or 23 other lines put the first one just inside or outside the last 24.
for count in 22 23; do
    COUNT=$count SLOW=1 PATH="$dir:$PATH" reject tests/native.sh -k fixture
    test "$(grep -c '^Transition ' "$dir/rejected")" -eq 24
    test "$(grep -c "$first" "$dir/rejected")" -eq 1
done

# A pass needs one final summary whose counts agree.
good='ok listed=0 picked=2 executed=2 passed=2 failed=0 skipped=0 refused=0'
printf '#!/bin/sh\ncat "%s"\nexit "${STATUS:-0}"\n' "$dir/out" >"$dir/blood"
echo "$good" >"$dir/out"
PATH="$dir:$PATH" tests/native.sh >/dev/null
# Output that can't be written must not count as a quiet pass.
PATH="$dir:$PATH" reject sh -c 'tests/native.sh 1</dev/null'
# Blood leaves out "ok" when a test failed or was refused.
for before in "$good" 'listed=0 picked=1 executed=1 passed=0 failed=1 skipped=0 refused=0' \
    'listed=0 picked=0 executed=0 passed=0 failed=0 skipped=0 refused=1' '  skip cases=1: run make test' \
    'ok listed=0' 'listed=0  picked=1 executed=1 passed=0 failed=1 skipped=0 refused=0' ' ok  listed=' 'listed=x' 'listed = 0 picked=1'; do
    printf '%s\n' "$before" "$good" >"$dir/out"
    PATH="$dir:$PATH" reject tests/native.sh
done
for change in s/listed=0/listed=9/ s/picked=2/picked=3/ s/executed=2/executed=1/ s/passed=2/passed=1/ s/failed=0/failed=1/ \
    s/skipped=0/skipped=1/ s/refused=0/refused=1/ s/=2/=0/g; do
    echo "$good" | sed "$change" >"$dir/out"
    PATH="$dir:$PATH" reject tests/native.sh
done
printf '%s\n' "$good" trailing >"$dir/out"
PATH="$dir:$PATH" reject tests/native.sh
# Nothing may follow the summary, and a transition there is printed once.
printf '%s\n' "$good" 'Transition t=5' >"$dir/out"
PATH="$dir:$PATH" reject tests/native.sh
test "$(grep -c '^Transition ' "$dir/rejected")" -eq 1
# awk reads the summary, so its failure counts.
echo "$good" >"$dir/out"
printf '#!/bin/sh\n/usr/bin/awk "$@"\nexit 3\n' >"$dir/awk"
chmod +x "$dir/awk"
PATH="$dir:$PATH" reject tests/native.sh
rm "$dir/awk"

# Blood's exit code survives a reader that stops early, and a pass stays one.
awk 'BEGIN { for (i = 0; i < 20000; i++) print "output line " i }' >"$dir/out"
echo "$good" >>"$dir/out"
for expected in 0 37; do
    { status=0; STATUS=$expected PATH="$dir:$PATH" tests/native.sh 2>&1 || status=$?; echo "$status" >"$dir/status"; } | head -n 1 >/dev/null
    test "$(cat "$dir/status")" -eq "$expected"
done
