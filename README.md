<img src="assets/icon.svg" width="64" height="64" alt="">

# siphon

Hover over a running app in the macOS Dock for a quarter second to see its windows. Move into the panel and click a thumbnail to bring that window forward. Scroll to see additional rows. Moving away dismisses the panel after 350 ms.

## Build and run

On Apple Silicon with macOS 15 or later, install Xcode Command Line Tools and [Blood](https://github.com/anomalyco/blood) (tested with 0.0.26).

```sh
make app
open build/siphon.app
```

siphon requests Accessibility first, then Screen Recording. An exclamation mark beside the overlapping rectangles in the menu bar indicates missing permission. Hover over the icon to see which one, or click it to open the permission controls. In System Settings → Privacy & Security, enable Accessibility for Dock detection and window control. Enable Screen & System Audio Recording for window images. Hover detection starts automatically after Accessibility approval. If macOS asks you to quit and reopen after granting screen access, use that option. The local build is ad hoc signed, so macOS may require permission again after a rebuild.

## Settings

Click the menu bar icon and choose **Settings…**. Search by category (General or Permissions) or by setting name. **Launch at login** starts siphon in the background when you sign in. If macOS asks for approval, allow siphon in System Settings → General → Login Items & Extensions.

With **Hide menu bar icon** on, open `siphon.app` again to bring up Settings, even if siphon is already running. From there you can restore the icon, manage permissions, or quit.

## How it works

Blood controls hover timing and dismissal. The Objective-C bridge uses Accessibility to identify Dock items and enumerate windows, AppKit for a nonactivating panel, and ScreenCaptureKit for one snapshot per window each time the panel opens. Images stay in memory. Windows that macOS cannot capture, including some minimized or protected windows, retain an app icon and title.

The bridge optionally resolves the private macOS function `_AXUIElementGetWindow` to pair snapshots with Accessibility windows. If unavailable, it uses frame and title matching and skips ambiguous images. Clicking always uses the original Accessibility window.

## Verify

Run `make test` in a graphical macOS session to check Blood logic, panel placement, click routing, settings search, and icon visibility across launches. Run `make run` to rebuild and open the app. To test manually, open two windows in one app, hover over its Dock icon, and select the background window. Repeat with a minimized window.

To verify settings, enable both switches, close Settings, then reopen `build/siphon.app`. Quit from Settings and open the app again. Check that both switches are still on and the icon is hidden. Restore the original settings afterward.

## Contributing

Please follow our [Code of Conduct](CODE_OF_CONDUCT.md) in issues, reviews, and pull requests.

Contributions are welcome. [Report a bug or suggest a change](https://github.com/healingpro/siphon/issues/new/choose), improve the docs, or pick a task from the [roadmap](ROADMAP.md). The [contributing guide](CONTRIBUTING.md) covers setup, testing, and pull requests.

Please [report security vulnerabilities privately](SECURITY.md).

## License

[MIT](LICENSE)
