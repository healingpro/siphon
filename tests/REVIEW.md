# Reviewing graphical changes

- What visible behavior would break if the handler never ran? Check the actual frame, pixels, focus or window state and prove the input reached its target.
- Could a result belong to an earlier app, window, panel or gesture? Check identity again after every event pump and asynchronous boundary.
- What still works when a permission, capture, AX read or background job fails?
- Could another window, process, personal file or preference be affected? Check ownership and cleanup on every exit.
- Which observed transition distinguishes an app defect from an invalid fixture or a host problem?

Separate **confirmed defects** with reproduction evidence, **plausible risks** with a discriminating check, and **optional improvements**. The implementation author should independently verify findings.

Use `make test-guards` for mechanical checks. Before opening a PR use `make check-pr TITLE='test: describe the change' BODY_FILE=/path/to/body.md`. When claiming graphical CI passed, include the run URL and tested SHA in Evidence. See [the graphical guide](README.md) for coverage and diagnostics.
