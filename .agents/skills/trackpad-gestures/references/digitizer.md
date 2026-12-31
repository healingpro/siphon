# Digitizer events in siphon

`src/switch_swipe.blood` reads the HID event inside each gesture event. The fields are undocumented. This is what the code relies on.

## Path of a frame

1. A listen-only session tap (`GESTURE_MASK`, event type 29) calls `switch_key` in `src/switcher.blood`. It is separate from the keyboard tap so that macOS never waits for siphon on a contact frame.
2. `switch_gesture` copies the HID event, checks it, and turns its children into `Touch` values.
3. `swipe_frame` sorts out renumbered, resting, lifted and canceled fingers.
4. `swipe_sample` measures movement and queues `Swipe`, `Lower`, `Accept` or `Cancel`.
5. `drive_switcher` runs the queue outside the callback.

Tests can enter at step 3 or 4 without a desktop. Use step 3 when masks matter.

## Fields

Functions are found at run time with `symbol(...)`. If one is missing, the feature does nothing. Release the copied HID event.

| Field | Meaning |
|---|---|
| `IOHIDEventGetType` = 11 | Digitizer event, for the hand and for each finger |
| `0xb0000`, `0xb0001` | x and y, 0 to 1 on each axis |
| `0xb0004` | Transducer type. 2 is a finger |
| `0xb0005` | Slot (index) |
| `0xb0006` | Identity |
| `0xb0007` | Event mask, below |
| `0xb0009` | Touching |
| `0xb0019` | Nonzero for a touchscreen. Skip these |

| Mask bit | Meaning |
|---|---|
| `0x1` | In-range changed |
| `0x2` | Touching changed: a landing if touching, otherwise a lift |
| `0x4` | Position changed |
| `0x20` | Identity changed |
| `0x40` | Attribute changed |
| `0x80` | Canceled |
| `0x200` | Resting |

Bits combine. `0x43` with identity 0 is a lift that cleared its identity in the same frame.

## Finger bookkeeping

- `here`: every finger on the trackpad in the last frame, touching or resting.
- `origin`: where each finger of the current swipe began. Empty means no swipe is being measured.
- `spent`: fingers that must lift before they can swipe again. Every reset, cancel and Option-Tab fills this through `spend_fingers`. A new way to end a gesture must do the same, or the fingers still on the trackpad start another one.
- `open`: the picker has been asked to open. Before that, a failed swipe ends silently. After it, a `Cancel` or `Accept` must be queued.

Three- and four-finger swipes open and drift by the same rules. Only three-finger swipes survive one finger slipping off the edge and returning. `follow_slots` handles renumbering for both finger counts. It demands the same slot, an explicit identity bit or a cleared identity on a lift, and a position within `FINGER_JUMP` (0.15) of the last one. Loosening a condition can let a different finger take over a swipe, so add a recorded case first. `Contact` alone has no identity bit. Code that takes only contacts has to rely on the slot and the position.

A gap of 5 seconds without a frame clears everything (`expire_swipe`). siphon doesn't check which trackpad sent a frame, so two used at once can disturb each other.

## Thresholds

Along the swipe, in normalized units before dividing by sensitivity:

| Value | Purpose |
|---|---|
| 0.03 to open, 0.018 to return to zero | First step and its hysteresis |
| `second_step`, then 0.05 each, minus 0.012 going back | Further steps |
| 0.10 across (times 0.65 when sideways) | Drift that cancels before the picker opens. Once open, a swipe cancels only if most fingers turn away |
| 1.3 each, 1.6 in total | How much further along than across the fingers must move to open. Sideways swipes first multiply the across part by `TRACKPAD_ASPECT` (0.65) |

`second_step` also changes during a swipe: a quick flick pushes it out so that the whole flick counts as one step. Read `swipe_sample` before changing any single number, because the grid limits and `browse_after` depend on it.

## Recording real gestures

[touch-recorder.swift](../assets/touch-recorder.swift) is a small Mac window, separate from siphon. It shows one gesture at a time, draws the fingers, rejects a wrong count or direction and saves three good repeats of each. It only listens, and changes no settings.

```sh
swiftc -O -swift-version 5 .agents/skills/trackpad-gestures/assets/touch-recorder.swift -o /tmp/touch-recorder
/tmp/touch-recorder --out /tmp/before.txt --only three-left,three-flick-left
```

Run it in the background. It ends when the user closes the window. Without `--only` it asks for all 63 gestures, which takes about 12 minutes; without `--out` it lists their names. For a gesture it doesn't know, add a line to `everyStep`. If it prints `NO TAP`, the app you run it from lacks Accessibility or Input Monitoring permission, and only the user can grant that.

The output has the same format as `tests/real_touches.txt`. Load it by pointing `real_touches` at the file while you work. Add a recording to the baseline when it shows something new, not to replace one that fails. It holds only finger positions and times, but the project is public, so ask the user before adding theirs.

## What real frames showed

From 189 recordings on macOS 27.4 with the built-in trackpad:

- **macOS can repeat an old frame right after a lift.** An exact copy of the frame from before the lift arrives 0.2 to 0.4 ms later with a newer timestamp, so the lifted finger seems to be back. It canceled 3 of 15 vertical three-finger swipes in a live trial. `swipe_frame` skips it.
- **Hands arc.** In quick four-finger flicks one finger drifted up to 0.19 sideways while all four moved the right way. Judge most fingers, not the worst one: a rule that canceled on any finger lost 4 of 5 live flicks.
- **Renumbering is normal.** Identities changed about 1,400 times, often for the remaining fingers in the frame where another lifts. Slots stayed.
- **Fast fingers jump.** A renumbered finger moved up to 0.12 between frames in three-finger swipes, and up to 0.16 in five-finger pinches. An earlier limit of 0.05 lost them and canceled the swipe. Following slots within 0.15 raised the swipes that switch windows from 22 to 58 of 63. The rules above and `TRACKPAD_ASPECT` brought it to 62.
- **Still fingers go quiet,** for up to 845 ms while touching. A short timeout would end a gesture that someone is holding.
- **Resting, tapping, pinching and twisting never opened the picker.** In the resting recordings the hand moved less than 0.5 mm, so none reproduced a picker that opens while fingers land.

## Finding the trackpad's size

siphon doesn't read it today. Two ways, best first:

1. **From the frame.** `IOHIDEventGetSenderID` gives the registry ID of the trackpad that sent the event. This follows whichever trackpad is in use. Look the size up when the sender changes, never in the middle of a swipe:
   - `IORegistryEntryIDMatching(id)` makes a matching dictionary, and `IOServiceGetMatchingService(0, dictionary)` finds its entry and releases the dictionary for you.
   - `IORegistryEntrySearchCFProperty(entry, "IOService", key, 0, 1)` reads `Sensor Surface Width` and `Sensor Surface Height`, in hundredths of a millimetre. The final `1` also searches below the entry. Real swipes named the device that holds the size, but its parent driver has no size of its own, so keep the option.
   - Release both values with `CFRelease` and the entry with `IOObjectRelease`.
2. **From the device list.** `MTDeviceCreateList` and `MTDeviceGetSensorSurfaceDimensions` give the same numbers without starting a device, but you have to guess which trackpad is in use when there are several.

Every one of the 3,286 real frames checked on macOS 27.4 carried this ID, and it led to 12480 × 7680. Only a built-in trackpad was tried, and simulated events carry none, so keep a fallback. Fall back to a real trackpad's shape, because falling back to raw values brings the difference between axes back. Reject sizes that aren't trackpad-shaped: the Touch Bar and Magic Mouse are multitouch devices too.

## Blocking system swipes

Reading fingers never stops Mission Control or Spaces. The Dock acts on a different event. Loop, by Subsurface's author, drops that event in [`SystemGestureFilter.swift`](https://github.com/MrKai77/Loop/blob/8e391f54effa68657cf6e9a95a38373c05c6128c/Loop/Core/Multitouch/SystemGestureFilter.swift). Loop is GPL-3.0 and siphon is MIT, so learn from its behavior and don't port its code.

Nothing like this has been tried in siphon. Treat it as "investigate first", and find out on a real trackpad:

- whether dropping the event works on macOS 27;
- whether the Dock's swipe begins before siphon has opened the picker, which would make blocking too late;
- whether an active tap can run off the main thread. siphon's gesture tap only listens because macOS would otherwise wait during every window scan.

Decide once per swipe and drop all of it or none. Dropping part can leave the Dock halfway through an animation. Never edit the user's trackpad settings to get the same effect, because a crash would leave them changed.
