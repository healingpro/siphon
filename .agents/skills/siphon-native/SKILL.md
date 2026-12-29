---
name: siphon-native
description: "Use when implementing, diagnosing, or demonstrating Siphon’s native macOS features in Blood, especially AppKit materials, Dock previews, and ScreenCaptureKit frame delivery."
---

# Siphon Native

## Reach native APIs from Blood

Before adding a helper in another language, inspect the SDK declaration, the bindings in `src/mac.blood` and `objc/`, and the grants in `package.blood`. Look for a way to express the call through the existing Blood bridge. If a shim is necessary, explain which part of the native signature or calling convention requires it.

Separate build compatibility from runtime availability. For an optional AppKit class, see `glass_class` in `src/appearance.blood`. A nullable lookup by name avoids a direct class import on older SDKs. Check availability on the running OS before using the class or a newer selector. Account for saved preferences that request an unavailable feature.

## Judge the visible result

For a material change, hold the panel content, size, position and backdrop constant. Compare both styles over the same moving detail crossing an exposed edge. A flat backdrop can make distinct materials look identical. Check whether the difference survives at the viewer’s scale and whether captions stay legible over bright and dark areas. Inspect Reduce Transparency and Increase Contrast before attributing the result to the renderer.

Identify what produced each screenshot or video. A staged panel with local artwork can isolate a visual difference. To demonstrate the shipping interaction, launch the built app with `make run`, change the setting through the UI and hover over a real Dock icon. If only the staged comparison was possible, label it and say which interaction remains unverified.

## Trace capture stalls

For a stale thumbnail, distinguish the window’s repaint, the arrival of a new stream sample and its display on the intended tile. A retained image can still pin a capture buffer even after the sample is released. Trace the backing pixels through visible tiles, caches and full-size previews before choosing where to copy or release them.

For a delayed switch or dismissal, compare when the pointer moved, when the app observed it and when the main loop ran again. Measure the combined cost of callbacks across active streams during that gap. When detaching pixels off the main thread, preserve per-stream ordering and recheck stream identity before applying late results on the UI thread.
