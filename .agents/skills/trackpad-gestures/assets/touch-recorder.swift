// Touch Recorder: record labelled trackpad gestures as test data. See references/digitizer.md.
//   swiftc -O -swift-version 5 touch-recorder.swift -o /tmp/touch-recorder
//   /tmp/touch-recorder --out /tmp/before.txt --only three-left,three-flick-left
import AppKit
import SwiftUI
import IOKit

// MARK: Steps

enum Check { case swipe(Double, Double), flick(Double, Double), slow(Double, Double), diagonal, rest, tiny, pinch(Double), twist(Double), tap, hold, move, any }
struct Step { let id: String, block: Int, title: String, how: String, fingers: Int, check: Check }
let blocks = ["Four fingers", "Three fingers", "Two fingers", "Five fingers", "Changing your mind", "Accidents", "Other hand"]
let R = (1.0, 0.0), L = (-1.0, 0.0), U = (0.0, -1.0), D = (0.0, 1.0)
let lift = "Lift your whole hand between repeats."
let everyStep: [Step] = [
    Step(id: "four-right", block: 0, title: "Swipe right", how: "Four fingers. " + lift, fingers: 4, check: .swipe(R.0, R.1)),
    Step(id: "four-left", block: 0, title: "Swipe left", how: "Four fingers. " + lift, fingers: 4, check: .swipe(L.0, L.1)),
    Step(id: "four-up", block: 0, title: "Swipe up", how: "Four fingers. " + lift, fingers: 4, check: .swipe(U.0, U.1)),
    Step(id: "four-down", block: 0, title: "Swipe down", how: "Four fingers. " + lift, fingers: 4, check: .swipe(D.0, D.1)),
    Step(id: "four-flick-right", block: 0, title: "Quick flick right", how: "Four fingers, as fast as feels natural.", fingers: 4, check: .flick(R.0, R.1)),
    Step(id: "four-flick-left", block: 0, title: "Quick flick left", how: "Four fingers, as fast as feels natural.", fingers: 4, check: .flick(L.0, L.1)),
    Step(id: "four-rest", block: 0, title: "Rest, don't swipe", how: "Put four fingers down, then lift them.", fingers: 4, check: .rest),
    Step(id: "four-close", block: 0, title: "Pinch closed", how: "Thumb and three fingers.", fingers: 4, check: .pinch(-1)),
    Step(id: "four-open", block: 0, title: "Spread open", how: "Thumb and three fingers.", fingers: 4, check: .pinch(1)),
    Step(id: "three-rest", block: 1, title: "Rest, don't swipe", how: "Put three fingers down, then lift them.", fingers: 3, check: .rest),
    Step(id: "three-right", block: 1, title: "Swipe right", how: "Three fingers. " + lift, fingers: 3, check: .swipe(R.0, R.1)),
    Step(id: "three-left", block: 1, title: "Swipe left", how: "Three fingers. " + lift, fingers: 3, check: .swipe(L.0, L.1)),
    Step(id: "three-up", block: 1, title: "Swipe up", how: "Three fingers. " + lift, fingers: 3, check: .swipe(U.0, U.1)),
    Step(id: "three-down", block: 1, title: "Swipe down", how: "Three fingers. " + lift, fingers: 3, check: .swipe(D.0, D.1)),
    Step(id: "three-flick-right", block: 1, title: "Quick flick right", how: "Three fingers, as fast as feels natural.", fingers: 3, check: .flick(R.0, R.1)),
    Step(id: "three-close", block: 1, title: "Pinch closed", how: "Thumb and two fingers.", fingers: 3, check: .pinch(-1)),
    Step(id: "three-open", block: 1, title: "Spread open", how: "Thumb and two fingers.", fingers: 3, check: .pinch(1)),
    Step(id: "three-close-still-thumb", block: 1, title: "Pinch closed, thumb still", how: "Only the two fingers move.", fingers: 3, check: .pinch(-1)),
    Step(id: "three-flick-left", block: 1, title: "Quick flick left", how: "Three fingers, as fast as feels natural.", fingers: 3, check: .flick(L.0, L.1)),
    Step(id: "three-flick-up", block: 1, title: "Quick flick up", how: "Three fingers, as fast as feels natural.", fingers: 3, check: .flick(U.0, U.1)),
    Step(id: "three-flick-down", block: 1, title: "Quick flick down", how: "Three fingers, as fast as feels natural.", fingers: 3, check: .flick(D.0, D.1)),
    Step(id: "three-slow-right", block: 1, title: "Slow swipe right", how: "Three fingers. Take about two seconds.", fingers: 3, check: .slow(R.0, R.1)),
    Step(id: "three-slow-up", block: 1, title: "Slow swipe up", how: "Three fingers. Take about two seconds.", fingers: 3, check: .slow(U.0, U.1)),
    Step(id: "three-diagonal", block: 1, title: "Swipe diagonally", how: "Three fingers, up and to the right.", fingers: 3, check: .diagonal),
    Step(id: "three-tiny", block: 1, title: "Tiny move", how: "Three fingers. Move a few millimetres, too little to count as a swipe.", fingers: 3, check: .tiny),
    Step(id: "three-clockwise", block: 1, title: "Twist clockwise", how: "Thumb and two fingers, like turning a dial.", fingers: 3, check: .twist(1)),
    Step(id: "three-counterclockwise", block: 1, title: "Twist counterclockwise", how: "Thumb and two fingers, like turning a dial.", fingers: 3, check: .twist(-1)),
    Step(id: "two-right", block: 2, title: "Swipe right", how: "Two fingers. " + lift, fingers: 2, check: .swipe(R.0, R.1)),
    Step(id: "two-left", block: 2, title: "Swipe left", how: "Two fingers. " + lift, fingers: 2, check: .swipe(L.0, L.1)),
    Step(id: "two-up", block: 2, title: "Swipe up", how: "Two fingers. " + lift, fingers: 2, check: .swipe(U.0, U.1)),
    Step(id: "two-down", block: 2, title: "Swipe down", how: "Two fingers. " + lift, fingers: 2, check: .swipe(D.0, D.1)),
    Step(id: "two-flick-right", block: 2, title: "Quick flick right", how: "Two fingers, as fast as feels natural.", fingers: 2, check: .flick(R.0, R.1)),
    Step(id: "two-rest", block: 2, title: "Rest, don't swipe", how: "Put two fingers down, then lift them.", fingers: 2, check: .rest),
    Step(id: "two-close", block: 2, title: "Pinch closed", how: "Thumb and one finger.", fingers: 2, check: .pinch(-1)),
    Step(id: "two-open", block: 2, title: "Spread open", how: "Thumb and one finger.", fingers: 2, check: .pinch(1)),
    Step(id: "two-clockwise", block: 2, title: "Twist clockwise", how: "Thumb and one finger.", fingers: 2, check: .twist(1)),
    Step(id: "two-counterclockwise", block: 2, title: "Twist counterclockwise", how: "Thumb and one finger.", fingers: 2, check: .twist(-1)),
    Step(id: "five-right", block: 3, title: "Swipe right", how: "All five fingers.", fingers: 5, check: .swipe(R.0, R.1)),
    Step(id: "five-left", block: 3, title: "Swipe left", how: "All five fingers.", fingers: 5, check: .swipe(L.0, L.1)),
    Step(id: "five-up", block: 3, title: "Swipe up", how: "All five fingers.", fingers: 5, check: .swipe(U.0, U.1)),
    Step(id: "five-down", block: 3, title: "Swipe down", how: "All five fingers.", fingers: 5, check: .swipe(D.0, D.1)),
    Step(id: "five-rest", block: 3, title: "Rest, don't swipe", how: "Put all five fingers down, then lift them.", fingers: 5, check: .rest),
    Step(id: "five-close", block: 3, title: "Pinch closed", how: "All five fingers.", fingers: 5, check: .pinch(-1)),
    Step(id: "five-open", block: 3, title: "Spread open", how: "All five fingers.", fingers: 5, check: .pinch(1)),
    Step(id: "three-return", block: 4, title: "Swipe right, then back", how: "Three fingers. Go right, return to where you began, then lift.", fingers: 3, check: .move),
    Step(id: "three-hold", block: 4, title: "Swipe right and hold", how: "Three fingers. Go right, hold still for two seconds, then lift.", fingers: 3, check: .hold),
    Step(id: "three-turn-down", block: 4, title: "Swipe right, then down", how: "Three fingers, in one touch.", fingers: 3, check: .move),
    Step(id: "three-staggered", block: 4, title: "Swipe right, lift one by one", how: "Three fingers. Lift them one at a time.", fingers: 3, check: .move),
    Step(id: "three-edge", block: 4, title: "Slip off the edge", how: "Three fingers. Swipe right until one finger leaves the trackpad, then bring it back.", fingers: 3, check: .move),
    Step(id: "three-plus-one", block: 4, title: "Fourth finger lands late", how: "Start a three-finger swipe, then add a fourth finger partway.", fingers: 4, check: .move),
    Step(id: "four-minus-one", block: 4, title: "Four become three", how: "Put four fingers down, lift one, then swipe right with the other three.", fingers: 4, check: .move),
    Step(id: "three-tap", block: 5, title: "Three-finger tap", how: "Tap lightly with three fingers. Don't press.", fingers: 3, check: .tap),
    Step(id: "one-move", block: 5, title: "Move the pointer", how: "One finger, any direction.", fingers: 1, check: .any),
    Step(id: "palm-rest", block: 5, title: "Rest your palm", how: "Lay your palm on the trackpad as you might while typing. If nothing appears, press S to skip.", fingers: 0, check: .any),
    Step(id: "palm-swipe", block: 5, title: "Swipe with your palm resting", how: "Palm on the trackpad, then swipe right with three fingers.", fingers: 0, check: .any),
    Step(id: "thumb-swipe", block: 5, title: "Swipe with your thumb resting", how: "Thumb at the bottom edge, then swipe right with three fingers.", fingers: 0, check: .any),
    Step(id: "two-hands", block: 5, title: "Both hands at once", how: "Two fingers of each hand, moving together.", fingers: 4, check: .move),
    Step(id: "left-hand-right", block: 6, title: "Left hand: swipe right", how: "Three fingers of your left hand.", fingers: 3, check: .swipe(R.0, R.1)),
    Step(id: "left-hand-left", block: 6, title: "Left hand: swipe left", how: "Three fingers of your left hand.", fingers: 3, check: .swipe(L.0, L.1)),
    Step(id: "left-hand-up", block: 6, title: "Left hand: swipe up", how: "Three fingers of your left hand.", fingers: 3, check: .swipe(U.0, U.1)),
    Step(id: "left-hand-down", block: 6, title: "Left hand: swipe down", how: "Three fingers of your left hand.", fingers: 3, check: .swipe(D.0, D.1)),
    Step(id: "left-hand-flick", block: 6, title: "Left hand: quick flick right", how: "Three fingers of your left hand.", fingers: 3, check: .flick(R.0, R.1)),
    Step(id: "left-hand-close", block: 6, title: "Left hand: pinch closed", how: "Thumb and two fingers of your left hand.", fingers: 3, check: .pinch(-1)),
]

func option(_ name: String) -> String? {
    let a = CommandLine.arguments
    return a.firstIndex(of: name).flatMap { $0 + 1 < a.count ? a[$0 + 1] : nil }
}
let chosen = option("--only")?.split(separator: ",").map(String.init)
let steps = chosen.map { ids in ids.compactMap { id in everyStep.first { $0.id == id } } } ?? everyStep

// MARK: Data

struct Finger: Codable { var id: Int, slot: Int, x: Double, y: Double, mask: Int, touching: Bool, kind: Int }
struct Frame: Codable { var time: Double, mask: Int, fingers: [Finger]; var down: [Finger] { fingers.filter { $0.touching } } }
struct Scroll: Codable { var time: Double, dx: Double, dy: Double, phase: Int, momentum: Int }
struct Take: Codable { var frames: [Frame], scrolls: [Scroll], note: String, kept: Bool }
struct Saved: Codable { var macOS: String, padWidth: Double, padHeight: Double, sender: UInt64, takes: [String: [Take]] }

// Returns nil when the take matches its step, or what looks wrong.
func problem(_ frames: [Frame], _ step: Step, _ w: Double, _ h: Double) -> String? {
    let most = frames.map { $0.down.count }.max() ?? 0
    if step.fingers > 0 && most != step.fingers { return "\(most) finger\(most == 1 ? "" : "s") touched, expected \(step.fingers)" }
    let full = frames.filter { $0.down.count == most }
    guard let a = full.first, let b = full.last, let t0 = frames.first(where: { !$0.down.isEmpty })?.time, let t1 = frames.last(where: { !$0.down.isEmpty })?.time else { return "No fingers seen" }
    let ms = (t1 - t0) * 1000
    // Follow slots, because macOS renumbers identities.
    let pairs = a.down.compactMap { f in b.down.first { $0.slot == f.slot }.map { (f, $0) } }
    if pairs.isEmpty { return "Fingers changed places" }
    let n = Double(pairs.count)
    let dx = pairs.map { ($0.1.x - $0.0.x) * w }.reduce(0, +) / n, dy = pairs.map { ($0.1.y - $0.0.y) * h }.reduce(0, +) / n
    var far = 0.0
    for f in full { for p in f.down { if let q = a.down.first(where: { $0.slot == p.slot }) { far = max(far, hypot((p.x - q.x) * w, (p.y - q.y) * h)) } } }
    func median(_ v: [Double]) -> Double { v.isEmpty ? 0 : v.sorted()[v.count / 2] }
    var gaps: [Double] = [], turns: [Double] = []
    for i in pairs.indices { for j in pairs.indices where i < j {
        func v(_ p: Finger, _ q: Finger) -> (Double, Double) { ((q.x - p.x) * w, (q.y - p.y) * h) }
        let s = v(pairs[i].0, pairs[j].0), e = v(pairs[i].1, pairs[j].1)
        gaps.append(hypot(e.0, e.1) - hypot(s.0, s.1))
        turns.append(remainder(atan2(e.1, e.0) - atan2(s.1, s.0), 2 * .pi) * 180 / .pi)
    } }
    func direction(_ x: Double, _ y: Double) -> String? {
        let along = dx * x + dy * y, across = abs(dx * y) + abs(dy * x)
        return along < 8 ? "Moved \(Int(along.rounded())) mm that way, expected at least 8" : across > along * 0.7 ? "Too diagonal" : nil
    }
    switch step.check {
    case .swipe(let x, let y): return direction(x, y)
    case .flick(let x, let y): return direction(x, y) ?? (ms > 450 ? "Took \(Int(ms)) ms, slow for a flick" : nil)
    case .slow(let x, let y): return direction(x, y) ?? (ms < 900 ? "Took \(Int(ms)) ms, fast for a slow swipe" : nil)
    case .diagonal: return dx > 6 && dy < -6 ? nil : "Not up and to the right"
    case .rest: return far > 4 ? "Moved \(Int(far.rounded())) mm" : nil
    case .tiny: return far > 10 ? "Moved \(Int(far.rounded())) mm, that's a real swipe" : far < 0.5 ? "Didn't move" : nil
    case .pinch(let s): return median(gaps) * s < 5 ? (s < 0 ? "Fingers didn't close enough" : "Fingers didn't spread enough") : nil
    case .twist(let s): return median(turns) * s < 10 ? "Turned \(Int((median(turns) * s).rounded()))° that way, expected at least 10" : nil
    case .tap: return ms > 400 ? "Took \(Int(ms)) ms, long for a tap" : nil
    case .hold: return ms < 1800 ? "Lifted after \(Int(ms)) ms" : far < 8 ? "Didn't swipe first" : nil
    case .move: return far < 8 ? "Didn't move enough" : nil
    case .any: return nil
    }
}

final class Model: ObservableObject {
    @Published var index = 0
    @Published var takes: [String: [Take]] = [:]
    @Published var pending: Take?          // finished, but it doesn't match the step
    @Published var live: [Finger] = []
    @Published var trail: [Frame] = []
    @Published var status = "Waiting for your fingers"
    var pad = (124.8, 76.8), sender: UInt64 = 0, frames: [Frame] = [], scrolls: [Scroll] = [], early: [Frame] = []
    var clicked = false, ignoring = false, ender: Timer?, file: URL?
    var step: Step { steps[index] }
    var good: [Take] { takes[step.id] ?? [] }
    var full: Bool { good.count >= 3 }

    func feed(_ f: Frame) {
        live = f.down
        if full { frames = []; return }
        // A touch that began before this step, or a click on a button, isn't a take.
        if ignoring { if f.down.isEmpty { ignoring = false }; return }
        if frames.isEmpty {
            if f.down.isEmpty { early = early.filter { f.time - $0.time < 0.1 } + [f]; return }
            pending = nil; clicked = false; scrolls = []; status = "Recording"
            frames = early.filter { f.time - $0.time < 0.1 }; early = []
        }
        frames.append(f)
        trail = frames
        ender?.invalidate()
        // Lifts can arrive over several frames, so wait briefly before ending.
        if f.down.isEmpty { ender = Timer.scheduledTimer(withTimeInterval: 0.18, repeats: false) { [weak self] _ in self?.end() } }
    }
    func scroll(_ s: Scroll) {
        if !frames.isEmpty { scrolls.append(s) }
        // Momentum continues after the fingers lift. Keep it with its take.
        else if var list = takes[step.id], var last = list.last, let t = last.frames.last?.time, s.time - t < 3 {
            last.scrolls.append(s); list[list.count - 1] = last; takes[step.id] = list
        }
    }
    func end() {
        ender?.invalidate()
        let done = frames; frames = []
        guard !done.isEmpty else { return }
        let most = done.map { $0.down.count }.max() ?? 0
        if clicked || (step.fingers > 1 && most < 2) { status = "Waiting for your fingers"; return }
        let bad = problem(done, step, pad.0, pad.1)
        let take = Take(frames: done, scrolls: scrolls, note: bad ?? "", kept: false)
        if let bad { pending = take; status = bad } else { add(take) }
        if NSApp != nil { NSApp.activate(ignoringOtherApps: true) }
    }
    func add(_ t: Take) { takes[step.id, default: []].append(t); pending = nil; status = full ? "Done" : "Saved"; save() }
    func keep() { if var t = pending { t.kept = true; add(t) } }
    func remove() { if pending != nil { pending = nil; status = "Removed" } else if !good.isEmpty { takes[step.id]!.removeLast(); status = "Removed"; save() }; trail = [] }
    func go(_ to: Int) {
        guard steps.indices.contains(to) else { return }
        save(); index = to; pending = nil; trail = []; frames = []; early = []; ender?.invalidate()
        ignoring = !live.isEmpty; status = full ? "Done" : "Waiting for your fingers"
    }
    func save() {
        guard let file else { return }
        let v = ProcessInfo.processInfo.operatingSystemVersionString
        let all = Saved(macOS: v, padWidth: pad.0, padHeight: pad.1, sender: sender, takes: takes)
        do { try JSONEncoder().encode(all).write(to: file, options: .atomic); try text(takes).write(to: file.deletingPathExtension(), atomically: true, encoding: .utf8) } catch { status = "Couldn't save: \(error.localizedDescription)" }
    }
    func load() {
        guard let file, let data = try? Data(contentsOf: file) else { return }
        if let s = try? JSONDecoder().decode(Saved.self, from: data) { takes = s.takes; index = steps.firstIndex { (takes[$0.id] ?? []).count < 3 } ?? 0; status = full ? "Done" : status }
        else { try? FileManager.default.moveItem(at: file, to: file.appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970))")) }
    }
}

// The format that tests/real_touches_tests.blood reads.
func text(_ takes: [String: [Take]]) -> String {
    var out = ""
    for s in steps { for t in takes[s.id] ?? [] {
        guard let zero = t.frames.first?.time else { continue }
        func ms(_ v: Double) -> String { String(format: "%.1f", (v - zero) * 1000) }
        var rows = t.frames.map { f in (f.time, ([ms(f.time)] + f.fingers.map { "\($0.id),\($0.slot),\(String(format: "%.4f,%.4f", $0.x, $0.y)),\($0.mask),\($0.touching ? 1 : 0)" }).joined(separator: " ")) }
        rows += t.scrolls.map { ($0.time, "scroll \(ms($0.time)) \($0.dx) \($0.dy) \($0.phase) \($0.momentum)") }
        out += "gesture \(s.id)\n" + rows.sorted { $0.0 < $1.0 }.map { $0.1 + "\n" }.joined()
    } }
    return out
}

// MARK: Window

struct Pad: View {
    @ObservedObject var m: Model
    let colors: [Color] = [.blue, .orange, .green, .pink, .purple]
    var body: some View {
        Canvas { c, size in
            var slots: [Int] = []
            func color(_ s: Int) -> Color { if !slots.contains(s) { slots.append(s) }; return colors[slots.firstIndex(of: s)! % colors.count] }
            var last: [Int: CGPoint] = [:]
            for f in m.trail { for p in f.down {
                let q = CGPoint(x: p.x * size.width, y: p.y * size.height)
                if let o = last[p.slot] { var l = Path(); l.move(to: o); l.addLine(to: q); c.stroke(l, with: .color(color(p.slot).opacity(0.6)), style: .init(lineWidth: 4, lineCap: .round)) }
                last[p.slot] = q
            } }
            for p in m.live { c.fill(Path(ellipseIn: CGRect(x: p.x * size.width - 16, y: p.y * size.height - 16, width: 32, height: 32)), with: .color(color(p.slot))) }
        }
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.primary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.primary.opacity(0.15)))
        .aspectRatio(m.pad.0 / m.pad.1, contentMode: .fit)
    }
}

struct Main: View {
    @ObservedObject var m: Model
    var finished: Int { steps.filter { (m.takes[$0.id] ?? []).count >= 3 }.count }
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                Text("\(finished) of \(steps.count) done").font(.headline).monospacedDigit()
                ForEach(blocks.indices, id: \.self) { b in
                    let mine = steps.indices.filter { steps[$0].block == b }
                    VStack(alignment: .leading, spacing: 5) {
                        Text(blocks[b]).fontWeight(m.step.block == b ? .semibold : .regular).foregroundStyle(m.step.block == b ? .primary : .secondary)
                        HStack(spacing: 4) { ForEach(mine, id: \.self) { i in
                            Circle().fill((m.takes[steps[i].id] ?? []).count >= 3 ? Color.green : Color.primary.opacity(0.15)).frame(width: 9, height: 9)
                                .overlay(Circle().stroke(i == m.index ? Color.accentColor : .clear, lineWidth: 2).padding(-3))
                                .contentShape(Rectangle()).onTapGesture { m.go(i) }.help(steps[i].title)
                        } }
                    }
                }
                Spacer()
            }.padding(22).frame(width: 190, alignment: .leading).background(Color.primary.opacity(0.03))
            VStack(spacing: 14) {
                VStack(spacing: 6) {
                    Text(m.step.title).font(.system(size: 32, weight: .semibold))
                    Text(m.step.how).font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }.frame(height: 92)
                Pad(m: m).frame(maxHeight: 340)
                HStack(spacing: 12) { ForEach(0..<3, id: \.self) { i in
                    Image(systemName: i < m.good.count ? "checkmark.circle.fill" : "\(i + 1).circle").font(.system(size: 28))
                        .foregroundStyle(i < m.good.count ? Color.green : Color.secondary)
                } }
                Text(m.status).font(.title3).foregroundStyle(m.pending == nil ? Color.primary : Color.orange).frame(height: 24)
                HStack(spacing: 12) {
                    Button("Back  ←") { m.go(m.index - 1) }.disabled(m.index == 0)
                    Button("Remove last  ⌫") { m.remove() }.disabled(m.pending == nil && m.good.isEmpty)
                    Button("Keep anyway  K") { m.keep() }.disabled(m.pending == nil)
                    Button("Skip  S") { m.go(m.index + 1) }.disabled(m.full || m.index == steps.count - 1)
                    Button("Next  ↩") { m.go(m.index + 1) }.disabled(!m.full || m.index == steps.count - 1).buttonStyle(.borderedProminent)
                }.controlSize(.large).focusable(false)
            }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
        }.frame(width: 960, height: 660)
    }
}

// MARK: Trackpad events

typealias Copy = @convention(c) (CGEvent) -> Unmanaged<CFTypeRef>?
typealias Kids = @convention(c) (CFTypeRef) -> Unmanaged<CFArray>?
typealias Kind = @convention(c) (CFTypeRef) -> UInt32
typealias Whole = @convention(c) (CFTypeRef, UInt32) -> Int
typealias Real = @convention(c) (CFTypeRef, UInt32) -> Double
typealias Sender = @convention(c) (CFTypeRef) -> UInt64
func find<T>(_ n: String, _: T.Type) -> T? { dlsym(UnsafeMutableRawPointer(bitPattern: -2), n).map { unsafeBitCast($0, to: T.self) } }
let copyHID = find("CGEventCopyIOHIDEvent", Copy.self), children = find("IOHIDEventGetChildren", Kids.self), kindOf = find("IOHIDEventGetType", Kind.self)
let whole = find("IOHIDEventGetIntegerValue", Whole.self), real = find("IOHIDEventGetFloatValue", Real.self), senderOf = find("IOHIDEventGetSenderID", Sender.self)
let model = Model()
var port: CFMachPort?

func padSize(_ id: UInt64) -> (Double, Double)? {
    let s = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(id)); guard s != 0 else { return nil }
    defer { IOObjectRelease(s) }
    func get(_ k: String) -> Double? { (IORegistryEntrySearchCFProperty(s, kIOServicePlane, k as CFString, nil, IOOptionBits(kIORegistryIterateRecursively)) as? NSNumber).map { $0.doubleValue / 100 } }
    guard let w = get("Sensor Surface Width"), let h = get("Sensor Surface Height"), w > h, h > 0 else { return nil }
    return (w, h)
}
func read(_ e: CGEvent) {
    guard let copyHID, let children, let kindOf, let whole, let real, let hid = copyHID(e)?.takeRetainedValue(), kindOf(hid) == 11, whole(hid, 0xb0019) == 0 else { return }
    if let id = senderOf?(hid), id != 0, id != model.sender { model.sender = id; if let p = padSize(id) { model.pad = p } }
    var fingers: [Finger] = []
    if let list = children(hid)?.takeUnretainedValue() as? [CFTypeRef] {
        for t in list where kindOf(t) == 11 && whole(t, 0xb0019) == 0 {
            fingers.append(Finger(id: whole(t, 0xb0006), slot: whole(t, 0xb0005), x: real(t, 0xb0000), y: real(t, 0xb0001), mask: whole(t, 0xb0007), touching: whole(t, 0xb0009) != 0, kind: whole(t, 0xb0004)))
        }
    }
    // Only transducer type 2 is a finger; keep that rule the same as siphon's.
    fingers = fingers.filter { $0.kind == 2 }
    model.feed(Frame(time: Double(e.timestamp) / 1e9, mask: whole(hid, 0xb0007), fingers: fingers))
}
let onEvent: CGEventTapCallBack = { _, type, event, _ in
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { if let port { CGEvent.tapEnable(tap: port, enable: true) }; model.frames = []; model.ignoring = true; model.status = "macOS paused the recorder. Lift your hand and repeat that one." }
    else if type.rawValue == 29 { read(event) }
    else if type == .scrollWheel {
        model.scroll(Scroll(time: Double(event.timestamp) / 1e9, dx: event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2), dy: event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1),
            phase: Int(event.getIntegerValueField(.scrollWheelEventScrollPhase)), momentum: Int(event.getIntegerValueField(.scrollWheelEventMomentumPhase))))
    }
    return Unmanaged.passUnretained(event)
}

// MARK: Self test: replay the first recordings, frame by frame

func selfTest(_ path: String) {
    var right = 0, wrong = 0
    for part in ("\n" + (try! String(contentsOfFile: path, encoding: .utf8))).components(separatedBy: "\ngesture ").dropFirst() {
        let lines = part.split(separator: "\n").filter { !$0.hasPrefix("scroll") }; let step = everyStep.first { $0.id == lines[0] }!
        let frames = lines.dropFirst().map { l -> Frame in let w = l.split(separator: " ")
            return Frame(time: Double(w[0])! / 1000, mask: 0, fingers: w.dropFirst().map { let v = $0.split(separator: ","); return Finger(id: Int(v[0])!, slot: Int(v[1])!, x: Double(v[2])!, y: Double(v[3])!, mask: Int(v[4])!, touching: v[5] == "1", kind: 2) }) }
        if let p = problem(frames, step, 124.8, 76.8) { wrong += 1; print("refused", step.id, p) } else { right += 1 }
    }
    print("accepted \(right) of \(right + wrong) recordings under their own name")
    // The whole flow: three good takes stop recording, a wrong one waits, removal works, saving round-trips.
    let m = Model(); m.file = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("touch-test-\(getpid()).json")
    func hand(_ n: Int, _ dx: Double, _ on: Bool, _ t: Double) -> Frame { Frame(time: t, mask: 0, fingers: (1...n).map { Finger(id: $0, slot: $0, x: 0.15 * Double($0) + 0.1 + dx, y: 0.5, mask: 0, touching: on, kind: 2) }) }
    func swipe(_ n: Int, _ t: Double) { for i in 0...10 { m.feed(hand(n, 0.02 * Double(i), true, t + Double(i) * 0.01)) }; m.feed(hand(n, 0.2, false, t + 0.11)); m.end() }
    swipe(4, 1); precondition(m.good.count == 1)
    swipe(3, 2); precondition(m.good.count == 1 && m.pending != nil)
    m.keep(); precondition(m.good.count == 2 && m.good[1].kept)
    m.remove(); precondition(m.good.count == 1)
    swipe(1, 3); precondition(m.good.count == 1 && m.pending == nil)
    swipe(4, 4); swipe(4, 5); swipe(4, 6); precondition(m.good.count == 3 && m.full)
    m.feed(hand(4, 0, true, 7)); m.go(1); m.feed(hand(4, -0.3, true, 7.1)); m.feed(hand(4, -0.3, false, 7.2)); m.end(); precondition(m.good.isEmpty && m.pending == nil && !m.ignoring)
    let again = Model(); again.file = m.file; again.load(); precondition(again.takes[steps[0].id]!.count == 3 && again.index == 1)
    let written = try! String(contentsOf: m.file!.deletingPathExtension(), encoding: .utf8); precondition(written.components(separatedBy: "gesture four-right").count == 4)
    try? FileManager.default.removeItem(at: m.file!); try? FileManager.default.removeItem(at: m.file!.deletingPathExtension())
    print("flow ok, \(steps.count) steps, \(Set(steps.map(\.id)).count) different names")
}

// MARK: Start

let args = CommandLine.arguments
if args.count > 2 && args[1] == "--test" { selfTest(args[2]); exit(0) }
let app = NSApplication.shared
app.setActivationPolicy(.regular)
guard let out = option("--out"), !steps.isEmpty, steps.count == (chosen?.count ?? steps.count) else {
    print("usage: touch-recorder --out FILE.txt [--only NAME,NAME]\nnames: " + everyStep.map(\.id).joined(separator: " ")); exit(2)
}
model.file = URL(fileURLWithPath: out + ".json"); model.load()
port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: (1 << 29) | (1 << CGEventType.scrollWheel.rawValue), callback: onEvent, userInfo: nil)
if let port { CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes); print("listening, \(model.file!.path)") }
else { model.status = "macOS won't let this window listen to the trackpad"; print("NO TAP") }
fflush(stdout)
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 660), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
window.title = "Touch Recorder"; window.contentView = NSHostingView(rootView: Main(m: model)); window.isReleasedWhenClosed = false
// Stay in view when a swipe switches Spaces or opens Mission Control.
window.level = .floating; window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
window.center(); window.makeKeyAndOrderFront(nil); app.activate(ignoringOtherApps: true)
final class Closer: NSObject, NSWindowDelegate { func windowWillClose(_: Notification) { model.save(); NSApp.terminate(nil) } }
let closer = Closer(); window.delegate = closer
NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .keyDown]) { e in
    if e.type == .leftMouseDown { model.clicked = true; return e }
    if e.modifierFlags.contains(.command) { if e.charactersIgnoringModifiers == "q" { model.save(); NSApp.terminate(nil) }; return e }
    switch e.keyCode {
    case 36, 49, 124: if model.full { model.go(model.index + 1) }
    case 123: model.go(model.index - 1)
    case 51: model.remove()
    case 40: model.keep()
    case 1: if !model.full { model.go(model.index + 1) }
    default: return e
    }
    return nil
}
app.run()
