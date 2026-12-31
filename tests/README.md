# Testing graphical changes

**Could this test pass if the action never happened?** For a middle-click, identify the open window, check that it closes, then check that its same-titled siblings and the foreground app are unchanged.

## Pick the smallest check that reaches the behavior

| Change | Check | What to verify |
|---|---|---|
| Panels, appearance, settings, capture or controls | `make test-gui` | AppKit behavior, actual frames, stream cleanup and settings after relaunch |
| Dock hover, dismissal or exclusions | `make test-dock` | Both timing modes on the current Dock configuration |
| Window discovery and ordering | `make test-windows` | Grouping, filters and interrupted Accessibility reads |
| Focus, Spaces or frozen apps | `make test-spaces` | Window identity, active Space, responsiveness and recovery |
| Preview actions | `make test-actions` | Four same-titled windows on two desktops. Check real file dragging separately |
| Signed app or permissions | `make test-app` or `make test-denied` | The launched bundle's permissions and behavior |

Use [the Makefile](../Makefile) to find a focused native test. Run `make test` and `blood build` once on the final code. `make test` includes `test-gui`. `make test-live` groups Dock, Spaces and actions. See [Verify](../README.md#verify) for manual checks.

## Local harness

Use an idle, unlocked Mac with two ordinary desktops, the Xcode command line tools, Python 3.9+ and Blood. Keep your hands off the keyboard and pointer during a run. Stop competing Dock utilities first. The runner checks Accessibility, input posting and Screen Recording without requesting grants. It creates two disposable apps and a temporary folder. It never edits the privacy database.

| Command | Scope |
|---|---|
| `make test-preflight` | Check the session, tools, displays, Spaces, permissions and fixture startup |
| `make test-matrix` | Restart the Dock for three edges × two auto-hide states × two magnification states. Require frames and a folder crossing in both timing modes per case |
| `make test-full` | Run unit, build, AppKit, signed smoke, switcher, simulated touch, Spaces, actions, disposable Dock clicks and the matrix serially |
| `make test-record` | Run the full suite while recording the main display, including anything personal shown on it. Close sensitive windows and silence notifications first |
| `make test-restore` | Retry restoration after a crash or a failed verification |

Reports, logs, optional video and the pending snapshot live under `~/Library/Application Support/siphon-tests` with owner-only access. Nothing is uploaded. Delete old run directories when finished. Keep the snapshot until restoration succeeds. Avoid editing the Dock during a run. Recovery writes just the five saved keys, including the original stack list, and compares values, types and absent keys after restart. A second harness run cannot overwrite a pending recovery. After a hard kill check for leftover test processes before recovery.

A locked session, lost fixture, missing marker or interrupted suite fails the run. Inspect the last started case in the private report. Use `python3 -B tests/harness/test_run.py` for isolated restoration tests. Signed denial needs different privacy grants and remains a separate CI check. Physical gestures, file dragging and real media still need manual verification.

## Prepare the Mac

- Use an unlocked, idle graphical session. Run one desktop suite at a time. Have two running Dock apps with windows and a second ordinary desktop for Spaces. Use disposable fixtures for close, drag and freeze tests.
- Check Accessibility, input posting and Screen Recording for the process doing each job. The terminal and signed app can have different grants. The denied test needs a recording-capable observer and a denied app. Leave the CI runner's privacy setup on the runner.
- Before changing settings, record the original types, values and absent keys. Install cleanup first and verify it after failures too. Restore the pointer, release synthetic buttons and modifiers, resume frozen fixtures and stop only processes the test started. Restore Dock booleans as booleans even when `defaults read` prints `0` or `1`.

## When a check fails

1. Find the first failed assertion or last completed step in the job log. Record the commit, OS, Dock edge, auto-hide, magnification, timing and permissions that matter. Keep the failed attempt. A later workflow summary can hide which step failed.
2. Identify what would distinguish an app fault, an invalid test setup and a host problem. Log the transition **before** changing behavior. Include elapsed time, phase, expected and observed IDs, and the last good state. Print progress as it happens. For a hang, sample the blocked process. Redact personal window titles and contents.
3. Reproduce the failing configuration. If it only fails on CI, narrow the diagnostic run to that case. Compile the native test locally first and declare new FFI symbols in [package.blood](../package.blood). `blood check` alone missed an undeclared diagnostic binding. Keep temporary tracing off the PR branch.
4. Fix the first proven failure and check other callers with the same assumption. Exercise missing or stale input as well as success. Preserve the assertion and a bounded deadline. Only increase a timeout when measurements show progress.
5. If the fix fails, stop and record which prediction was wrong. Recheck the raw trace by step and review the whole change for ways the test could pass incorrectly before pushing again. A stricter test can expose a pre-existing bug. Check the evidence before calling it a regression.

### Reading a transition history

The native runner prints the last 24 `Transition` records from each failing process. Read them in monotonic order. Look for the last accepted event, a change in foreground PID, an incomplete scan, a replacement panel or a stream without a fresh frame. Use [wait_for_transition](diagnostics_tests.blood) with an observable predicate and a named deadline. Call `same_panel` with the saved panel number and PID after processing events. Use `describe_panel` for state before assertions. Keep phase names free of paths, titles and content. Direct native Blood selections show the full trace.

## What the test must prove

### Media and folders

Run `SIPHON_GUI=first BLOOD_NO_VERDICT_CACHE=1 blood test --engine native --show-output -k 'AppKit widgets'`. A local Apple event recipient supplies track changes and artwork and accepts transport commands. A disposable directory exercises pagination, natural sorting, hidden items, missing paths and denied reads. Check Music and TV separately with real media and Automation allowed and denied.

For live folder crossings, pin a temporary folder containing a subfolder named `Siphon fixture` in the Dock. Run `SIPHON_DOCK_FOLDER="/absolute/physical/path" make test-dock`. The test verifies the hit URL, enters the live panel and switches back to an app in both timing modes. Remove the fixture and restore Dock preferences afterward. The graphical workflow requires both folder markers on each edge.

### Repeatable failure cases

- Run `make test-windows` to interrupt AX before the first result, between results and while retaining minimized tab titles across a pool drain. `make test-actions` drops both ends of a confirmed swipe, checks the unchanged target and dismisses the incomplete gesture before exercising normal input.
- Run `blood test -k 'missing swipe end'`, `blood test -k 'delayed Escape'` and `blood test -k 'small display matrix'` without a desktop. These cover retry eligibility, cancellation with a late key release, and edge placement with small and magnified icons at negative and zero origins.
- Run `blood test -k 'frozen hover:'` without a desktop to drive the first scan and its retries against [scripted Accessibility answers](frozen_hover_tests.blood) and a virtual clock. A mismatch prints the first divergence and the calls before it. Opening the panel and real app timeouts still need `make test-windows` and `make test-spaces`.
- The AppKit actions, capture and widgets checks inject a mismatched same-title window ID, a retired stream callback and denied player commands. They use local fixtures and preserve system privacy grants. See [review guidance](REVIEW.md).

### Option-Tab

Run `SIPHON_GUI=first BLOOD_NO_VERDICT_CACHE=1 blood test --engine native --show-output -k 'AppKit Option-Tab'` in an idle session with Accessibility and input posting enabled. The test posts real keys to its own foreground windows. It checks the selected window ID before cancellation and acceptance, checks that an empty search preserves focus, verifies the filtered ID after Delete, then checks that the foreground app receives Option-Tab after disabling the tap.

Run `blood test -k 'gesture warnings'` for the preference combinations. The native check in `make test-gui` changes the finger count, direction and sensitivity, compares the warning to this Mac’s settings, checks search visibility and layout, and restores the original siphon preference. It leaves macOS gesture settings untouched. To compare the reported values, read `TrackpadThreeFingerHorizSwipeGesture`, `TrackpadFourFingerHorizSwipeGesture` their `VertSwipeGesture` counterparts and `TrackpadThreeFingerDrag` in both `com.apple.AppleMultitouchTrackpad` and `com.apple.driver.AppleBluetoothMultitouch.trackpad`. Also check `defaults -currentHost read -g` for the corresponding `com.apple.trackpad.*` values. These keys are undocumented. Verify against System Settings on new macOS versions.

Run `make test-switcher` with at least two regular apps with windows. This posts Command-Tab, checks the live panel against two different selected app PIDs and the native switcher’s frame, then cancels and checks the foreground PID.

Run `make test-touch` separately. The fixture serializes a hand with three or four individual finger contacts into gesture events and posts them through the session tap. It exercises horizontal and vertical swipes at 0.5× and 2.0×, rejects wrong-axis and short movements, checks that mismatched counts reached the recognizer, verifies the reverse command without activating an unrelated app, and follows the highlighted selection across two same-titled windows and back. It verifies the same panel stays open and the original window keeps focus until lift. For horizontal three-finger switching, it checks that a downward turn highlights the card below in the same panel and moving up restores the original column selection. It also tests a three-finger edge slip and return, a marked resting finger, returning to the original window, Escape with keyboard switching off, changed identities, foreign lifts and cancellation. If a new OS changes private event fields, inspect each contact’s identity, slot, motion and touch transitions before adjusting recognition. Simulated input does not test physical trackpad delivery or simultaneous system gestures.

For cross-app coverage, switch between two disposable apps, then repeat with a window on another Space. Check the focused window ID after release and after Escape. Check reverse cycling with Shift and verify that excluded apps stay out of the list.

### Dock clicks

Run `make test-click` separately from `make test-live`. It also runs in the graphical GUI jobs and the full harness. The harness creates disposable apps with unique bundle IDs and records the OS, Dock settings and commit. Keep the desktop idle.

The click test verifies the icon URL, foreground PID, hide and reactivation, indicator placement and mouse pass-through. It checks both original window IDs in a complete minimized scan, turns off interception and verifies a standard click activates the fixture.

Quick quit uses two new fixtures. Command-right-click opens an edited document’s save sheet. The fixture clicks Cancel and reports the sheet response, and the observer checks the original process and both windows survived. Command-Option-right-click targets a fresh process with no edits that refuses normal quit. The harness requires its abnormal exit. Never test force quit on a working app.

### Dock visibility and exclusions

Trace the switch, dismissal, hide, reveal and excluded hover separately. Two failures in [PR #27](https://github.com/healingpro/siphon/pull/27) looked alike until the traces separated them.

- **Switch.** A magnified icon can extend past the Dock list. [`over_dock`](../src/reveal.blood) also asks [`element_at`](../src/access.blood) what's under the pointer. Verify that the new panel belongs to the intended app, stays open under a resting pointer and releases auto-hide when the pointer leaves.
- **Reveal.** An icon's center goes offscreen before the Dock finishes hiding. Returning to the edge mid-slide can leave the Dock hidden. Use [`wait_for_dock`](live_tests.blood) for two matching, nonempty frames in the expected state. Check the screen edge with `dock_shown`. A hidden magnified icon can still overlap the pointer.
- **Exclusion.** First show that the app can open a preview. After excluding it, use `hover_dock_icon`, wait through the hover delay and verify the visible frame, actual pointer and hit item's `AXURL`. Require both an absent panel and an unchanged preview generation. Following a retreating icon offscreen used to pass this check.

The exclusion check starts with the panel dismissed. When changing app switching, also move directly from an open preview to a neighboring excluded icon under magnification and check that the previous preview goes away.

### Window scans and capture

- A timed-out Accessibility (AX) read can interrupt a scan before the first window or halfway through the list. Even a zero scan budget leaves the 80 ms per-call timeout set by [`new_delegate`](../src/main.blood). Waiting longer did nothing when there was no panel and no timer to resume the scan. In tests without the timer, use [`finish_scan`](diagnostics_tests.blood) after `show_preview` to drive `continue_preview`, then assert the expected tiles.
- For absence, counts or ordering, preserve the same `Scan` until `complete` or fail at the deadline. [`all_windows`](diagnostics_tests.blood) does this for an empty focus history. Use `complete_windows` to supply a focus history. Use [`FaultAx`](windows_tests.blood) to exercise stalls deterministically.
- For Spaces, `click_frozen` finishes the preview scan and checks the live sender before clicking. `check_capture_windows` requires completed local and cross-Space scans. A discovery pass can ignore incomplete candidates and try again within its deadline.
- Distinguish a missing window, missing pixels and an icon fallback. Check that frames actually arrive and change. For denied capture, first prove the observer can [see the fixture's pixels](app_tests.blood). `SIPHON_CAPTURE=off` covers fallback only.
- Shut streams down with `finish_test_captures`. If unrelated captures fail too, inspect the host's capture logs before relaunching repeatedly. During Phase 6, `replayd` reported “Too many open files”. The source of the exhaustion was never established. Restarting that shared service can interrupt recordings and screen sharing and needs explicit permission.

### Input, window identity and focus

- Queue mouse-down and mouse-up before pumping AppKit for a click. [`click_button`](live_actions_tests.blood) does this because synchronous mouse tracking can block waiting for the release. After pumping events or tracking a menu, reacquire `live_panel` and check its window number before touching its views. A saved panel can already have been released.
- For the window switcher, measure finger movement using the [Quartz event timestamp](https://developer.apple.com/documentation/coregraphics/cgeventtimestamp). A delayed callback can make a short flick look like continued browsing. The last case in `make test-touch` checks picker visibility and activation without a Dock timer or a manual call to the switcher. Test physical gestures separately with the original settings recorded. Apple describes [system gesture priority and resting touches](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/EventOverview/HandlingTouchEvents/HandlingTouchEvents.html) for AppKit. The private digitizer fields used by the global observer remain undocumented.
- For swipes, check the live panel number, window ID and accumulated movement before ending the gesture. On [macOS 15](https://github.com/healingpro/siphon/actions/runs/52792799082/job/163410148329), all four movement events arrived but the end never reached the handler. The test can resend the end once while the same swipe is still pending. Keep the separate status and frame assertions.
- Run both preview-action processes through `make test-actions`. The fixture keeps answering Accessibility requests until the observer finishes its final complete scan. Exiting as soon as the last window closes can interrupt that scan.
- Validate the current sender, live app and window ID again when dispatching [an action](../src/actions.blood), including bulk actions. A stale element, title or tile index can point to a sibling. Test menu rebuilds, closed targets, fixed-size windows and an edited document's real save prompt.
- Distinguish a window on another Space that AX hasn't seen yet from a known window whose identity changed. Never redirect an action to a different window. Bound the total time spent on an unresponsive app across all targets. A timed-out read leaves the state unknown. A timed-out write may have arrived, so inspect the result before retrying.
- Establish focus after opening the first panel. Log the front PID, target window ID, Space and [jump result](../src/spaces.blood) across the action. Respect `MovedOn` when another app takes focus. Shrink a window before testing a second maximize so the action has to change it.
- Stale pasteboard contents can outlast a drag. Check a fresh file drag and button release. A resting drag can activate siphon. Simulate that transition with a frozen target and require one switch attempt while hovering, then another after leaving and returning. Check a real drag separately. Record which Spaces and displays the test actually used.

## Optional compatibility checks

macOS 27 is the primary development and testing target. macOS 15 and 26 remain available on a best-effort basis. Contributors can test those versions and submit fixes. Their results do not block merges or releases. For routine work, run `make test` and the relevant live tests locally on macOS 27. Use the following checklist only when reporting compatibility coverage.

1. Match the run to the intended commit. [Regular CI](../.github/workflows/ci.yml) checks portable code. Run [macOS compatibility](../.github/workflows/compatibility.yml) for signed builds and [Graphical regression](../.github/workflows/graphical.yml) for the desktop matrix. Both require manual dispatch.
2. Check all ten graphical jobs. Each of macOS 15 and 26 runs `gui`, `spaces` (including preview actions) and three Dock edges. Each edge covers auto-hide and magnification independently on and off, with default and instant timing. A reduced diagnostic run covers only its selected cases.
3. Check the test exit status and the live markers required by the workflow. For example, after saving a successful Dock run's output, run `tests/require-live.sh dock.log "Dock frames, default timing" "Dock frames, instant timing"` from the repository root. A skip or missing marker leaves that coverage unverified.
4. Link the runs in the PR. Record failed attempts and retries on the same commit, manual checks and remaining gaps. A successful retry alone leaves the original failure unexplained.

### Check the runner without a desktop

Run `make test-guards` to exercise both process exits, missing or contradictory coverage markers and an uncached AppKit selection with its gate unset. Plain Blood reports disabled tests as skips. The graphical Make targets require a positive native verdict with zero skipped tests. Use a direct Blood selection for intentional partial runs. A native verdict alone cannot prove individual frame checks ran, so also use `tests/require-live.sh` on each configuration's own log. The guards also run the workflow steps that change the Dock and that decide which builds a push needs, with stand-ins for the Dock, Git and GitHub.

### Dispatch and audit GitHub Actions

Use `make test-guards` before launching the desktop. Its Spaces checks inject stale focus and inconsistent permission results without touching the Mac. After a successful permission check, require two captured windows and a live near stream. When focus moves, inspect the source PID, target PID, window ID and the first foreground change before deciding whether to change the app or fixture. A deliberate switch away must still cancel the jump.

Before a merge, run `git fetch origin` and `make ci-preflight PR=123` with the actual PR number on its branch. For another checked-out branch, specify `BRANCH` and `SHA`. The command reads the PR and target rules, checks the head, and simulates the merge without changing files. A dependent PR needs its parent resolved first. After a squash, check the new base and compare the resulting Git tree with the prediction.

With an authenticated GitHub CLI that supports `gh api --allow-escape-sequences`, push the branch and run `make ci-graphical`. It checks the origin branch tip before dispatch and validates the returned run's SHA. This is optional. You can also dispatch either compatibility workflow in Actions.

Use `make ci-report` for portable CI or `make ci-report GRAPHICAL=1` for the optional graphical matrix. For another pushed commit use `make ci-report SHA=<commit> BRANCH=<branch>`. The graphical report reads the job logs into memory, checks every required step and both the emitted and confirmed markers per Dock configuration, and reports earlier attempts. It exits nonzero for incomplete evidence or a failure. Stage Manager deliberately omits minimized and hidden checks and live Dock frames. Those checks must still run in their normal jobs.

Use `make ci-diagnose` with the same arguments to see the failing step, first failing Dock configuration and available transition history. Review any prior failures before claiming compatibility, even after a successful retry. A separate run for another SHA cannot supply missing coverage. Keep [the coverage contract](coverage.json) aligned with the workflow matrices. `make test-guards` checks for drift and exercises incomplete reports without network access.
