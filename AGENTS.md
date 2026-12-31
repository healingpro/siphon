This is a Blood package (`package.blood` + `.blood` files).
Run `blood guide` for syntax/laws, `blood guide std` for typed stdlib signatures, and `blood guide list` for all topics.
Run `blood check` and `blood test` after edits (both auto-sync disk).
Run `blood lint` and `blood build` before finishing.

## siphon

siphon is a macOS menu bar app that shows previews of an app's windows when you hover over its Dock icon.

## Working rules

- Planned features are in `ROADMAP.md`. Build only the features listed there.
- macOS 27 is the primary development and testing target. macOS 15 and 26 remain available on a best-effort basis. Contributors can test those versions and submit fixes. Their results do not block merges or releases.
- Work on one phase at a time. Before starting, check each dependency's “Done when” evidence, including any outstanding macOS 27 checks. For “Investigate first” items, report feasibility before implementing.
- Verify with `make test`, which needs a graphical macOS session. Use `make run` to try the app.
- siphon is a public project, not built for one person's Mac. Change Dock preferences and other settings as needed to test all edge cases.
- Check a roadmap box only when the feature works and has been verified. Mark a phase done only when its "Done when" checks pass.

## Before spending a desktop or CI run

- Run `make test-guards` first. Turn a reproduced failure into a fast regression before changing behavior. Use a fake clock, counted calls or injected events when possible. Keep the live assertion for the visible result.
- Trace a failure label back to the call that produced it. A second permission preflight can disagree with delivered frames. A focus change can happen between key events. Save the first failure, the input and the last verified target. Do not rerun unchanged code until it passes.
- Prefer independent branches from `main`. Use a stack only for real dependencies. Before landing, fetch origin and run `make ci-preflight PR=<number>` on the pushed head. Use the reported branch rules and stack status. Compare the merged tree with the predicted tree.
- Use `make ci-diagnose GRAPHICAL=1` when auditing the optional graphical workflow. Regular PR checks cannot tell you which graphical job failed. Check the existing run for this SHA before dispatching. Keep earlier failures and retries in the evidence.

## Graphical changes and CI failures

- Read the [graphical testing guide](tests/README.md) before changing the Dock, previews, capture, input or their tests. Run desktop suites serially. Save settings before changing them and verify restoration on every exit.
- Before pushing another fix, identify the first failed step, its configuration and the last state the test proved. If app, test and host failures could explain the same symptom, trace the transition that distinguishes them. A longer delay or a green retry doesn't explain a failure.
- Prove the input reached its target before asserting that nothing happened. Require a complete window scan for absence or counts. After processing events, look up the live panel and recheck its identity before using it.
- Run the affected check first and the full suite once at the end. `make test` includes `blood test`, `blood check` and `blood lint`. Run `make test-live` separately for pointer checks. Reuse passing results for unchanged code and investigate primary failures on macOS 27 with the affected settings. Leave older-version testing to contributors.
- The required `verify` check covers portable CI. Verify native behavior locally on macOS 27. Run older macOS workflows only when requested. When reporting a compatibility run, check each expected job and live coverage marker on its exact commit. Report skips, retries and unverified cases.

## Out of scope

Standalone window management, such as snapping, centering, moving windows between Spaces or a menu bar window manager. Keep window arrangement commands out of context menus and automation.
