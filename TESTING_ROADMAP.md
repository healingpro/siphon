# siphon testing roadmap

**Goal.** When CI fails, identify what broke, the last state the test proved, and how to reproduce the failure locally. Exercise most decisions without moving the pointer, restarting the Dock, waiting for animations, or requiring Screen Recording.

**Platform policy.** macOS 27 is the primary development and testing target. macOS 15 and 26 remain available on a best-effort basis. Contributors can test those versions and submit fixes. Their results do not block merges or releases.

**Status.** Proposed work. No phase is signed off. This plan covers testing of existing [product roadmap](ROADMAP.md) behavior. Follow [AGENTS.md](AGENTS.md) and the [graphical testing guide](tests/README.md). Work on one phase at a time. Check the preceding phase's evidence and outstanding graphical jobs before starting the next. Check a box only after verifying the behavior.

Keep the application and deterministic scenarios in Blood. Expand Swift's role in disposable native fixtures and keep Python responsible for supervision. Leave `blood-swift` out of the initial implementation.

**First milestone.** Reproduce a previously observed graphical defect in a fraction of a second, fix it locally, and confirm the fix on the original macOS version and settings.

## Starting point

The planning baseline is [main at e56ece5](https://github.com/healingpro/siphon/commit/e56ece5f4b204248760f311f4aaf3f829e96f3bc). The checkout used to draft this plan was at `492edbf`. Account for two changes that have already landed on main before assigning new work.

- [#35](https://github.com/healingpro/siphon/pull/35) keeps Space focus transfers together, guards against stale focus and inconsistent permission results, and strengthens transition evidence. [Regular CI passed](https://github.com/healingpro/siphon/actions/runs/52859951650).
- [#37](https://github.com/healingpro/siphon/pull/37) expands coverage for interrupted tabs, stale callbacks and small displays. [Regular CI passed](https://github.com/healingpro/siphon/actions/runs/52863712252).

At planning time no separate Graphical regression runs were found on those exact merge SHAs. Verify the chosen baseline independently. A branch run or a green `verify` check cannot supply missing graphical evidence.

| Existing component | Reuse |
|---|---|
| [FaultAx](tests/windows_tests.blood) | Inject interrupted Accessibility (AX) reads |
| [Hover retry tests](tests/hover_retry_tests.blood) | Simulate time and charge expensive operations to a budget |
| [Desktop.swift](tests/harness/Desktop.swift) | Check sessions, permissions, displays and desktops, launch disposable windows, inspect focus and pointer position, assist cleanup |
| [Local harness](tests/harness/run.py) | Supervise processes, prepare the desktop, save settings, restore and verify them |
| [CI diagnostics](tests/ci.py) | Audit attempts and inspect transitions on an exact commit |
| [Coverage contract](tests/coverage.json) and [checker](tests/contract.py) | Require live evidence for each configuration |
| [Native runner](tests/native.sh) and [guards](tests/guards.sh) | Require actual native execution and reject skipped or contradictory results |

## Test architecture

| Layer | Question | Desktop | Repeatability |
|---|---|---|---|
| 1. Pure Blood unit tests | Are geometry, calculations, filtering and decisions correct? | No | Deterministic |
| 2. Blood simulations | Does production logic respond correctly to scripted time, failures and event order? | No | Deterministic |
| 3. Controlled native integration | Does siphon interact correctly with real windows and events in disposable Swift apps? | Yes | Controlled inputs, variable OS scheduling |
| 4. macOS end to end | Do the Dock, Spaces, permissions, input and capture work together? | Yes | Inherently variable |

Invest first in layer 2. Use layer 3 to observe what happened independently of siphon. Keep layer 4 for real system behavior. A simulation can prove the decision made from a window list. Only a live test can establish that macOS supplied that list, accepted the action and displayed the intended window.

### Example scenario

Use explicit observations and virtual time. The following times illustrate a configured scenario. Derive actual boundaries from production policy.

| Virtual time | Input | Expected decision |
|---:|---|---|
| 0 ms | Pointer enters an icon | Start the hover timer |
| 249 ms | Pointer remains | Wait |
| 250 ms | Hover threshold reached | Begin discovery |
| 330 ms | AX times out | Schedule recovery |
| 530 ms | One window discovered in an incomplete scan | Preserve pending state |
| 730 ms | Two windows discovered in a complete scan | Complete the preview |
| 800 ms | Pointer leaves | Begin dismissal |
| 1,150 ms | Dismissal expires | Close the preview |

Replay without waiting 1,150 ms. Change one event at a time. Leave at 729 ms, quit the app at 529 ms, deliver a previous app's capture callback at 731 ms, or replace a disappearing window with a same-titled sibling. Each input sequence must yield the same decisions on every replay.

## Sequence and estimates

Effort estimates exclude unpredictable CI investigations. They are planning ranges. Each phase depends on verification of the previous one.

| Phase | Work | Priority | Engineering days |
|---|---|---|---:|
| 0 | Baseline and failure inventory | Critical | 0.5–1 |
| 1 | Deterministic infrastructure | Critical | 2–3 |
| 2 | Window discovery and Accessibility | Critical | 2–4 |
| 3 | Hover, Dock and preview lifecycle | Critical | 2–4 |
| 4 | Spaces, focus and actions | Critical | 3–5 |
| 5 | Capture and asynchronous events | High | 3–5 |
| 6 | Native Swift fixtures | High | 3–5 |
| 7 | Graphical suite migration | High | 3–5 |
| 8 | CI, replay and measurement | High | 2–3 |

## Phase 0 — Establish the baseline

- [ ] Start from the latest main, record the exact SHA and verify the merged diagnostics changes.
- [ ] Audit recent graphical workflows, including every failed attempt and successful retry. Record the first failed step, last proven state, OS, Dock edge, auto-hide, magnification, timing, permissions and relevant IDs.
- [ ] Classify each failure from evidence. Identify the next observation needed wherever several explanations fit.
- [ ] Measure suite and job durations, fixture startup time, and time spent waiting for OS transitions.
- [ ] Inventory fixed sleeps, polling deadlines and the condition each wait protects.
- [ ] Map every existing graphical assertion and coverage marker to the behavior it protects. Identify which cases require a desktop and which decisions can also run in simulation.
- [ ] Record first-attempt success per workflow and job, failures per scenario, retries, missing markers, median and slowest job durations, and unexplained failures.

| Classification | Example |
|---|---|
| Application defect | Wrong window raised |
| Application performance | AX processing exceeds its budget |
| Test defect | Assertion reads a released panel |
| Fixture defect | Fixture exits before the observer finishes |
| Runner environment | Desktop session becomes unavailable |
| Permission state | Screen Recording preflight fails |
| Infrastructure | Blood compiler installation fails |
| Undetermined | Evidence cannot distinguish the causes |

Keep unexplained failures open. A green retry does not establish a cause. Start with [three macOS 15 attempts](https://github.com/healingpro/siphon/actions/runs/52854135361) where two lacked frame coverage and one ended in `MovedOn`, and [the macOS 26 frozen-hover failure](https://github.com/healingpro/siphon/actions/runs/52848367914/job/163599502015) where both stop conditions passed but the slowest operation took 470 ms against a 400 ms limit. Treat these as historical examples and recheck current behavior.

**Done when** the baseline can be reproduced from the recorded commit, configuration, commands and run links, and every graphical assertion has a documented purpose and coverage location.

## Phase 1 — Build deterministic infrastructure

### Virtual clock

- [ ] Pass explicit time into decisions where practical. Use a Blood service and test layer when a dependency must read a clock repeatedly. Prefer the smallest production change.
- [ ] Advance time without sleeping for hover, dismissal, AX budgets, recovery, focus retries, capture expiration and gesture thresholds.
- [ ] Test just before, exactly at and just after each deadline. Start at zero, advance 249 ms with the preview closed, then 1 ms to eligibility. Advance ten seconds instantly to exercise expiration.
- [ ] Maintain separate real-time performance checks. Simulating an 80 ms operation cannot prove that an actual call stayed under 400 ms.

### Scripted operating system responses

- [ ] Script application state success, window list [41, 42], successful read of 41, timeout reading 42, then successful retry of 42.
- [ ] Verify requested operations, order, counts, targets and simulated costs. Fail on unexpected calls, unused required responses, repeated unnecessary queries or budget violations.

### Event recording and scenario execution

- [ ] Supply initial state, virtual time, scripted responses, input events, expected decisions and final state.
- [ ] Execute the same decisions used by the application. Extract small functions where needed and avoid duplicating the production algorithm.
- [ ] Record significant transitions in tests without adding extensive permanent application logging. Print the first divergence and preceding observations on failure.

Example trace for a different script in which the retry succeeds immediately.

```text
000 ms   Hover began              PID 100
250 ms   Window scan started      PID 100
330 ms   Window read interrupted  ID 42
530 ms   Scan resumed             ID 42
540 ms   Preview published        Generation 3
```

Proposed layout. Introduce each helper only when a real scenario needs it.

```text
tests/simulation/
    clock.blood
    events.blood
    responses.blood
    observations.blood
    simulation_tests.blood
```

**Done when** time advances without sleeping, scripts reject unexpected operations, ordered decisions and final state are checked, repeated desktop-free runs agree, and production behavior is unchanged.

## Phase 2 — Window discovery and Accessibility

Build on [window discovery](src/windows.blood), [FaultAx](tests/windows_tests.blood) and the existing retry tests. Separate the native operation, interpretation of its result and decision about the next operation. Keep the adapter thin.

**Core invariant.** A complete empty scan proves there are no matching windows. An incomplete empty scan leaves the answer unknown. Preserve the same scan until completion or a bounded failure before asserting absence, counts or ordering. Apply this to previews, actions, capture and focus.

### Enumeration

- [ ] Zero, one and many windows.
- [ ] Same-titled windows with distinct identities and different enumeration orders.
- [ ] A window disappears, appears or changes title during a scan.
- [ ] A window minimizes or changes Spaces during discovery.
- [ ] The application quits during discovery.

### Interrupted reads

- [ ] Time out before the window list, on the first window, midway and on the final window.
- [ ] Interrupt each read of ID, title, bounds, minimized state and tab information separately.
- [ ] Recover after one retry, after several retries and never.
- [ ] Verify partial work remains associated with the correct application and scan.

### Budgets

- [ ] Exhaust the budget just before a call, exactly at the deadline and during enumeration.
- [ ] Verify repeated failed reads avoid redundant enumeration.
- [ ] Resume the correct scan and ensure a frozen application cannot monopolize processing.

**Done when** every relevant interruption position has a deterministic regression case and real AppKit tests still verify discovery against genuine windows.

## Phase 3 — Hover, Dock and preview lifecycle

Exercise [hover decisions](src/hover.blood), [timing](src/timing.blood), [geometry](src/geometry.blood) and [Dock visibility](src/reveal.blood) separately from live pointer delivery.

```text
Idle → Waiting for hover → Discovering windows → Showing preview
                            ↕                    ├─ New app → Switching
                         Waiting to retry        ├─ Enter preview → Keep open
                                                 └─ Leave → Waiting to dismiss → Idle
```

### Hover transitions

- [ ] Enter and leave immediately, 1 ms before opening and exactly at eligibility.
- [ ] Switch icons during the initial delay and after the first preview opens.
- [ ] Return during dismissal, rest on the same icon and enter the panel without closing it.
- [ ] Exercise zero hover delay and zero dismissal delay independently and together.
- [ ] Hover an excluded app, including a direct move from an open neighboring preview.
- [ ] Switch to an app with no windows and to a frozen app.
- [ ] Quit the target while opening, finish a pending query after departure and leave then return during recovery.

### Geometry and visibility

- [ ] Cover bottom, left and right Docks with auto-hide and magnification independently enabled and disabled.
- [ ] Model enlarged icons extending beyond Dock bounds, partially hidden icons and travel across the gap to the preview.
- [ ] Include negative display origins, different screen arrangements, small displays and scale factors.
- [ ] Keep real Dock checks for reported AX geometry, hit identity, hide and reveal animations.

### Preview identity

- [ ] Open A, start capture A, close A, open B, then finish capture A. Verify B's identity and content remain unchanged.
- [ ] Repeat with delayed scans, timers, permission callbacks, media artwork, folder thumbnails and window actions.
- [ ] After every event pump or asynchronous boundary, reacquire the live panel and verify its number, application, generation and intended window before using it.

**Done when** hover and delayed-response scenarios run without moving a real pointer and all required live Dock integration checks still pass.

## Phase 4 — Spaces, focus and window actions

Separate decisions in [Spaces](src/spaces.blood) and [actions](src/actions.blood) from native execution. Build on the [focus transfer guards](https://github.com/healingpro/siphon/blob/b28c212f1ceaf5dc712ced18631a576e9ec3dba0/tests/focus_transfer_tests.blood) already merged.

### Focus example

Start with foreground PID 1032, target PID 5226, current window 48 and target window 49 on desktop 2. Script activation accepted, foreground 5226, stale focused window 48, accepted key transfer and finally focused window 49. Check targets and operation order, including resign and gain-key requests in the same update when required.

Replay with PID 352 becoming foreground during the guarded transition. Verify cancellation under the existing `MovedOn` rules. Preserve deliberate switch-away behavior and the special handling for an active drag. A live test must still confirm which window actually gained focus.

### Spaces and activation

- [ ] Already focused target, target on another Space, background app and active app with another key window.
- [ ] Activation succeeds with stale focus information or focus changes between operations.
- [ ] The user intentionally switches away.
- [ ] Target app quits, target window closes or the window becomes temporarily undiscoverable.
- [ ] AX times out before raising or after activation.
- [ ] Focus becomes available exactly at the deadline. Check the specified precedence of expiration and arrival.
- [ ] Request is explicitly refused or superseded by a newer request.
- [ ] Exercise each terminal result, including `Arrived`, `Replaced`, `Quit`, `MovedOn`, `Closed`, `Expired` and `Refused`.

### Window actions

- [ ] Close the correct same-titled window and preserve every sibling and the expected foreground app.
- [ ] Minimize only the intended window and restore a minimized window.
- [ ] Reject replacement windows, stale menu senders and stale preview tiles. Revalidate sender, app and window ID at dispatch.
- [ ] Exercise fixed-size windows and edited documents requiring confirmation, including cancellation of a real save prompt.
- [ ] Respect foreground changes and bound total work across multiple frozen targets.
- [ ] Simulate a timed-out write that arrived and one that never arrived. Inspect subsequent state before considering another request. Never blindly repeat a destructive operation. Treat a timed-out read as unknown.

**Done when** each terminal focus result and important interrupted action has a deterministic regression test, and live cross-Space actions still reach the intended windows.

## Phase 5 — Capture and asynchronous events

Use the existing [capture lifecycle](src/capture.blood) and [capture tests](tests/capture_tests.blood). Script discovery success or failure, stream start, first and updated frames, unavailable frames, resize completion, permission revocation, stream stop, unexpected termination and callbacks after shutdown. Deliver events in deliberately varied orders.

| Scenario | Required result |
|---|---|
| First frame arrives late | Update only the matching preview |
| Preview closes before the first frame | Discard the stale result |
| Stream stops twice | Release owned resources once |
| Recording permission disappears | Enter fallback safely |
| Source window resizes | Update configuration for the correct source |
| Applications switch rapidly | Preserve stream ownership |
| Retired stream emits another frame | Reject the outdated frame |
| Preview reopens | Reuse valid cached content where policy allows |
| Discovery fails | Never show unrelated pixels |
| Shutdown overlaps startup | Finish cleanup safely |

- [ ] Cover each row and verify both visible state and native operations requested.
- [ ] Add test-only counts for streams created, started, stopped and retired, pending operations, outstanding callbacks, cache entries and resources owned at shutdown.
- [ ] Check accounting after expiration, reuse, failure and shutdown. Verify no double release or abandoned work.
- [ ] Keep real ScreenCaptureKit tests for actual resource behavior, changing pixels, frame delivery and stream shutdown. Distinguish a missing window, missing pixels and an icon fallback.

**Done when** callback permutations consistently reject stale results, preserve ownership and complete cleanup, and the native suite verifies actual frame changes.

## Phase 6 — Expand native Swift fixtures

[Desktop.swift](tests/harness/Desktop.swift) currently creates two simple windows and writes a readiness file. The [graphical workflow](.github/workflows/graphical.yml) starts TextEdit, Calculator and Finder and waits a minimum startup interval. Replace uncontrolled dependencies where a particular system application is unnecessary.

```text
Python runner
    ├── Fixture A — two real windows
    ├── Fixture B — four same-titled windows
    └── Fixture C — controlled suspension and recovery
              ↕
   macOS Dock, AppKit, AX, Spaces and capture
              ↕
            siphon
```

Give fixtures real event loops, activation behavior, windows and Dock icons. Have them report independent facts. Let the observer decide whether siphon behaved correctly.

### Fixture capabilities

- [ ] **Window factory.** Configure title, size, position, background, minimum and maximum size, resizability, minimized state, visibility, tab groups, edited documents and attached sheets. Associate each logical fixture window with its actual macOS window number.
- [ ] **Focus observer.** Report app activation and resignation, windows becoming or resigning key or main status, close, minimize and restore. Distinguish an activation request from the app becoming active and the intended window becoming key.
- [ ] **Input observer.** Record mouse-down, mouse-up, keyboard, scroll and applicable gesture events received by the fixture. Observe Dock clicks at the Dock and preview clicks at siphon's handlers. Use fixture state as independent evidence of the result. Prove delivery before asserting no effect.
- [ ] **Capture patterns.** Give windows distinct patterns and change them on command. For example, cycle A through red, green and yellow and B through blue, purple and orange. Use tolerant comparisons for scaling, compositing and color management. Verify source identity, real pixels, updates, resizing, absence of stale content and distinction from fallback icons.
- [ ] **Frozen app.** Have the supervisor suspend only an owned fixture before or during discovery, before focus transfer, during an action and after capture starts. Exercise recovery before and after expiration and loss of the process. The supervisor must resume it on failures because a suspended event loop cannot receive a resume command.
- [ ] **Same-title app.** Create four visually distinct windows with identical titles and distinct IDs. Use existing test-only Spaces machinery to place two on each desktop. Check focus, close, minimize, swipe, capture, ordering and sibling preservation. Retain the [Blood action fixture](tests/live_actions_tests.blood) until equivalent coverage is demonstrated.
- [ ] **Competing focus.** Activate another owned app after a specific observed transition to exercise `MovedOn`. Avoid arbitrary delays intended to create a race.

### Communication and identity

Use dedicated local pipes for commands and structured responses. Keep reports and recovery records in a private per-run directory. Correlate events by run, fixture instance, PID, logical window, real window ID, sequence number and operation where applicable. Keep unsolicited events distinct from command acknowledgements. Record monotonic elapsed time with an explicit origin so traces from different processes can be aligned.

Example command, acknowledgement and subsequent observation, shown without the common run metadata.

```json
{
  "request": 12,
  "command": "createWindow",
  "name": "twin-a",
  "title": "Identical",
  "color": "red"
}
```

```json
{
  "request": 12,
  "result": "created",
  "pid": 5226,
  "windowID": 49
}
```

```json
{
  "sequence": 37,
  "event": "windowBecameKey",
  "pid": 5226,
  "windowID": 49,
  "elapsedMs": 817
}
```

- [ ] Test malformed responses, mismatched requests, stale run IDs, timeouts, pipe closure and child exit. Fail with the last confirmed observation.

### Observable readiness

Wait only for the conditions the specific test needs. Give each wait a bounded deadline and report the last satisfied condition. A process launch or readiness file alone cannot prove later stages.

1. Process started.
2. AppKit finished launching.
3. Window created and identified.
4. Window ordered onscreen.
5. External observer sees the intended window.
6. AX can enumerate it in a complete scan.
7. Dock exposes the correct application icon.
8. Required capture content is observable.

### Cleanup and isolation

- [ ] Assign each process to the current run, use distinct bundle identifiers where necessary, and use disposable data only. Never act on unrelated apps or personal documents.
- [ ] Install cleanup before mutation. Monitor both fixture and observer exits. Keep the fixture answering AX requests until the observer finishes its final complete scan, even after the last window closes.
- [ ] Exit on supervisor loss where possible. Provide external recovery for a suspended child. Resume owned frozen processes before termination and verify they exit.
- [ ] Restore pointer position, release synthetic keys and buttons, and restore preferences on every exit. Preserve original types, absent keys and Dock stack contents. Verify restoration after restart.
- [ ] Preserve the existing pending snapshot after an interrupted or unverified restoration. Prevent another run from overwriting it. Exercise interruption and recovery, including `make test-restore`.
- [ ] Keep local reports private, redact personal titles and contents, and preserve the existing opt-in recording behavior.

### Proposed layout

Compile using the existing Swift toolchain. Introduce files as capabilities grow.

```text
tests/harness/
    Desktop.swift
    run.py
    test_run.py
    fixtures/
        FixtureApp.swift
        WindowFactory.swift
        WindowObserver.swift
        InputObserver.swift
        CapturePattern.swift
        Protocol.swift
    fixture.py
    test_fixture.py
```

**Done when** owned applications launch on macOS 27 without personal apps, the runner can create, modify and close identified windows, observe focus and input, change capture patterns, recover suspended fixtures during cleanup, and verify restoration after normal and interrupted execution.

## Phase 7 — Migrate graphical tests one suite at a time

Compare each replacement with the phase 0 inventory. Retire an existing fixture responsibility only when its replacement provides equivalent evidence, including failure cases.

| Order | Suite | Evidence to add |
|---:|---|---|
| 1 | Dock | Known applications and verified icon readiness |
| 2 | Window discovery | Known IDs and controlled configurations |
| 3 | Capture | Predictable pixels and visual updates |
| 4 | Spaces | Independent activation and focus reports |
| 5 | Preview actions | Independent target and sibling outcomes |
| 6 | Keyboard switching | Known foreground apps and selected windows |
| 7 | Trackpad simulation | Event delivery, gesture identity and selection |
| 8 | Permissions | Distinct allowed, denied and unavailable states |

### Dock migration example

1. Launch fixture A.
2. Launch fixture B.
3. Receive both PIDs.
4. Receive their expected window IDs.
5. Verify both apps have discoverable windows using complete scans.
6. Verify both Dock icons. Reuse `SIPHON_FIXTURES` from the local harness to restrict CI candidates.
7. Resolve the intended icon and its visible frame.
8. Move the pointer and verify its actual position and the hit item's AX URL.
9. Verify the live preview belongs to the expected PID.
10. Verify displayed window IDs.
11. Verify live capture content.
12. Move to fixture B and confirm delivery there.
13. Reacquire the panel and verify the expected application and window identities.
14. Verify dismissal and release of any auto-hide hold.
15. Verify cleanup and restoration.

### Example Spaces failure report

Illustrative event sequence. Report observed transitions only, leaving missing observations explicit.

```text
Scenario      Focus window on another Space
Target PID    5226
Target ID     49
Source PID    1032

000 ms   Preview visible
004 ms   Click dispatched
006 ms   siphon accepted target 49
037 ms   Activation requested
136 ms   Target application became active
746 ms   Previous window resigned key
817 ms   Competing application became active
818 ms   siphon cancelled focus transfer

Expected     Target window became key
Observed     Focus transferred elsewhere
```

The trace should identify whether siphon issued the operation, whether macOS delivered it, whether the fixture completed it and whether the observer asserted too early. Record the first foreground change, window and Space identity, phase, elapsed time and deadline. Sample a blocked process when investigating a hang.

### Preserve compatibility coverage

- [ ] Retain real Music and TV checks, including Automation permission behavior.
- [ ] Keep Finder folder crossings, native document tabs, actual file dragging, physical trackpads and applications with unusual AX behavior as explicit compatibility checks.
- [ ] Record which apps, displays, Spaces and permissions were exercised and which remain unverified. Simulated contacts cannot certify physical delivery or simultaneous system gestures.

**Done when** every migrated suite shows equivalent or better evidence on macOS 27, controlled scenarios can run without unrelated apps, and remaining real-world checks are documented separately.

## Phase 8 — CI, replay and regression measurement

### Regular CI

Keep [regular CI](.github/workflows/ci.yml) separate from [Graphical regression](.github/workflows/graphical.yml). Run portable checks in CI and the following native checks locally on macOS 27.

- [ ] Blood check, lint, pure unit tests and deterministic scenarios.
- [ ] Fixture protocol tests, runner guards and native fixture compilation.
- [ ] Application build and signing, existing signed-app smoke tests and denied Screen Recording checks.

A hover retry regression should fail a desktop-free test before a full graphical run is needed. Include deterministic scenarios in ordinary `blood test` so focused commands remain optional.

### Graphical regression

Keep all ten jobs available by manual dispatch for contributors. The matrix below describes optional coverage.

| System | GUI | Spaces and actions | Dock bottom | Dock left | Dock right |
|---|---|---|---|---|---|
| macOS 15 | Optional | Optional | Optional | Optional | Optional |
| macOS 26 | Optional | Optional | Optional | Optional | Optional |

Two systems × three edges × two auto-hide settings × two magnification settings × two timing modes give **48 Dock configurations**. Require default and instant frames and folder crossings in each applicable case. Keep Stage Manager's documented omissions explicit and require the omitted coverage in normal jobs. Preserve GUI, switcher, simulated touch, Spaces, frozen-app and preview-action markers in the [coverage contract](tests/coverage.json).

For each job, in order, perform the relevant steps.

1. Verify the graphical session is ready.
2. Establish permissions for each acting process.
3. Launch owned fixtures.
4. Verify scenario-specific readiness.
5. Run desktop suites serially within the session.
6. Collect structured transitions as they occur.
7. Check exit statuses, actual native execution and both emitted and confirmed live markers per configuration.
8. Clean up on every exit and verify restoration.
9. Report the first failure with the original evidence, including skips, retries and unverified cases.

Keep the workflow, coverage contract and guard tests synchronized. A reduced diagnostic run covers only its selected cases.

### Commands

Preserve existing [Make targets](Makefile). Add focused entry points incrementally as the corresponding tests land.

| Command | Status | Purpose |
|---|---|---|
| `make test-unit` | Existing | Runner guards, Blood tests, check and lint |
| `make test-sim` | Proposed | All deterministic scenarios |
| `make test-sim-windows` | Proposed | Interrupted window scans |
| `make test-sim-hover` | Proposed | Hover and preview lifecycle |
| `make test-sim-spaces` | Proposed | Focus and activation sequences |
| `make test-sim-capture` | Proposed | Callback ordering and cleanup |
| `make test-fixtures` | Proposed | Fixture protocol and lifecycle, separating desktop-free checks from live ones |
| `make test-guards` | Existing | Runner, restoration, CI evidence and convention checks |
| `make test-gui` | Existing | Graphical integration |
| `make test` | Existing | Unit and GUI verification |
| `make test-live` | Existing | Dock, Spaces and actions |
| `make test-full` | Existing | Full local regression with documented exclusions |
| `make test-matrix` | Existing | Local Dock configuration matrix |
| `make ci-graphical` | Existing | Dispatch graphical verification for a pushed commit |
| `make ci-report` | Existing | Audit CI or use `GRAPHICAL=1` for the optional matrix |
| `make ci-diagnose` | Existing | Investigate failures and prior attempts |

### Permanent regression replay

- [ ] Inspect the original evidence. Identify the smallest relevant sequence of observations.
- [ ] Encode that sequence as a deterministic regression case using production decisions.
- [ ] Confirm the case fails against the defective behavior before fixing it.
- [ ] Fix the production code, repeat the deterministic case and verify the original graphical configuration.
- [ ] When simulation cannot reproduce a failure, preserve a focused native reproducer and improve observation.

For the historical focus case, start a transfer to another Space, activate the target while AX still reports the previous window, request the key transfer, then introduce a competing foreground process. Assert the intended cancellation. Separately verify that normal key transfer does not leave an avoidable gap between resigning the old key window and requesting the new one.

### Seeded scenario generation

After explicit cases pass, vary hover duration, window count, interruption point, callback order, foreground transitions, app exits, minimized and hidden combinations, and display geometry. Record the seed, initial state and ordered inputs for exact replay. Start with bounded regular CI runs. Measure their cost before adding larger scheduled runs.

Check these properties across generated sequences.

- [ ] A stale preview cannot receive a new frame.
- [ ] A close request cannot silently redirect to a sibling.
- [ ] An incomplete scan cannot prove absence.
- [ ] An expired retry cannot reopen a dismissed preview.
- [ ] A newer focus request supersedes the previous one.
- [ ] A stale callback cannot reactivate a closed stream.
- [ ] A deliberate switch to another application is respected.
- [ ] Work stops within the recovery policy.
- [ ] Delayed work cannot open a preview for an excluded application.
- [ ] Cleanup cannot release the same owned resource twice.

### Measurement and acceptance

Set the measurement window and sample size after phase 0. These are proposed targets, not observed results. Compare equivalent configurations before and after migration. Report sample sizes, skips, cancellations, missing coverage and retries separately. Preserve first-attempt outcomes even after successful reruns.

| Metric | Proposed target |
|---|---|
| Repeated deterministic scenarios with identical inputs | 100% agreement and passing expected results |
| Unexplained deterministic failures | Zero |
| Required live coverage silently skipped | Zero |
| Unexpected fixture exits accepted as success | Zero |
| Tests leaving desktop settings modified | Zero |
| Destructive actions against unrelated apps | Zero |
| Known reproducible application races | Every case covered by a regression |
| Complete graphical workflows passing on the first attempt | Aim for at least 95% over a meaningful sample |
| Existing graphical configurations | All 48 Dock configurations and all other required checks preserved |
| Failed jobs with actionable transition evidence | Aim for 100% |

Measure fixture preparation, OS waits and test execution separately. Report first-attempt success for each job as well as whole workflows. Compare median and slowest durations with the baseline. Investigate unexplained differences before claiming improvement.

**Done when** ordinary CI runs the deterministic suite, failures can be replayed or have a native reproducer, the complete graphical matrix is audited on the intended commit, and a before-and-after report documents results, remaining gaps and follow-up work.

## Engineering constraints

- Increase a timeout only when measurements show progress toward the intended transition. A longer wait cannot issue a missing request or restore a missing callback.
- Preserve the original failure. Use retries for diagnosis and never retry automatically until green.
- Keep difficult graphical checks even when simulations pass. Simulate only observations and failures that siphon uses. Avoid recreating AppKit, AX or WindowServer.
- Extract decisions incrementally. Keep production changes small, reviewable and behavior-preserving unless a reproduced defect calls for a separate fix.
- Fixtures report facts. Independent observers assert outcomes and prove that inputs reached their intended recipients.
- Keep Swift focused on native environments. Keep deterministic application behavior in Blood. Avoid an application rewrite for test infrastructure.

## Proposed PR sequence

| PR | Scope | Phase |
|---:|---|---:|
| 1 | Baseline report and graphical coverage inventory | 0 |
| 2 | Virtual clock and scripted response helpers | 1 |
| 3 | Deterministic enumeration and AX interruption tests | 2 |
| 4 | Hover recovery and lifecycle simulations | 3 |
| 5 | Focus transfer and Spaces simulations | 4 |
| 6 | Window action identity and uncertain writes | 4 |
| 7 | Capture callback ordering and cleanup | 5 |
| 8 | Swift fixture protocol and process supervision | 6 |
| 9 | Native window factory and focus observer | 6 |
| 10 | Capture patterns and input observation | 6 |
| 11 | Controlled Dock fixtures in CI | 7 |
| 12 | Controlled Spaces and action fixtures, remaining suite migrations | 7 |
| 13 | Structured graphical diagnostics and CI reporting | 8 |
| 14 | Seeded scenario generation and permanent regression cases | 8 |
| 15 | Final verification, performance comparison and documentation | 8 |

For each implementation PR, run the affected check first. Run `blood check` and `blood test` after edits, then `blood lint` and `blood build` before finishing. Reuse passing results for unchanged code. Run the full `make test` once at the end in a graphical macOS session. It includes Blood test, check and lint. Run `make test-live` separately for pointer checks and the relevant switcher, touch, signed-app and matrix checks where applicable. Save settings first and verify restoration on every exit.

Record the tested macOS 27 commit and local results. When reporting optional compatibility coverage, link the exact tested SHA and workflow runs. Audit each expected job, configuration and live marker. Report failures, retries, skips, manual checks and remaining gaps. Verify each phase before starting dependent work.

## Where blood-swift fits

[Blood's Swift generator](https://github.com/anomalyco/blood/tree/4385f3b3d91c06e7585ab7719e65d7f2d51ffdda/tools/blood-swift) lets Swift call exported Blood logic. An isolated experiment with siphon's timing function passed three Swift tests in debug and release. The exercise demonstrated feasibility for a small compatible module. It did not establish compatibility with the whole application.

| Capability | Requires blood-swift? |
|---|---|
| Virtual clock and scripted AX failures | No |
| Window discovery, hover, focus and capture simulations | No |
| Native Swift fixtures and controlled communication | No |
| Independent native observation and regression replay | No |
| Swift tests directly invoking Blood logic | Requires a bridge such as blood-swift |
| Future Swift frontend calling a Blood core | Potentially useful if that architecture is chosen |

Revisit the generator when a real Swift consumer needs direct access to Blood. Start with an isolated timing or geometry module and measure toolchain compatibility, maintenance and build cost before integrating it.

## Priorities

1. Make AX and window scans reproducible.
2. Reproduce hover and Spaces transitions without a desktop.
3. Get independent native evidence from controlled Swift fixtures.
4. Verify capture ownership and predictable visual updates.
5. Preserve CI evidence and turn reproducible failures into permanent tests.

The phase sequence puts capture simulation before fixture construction so the decision tests can run independently. Native pixel verification follows fixture development.
