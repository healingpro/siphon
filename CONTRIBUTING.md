# Contributing to Siphon

Please read the [Code of Conduct](CODE_OF_CONDUCT.md) before participating.

Bug reports, documentation fixes, tests, and code changes are welcome. You can help without building the app by sharing a reproducible [issue](https://github.com/healingpro/siphon/issues/new/choose).

## Choose a change

Search [open issues](https://github.com/healingpro/siphon/issues) and [pull requests](https://github.com/healingpro/siphon/pulls) to avoid duplicating work. For new features, follow the [roadmap](ROADMAP.md). Work on one phase at a time, after its dependencies. For items marked “Investigate first,” share your findings before implementing anything.

If an idea isn't on the roadmap, open an issue to discuss it first. Standalone window management such as snapping or moving windows between Spaces is out of scope.

## Build and test

Fork the repository, clone your fork, and create a branch from `main`. Follow the [build instructions](README.md#build-and-run) for Apple Silicon, macOS 15 or later, Xcode Command Line Tools, Blood, and app permissions.

- For hover timing and dismissal, start in [main.blood](main.blood).
- For Dock detection, window capture, and panel behavior, start in [native](native/).
- Run `make test` in a graphical macOS session. It runs Blood tests, checks, and lint, then builds and runs the native panel tests.
- Run `blood build` to check the build. For changes to app behavior, use `make run` and repeat the [manual checks](README.md#verify).

Only check off roadmap items you've verified. Mark a phase complete when its “Done when” checks pass.

## Open a pull request

Target `main` and keep the change focused. Use a plain-language title such as `fix(dock): dismiss previews when the pointer leaves the Dock`. Show what changed, include before-and-after evidence, and explain who could be affected and what a revert would undo. List the checks you ran and any you couldn't run.

Crop or redact private window titles and contents in screenshots and logs. Use [private reporting](SECURITY.md) for security concerns.
