# Contributing to siphon

Please read the [Code of Conduct](CODE_OF_CONDUCT.md) before participating.

Bug reports, documentation fixes, tests, and code changes are welcome. You can help without building the app by sharing a reproducible [issue](https://github.com/healingpro/siphon/issues/new/choose).

## Choose a change

Search [open issues](https://github.com/healingpro/siphon/issues) and [pull requests](https://github.com/healingpro/siphon/pulls) to avoid duplicating work. For new features, follow the [roadmap](ROADMAP.md). Work on one phase at a time, after its dependencies. For items marked “Investigate first,” share your findings before implementing anything.

If an idea isn't on the roadmap, open an issue to discuss it first. Standalone window management such as snapping or moving windows between Spaces is out of scope.

## Build and test

macOS 27 is the primary development and testing target. macOS 15 and 26 remain available on a best-effort basis. Contributors can test those versions and submit fixes. Their results do not block merges or releases.

To help with compatibility, run the relevant checks on your Mac or start **macOS compatibility** or **Graphical regression** from Actions in your fork. Include the commit, macOS version, Dock settings, steps to reproduce and any failed checks in your report.

Fork the repository, clone your fork, and create a branch from `main`. Follow the [build instructions](README.md#build-and-run) for Apple Silicon, macOS 15 or later, Xcode Command Line Tools, Blood, and app permissions.

- Keep the app in [src/](src/) and the test suites in [tests/](tests/). Both use Blood. [timing.blood](src/timing.blood) contains the timing rules and [hover.blood](src/hover.blood) tracks the pointer.
- See [access.blood](src/access.blood) for Dock detection, [reveal.blood](src/reveal.blood) for auto-hide, [windows.blood](src/windows.blood) for window order and status, [spaces.blood](src/spaces.blood) for other Spaces, [exclude.blood](src/exclude.blood) for excluded apps, [capture.blood](src/capture.blood) for live streams, [peek.blood](src/peek.blood) for full-size hover previews, [actions.blood](src/actions.blood) for window actions and gestures, and [panel.blood](src/panel.blood) for previews. [mac.blood](src/mac.blood) declares the system bindings.
- Run `make test` in a graphical macOS session. It runs Blood tests, checks, and lint, then runs the graphical panel and settings tests. Use `make test-live` for the opt-in pointer checks and `make test-app` after changing the app bundle or its signature.
- Use the [graphical testing guide](tests/README.md) to choose a focused check, debug a failure and verify live coverage. The required `verify` check covers portable CI. Report native testing separately.
- Every rebuild makes macOS forget siphon's permissions, because an ad-hoc signature changes each time. To keep them, open Keychain Access → Certificate Assistant → Create a Certificate, name it `siphon local signing`, and choose **Self-Signed Root** and **Code Signing**. `make app` then uses it. Grant the permissions once more after the first signed build.
- Run `blood build` to check the build. For changes to app behavior, use `make run` and repeat the [manual checks](README.md#verify).

Only check off roadmap items you've verified. Mark a phase complete when its “Done when” checks pass.

## Open a pull request

Target `main` and keep the change focused. Use a plain-language title such as `fix(dock): dismiss previews when the pointer leaves the Dock`. Show what changed, include before-and-after evidence, and explain who could be affected and what a revert would undo. List the checks you ran and any you couldn't run.

Crop or redact private window titles and contents in screenshots and logs. Use [private reporting](SECURITY.md) for security concerns.
