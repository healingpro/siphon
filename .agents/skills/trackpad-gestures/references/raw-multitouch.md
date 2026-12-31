# Raw multitouch from Blood

Use this layer only for something the digitizer events lack: pressure, contact size or palm detection. The trackpad's size doesn't need it; see [digitizer.md](digitizer.md#finding-the-trackpads-size). It is a private framework and Apple can change the record layout in any release. Tell the user about that cost before building on it.

[raw_touch.blood](../assets/raw_touch.blood) has the record, the bindings and a callback.

**Checked** on macOS 27.4 with Blood 0.0.26 and a built-in trackpad: it compiles, the record is 96 bytes, every function resolves through siphon's `symbol(...)` without opening the framework first, and register, start, unregister and stop succeed. The trackpad reported 12480 × 7680, in hundredths of a millimetre.

**Not checked:** reading a real contact in Blood. No finger touched the trackpad during that run. The layout comes from Subsurface. Print a few contacts and compare them with where your fingers are before trusting it.

To use it, copy the file into `src/`, and add `"siphon_raw_touch"` to `ffi.symbols` in `package.blood`.

## Order of operations

1. `MTDeviceCreateList` returns an array you must release. Its devices belong to the array, so keep the array (or retain each device) while you use them.
2. Register the callback, **then** start the device, or the first frames are lost.
3. To finish: unregister, stop, then release. Pass the **same callback** to unregister. Subsurface found that passing null leaves the callback running against freed memory.
4. A frame may still be in flight after stopping. Subsurface keeps the device alive for another second. In Blood, use `std.hot.try_with_box_mut`, so that a late callback finds nothing instead of trapping.

## In the callback

- It runs on a framework thread. Never touch AppKit or `App` from it. State it writes must be in a box made with `box_new_shared`; an ordinary box belongs to one thread.
- The records are valid only during the call. Copy them.
- To reach the main thread, follow `deliver` in `src/capture.blood`.
- An empty frame means every finger is up. Never drop it to save work, or the finger count sticks. Repeated empty frames can be skipped.
- Reject a frame if a state is outside 0 to 7, the time isn't finite, or a position is outside about -1 to 2. That means the layout changed, so turn the feature off instead of guessing.

## The record

| Values | Meaning |
|---|---|
| `state` | 0 not tracking, 1 starting, 2 hovering, 3 making, 4 touching, 5 breaking, 6 lingering, 7 out of range. Count 3 and 4 as down |
| `finger` | 1 thumb to 5 little finger. Anything else is probably a palm |
| `hand` | -1 left, 1 right. Anything else is probably a palm |
| `x`, `y` | 0 to 1 from the bottom-left corner, y up |
| `pressure`, `density`, `major`, `minor` | Relative values. Measure before choosing thresholds |

## Devices

- A Magic Mouse also appears here, as family 112 or 113. A built-in trackpad on MacBook Pros with a Touch Bar can also report 113, so check `MTDeviceIsBuiltIn`.
- Skip the Touch Bar (family 176). Touchscreens can be listed but send no frames.
- Bind a gesture to the first device that reports a finger until that device reports none. Otherwise two trackpads mix.
- Trackpads connect and disconnect, and sleep or switching users stops frames. Subsurface rebuilds every device 2 seconds after waking and when the session becomes active, because stopping and starting again isn't enough. It retries a failed start after 0.5, 1, 2, 4 and 8 seconds.
