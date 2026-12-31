# Ideas from Subsurface

Described at commit [`60fdb40`](https://github.com/mrkai77/Subsurface/tree/60fdb408562e21d39cf3b0693a85832e49e7c79b). If a detail matters, read the source at that commit, and check whether newer commits changed it.

## What siphon has and what it could learn

| Idea in Subsurface | siphon today |
|---|---|
| Physical distances, in millimetres | Partial. Swipes are measured in parts of the width on both axes with one assumed shape, so distances still grow with the trackpad |
| Settle time before a swipe can start (it still counts movement made while landing) | Missing. The origin is set on the first frame with enough fingers, and movement counts from the next one |
| Choosing between swipe, pinch and rotate, then locking | Swipe only |
| Palm rejection | Partial. Ignores fingers macOS marks as resting, but has no palm check |
| Following one trackpad at a time | Missing. Frames from two trackpads mix |
| Refusing a gesture after the finger count drops | Has it, per finger, through `spent` |
| Carrying on after a finger lifts | Has it for three fingers, more carefully: survivors hold the selection and a returning finger resumes it |
| Following renumbered fingers | siphon only |
| Steps, hysteresis and flick handling | siphon only |
| Watching trackpads connect, sleep and wake | Not needed for gesture events, which macOS delivers from every trackpad |

"Missing" means a possible improvement, not a task. Check the source first, because this table can go stale.

## Where things are

Under `Sources/Subsurface/`:

| File | Read it for |
|---|---|
| `Gesture Processing/SubsurfaceGestureRecognizer.swift` | Deciding between swipe, pinch and rotate; when a gesture ends |
| `Gesture Processing/SubsurfaceContactFilter.swift` | Palms, millimetres, average position, finger distance and angle |
| `Touch/MTContact.swift` | The raw contact record |
| `SubsurfaceDevice.swift` | Starting, stopping, callbacks, device kinds |
| `SubsurfaceMonitor.swift` | Trackpads coming and going, sleep and user switching |
| `MTSymbolLoader.swift` | Private function signatures |
| `SubsurfaceActuator.swift`, `Haptics/` | Haptics |

`Tests/SubsurfaceTests/` has cases worth translating, especially `SwipeGestureTests`, `MagnifyGestureTests`, `RotationGestureTests` and `MillimeterGeometryTests`. The `Visualizer` app draws live contacts, which helps when checking what a trackpad reports.

## Recognizer

Each frame:

1. Drop palms (no finger or hand assigned) and keep contacts that are `making` or `touching`.
2. If a gesture is already locked, keep reporting it while at least two fingers remain, whatever the original count. macOS does the same.
3. Otherwise require the exact finger count, and refuse if the count fell during this touch.
4. On the first such frame, store the origin: average position, largest distance between two fingers, and the angle of that pair.
5. On later frames, lock the first that passes: pinch, rotation, swipe.

| Setting | Default |
|---|---|
| Swipe distance | 1.5 mm for two fingers, 3 mm for more. Described as macOS's own values |
| Swipe settle time | 20, 28 or 44 ms for two, three, or four and more fingers |
| Pinch distance | 5 mm change |
| Rotation | 0.15 radians, about 8.6° |
| Silence before ending | 250 ms |
| Trackpad size when unknown | 119.6 × 72.0 mm |

Pinch goes first because spreading fingers also moves their average, which would otherwise count as a swipe. It ends with a reason: lifted, finger count changed, timed out or canceled.

## Leave these behind

- **Average position after a lock.** The origin isn't moved when a finger lifts, so the translation jumps. siphon follows each finger instead.
- **Angle between "the farthest pair".** The pair is chosen again on every frame, in list order. With three or more fingers it can switch pairs, and if two contacts swap places in the list the angle flips by 180°. Pick a pair by slot at the start and keep it.
- **Wall-clock velocity.** It uses the time a frame was processed. Use the frame's timestamp.
- **The 250 ms timeout, without checking.** siphon lets a person hold still on a selection, and waits 5 seconds. In real recordings, still fingers sent nothing for up to 845 ms, so 250 ms would end the gesture under them.
- **Async streams and locks.** They fit Swift. siphon queues commands and handles them on the main loop.

## Adding pinch or rotate in Blood

Subsurface compares the farthest pair and the average position. For three or more fingers, use every pair, each fixed by slot when the gesture starts, with contacts in millimetres:

```text
spread = median over pairs of   distance now - distance at the start
turned = median over pairs of   wrap(angle now - angle at the start)
shared = least distance any finger moved along the hand's average direction

pinch  when |spread| > 5         then lock
rotate when |turned| > 0.15
swipe  when shared > 3
```

- `wrap` brings an angle into -π to π.
- With three or more fingers, also require a second finger to have moved about 1.5 mm (an estimate). Otherwise one stray finger can pinch.
- Don't use median movement for the swipe. People often pinch with the thumb still, and then the other fingers pass 3 mm before the spread passes 5, so every such pinch becomes a swipe.

A script ran these rules, with the late-frame rule below, on 168 real recordings from two to five fingers. They got 159 right: every pinch closed and every twist, 104 of 108 swipes, but only 8 of 12 spreads. A four-finger spread is easily taken for a twist. Two limits to know:

- **A late frame can pass two limits at once.** A fast swipe with a trailing finger then looks like a pinch. Pick the kind that passed its limit by the larger ratio, not the first in the list.
- **A swipe where one finger covers less than about a third of the others' distance looks the same as a still-thumb pinch.** Only recordings can show how often that happens.

Test those cases, one stray finger and a turn across the ±π boundary.

siphon's swipe opens as soon as it passes its own threshold, so a new kind must be decided before `swipe_sample` commits, not beside it.

## License

Subsurface is Apache-2.0 and siphon is MIT. Taking ideas and values and writing your own logic needs nothing. If a file follows Subsurface's code closely, keep its copyright notice, include the Apache license text and mark the file as changed. Tell the user before doing that, because it adds a second license to the project.
