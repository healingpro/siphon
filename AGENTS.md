This is a Blood package (`package.blood` + `.blood` files).
Run `blood guide` for syntax/laws, `blood guide std` for typed stdlib signatures, and `blood guide list` for all topics.
Run `blood check` and `blood test` after edits (both auto-sync disk).
Run `blood lint` and `blood build` before finishing.

## siphon

siphon is a macOS menu bar app that shows previews of an app's windows when you hover over its Dock icon.

## Working rules

- Planned features are in `ROADMAP.md`. Build only the features listed there.
- Work on one phase at a time, after the phases it depends on.
- Verify with `make test`, which needs a graphical macOS session. Use `make run` to try the app.
- siphon is a public project, not built for one person's Mac. Change Dock preferences and other settings as needed to test all edge cases.
- Check a roadmap box only when the feature works and has been verified. Mark a phase done only when its "Done when" checks pass.

## Out of scope

Standalone window management, such as snapping, centering, moving windows between Spaces or a menu bar window manager. Keep window arrangement commands out of context menus and automation.
