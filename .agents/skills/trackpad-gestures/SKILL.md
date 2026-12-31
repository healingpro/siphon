---
name: trackpad-gestures
description: How to build, tune and test trackpad gestures in siphon in Blood, taking ideas from mrkai77/Subsurface. Use for anything involving fingers on a trackpad - three- or four-finger swipes, two-finger thumbnail swipes, pinch, rotate, palm or resting-finger handling, haptics, swipe sensitivity or thresholds, gestures that misfire, cancel, jump or fight with Spaces and Mission Control - and before editing switch_swipe.blood, gesture_conflicts.blood, track_swipe in actions.blood or their tests. Also use when someone mentions Subsurface, MultitouchSupport, MTDevice, MTContact or digitizer events, even if they only ask to "make the swipe feel better".
---

# Trackpad gestures

siphon has its own gesture code, written in Blood. Blood is young and has no gesture library, so this code is the groundwork that later gestures build on. [Subsurface](https://github.com/mrkai77/Subsurface), a Swift library, is where to look for ideas: which problems real fingers cause, which values work and which cases to test. Take the idea and write siphon's own version.

Start from what siphon already does. Its swipe recognizer handles some things Subsurface doesn't, so improve it where it falls short instead of replacing it. Improving an existing gesture is fine. A new kind of gesture needs a `ROADMAP.md` entry or the user's approval first.

Blood is too new to know from memory, and habits from Swift, Rust or C are guesses here. Load the [`blood` skill](../blood/SKILL.md) for the language, run `blood guide ffi` before calling a private macOS function, and copy patterns from siphon's own code. [blood-notes.md](references/blood-notes.md) lists the errors agents have already hit in gesture code. Skim it before writing any.

## Bring an idea over

1. **Name the problem in siphon.** For example, "a palm at the edge of the trackpad counts as a finger". An idea that fixes nothing here isn't worth its code.
2. **See how Subsurface handles it.** [subsurface.md](references/subsurface.md) lists each idea, what siphon has today and which parts to leave behind.
3. **Fit it to siphon.** Keep the logic a plain function over a small struct: contacts and an event time go in, a decision comes out. No macOS calls and no clock, so tests can replay any hand. `swipe_sample` is the model.
4. **Name each value and say where it came from:** Subsurface, a recording or an estimate. Someone will tune it later and needs to know how far to trust it. Use millimetres for physical distances.
5. **Prove it with tests** that fail without the change, as described below.

## Choose the input layer

Use the highest layer that carries what the gesture needs. Each step down adds private API and work that macOS was doing for you.

| Need | Layer | In siphon |
|---|---|---|
| Two-finger swipe over siphon's own panel | `scrollWheel:` with `phase` and precise deltas. Public. | `track_swipe` in `src/actions.blood` |
| Three or more fingers anywhere, finger by finger | Digitizer children of gesture events (type 29) in a listen-only event tap. Private fields. | `switch_gesture` in `src/switch_swipe.blood` |
| Pressure, contact size or palm detection | `MultitouchSupport` contact frames, the source Subsurface reads. Private framework. | Not used. See [raw-multitouch.md](references/raw-multitouch.md) |

Pinch and rotate need only finger positions, so the digitizer layer can carry them. Don't add raw multitouch for those alone.

Every layer here only observes. None of them stops macOS from also acting on the gesture, so a three- or four-finger gesture can still switch Spaces. `src/gesture_conflicts.blood` warns about that, and people can move the system gesture in Trackpad settings. A new gesture needs its own entry there, covering every axis it uses. If someone asks siphon to block the system gesture itself, read [blocking system swipes](references/digitizer.md#blocking-system-swipes): it is a separate, unproven piece of work.

For haptics, start with the public `NSHapticFeedbackManager`. Subsurface's `MTActuator` calls are private and only add custom waveforms and intensity.

## Know your coordinates

Most subtle gesture bugs are unit or sign errors. The three layers disagree:

| Layer | Unit | Positive y | Time |
|---|---|---|---|
| Scroll events | points, after `isDirectionInvertedFromDevice` | down, once `track_swipe` applies its sign | event phase |
| Digitizer fields | 0 to 1 **per axis** | down | `CGEventGetTimestamp`, nanoseconds |
| `MTContact` | 0 to 1 per axis; Subsurface converts to mm | up, from the bottom-left corner | `timestamp`, seconds |

**Normalized distances differ by axis.** On one MacBook Pro's 124.8 × 76.8 mm trackpad, siphon's 0.03 opening threshold is 3.7 mm sideways but 2.3 mm vertically, and other trackpads differ again. That size is an example, not a constant to assume: siphon runs on other people's Macs. Diagonals and angles computed from raw 0 to 1 values are skewed the same way. Convert to millimetres before comparing axes or measuring a pinch or rotation. [Finding the trackpad's size](references/digitizer.md#finding-the-trackpads-size) explains how to get it, with a fallback for when it is missing. Compensate everywhere the value is used, including browsing steps, the rebase after an edge slip and the test fixtures, not only where the picker opens. Converting also changes how straight a vertical swipe must be, and the drift limit and grid rows use the other axis, so decide on those and tell the user.

**Digitizer y grows downward.** Real swipes up give a falling `y`. In vertical mode up means next, so `swipe_sample` flips the sign when it queues the command, unless **Reverse vertical direction** is on. Travel and steps inside the recognizer keep the raw sign. `MTContact` grows upward, so never copy a sign from Subsurface.

## What a recognizer has to survive

These come from Subsurface and from recordings behind siphon's recognizer. Check a new or changed gesture against each one.

1. **Decide once, then lock.** Subsurface stays undecided until one gesture passes its threshold, checking pinch, then rotation, then swipe. It then keeps that kind until the end. Without the lock, a swipe turns into a pinch as the hand relaxes.
2. **Wait for the fingers to land.** They never land in the same frame. Set the origin when the required count is reached. Subsurface also waits 20, 28 or 44 ms for two, three or four fingers before a swipe can start. The wait alone isn't enough, because a hand that slides while landing has already moved when it ends. Let the origin follow the fingers during the wait. Don't reset it on the first frame afterwards: that throws away a quick flick, which sends few frames.
3. **Follow fingers, not an average.** An average jumps when a finger lifts or lands. siphon matches each finger by `id` and `slot` and uses the median movement, so one slipping finger can't drive the picker.
4. **Expect identities to change.** A built-in trackpad constantly renumbers fingers that never lifted, often in the same frame where another finger lifts. Keep following a finger whose slot is unchanged and whose position is continuous, and start over only when it was really replaced. See [digitizer.md](references/digitizer.md) before touching that code.
5. **Make lifted fingers earn a restart.** Four fingers becoming three isn't a new three-finger swipe. siphon tracks these as `spent`; Subsurface has `disallowActivationFromFingerCountDecrease`.
6. **Separate a lift from a disappearance.** Only a reported lift may accept. A cancel or a missing finger cancels. Silence isn't a lift: still fingers send nothing for up to 0.8 seconds. A wrong accept switches the user's window, while a wrong cancel costs one more swipe.
7. **Use hysteresis for anything that repeats,** so a finger resting on a boundary doesn't flicker between two steps.
8. **Measure time with event timestamps.** A slow window scan delays delivery and makes a flick look like a slow drag. Subsurface computes velocity from the wall clock, so don't copy that part.
9. **Do little in the callback.** Update state, queue a command and return. Scan windows and draw elsewhere.

## Start from real hands

`tests/real_touches.txt` holds 63 gestures from a real trackpad, three recordings each: two to five fingers, swipes, flicks, pinches, twists, resting, palms and changes of mind. `real_touches("three-left")` in `tests/real_touches_tests.blood` loads them, and `replay` runs one through siphon. Measure every recognition change on them before and after. Made-up hands missed that 38 of 63 real swipes were being canceled.

**If the change is about how a gesture feels or triggers, have the user perform it.** Assume they are at the Mac unless they said otherwise. Don't finish by telling them to test it later.

1. **Before editing,** ask them to make the gesture that goes wrong, using the [recorder](references/digitizer.md#recording-real-gestures). Replay it and confirm that it fails the way they described.
2. **Make the change** and replay both their recording and the baseline.
3. **Ask them to make the same gesture again,** in siphon with the change running. Compare the two sets of numbers and ask how it felt.

Ask when you are ready to record, not earlier, and say which gestures, how many times, and what may move on their screen. If they aren't at the Mac, use the baseline and list the real-hand check as not done.

The baseline is one person on one trackpad. Passing it doesn't prove that other hands work, so don't fit values to it exactly.

## Change or tune a gesture

1. Say which layer the symptom comes from. "It didn't trigger" can mean no events arrived, the wrong finger count, a threshold, a cancel or a window action that failed.
2. Get real frames, from the baseline or a new recording, as described above. Guessing at a threshold without them usually moves the problem to another hand. For edge cases nobody recorded, build frames by hand, keep every finger between 0 and 1 (`valid_contacts` rejects the rest, which looks like a recognizer bug), and say in the report that they are invented.
3. Replay the frames in `tests/switch_swipe_tests.blood` and watch the test fail. `swipe_sample` takes contacts directly. `swipe_frame` also covers masks, lifts and renumbering. Both take the time as a number, so nothing sleeps. A rule based on time also affects `tests/switcher_keys_tests.blood`, where many swipes run with the clock stopped. Make its helpers advance the time instead of weakening the rule. Check the "must not open" tests too: with the clock stopped, a time rule makes them pass for the wrong reason.
4. Make the change. If it moves every threshold on an axis, tell the user what else changes, such as how many windows one swipe can reach. Test both directions, both axes, three and four fingers, and sensitivity 5, 10 and 20. For a threshold, test just below and just above it.
5. Add the cases that must **not** trigger: wrong count, diagonal, one finger resting, a cancel mid-gesture, and a lift with no movement.

Then run, in this order:

| Check | Proves |
|---|---|
| `blood test tests/switch_swipe_tests.blood tests/switcher_keys_tests.blood` | Recognition logic. No desktop needed. Add your own test file. Don't use `-k swipe`: it matches test names only and skips recognizer tests without that word |
| `blood test tests/real_touches_tests.blood --show-output` | How many real swipes switch windows, and that nothing else opens the picker. Raise its minimum counts when you improve them |
| `make test-guards`, then `blood test`, `blood check` and `blood lint` | Nothing else broke |
| `make test-touch` | Simulated contacts reach the event tap and switch real windows. Needs an idle, unlocked Mac. If you changed timing or distances, check that its simulated hand still waits long enough and stays on the trackpad |
| A person using a real trackpad | Direction, feel, palms, and conflicts with system gestures |

In your report, give the evidence, not just "tests pass":

- **Values:** each threshold, its unit and where it came from.
- **Real hands:** how many recorded gestures worked before and after, and what the user found when they repeated it.
- **Before and after:** which new tests failed without the change, and what they showed. To check, undo the change briefly, run them, then restore it. For new code, break the rule each test protects and confirm that the test notices.
- **Must-not-trigger cases:** which ones you covered.
- **Not proven:** skipped tests, and any real-hand check that didn't happen, with the reason.

Simulated contacts can't prove the last row. If nobody tried it, don't check a roadmap box that depends on it. Before a physical test, record the macOS gesture settings and restore them afterwards.

## References

- [blood-notes.md](references/blood-notes.md): Blood errors met in gesture code, with the form that works. Add to it when you prove a new one.
- [digitizer.md](references/digitizer.md): the private event fields and masks siphon reads, and its finger bookkeeping. Read it before editing `src/switch_swipe.blood`.
- [subsurface.md](references/subsurface.md): ideas worth taking, how they compare with siphon, default values and what to leave behind. Read it when adding a gesture kind, improving recognition or choosing thresholds.
- [raw-multitouch.md](references/raw-multitouch.md): calling `MultitouchSupport` from Blood, with a compiled binding in [raw_touch.blood](assets/raw_touch.blood). Read it only when the table above sends you to that layer.
