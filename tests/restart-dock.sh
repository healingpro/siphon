#!/bin/bash
# Restart the Dock and check that it kept the settings written before.
# Usage: tests/restart-dock.sh KEY=VALUE..., with values as `defaults read` prints them
set -euo pipefail

# tests/ci.py finds the first failure by this form of message.
fail() {
    echo "::error::Dock setup: $*"
    exit 1
}

# The number of the one running Dock, or nothing.
dock_pid() {
    local pid
    if pid=$(pgrep -x Dock) && [[ $pid =~ ^[0-9]+$ ]]; then echo "$pid"; fi
}

old=$(dock_pid)
[[ -n $old ]] || fail "expected one running Dock"
killall Dock || fail "could not quit the Dock"
restarted=
for _ in {1..40}; do
    new=$(dock_pid)
    if [[ -n $new && $new != "$old" ]] &&
        osascript -e 'tell application "System Events" to tell process "Dock" to count of UI elements of list 1' >/dev/null 2>&1; then
        restarted=1
        break
    fi
    sleep 0.15 || fail "could not wait"
done
[[ -n $restarted ]] || fail "the Dock did not restart"
sleep 0.8 || fail "could not wait"

# The old Dock can write its own settings back while it quits.
for setting; do
    value=$(defaults read com.apple.dock "${setting%%=*}") || value="nothing"
    [[ $value == "${setting#*=}" ]] || fail "expected $setting, found $value"
done
