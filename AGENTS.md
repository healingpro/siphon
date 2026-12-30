This is a Blood package (`package.blood` + `.blood` files).
Run `blood guide` for syntax/laws, `blood guide std` for typed stdlib signatures, and `blood guide list` for all topics.
Run `blood check` and `blood test` after edits (both auto-sync disk).
Run `blood lint` and `blood build` before finishing.

## siphon

siphon is a macOS menu bar app that shows previews of an app's windows when you hover over its Dock icon.

## Working rules

- Planned features are in `ROADMAP.md`. Build only the features listed there.
- Work on one phase at a time. Before starting, check each dependency's “Done when” evidence, including any outstanding graphical jobs. For “Investigate first” items, report feasibility before implementing.
- Verify with `make test`, which needs a graphical macOS session. Use `make run` to try the app.
- siphon is a public project, not built for one person's Mac. Change Dock preferences and other settings as needed to test all edge cases.
- Check a roadmap box only when the feature works and has been verified. Mark a phase done only when its "Done when" checks pass.

## Graphical changes and CI failures

- Read the [graphical testing guide](tests/README.md) before changing the Dock, previews, capture, input or their tests. Run desktop suites serially. Save settings before changing them and verify restoration on every exit.
- Before pushing another fix, identify the first failed step, its configuration and the last state the test proved. If app, test and host failures could explain the same symptom, trace the transition that distinguishes them. A longer delay or a green retry doesn't explain a failure.
- Prove the input reached its target before asserting that nothing happened. Require a complete window scan for absence or counts. After processing events, look up the live panel and recheck its identity before using it.
- Run the affected check first and the full suite once at the end. `make test` includes `blood test`, `blood check` and `blood lint`. Run `make test-live` separately for pointer checks. Reuse passing results for unchanged code and investigate failures on the affected macOS version and settings.
- The required `verify` check covers regular CI only. When graphical verification is needed, check **Graphical regression** separately on the intended commit. Check every expected job and live coverage marker. Report skips, retries and unverified cases before merging or marking a phase complete.

## Out of scope

Standalone window management, such as snapping, centering, moving windows between Spaces or a menu bar window manager. Keep window arrangement commands out of context menus and automation.
