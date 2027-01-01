# siphon roadmap

See `AGENTS.md` for the app description, working rules and scope.

**Platform policy.** macOS 27 is the primary development and testing target. macOS 15 and 26 remain available on a best-effort basis. Contributors can test those versions and submit fixes. Their results do not block merges or releases. Historical CI results below describe the listed commits.

**Current state.** Phases 1 through 7 are complete. Phase 8 passes its focus and shortcut checks. Placement across two physical displays still needs verification. Phase 9 has folder previews and navigation. Media playback is the next unchecked feature.

**Verification on December 31, 2026.** All ten Graphical regression jobs passed on the first attempt for each of [#42 (c121671)](https://github.com/healingpro/siphon/actions/runs/52985303383), [#43 (6e82d6e)](https://github.com/healingpro/siphon/actions/runs/52985308893), [#45 (7510274)](https://github.com/healingpro/siphon/actions/runs/52985314495) and [#46 (7e0c8e1)](https://github.com/healingpro/siphon/actions/runs/52985319880). These runs tested the individual PR commits before they landed on main at `8328a05`. Each matrix covered GUI, Spaces and three Dock edges on macOS 15 and 26. The Stage Manager step intentionally omits minimized and hidden windows and live Dock frames.

The first preview opens after 250 ms by default. Switching apps while the panel is open is immediate. Moving away dismisses it after 350 ms by default. Both delays are adjustable in Settings → Timing. Previews cover every Space, newest focus first. Windows and apps can be filtered in Settings → Windows. Hovering a live thumbnail shows a full-size preview without changing focus. Settings → Appearance previews thumbnail size, backgrounds, titles and the app header as you adjust them. Settings → Capture controls thumbnail quality, frame rate and stream keep-alive. Thumbnails have window controls, a right-click menu, middle-click to close and swipes to minimize or maximize.

"Investigate first" means API support is unconfirmed. Check feasibility and report the result before building.

## Phase overview

| Phase | Focus | Depends on |
|---|---|---|
| 1 | Settings and app lifecycle | None |
| 2 | Hover timing and panel position | 1 |
| 3 | Window list | 1 |
| 4 | Live capture and performance | 1, 3 |
| 5 | Appearance | 1, 4 |
| 6 | Preview actions | 3, 5 |
| 7 | Dock icon actions | 1 |
| 8 | Window switcher | 3, 4, 5 |
| 9 | Media and folder widgets | 2, 5 |
| 10 | Automation | 6, 8 |

## Phase 1: Settings and app lifecycle

**Goal:** a place to configure siphon, used by every later phase.

- [x] **Settings window:** native, with searchable categories.
- [x] **Launch at login:** user can turn it on or off.
- [x] **Hide menu bar icon:** launching siphon again reopens settings.

**Done when:** settings survive a relaunch, and settings stay reachable with the menu bar icon hidden.

## Phase 2: Hover timing and panel position

**Goal:** the panel appears, stays and closes predictably.

- [x] **Hover delay:** adjustable.
- [x] **Dismissal delay:** adjustable.
- [x] **Instant app switching:** the initial delay is skipped when moving between apps.
- [x] **Auto-hide Dock support:** the Dock stays visible while a preview is open and resumes auto-hide on dismissal.
- [x] **Stable anchoring:** the panel does not jump during Dock magnification.

**Done when:** the pointer can move from an icon into its panel with the Dock on the bottom, left and right.

## Phase 3: Window list

**Goal:** show the right windows, in the right order, with their status.

- [x] **Active window highlight:** the focused window is visibly marked.
- [x] **Minimized and hidden indicators:** these windows look distinct.
- [x] **Native tab grouping:** one preview per tabbed window.
- [x] **Space number:** each preview shows its Space.
- [x] **Excluded apps:** selected apps get no previews.
- [x] **Current Space filter:** option to show only windows on the current Space.
- [x] **Recent-use sorting:** most recently focused windows come first.
- [x] **Minimized window filter:** option to include or exclude minimized windows.

**How Spaces work:** macOS has no public API for this, so [spaces.blood](src/spaces.blood) asks the window server through private calls resolved at run time. If any are missing, previews cover the current Space only. Recheck them on each new macOS release.

**Done when:** filtering, sorting and indicators are correct with multiple windows, tabs and Spaces, and excluded apps never start capture.

## Phase 4: Live capture and performance

**Goal:** previews update continuously without wasting resources.

- [x] **Live thumbnails:** previews update while the panel is open, including video.
- [x] **Full-size peek:** hovering a thumbnail shows the window at full size without changing focus.
- [x] **Thumbnail cache:** captured images are reused for faster display.
- [x] **Capture quality:** adjustable.
- [x] **Frame rate:** adjustable for live previews.
- [x] **Stream keep-alive:** configurable time to retain streams for faster reopening.

**Done when:** no frame appears under another window's title, streams stop after the keep-alive time, and unavailable images still fall back to app icon and title.

## Phase 5: Appearance

**Goal:** a native look that the user can adjust.

- [x] **Thumbnail size:** adjustable.
- [x] **Aspect ratios:** previews keep each window's natural proportions.
- [x] **Liquid Glass:** available on macOS 26 and later. Runtime class lookup keeps the app compatible with the macOS 15 SDK.
- [x] **Background styles:** frosted and transparent options.
- [x] **Titles:** adjustable visibility, size and truncation.
- [x] **App header:** app name and icon can be shown or hidden.
- [x] **Live settings preview:** appearance changes are visible while adjusting them.

**Complete.** [CI](https://github.com/healingpro/siphon/actions/runs/52779390537) passed on macOS 15 and 26. [Graphical regression](https://github.com/healingpro/siphon/actions/runs/52779409944) verified panel appearance, live capture and settings after relaunch on both versions, including Liquid Glass on 26 and its absence on 15. All three Dock edges passed with auto-hide and magnification independently on and off, at both default and instant timing.

**Done when:** each setting applies correctly on every Dock edge and survives a relaunch, and both CI jobs pass.

## Phase 6: Preview actions

**Goal:** act on windows directly from the panel.

- [x] **Window buttons:** close, minimize, maximize and full screen.
- [x] **Embedded controls:** buttons sit on the thumbnails.
- [x] **Middle-click:** closes a window without focusing it.
- [x] **Right-click menu:** offers preview actions.
- [x] **Drag-and-drop activation:** dragging a file over a preview brings its window forward.
- [x] **Bulk actions:** close all or minimize all windows of the previewed app.
- [x] **Swipe to minimize:** swipe a thumbnail toward the Dock.
- [x] **Swipe to maximize:** swipe a thumbnail away from the Dock.

**Complete.** [PR #27](https://github.com/healingpro/siphon/pull/27) passed all [ten graphical jobs](https://github.com/healingpro/siphon/actions/runs/52779409944) on macOS 15 and 26. Tests targeted identically titled windows across Spaces and confirmed that closing an edited document shows its save prompt. A real file drag on one Space and the right-click menu were checked by hand on macOS 27.

The first [macOS 15 Spaces attempt](https://github.com/healingpro/siphon/actions/runs/52779409944/job/163364181079) lost focus to another process. The [retry](https://github.com/healingpro/siphon/actions/runs/52779409944/job/163369325130) passed on the same commit (`2e7cdfd`). The cause of that focus change remains unknown.

**Done when:** every action hits the intended window, even with identical titles, and closing a document still shows its normal save prompt.

## Phase 7: Dock icon actions

**Goal:** control apps by clicking their Dock icons. A Dock-specific event tap can intercept clicks. On macOS 27.4, suppressing both mouse events kept the foreground app in place. Passing the next click through activated the test app. See the [live click check](tests/README.md#dock-clicks).

- [x] **Click to minimize:** clicking the active app's icon minimizes its windows.
- [x] **Click to hide:** clicking the active app’s icon hides it.
- [x] **Quick quit:** Command-right-click quits, and adding Option force quits.
- [x] **Active app indicator:** the active app is marked on the Dock.

**Local verification.** On macOS 27.4 with a bottom Dock, auto-hide and magnification off, a disposable app activated, hid, reactivated and minimized both same-titled windows. The indicator covered the active icon without taking mouse input. Separate disposable processes exited on normal and forced quit gestures.

**Graphical verification.** [Regular CI](https://github.com/healingpro/siphon/actions/runs/53010245059) and all ten [graphical jobs on 9bdd150](https://github.com/healingpro/siphon/actions/runs/53010219006) passed on the first attempt. The GUI jobs ran [the disposable click checks](tests/README.md#dock-clicks) on [macOS 15.8.3](https://github.com/healingpro/siphon/actions/runs/53010219006/job/164137899603) and [26.7.3](https://github.com/healingpro/siphon/actions/runs/53010219006/job/164137899297) with the default Dock (no orientation, auto-hide or magnification overrides). Both verified inactive activation, hide, reactivation, indicator placement and mouse pass-through, minimization of both original windows and standard activation after removing the tap. Cancelling the save sheet kept both windows open. Force quit exited a separate fixture that refuses normal quit. The three-edge matrix covers crossings and folder previews separately.

**Done when:** the user can choose minimize, hide or standard macOS behavior (one at a time), and clicking an inactive app still activates it.

## Phase 8: Window switcher

**Goal:** switch between individual windows from the keyboard or trackpad.

- [x] **Option-Tab switcher:** cycles through windows across all apps.
- [x] **Command-Tab previews:** window previews above the native app switcher.
- [x] **Fuzzy search:** filter by app name or window title.
- [x] **Custom shortcuts:** activation and navigation keys can be remapped.
- [x] **Switcher position:** choose its monitor and position.
- [x] **Trackpad switching:** three- or four-finger swipes with adjustable direction and sensitivity.

**Local verification.** On macOS 27.4, the [keyboard test](tests/switcher_tests.blood) verified cancellation, selection between same-titled windows, fuzzy search, deleting a character, releasing with no matches and delivery of Option-Tab after disabling the switcher. It remapped activation to Option-Space and navigation to vertical arrows and checked top placement on the pointer’s display. A separate check switched to another app on a second desktop and back to its first desktop window, verifying the focused window ID and Space both times. Negative display origins were tested in geometry tests.

**Command-Tab.** The Dock exposed a frame and one selected button through `AXProcessSwitcherList`. The button had a title but no PID or app URL. Previews require a unique app name. `make test-switcher` verified two different selected apps, placement above the native switcher and unchanged focus after Escape.

**Trackpad.** The [contact simulator](tests/switch_swipe_tests.blood) posted individual three- and four-finger contacts through the session event tap. Both counts activated the intended window on both axes. The live picker kept focus unchanged while cycling and reversing across same-titled windows. The test also checked a resting contact, returning to the original selection and Escape. It rejected mismatched counts, off-axis movement, short swipes, replaced fingers and unrelated lifts. Activation and repeat thresholds were tested at all 16 sensitivity settings. The recognizer reads private digitizer fields because AppKit did not consistently expose movement in the simulation.

**Graphical verification.** The [run on 9bdd150](https://github.com/healingpro/siphon/actions/runs/53010219006) confirmed the keyboard switcher, Command-Tab previews and simulated trackpad contacts on both macOS 15 and 26.

**Physical trackpad.** On macOS 27.4 with the built-in 1512 × 982 point display at 2×, a temporary observer exercised the switcher from `9bdd150` with horizontal swipes at 1× sensitivity. The first observer timed out at 30 seconds. With three-finger Spaces and Mission Control gestures enabled, the picker appeared but macOS also responded. Turning off Spaces alone still allowed Mission Control to open. With competing gestures disabled, three and four fingers each highlighted a different window while the original kept focus, then activated the highlighted ID on lift. The final three-finger run recorded four cancellations before one acceptance. The recordings below explain cancellations like these. The original gesture preferences were restored and checked.

**Three-finger follow-up.** Later recordings showed contact IDs changing in place and one finger drifting during an otherwise horizontal swipe. The last batch contained 15 attempts, of which the previous recognizer accepted five. With the revised recognizer, all 31 recorded attempts across four batches selected the adjacent window in a live fixture. Replay feeds recorded frames directly and cannot measure input latency. The switcher now observes gestures passively while keeping keyboard handling active. A simulator run before that change lost the picker after reversing a vertical three-finger swipe at 0.5×. Its cause remains unknown. The simulator passed with the passive observer.

**Real-hand recordings.** On macOS 27.4 with a built-in 124.8 × 76.8 mm trackpad, one person made 63 gestures three times each. [The recordings](tests/real_touches.txt) are [replayed as tests](tests/real_touches_tests.blood). Swipes that switch windows rose from 22 to 63 of 63. Resting, tapping, pinching and twisting never opened the picker. Swipes had failed for four reasons: macOS renumbered fingers that never lifted, it repeated an old frame right after a lift, one drifting finger canceled a four-finger swipe, and tilt was judged finger by finger without the trackpad's shape. The tests also replay every swipe turned up to 25 degrees, stretched, and at half to double speed: 2,544 of 2,550 move exactly one window. Pinches and twists that slide switch in 3 of 257 variations, down from 65, because siphon compares the movement of all fingers with a pure slide and watches the distances between them.

**Live trials.** The same person then swiped between four windows, filmed and with finger positions recorded. A first build missed 8 of 29 swipes, including all five with four fingers. After a fix for repeated frames and drift, 38 of 44 swipes ended on the highlighted window. Three were interrupted by accidental clicks, and siphon now ignores clicks while the picker is open. Three tilted four-finger swipes never opened it. They do in a replay with the final code. A short live check of that code changed windows 26 times with four-finger flicks and 12 times with three-finger swipes that clicked the trackpad. It logged only the front window, so it can't show missed swipes. A later check with steep flicks, up to 43 degrees, missed 5 of 14, and 2 of 5 pinches that slid sideways switched. With the limits set from those recordings, a replay switches on all 14 flicks and on none of the pinches. In a last live check of that code, 10 of 10 steep flicks switched and 0 of 8 sliding pinches did.

**One swipe, one window.** Replaying the filmed swipes showed that many went too far: only 7 of 36 up or down and 31 of 36 sideways stopped at the next window. Distance can't fix that, because single flicks went 13 to 86 mm and slow slides across several windows 23 to 40. Now a flick lasts until the hand slows below 30 mm a second and moves one window. Going more than halfway back selects the original one, and only steep movement changes the row. With these rules 35 of 36 and 36 of 36 stop at the next window. At 0.5×, 1×, 1.5× and 2× sensitivity, 160 or 161 of all 162 recorded swipes do. With ten windows in two rows, all 35 recorded sideways swipes with three fingers do, up from 27. Seven had landed in the lower row.

Live at 1.5× on commit 19fb53e, 37 of 41 swipes by hand ended on the intended window, and `make test-gui`, `test-app` and `test-touch` passed (macOS 27.4, built-in trackpad). One miss was no mistake of siphon's, because the hand never went back. The other three led to three more rules. A hand that lifts while it moves gets the window it last slowed down on, if more than one flew by. The original window reaches as far past the start as before it. A hand that never got faster than 54 mm a second picks windows after a quarter second. These rules have been replayed, not yet tried live.

**Remaining verification.** Check responsiveness and continued browsing on a physical trackpad without forced focus resets. Connect a second physical display and verify the picker on a selected monitor and under the pointer after moving between monitors. Record the commit, macOS version and display layout here.

**Done when:** canceling keeps the current focus, selecting activates the intended window, and turning the switcher off restores system shortcuts.

## Phase 9: Media and folder widgets

**Goal:** useful previews for media apps and Dock folders.

- [ ] **Media player:** playback controls and artwork.
- [ ] **Other media sources:** compatible apps are supported too. Investigate first.
- [x] **Folder previews:** hovering a Dock folder shows its contents.
- [x] **Folder navigation:** browse subfolders, sort files and show or hide hidden items.

**Media compatibility.** Music and TV expose the same playback commands and track and artwork properties in their scripting dictionaries. On macOS 27.4, hovering each running app showed its window preview and the option to enable playback. The [widget test](tests/widget_tests.blood) sent Apple events to a local player fixture and verified transport, track changes, artwork and fallbacks. Playback with Automation granted to the actual apps remains unverified.

**Folders.** On macOS 27.4, a temporary Dock folder opened on all three edges with both timing modes, auto-hide and magnification on and off. The widget test checked the displayed names, page navigation, sorting, hidden items and recovery from a denied read.

**Done when:** unavailable media or denied folder access leaves window previews working normally.

## Phase 10: Automation

**Goal:** script siphon from outside.

- [ ] **AppleScript control:** open and control previews and the window switcher.

**Done when:** scripts can drive both, and no window arrangement commands are exposed.
