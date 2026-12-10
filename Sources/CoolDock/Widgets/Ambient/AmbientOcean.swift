import AppKit
import CoreText
import SwiftUI

// Ocean: a Swift port of ascii-ocean (ocean.py). Big ASCII sea creatures drifting with marine snow and a passing
// school of fish. The jellyfish, manta and sea turtle, and the rendering approach, come from ascii-animals by drewdi
// and ascii-chrome-theme by Mukund Kapoor (both MIT). The world is in square px: each cell is CW × CH px, split
// into 2 × 4 subpixels (one per braille dot) for supersampling.

// MARK: - Widget (160 pt) and its square panel

struct AmbientOceanTile: View {
    let w: WidgetInstance
    @Environment(\.metrics) private var m
    @State private var sim = OceanSim()

    var body: some View {
        let look = OceanLook(w)
        Tile(width: w.kind.spec.width, fill: AnyShapeStyle(look.background)) {
            OceanCanvas(sim: sim, look: look, cell: m.u(2.6), zoom: 1.35, fps: 30)  // a short strip: bigger, edges may crop
        }
        .contentShape(Rectangle())
        .onTapGesture { Panels.shared.toggle(w.id) { AmbientOceanPanel(w: w) } }
        .help(OceanLook.creatureTitle(look.creature))
    }
}

private struct AmbientOceanPanel: View {
    let w: WidgetInstance
    @State private var sim = OceanSim()

    var body: some View {
        // Read live, so changing Customize while it's open restyles it.
        let look = OceanLook(AppStore.shared.widget(w.id) ?? w)
        OceanCanvas(sim: sim, look: look, cell: 4.2, zoom: 1, fps: 60)
            .frame(width: 400, height: 400)
            .background(look.background)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Settings from Customize.
struct OceanLook {
    var creature: String
    var style: String
    var colour: String  // "auto": the creature's own
    var backgroundName: String

    init(_ w: WidgetInstance) {
        creature = Ocean.creatures.contains(w.string("creature")) ? w.string("creature") : "jellyfish"
        style = Ocean.styles.contains(w.string("style")) ? w.string("style") : "dots"
        colour = w.string("colour")
        backgroundName = Ocean.backgrounds[w.string("background")] == nil ? "night" : w.string("background")
    }

    var background: Color { Ocean.backgrounds[backgroundName]!.color }

    static func creatureTitle(_ name: String) -> String {
        switch name {
        case "manta": return L("Manta Ray")
        case "turtle": return L("Sea Turtle")
        case "whale": return L("Humpback Whale")
        case "lionfish": return L("Lionfish")
        default: return L("Jellyfish")
        }
    }
}

/// The running simulation; advanced while drawing (not observed, so it never triggers a redraw itself).
final class OceanSim {
    private(set) var creature: OceanSwimmer?
    private var acc = 0.0
    private var last: Double?

    /// Steps the physics to `t` on a fixed 60 Hz clock, as ocean.py does, then rasterizes a frame.
    func frame(t: Double, cols: Int, rows: Int, zoom: Double, look: OceanLook) -> OceanFrame {
        if creature?.name != look.creature { creature = Ocean.make(look.creature); last = nil }
        let c = creature!
        let S = Ocean.size(Double(cols) * Ocean.CW, Double(rows) * Ocean.CH, c) * zoom
        if last == nil {
            for _ in 0..<150 { c.step(Ocean.STEP, S) }  // settle the tentacles before the first frame
        } else if let last {
            acc += min(0.1, max(0, t - last))
            var steps = 0
            while acc >= Ocean.STEP && steps < Ocean.MAX_STEPS {
                c.step(Ocean.STEP, S)
                acc -= Ocean.STEP
                steps += 1
            }
            if steps == Ocean.MAX_STEPS { acc = 0 }
        }
        last = t
        return Ocean.frame(c, cols: cols, rows: rows, style: look.style, colour: look.colour == "auto" || look.colour.isEmpty ? c.colour : look.colour,
                           background: look.backgroundName, zoom: zoom)
    }
}

struct OceanCanvas: View {
    let sim: OceanSim
    let look: OceanLook
    /// Cell width in points; cells are twice as tall.
    let cell: CGFloat
    /// Creature size relative to ocean.py's.
    let zoom: Double
    let fps: Double

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / fps, paused: ReferenceScene.isActive)) { ctx in
            let t = ReferenceScene.date(ctx.date).timeIntervalSinceReferenceDate
            Canvas { g, size in
                let cols = max(1, Int(size.width / cell)), rows = max(1, Int(size.height / (2 * cell)))
                let f = sim.frame(t: t, cols: cols, rows: rows, zoom: zoom, look: look)
                let origin = CGPoint(x: (size.width - CGFloat(cols) * cell) / 2, y: (size.height - CGFloat(rows) * 2 * cell) / 2)
                Ocean.paint(f, in: g, origin: origin, cell: cell)
            }
        }
    }
}

// MARK: - Constants and helpers

enum Ocean {
    static let TAU = Double.pi * 2
    static let CW = 8.0, CH = 16.0, SUB = 4.0  // px per cell; subpixels are SUB × SUB px, 2 across and 4 down
    static let STEP = 1.0 / 60, MAX_STEPS = 4
    static let SNOW_AREA = 9000.0  // px² of water per speck of marine snow
    static let M32 = 0xFFFF_FFFF

    struct RGB: Equatable {
        var r, g, b: Double
        init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }
        var color: Color { Color(.sRGB, red: r / 255, green: g / 255, blue: b / 255) }
        var packed: Int { Int(r) << 16 | Int(g) << 8 | Int(b) }
        var luma: Double { 0.3 * r + 0.59 * g + 0.11 * b }
    }

    static let styles = ["glyph", "lit", "dots"]
    static let creatures = ["jellyfish", "manta", "turtle", "whale", "lionfish"]
    static let colours: [String: (RGB, RGB)] = [  // creature colours, name: (deep, bright)
        "pink": (RGB(150, 40, 120), RGB(255, 190, 235)),
        "teal": (RGB(10, 110, 104), RGB(150, 245, 228)),
        "blue": (RGB(36, 104, 200), RGB(156, 210, 255)),
        "violet": (RGB(96, 52, 190), RGB(214, 176, 255)),
        "amber": (RGB(130, 84, 30), RGB(250, 205, 120)),
        "coral": (RGB(170, 50, 40), RGB(255, 180, 150)),
        "slate": (RGB(44, 70, 120), RGB(176, 200, 235)),
    ]
    static let backgrounds: [String: RGB] = [
        "paper": RGB(246, 246, 243), "sand": RGB(236, 226, 204), "black": RGB(0, 0, 0), "night": RGB(6, 8, 16), "ocean": RGB(4, 28, 46),
    ]
    static let SNOW_INK = (RGB(96, 104, 120), RGB(214, 222, 236))  // neutral, so the creature stands out
    static let SCHOOL_INK = (RGB(70, 92, 110), RGB(200, 222, 236))  // silver fish
    static let RAMP = Array("`'.:;tos%X$8@")
    static let SPARKLES = [RGB(255, 255, 255), RGB(228, 246, 255), RGB(200, 244, 255)]
    static let BIT = [[0x01, 0x08], [0x02, 0x10], [0x04, 0x20], [0x40, 0x80]]  // braille dot of subpixel [y][x]
    static let THRESH: [[Double]] = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]].map { $0.map { ($0 + 0.5) / 16 } }

    /// Port of the upstream Math.imul hash → [0, 1); stable, so textures don't flicker.
    static func hash3(_ x: Double, _ y: Double, _ z: Double) -> Double { hash3(Int(x), Int(y), Int(z)) }
    static func hash3(_ x: Int, _ y: Int, _ z: Int) -> Double {
        var h = ((x &* 374_761_393) ^ (y &* 668_265_263) ^ (z &* 1_442_695_041)) & M32
        h = ((h ^ (h >> 13)) &* 1_274_126_177) & M32
        return Double(h ^ (h >> 16)) / 4_294_967_296
    }

    static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double { v < lo ? lo : v > hi ? hi : v }
    static func frac(_ x: Double) -> Double { x - x.rounded(.down) }
    /// Python's `%`: the result takes the divisor's sign.
    static func pmod(_ a: Double, _ b: Double) -> Double { a - b * (a / b).rounded(.down) }

    static func smoothstep(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
        let t = clamp((x - e0) / (e1 - e0), 0, 1)
        return t * t * (3 - 2 * t)
    }

    static func mix(_ a: RGB, _ b: RGB, _ f: Double) -> RGB {
        func c(_ x: Double, _ y: Double) -> Double { clamp((x + (y - x) * f + 0.5).rounded(.towardZero), 0, 255) }
        return RGB(c(a.r, b.r), c(a.g, b.g), c(a.b, b.b))
    }

    /// Distance from (px, py) to segment a-b, and how far along it (0-1) the nearest point is.
    static func toSegment(_ px: Double, _ py: Double, _ ax: Double, _ ay: Double, _ bx: Double, _ by: Double) -> (Double, Double) {
        let sx = bx - ax, sy = by - ay
        let l2 = sx * sx + sy * sy
        let t = clamp(((px - ax) * sx + (py - ay) * sy) / (l2 == 0 ? 1 : l2), 0, 1)
        return (hypot(px - ax - sx * t, py - ay - sy * t), t)
    }

    /// Shortest signed turn from a to b.
    static func angleDiff(_ a: Double, _ b: Double) -> Double { pmod(b - a + .pi, TAU) - .pi }

    static func make(_ name: String) -> OceanSwimmer {
        switch name {
        case "manta": return OceanManta()
        case "turtle": return OceanTurtle()
        case "whale": return OceanWhale()
        case "lionfish": return OceanLionfish()
        default: return OceanJelly()
        }
    }

    static func size(_ W: Double, _ H: Double, _ c: OceanSwimmer) -> Double { min(0.7 * H, 0.8 * W) * c.scale }
}

/// What a sample hits: brightness, glyphs to texture it with, and whether it is lit material.
typealias OceanMat = (v: Double, g: String, lit: Bool)

// MARK: - Grid

/// Per-cell coverage, accumulated from subpixel samples; styles turn it into glyphs.
final class OceanGrid {
    let cols: Int, rows: Int
    var cov: [Int], dots: [Int], lit: [Int], n: [Int]  // bitmasks, counts
    var sum: [Double], hint: [String], key: [Int]
    var who: [Int], layer = 0  // which layer (snow, school, creature) last drew each cell

    init(_ cols: Int, _ rows: Int) {
        let n = cols * rows
        self.cols = cols
        self.rows = rows
        cov = Array(repeating: 0, count: n); dots = cov; lit = cov; self.n = cov
        sum = Array(repeating: 0, count: n); hint = Array(repeating: "", count: n); key = cov; who = cov
    }

    /// A point feature (tentacle, frill, speck): always lights its braille dot.
    func mark(_ x: Double, _ y: Double, _ v: Double, _ hint: String) {
        let gx = Int((x / Ocean.SUB).rounded(.down)), gy = Int((y / Ocean.SUB).rounded(.down))
        let c = gx >> 1, r = gy >> 2
        guard 0 <= c, c < cols, 0 <= r, r < rows else { return }
        let i = r * cols + c, b = Ocean.BIT[gy & 3][gx & 1]
        cov[i] |= b
        dots[i] |= b
        sum[i] += v
        n[i] += 1
        self.hint[i] = hint
        key[i] = ((c &* 73_856_093) ^ (r &* 19_349_663)) & Ocean.M32
        who[i] = layer
    }

    func line(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ v: Double) {
        let a = Ocean.pmod(atan2(y1 - y0, x1 - x0), .pi)
        let glyph = a < .pi / 8 || a >= 7 * .pi / 8 ? "-" : a < 3 * .pi / 8 ? "\\" : a < 5 * .pi / 8 ? "|" : "/"
        let steps = max(1, Int((hypot(x1 - x0, y1 - y0) / (Ocean.SUB * 0.7)).rounded(.up)))
        for s in 1...steps {
            let f = Double(s) / Double(steps)
            mark(x0 + (x1 - x0) * f, y0 + (y1 - y0) * f, v, glyph)
        }
    }

    /// Sample every subpixel within reach; box = (u min, u max, |v| max) in body units lets whole cells that can't hit be skipped.
    func shape(_ x0: Double, _ y0: Double, _ heading: Double, _ S: Double, _ reach: Double,
               _ sample: (Double, Double) -> OceanMat?, box: (Double, Double, Double)? = nil) {
        let CW = Ocean.CW, CH = Ocean.CH, SUB = Ocean.SUB
        let hc = cos(heading) / S, hs = sin(heading) / S
        let R = reach * S, g = CW * 0.9 / S
        let m = 0.5 * hypot(CW, CH) / S  // half a cell's diagonal
        let b = box ?? (-reach, reach, reach)
        let bu0 = b.0 - m, bu1 = b.1 + m, bv = b.2 + m
        let r0 = max(0, Int(((y0 - R) / CH).rounded(.down))), r1 = min(rows - 1, Int(((y0 + R) / CH).rounded(.down)))
        let c0 = max(0, Int(((x0 - R) / CW).rounded(.down))), c1 = min(cols - 1, Int(((x0 + R) / CW).rounded(.down)))
        guard r0 <= r1, c0 <= c1 else { return }
        for r in r0...r1 {
            for c in c0...c1 {
                let dx = (Double(c) + 0.5) * CW - x0, dy = (Double(r) + 0.5) * CH - y0
                let u = dx * hc + dy * hs, v = dy * hc - dx * hs
                if u < bu0 || u > bu1 || abs(v) > bv { continue }
                let i = r * cols + c
                var got = 0  // 0 none yet, 1 a soft hit, 2 a lit hit
                for sy in 0..<4 {
                    let gy = 4 * r + sy
                    let dy = (Double(gy) + 0.5) * SUB - y0
                    let bits = Ocean.BIT[sy], th = Ocean.THRESH[gy & 3]
                    for sx in 0..<2 {
                        let gx = 2 * c + sx
                        let dx = (Double(gx) + 0.5) * SUB - x0
                        let u = dx * hc + dy * hs, v = dy * hc - dx * hs
                        guard let res = sample(u, v) else { continue }
                        cov[i] |= bits[sx]
                        if res.v > th[gx & 3] { dots[i] |= bits[sx] }  // ordered dither: brighter material lights more dots
                        sum[i] += res.v
                        n[i] += 1
                        let isLit = res.lit ? 1 : 0
                        lit[i] += isLit
                        if got < 1 + isLit {  // glyph texture anchored to the body, so it rides along
                            got = 1 + isLit
                            hint[i] = res.g
                            who[i] = layer
                            key[i] = Int(Ocean.hash3((u / g + 0.5).rounded(.down), (v / g + 0.5).rounded(.down), 1) * Double(Ocean.M32))
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Swimmers

/// Shared motion: a stroke gives thrust, the heading eases toward a course that changes every so often, plus a slow
/// wander; the camera follows.
class OceanSwimmer {
    var name: String { "" }
    var rate: Double { 0.42 }  // stroke Hz
    var scale: Double { 1 }
    var lead: Double { 0 }  // camera lead, s
    var colour: String { "teal" }
    var center: Double { 0 }  // body u (along the heading) kept at the middle of the screen
    var reach: Double { .pi }  // how far from straight up a course may point; pi = any direction

    var x = 0.0, y = 0.0, vx = 0.0, vy = 0.0  // body, world px
    var cx = 0.0, cy = 0.0, cvx = 0.0, cvy = 0.0  // camera
    var svx = 0.0, svy = 0.0  // velocity averaged over a few seconds, for the camera's lead
    var course = 0.0, target = 0.0, nextTurn = 0.0
    var heading = 0.0, spin = 0.0, phase = 0.0, t = 0.0

    init() {
        course = -.pi / 2 + Double.random(in: -reach...reach)
        target = course
        nextTurn = Double.random(in: 8...16)
        heading = course
    }

    /// A fresh direction, clearly different from the current one.
    func newCourse() -> Double {
        while true {
            let c = -.pi / 2 + Double.random(in: -reach...reach)
            if abs(Ocean.angleDiff(course, c)) > 0.7 { return c }
        }
    }

    /// Update the pose for `phase`; return forward thrust, px/s².
    func stroke(_ S: Double) -> Double { 0 }
    func after(_ dt: Double, _ S: Double) {}
    func draw(_ g: OceanGrid, _ ox: Double, _ oy: Double, _ S: Double) {}

    /// Turn toward the course; return the share of a stroke that moves it across the screen.
    func steer(_ t: Double, _ dt: Double) -> Double {
        if t > nextTurn {
            target = newCourse()
            nextTurn = t + Double.random(in: 12...24)
        }
        course += Ocean.clamp(Ocean.angleDiff(course, target) * 0.4, -0.25, 0.25) * dt
        let want = course + 0.3 * sin(t * 0.11) + 0.15 * sin(t * 0.27 + 1.7)
        spin += (0.5 * Ocean.angleDiff(heading, want) - 1.4 * spin) * dt
        heading += spin * dt
        return 1
    }

    func step(_ dt: Double, _ S: Double) {
        t += dt
        phase += dt * Ocean.TAU * rate * (1 + 0.08 * sin(t * 0.07))  // a beat that drifts a little
        let thrust = stroke(S) * steer(t, dt)
        // Water: light drag along the body, so it glides; heavy drag across it, so it carves its turns.
        let hc = cos(heading), hs = sin(heading)
        var fwd = vx * hc + vy * hs, lat = vy * hc - vx * hs
        fwd += (thrust - fwd) * dt
        lat -= lat * min(1, 4 * dt)
        vx = fwd * hc - lat * hs
        vy = fwd * hs + lat * hc
        x += vx * dt
        y += vy * dt
        // Camera on a soft spring, aimed ahead by the averaged velocity.
        let k = min(1, 0.4 * dt)
        svx += (vx - svx) * k
        svy += (vy - svy) * k
        cvx += ((x + svx * lead - cx) * 0.6 - 1.5 * cvx) * dt
        cvy += ((y + svy * lead - cy) * 0.6 - 1.5 * cvy) * dt
        cx += cvx * dt
        cy += cvy * dt
        after(dt, S)
    }
}

/// Seen side-on: back up, facing left or right and pitching a little. It turns round by yawing, foreshortening as it
/// faces the camera. course and target are pitches here (rad, - is nose up); yaw is 0 facing right, pi facing left.
class OceanSide: OceanSwimmer {
    override var reach: Double { 0.3 }
    var pitch = 0.0, yaw = 0.0, goal = 0.0, yawV = 0.0

    override init() {
        super.init()
        course = Double.random(in: -reach...reach)
        target = course
        pitch = course
        yaw = Bool.random() ? 0 : .pi
        goal = yaw
        heading = yaw == 0 ? pitch : .pi - pitch
    }

    override func steer(_ t: Double, _ dt: Double) -> Double {
        if t > nextTurn {  // a new pitch, and more often than not the other way round
            target = Double.random(in: -reach...reach)
            nextTurn = t + Double.random(in: 12...24)
            if Double.random(in: 0..<1) < 0.6 { goal = .pi - goal }
        }
        course += Ocean.clamp((target - course) * 0.4, -0.25, 0.25) * dt
        let want = course + reach * (0.4 * sin(t * 0.11) + 0.2 * sin(t * 0.27 + 1.7))
        spin += (0.5 * (want - pitch) - 1.4 * spin) * dt
        pitch += spin * dt
        yawV += (0.8 * (goal - yaw) - 1.8 * yawV) * dt  // critically damped
        yaw += yawV * dt
        let cy = cos(yaw), cp = cos(pitch), sp = sin(pitch)
        heading = atan2(sp, cy * cp)  // where it is going, as seen on screen
        return hypot(cy * cp, sp)  // side-on it crosses the screen; mid-turn it mostly doesn't
    }

    /// (screen angle, scale along the body): negative scale mirrors it to face left.
    func pose() -> (Double, Double) {
        var k = cos(yaw)
        k = (k < 0 ? -1 : 1) * max(abs(k), 0.3)  // end-on it still reads as a body
        return (pitch * k, k)
    }

    func at(_ X: Double, _ Y: Double, _ S: Double, _ u: Double, _ v: Double) -> (Double, Double) {
        let (a, k) = pose()
        let u = u * k
        return (X + (u * cos(a) - v * sin(a)) * S, Y + (u * sin(a) + v * cos(a)) * S)
    }

    func shape(_ g: OceanGrid, _ X: Double, _ Y: Double, _ S: Double, _ reach: Double,
               _ body: @escaping (Double, Double) -> OceanMat?, _ box: (Double, Double, Double)) {
        let (a, k) = pose()
        g.shape(X, Y, a, S, reach, { u, v in body(u / k, v) }, box: (min(box.0 * k, box.1 * k), max(box.0 * k, box.1 * k), box.2))
    }

    func line(_ g: OceanGrid, _ a: (Double, Double), _ b: (Double, Double), _ v: Double) { g.line(a.0, a.1, b.0, b.1, v) }
}

private let CONTRACT = 0.35  // jelly: contraction takes 35% of the beat, the rest is a long relax
private let U0 = -0.04  // where the bell's margin sits, body units

/// (u, v, segment length, segments) for each strand: 8 thin tentacles, then 4 oral arms.
private func roots(_ sq: Double) -> [(Double, Double, Double, Int)] {
    let b = 0.3 * (1 - 0.2 * sq)
    var out: [(Double, Double, Double, Int)] = []
    for n in 0..<8 {
        out.append((U0 - 0.02, (Double(n) / 7 - 0.5) * 2 * b * 0.6, 1.2 * (0.75 + 0.35 * Ocean.hash3(1, n, 4)) / 14, 14))
    }
    for n in 0..<4 {
        out.append((U0, (Double(n) / 3 - 0.5) * 0.11, 0.85 * (0.8 + 0.3 * Ocean.hash3(1, n, 7)) / 26, 26))
    }
    return out
}

/// A bell that pulses and coasts, trailing tentacles and frilly oral arms.
final class OceanJelly: OceanSwimmer {
    override var name: String { "jellyfish" }
    override var center: Double { -0.1 }  // just below the bell: tentacles may run off-screen, the bell must not
    override var colour: String { "pink" }
    override var reach: Double { 1.4 }  // seen side-on, so it never swims bell-down
    var squeeze = 0.0
    var chains: [(pts: [(Double, Double)], old: [(Double, Double)])]?
    var chainS = 0.0

    override func stroke(_ S: Double) -> Double {
        // Ease in to a squeeze, then a long eased relax; thrust follows the contraction as a soft hump.
        let p = Ocean.frac(phase / Ocean.TAU)
        if p < CONTRACT {
            squeeze = 0.5 - 0.5 * cos(.pi * p / CONTRACT)
            return 0.55 * S * pow(sin(.pi * p / CONTRACT), 2)
        }
        let q = (p - CONTRACT) / (1 - CONTRACT)
        squeeze = 0.5 + 0.5 * cos(.pi * q)
        return -0.06 * S * pow(sin(.pi * q), 2)
    }

    override func after(_ dt: Double, _ S: Double) {
        // Strands: Verlet points with water drag, a weak pull back to trailing straight behind, and a current that
        // ripples down them; then re-spaced root-to-tip so they never stretch.
        let hc = cos(heading), hs = sin(heading)
        func world(_ u: Double, _ v: Double) -> (Double, Double) { (x + (u * hc - v * hs) * S, y + (u * hs + v * hc) * S) }
        let strands = roots(squeeze)
        if chains == nil || chainS != S {
            chainS = S
            chains = strands.map { u, v, L, n in
                let pts = (0...n).map { world(u - Double($0) * L, v) }
                return (pts, pts)
            }
        }
        let damp = exp(-2 * dt), dt2 = dt * dt
        for (s, (u, v, L, n)) in strands.enumerated() {
            var pts = chains![s].pts, old = chains![s].old
            pts[0] = world(u, v)
            old[0] = pts[0]
            let seg = L * S
            for k in 1...n {
                let f = Double(k) / Double(n)
                let (px, py) = pts[k]
                let (rx, ry) = world(u - Double(k) * L, v * (1 - 0.3 * f))
                let pull = 3 * (1 - 0.75 * f)  // tips are floppier than roots
                let wave = 0.35 * S * f * sin(t * 0.9 - Double(k) * 0.3 + Double(s) * 1.3)
                let ax = (rx - px) * pull - hs * wave, ay = (ry - py) * pull + hc * wave
                let (ox, oy) = old[k]
                old[k] = (px, py)
                pts[k] = (px + (px - ox) * damp + ax * dt2, py + (py - oy) * damp + ay * dt2)
            }
            for k in 1...n {
                let (px, py) = pts[k - 1], (qx, qy) = pts[k]
                var d = hypot(qx - px, qy - py)
                if d == 0 { d = 1e-9 }
                pts[k] = (px + (qx - px) / d * seg, py + (qy - py) / d * seg)
            }
            chains![s] = (pts, old)
        }
    }

    override func draw(_ g: OceanGrid, _ ox: Double, _ oy: Double, _ S: Double) {
        let sq = squeeze, t = self.t
        let a = 0.32 * (1 + 0.14 * sq), b = 0.3 * (1 - 0.12 * sq), u0 = U0
        let frills = Array("{}~§")
        for (s, chain) in (chains ?? []).enumerated() {
            let pts = chain.pts, n = pts.count - 1
            if s < 8 {  // hair-thin tentacles
                for k in 1...n {
                    let (x0, y0) = pts[k - 1], (x1, y1) = pts[k]
                    g.line(x0 + ox, y0 + oy, x1 + ox, y1 + oy, 0.55 * (1 - 0.6 * Double(k) / Double(n)))
                }
                continue
            }
            for k in 1...n {  // oral arms: twisting ribbons, ruffled edges around a dim core
                let f = Double(k) / Double(n)
                let (x0, y0) = pts[k - 1], (x1, y1) = pts[k]
                var d = hypot(x1 - x0, y1 - y0)
                if d == 0 { d = 1e-9 }
                let w = 0.055 * S * (1 - 0.5 * f) * cos(f * 9 + Double(s) * 1.3 + t * 0.6) / d
                let nx = (y0 - y1) * w, ny = (x1 - x0) * w
                let x = x1 + ox, y = y1 + oy
                g.mark(x, y, 0.5 * (1 - 0.4 * f), k % 3 != 0 ? ":" : "|")
                for side in [-1.0, 1] {
                    g.mark(x + nx * side, y + ny * side, 0.8 * (1 - 0.4 * f), String(frills[(k + s + (side > 0 ? 1 : 0)) % 4]))
                }
            }
        }

        // The bell, lit from within, in a faint halo that glows softly with each pulse.
        let flash = sq * sq * (3 - 2 * sq)
        let light = 0.8 + 0.08 * sq + 0.25 * flash
        let h2 = pow(1.3 * (1 + 0.18 * flash), 2)
        let halo: OceanMat = (0.12 + 0.15 * flash, ".", false)
        let lobe: OceanMat = (min(1, 0.85 * light), "o", true), rim: OceanMat = (min(1, 0.95 * light), ":;", true)
        let dot: OceanMat = (min(1, light), ".'", true), rib: OceanMat = (min(1, 0.85 * light), "|", true)

        g.shape(x + ox, y + oy, heading, S, 0.6, { u, v in
            let du = (u - u0) / a, dv = v / b
            let r2 = du * du + dv * dv
            let margin = u0 - 0.04 * dv * dv
            if r2 > 1 || u < margin {  // scalloped lobes hanging just off the margin, else halo
                if abs(dv) <= 1 && margin - 0.04 <= u && u <= margin && u > margin - 0.04 * sin(Ocean.frac((dv + 1) * 5.5) * .pi) {
                    return lobe
                }
                return r2 < h2 && u > u0 - 0.08 ? halo : nil
            }
            if r2 > 0.7744 { return rim }  // 0.88²
            if du > 0.3 {  // a dusting of white dots over the crown
                let gu = (du * 11 + 0.5).rounded(.down), gv = (dv * 13 + 0.5).rounded(.down)
                if pow(du * 11 - gu, 2) + pow(dv * 13 - gv, 2) < 0.1024 && Ocean.hash3(gu, gv, 1) > 0.45 { return dot }
            }
            if r2 > 0.1225 && Ocean.frac(atan2(dv, du) / .pi * 6) < 0.1 { return rib }  // radial ribs
            let m = Ocean.clamp(du, 0, 1)
            return (min(1, (0.4 + 0.45 * m) * (0.75 + 0.25 * max(m, r2)) * light), " .", true)
        })
    }
}

/// Seen from below as it glides overhead: a broad diamond of wing that flies by undulation, a pale spotted belly,
/// five pairs of gill slits, a wide mouth between unrolled cephalic fins, dusky margins and a whip of a tail.
final class OceanManta: OceanSwimmer {
    override var name: String { "manta" }
    override var rate: Double { 0.3 }
    override var scale: Double { 1.25 }
    override var lead: Double { 2.5 }
    override var center: Double { -0.1 }
    override var colour: String { "slate" }

    override func stroke(_ S: Double) -> Double { S * (0.1 + 0.08 * pow(0.5 + 0.5 * sin(phase), 2)) }

    override func draw(_ g: OceanGrid, _ ox: Double, _ oy: Double, _ S: Double) {
        let ph = phase
        let head = heading + 0.03 * sin(ph)
        let bank = Ocean.clamp(spin * 0.3, -0.06, 0.06)  // it banks a little into its turns
        let hc = cos(head), hs = sin(head)
        let X = x + ox, Y = y + oy
        func at(_ u: Double, _ v: Double) -> (Double, Double) { (X + (u * hc - v * hs) * S, Y + (u * hs + v * hc) * S) }

        let a = at(-0.24, 0), b = at(-0.62, 0.04 * sin(ph - 1.5))
        g.line(a.0, a.1, b.0, b.1, 0.4)
        let light = 0.85 + 0.15 * cos(ph)
        let dark: OceanMat = (0.25, "%#", true), slit: OceanMat = (0.2, "|", true), edge: OceanMat = (min(1, 0.85 * light), ":;", true)

        g.shape(X, Y, head, S, 0.6, { u, v in
            let av = abs(v)
            if av > 0.5 || !(-0.33 < u && u < 0.31) { return nil }  // outside the wing's bounding box
            if pow((u - 0.23) / 0.075, 2) + pow((av - 0.075) / 0.02, 2) <= 1 { return dark }  // cephalic fins
            if 0.17 < u && u < 0.195 && av < 0.06 { return dark }  // the wide mouth between them
            let q0 = min(1, av / 0.5)  // wing wave: the outer wing lifts later and higher
            let lift = (sin(ph - q0 * 1.6) * 0.22 + (v > 0 ? bank : -bank)) * Ocean.smoothstep(0.1, 1, q0)
            let q = av / (1 - lift * lift / 0.22) / 0.5
            if q > 1 { return nil }
            let lead = 0.2 * (1 - pow(q, 1.5)) - 0.06 * q  // leading edge curves back, trailing edge straighter
            let trail = -0.26 * pow(1 - q, 0.9) - 0.06 * q
            let du = u - lift * 0.08
            if du > lead || du < trail { return nil }
            if 0.05 < av && av < 0.11 && -0.03 < u && u < 0.13 {  // five pairs of gill slits, shorter toward the tail
                let i = ((0.11 - u) / 0.03).rounded(.toNearestOrEven)
                if i < 5 && abs(u - 0.11 + 0.03 * i) < 0.006 && av < 0.11 - 0.006 * i { return slit }
            }
            if av < 0.14 && -0.2 < u && u < 0.04 {  // belly spots, unique to each manta
                let gu = u / 0.035, gv = v / 0.035
                let cu = gu.rounded(.down), cv = gv.rounded(.down)
                if Ocean.hash3(cu, cv, 5) > 0.8 && pow(gu - cu - 0.5, 2) + pow(gv - cv - 0.5, 2) < 0.06 { return dark }
            }
            if q > 0.8 || du - trail < 0.02 { return q > 0.9 ? dark : (0.45, ":", true) }  // dusky margins
            if lead - du < 0.03 { return edge }  // lit edge where the wing curls toward the light
            return (min(1, (0.75 + 0.2 * max(0, -lift)) * light), ".:", true)
        }, box: (-0.33, 0.31, 0.5))
    }
}

/// Turtle flipper angle (0 straight out, + swept back): a slow power stroke, then a quicker recovery, both eased.
private func sweep(_ phase: Double) -> Double {
    let p = Ocean.frac(phase / Ocean.TAU)
    let e = 0.5 - 0.5 * cos(.pi * (p < 0.6 ? p / 0.6 : (p - 0.6) / 0.4))
    return p < 0.6 ? -0.35 + 1.45 * e : 1.1 - 1.45 * e
}

/// Seen from above: a teardrop carapace of scutes, a scaled head, long front flippers rowing in slow power strokes,
/// and small rear flippers that steer.
final class OceanTurtle: OceanSwimmer {
    override var name: String { "turtle" }
    override var rate: Double { 0.3 }
    override var lead: Double { 2.5 }
    override var colour: String { "amber" }

    override func stroke(_ S: Double) -> Double {
        let p = Ocean.frac(phase / Ocean.TAU)
        return S * (0.03 + 0.14 * (p < 0.6 ? pow(sin(p / 0.6 * .pi), 2) : 0))  // power, then glide
    }

    override func draw(_ g: OceanGrid, _ ox: Double, _ oy: Double, _ S: Double) {
        let a = sweep(phase)
        let tipU = 0.12 - sin(a) * 0.42, tipV = 0.16 + cos(a) * 0.42
        let rears = [-1.0, 1].map { side -> (Double, Double) in  // the one on the inside of a turn swings out
            let rear = 0.6 + 0.25 * sin(phase + 1) - Ocean.clamp(side * spin * 2.5, -0.5, 0.5)
            return (-0.2 - sin(rear) * 0.14, 0.1 + cos(rear) * 0.14)
        }
        let rearU = min(rears[0].0, rears[1].0), rearV = max(rears[0].1, rears[1].1)
        let minW = Ocean.CW * 0.5 / S
        let light = 0.9 + 0.1 * cos(phase)
        let seam: OceanMat = (0.15, "#%", true), rim: OceanMat = (0.45, ":;", true), skinDark: OceanMat = (0.3, "%#", true)
        let scute: OceanMat = (0.65 * light, ".:", true), ring: OceanMat = (0.75 * light, ":", true), scuteLight: OceanMat = (0.9 * light, ". ", true)
        let skin: OceanMat = (0.6 * light, ".:", true)
        let m = max(minW, 0.077)  // flipper bounding boxes, for a cheap reject before the distance maths
        let fb = (min(0.12, tipU) - m, max(0.12, tipU) + m, min(0.13, tipV) - m, max(0.13, tipV) + m)
        let rb = (rearU - m, -0.2 + 0.14 + m, 0.1 - 0.14 - m, rearV + m)

        g.shape(x + ox, y + oy, heading, S, 0.62, { u, v in
            if u * u + v * v > 0.3844 { return nil }  // 0.62², nothing reaches further
            let av = abs(v)
            if pow((u - 0.34) / 0.085, 2) + pow(av / 0.065, 2) <= 1 {  // head, a mosaic of scales
                return Ocean.frac(u * 40) < 0.2 || Ocean.frac(av * 40 + 0.5) < 0.2 ? skinDark : skin
            }
            if pow((u - 0.26) / 0.06, 2) + pow(av / 0.05, 2) <= 1 { return skin }
            let cu = (u + 0.02) / 0.27  // carapace: a teardrop, broad in front
            if abs(cu) <= 1 {
                let half = 0.2 * (1 - cu * cu).squareRoot() * (cu > 0 ? 1 : 0.85 + 0.15 * (1 + cu))
                if av < half {
                    let r = av / max(half, 1e-3)
                    if r > 0.86 || abs(cu) > 0.9 { return Ocean.frac((cu + 1) * 6 + r) < 0.12 ? seam : rim }
                    let cell = Ocean.frac((cu + 0.9) / 1.8 * (r < 0.32 ? 5 : 4) + (r < 0.32 ? 0 : 0.15))
                    if abs(r - 0.32) < 0.05 || cell < 0.08 { return seam }  // a centre row of five, four either side
                    let mid = 1 - abs(cell - 0.5) * 2  // lighter toward the middle, with growth rings
                    return mid > 0.55 ? scuteLight : Ocean.frac(mid * 3) < 0.25 ? ring : scute
                }
            }
            if fb.0 < u && u < fb.1 && fb.2 < av && av < fb.3 {  // front flippers: long rowing blades
                let (d, t) = Ocean.toSegment(u, av, 0.12, 0.13, tipU, tipV)
                if d < max(minW, 0.065 * pow(1 - t, 0.6) + 0.012) { return t > 0.75 || Ocean.frac(t * 6) < 0.15 ? skinDark : skin }
            }
            if rb.0 < u && u < rb.1 && rb.2 < av && av < rb.3 {  // rear flippers: short paddles
                let r = rears[v > 0 ? 1 : 0]
                let (d, t) = Ocean.toSegment(u, av, -0.2, 0.1, r.0, r.1)
                if d < max(minW, 0.04 * (1 - t) + 0.012) { return skin }
            }
            return nil
        }, box: (-0.4, 0.43, 0.6))
    }
}

/// A humpback passing a diver, side-on: dark above and pale below, knobs along the head, a throat of long grooves, a
/// small dorsal fin, a very long white flipper that rows slowly, and flukes that tilt as they beat.
final class OceanWhale: OceanSide {
    override var name: String { "whale" }
    override var rate: Double { 0.16 }
    override var lead: Double { 3 }
    override var colour: String { "blue" }

    override func stroke(_ S: Double) -> Double { S * (0.06 + 0.04 * (0.5 + 0.5 * sin(phase))) }

    override func draw(_ g: OceanGrid, _ ox: Double, _ oy: Double, _ S: Double) {
        let ph = phase
        let light = 0.9 + 0.1 * cos(ph)
        let bend = Ocean.clamp(spin * 0.25, -0.04, 0.04)  // the body curves as it pitches
        let tilt = abs(cos(ph - 2))  // flukes edge-on at the ends of the beat, tilted mid-stroke
        let row = 0.95 + 0.25 * sin(ph + 1)  // the flipper sweeps back and forth, hanging down and back
        let tipU = 0.2 - sin(row) * 0.34, tipV = 0.06 + cos(row) * 0.34
        let fb = (min(0.2, tipU) - 0.05, max(0.2, tipU) + 0.05, 0.01, max(0.06, tipV) + 0.05)
        let fin: OceanMat = (min(1, 0.95 * light), ":.", true), finTip: OceanMat = (0.5, ":", true)
        let fluke: OceanMat = (0.45 * light, ".:", true), flukeEdge: OceanMat = (0.8 * light, ":;", true)
        let scar: OceanMat = (0.9, ".'", true), knob: OceanMat = (0.85, "o", true), eye: OceanMat = (0.06, "@", true)
        let rim: OceanMat = (0.75 * light, ":;", true)
        let groove: OceanMat = (0.35, "-", true), line: OceanMat = (0.1, "-", true)

        shape(g, x + ox, y + oy, S, 0.65, { u, v in
            let k = max(0, 0.2 - u) / 0.62  // 0 ahead of mid-body, 1 at the root of the flukes
            let vb = v - (0.05 * sin(ph - k * 2) + bend) * k * k
            if fb.0 < u && u < fb.1 && fb.2 < vb && vb < fb.3 {  // flipper, knobbly along its leading edge
                let (d, t) = Ocean.toSegment(u, vb, 0.2, 0.06, tipU, tipV)
                if d < 0.036 * pow(1 - t, 0.5) + 0.008 + 0.006 * max(0, sin(t * 30)) { return t > 0.9 ? finTip : fin }
            }
            if -0.42 < u && u < 0.5 {
                let w = u > 0.08 ? 0.12 * max(0, 1 - pow((u - 0.08) / 0.42, 2)).squareRoot()
                                 : 0.02 + 0.1 * (1 - pow((0.08 - u) / 0.5, 1.6))
                let top = -0.85 * w - 0.035 * max(0, min((u + 0.16) / 0.07, (-0.06 - u) / 0.03)), bottom = 1.05 * w
                if top < vb && vb < bottom {
                    let e = (vb - top) / (bottom - top)  // 0 along the back, 1 along the belly
                    if pow(u - 0.29, 2) + pow((vb + 0.005) / 0.8, 2) < 0.012 * 0.012 { return eye }
                    if u > 0.3 && abs(vb - 0.03 * (0.5 - u) / 0.2) < 0.006 { return line }  // the long arc of the mouth
                    if u > 0.3 && e < 0.3 {  // tubercles: knobs along the top of the head
                        let gu = (u * 60 + 0.5).rounded(.down), gv = (vb * 60 + 0.5).rounded(.down)
                        if pow(u * 60 - gu, 2) + pow(vb * 60 - gv, 2) < 0.08 && Ocean.hash3(gu, gv, 2) > 0.5 { return knob }
                    }
                    if e > 0.6 && -0.02 < u && u < 0.47 {  // throat grooves running back from the chin
                        return Ocean.frac(vb * 70) < 0.3 ? groove : (0.9 * light, ".:", true)
                    }
                    if e < 0.1 { return rim }  // light from above catching the back
                    let gu = u / 0.05, gv = vb / 0.05  // pale scars on a jittered grid
                    let cu = gu.rounded(.down), cv = gv.rounded(.down)
                    if e < 0.55 && Ocean.hash3(cu, cv, 3) > 0.75 && pow(gu - cu - 0.5, 2) + pow(gv - cv - 0.5, 2) < 0.05 { return scar }
                    return (min(1, (0.3 + 0.55 * Ocean.smoothstep(0.4, 0.75, e)) * light), " .", true)
                }
            }
            let du = -0.42 - u
            if 0 <= du && du < 0.14 && abs(vb) < 0.008 + 0.06 * tilt * du / 0.14 { return du > 0.11 ? flukeEdge : fluke }  // flukes
            return nil
        }, (-0.58, 0.5, 0.45))
    }
}

/// Hovering side-on over the reef: a deep body in bold vertical bands, a crown of long spines, two huge feathery
/// pectoral fans that breathe open and shut, tentacles over the eye, and a rounded striped tail that sculls.
final class OceanLionfish: OceanSide {
    override var name: String { "lionfish" }
    override var rate: Double { 0.35 }
    override var scale: Double { 1.1 }
    override var lead: Double { 2 }
    override var colour: String { "coral" }
    override var reach: Double { 0.15 }  // it hangs nearly level

    override func stroke(_ S: Double) -> Double { S * (0.03 + 0.03 * (0.5 + 0.5 * sin(phase))) }

    override func draw(_ g: OceanGrid, _ ox: Double, _ oy: Double, _ S: Double) {
        let ph = phase, t = self.t
        let X = x + ox, Y = y + oy
        let fore = 0.75 + 0.25 * cos(ph)  // the tail turns edge-on as it sculls
        let a0 = -0.5, a1 = -0.5 + 2.1 * (0.8 + 0.2 * sin(ph)), n = 10.0  // fans open and close
        let bandL: OceanMat = (0.9, ":.", true), bandD: OceanMat = (0.3, "%#", true), eye: OceanMat = (0.04, "@", true)
        let rayL: OceanMat = (0.85, ":", true), rayD: OceanMat = (0.35, ";", true)
        let memL: OceanMat = (0.28, ".", false), memD: OceanMat = (0.16, "'", false)

        func fan(_ u: Double, _ v: Double) -> (OceanMat?, Bool) {
            let dx = u - 0.06, dy = v - 0.03  // rooted behind the gill, spreading back and down
            let r2 = dx * dx + dy * dy
            if r2 > 0.1296 { return (nil, false) }
            let r = r2.squareRoot()
            var x = (atan2(dy, -dx) - a0) / (a1 - a0)
            if !(0 <= x && x <= 1) { return (nil, false) }
            let L = 0.36 * (0.65 + 0.35 * sin(.pi * x))
            x = x * (n - 1) + 0.25 * sin(t * 1.1 + r * 9)  // rays ripple like feathers
            let off = abs(x - (x + 0.5).rounded(.down))
            if off < 0.13 && r < L { return (Ocean.frac(r / L * 5) < 0.55 ? rayL : rayD, true) }
            if r < L * (1 - 0.45 * off) { return (Ocean.frac(r / L * 5) < 0.55 ? memL : memD, false) }  // membrane
            return (nil, false)
        }

        shape(g, X, Y, S, 0.55, { u, v in
            let (f, isRay) = fan(u, v)
            if isRay { return f }  // the near fan's rays lie over the body
            if -0.2 < u && u < 0.27 {
                let d = 0.1 * max(0, 1 - pow((u - 0.03) / 0.24, 2)).squareRoot()
                if -1.1 * d < v && v < 0.9 * d {
                    if pow(u - 0.17, 2) + pow(v + 0.025, 2) < 0.018 * 0.018 { return eye }
                    return Ocean.frac((u - 0.3 * v) * 16) < 0.45 ? bandD : bandL
                }
            }
            if -0.2 < u && u < -0.08 {  // soft dorsal and anal fins, ahead of the tail
                let h = 0.05 * (1 - abs(u + 0.14) / 0.06)
                if -0.07 - h < v && v < 0.06 + h { return Ocean.frac(u * 60) < 0.3 ? rayL : memL }
            }
            let du = (-0.2 - u) / fore
            if 0 < du && du < 0.16 {  // tail: a rounded fan of banded rays
                let r = hypot(du, v)
                if r < 0.16 && abs(v) < 0.025 + 0.9 * du {
                    if Ocean.frac(atan2(v, du) * 7) < 0.25 { return Ocean.frac(r * 22) < 0.5 ? rayL : rayD }
                    return memL
                }
            }
            return f
        }, (-0.38, 0.3, 0.42))
        for i in 0..<13 {  // the spines: long, raked back, each swaying on its own
            let f = Double(i) / 12
            let u = 0.14 - 0.24 * f
            let top = -0.11 * max(0, 1 - pow((u - 0.03) / 0.24, 2)).squareRoot()
            let L = 0.1 + 0.12 * sin(.pi * (0.15 + 0.85 * f))
            let sway = 0.02 * sin(t * 1.4 + Double(i) * 0.9)
            line(g, at(X, Y, S, u, top), at(X, Y, S, u - 0.06 + sway, top - L), 0.75)
        }
        line(g, at(X, Y, S, 0.17, -0.045), at(X, Y, S, 0.2, -0.11 + 0.01 * sin(t * 2)), 0.6)  // tentacle
        for s in [0.0, 0.025] {  // pelvic fins, trailing down and back
            line(g, at(X, Y, S, 0.08 + s, 0.07), at(X, Y, S, -0.02 + s, 0.17 + 0.01 * sin(t + s * 40)), 0.6)
        }
    }
}

// MARK: - Scene layers and frame

extension Ocean {
    /// Marine snow, sliding past at different depths as the creature swims.
    static func drawSnow(_ g: OceanGrid, _ W: Double, _ H: Double, _ c: OceanSwimmer) {
        let t = c.t
        for i in 0..<Int((W * H / SNOW_AREA).rounded()) {
            let d = Double(i)
            let depth = 0.3 + 0.7 * hash3(i, 6, 1)
            let x = pmod(hash3(i, 1, 1) * W - c.cx * depth * 0.5 + sin(t * 0.25 + d) * 6, W)
            let y = pmod(hash3(i, 2, 1) * H - c.cy * depth * 0.5 - t * (3 + 9 * hash3(i, 3, 1)), H)
            let twinkle = 0.5 + 0.5 * sin(t * (0.8 + 1.6 * hash3(i, 4, 1)) + d)
            g.mark(x, y, depth * (0.25 + 0.35 * twinkle), hash3(i, 5, 1) > 0.92 ? "*" : ".")
        }
    }

    /// Every `period` seconds a small school of fish drifts across, each fish swishing its tail.
    static func drawSchool(_ g: OceanGrid, _ W: Double, _ H: Double, _ F: Double, _ t: Double, n: Int = 9, period: Double = 30, crossing: Double = 18) {
        let cycle = (t / period).rounded(.down)
        let p = (t - cycle * period) / crossing
        if p > 1 { return }
        let d = hash3(cycle, 1, 9) < 0.5 ? 1.0 : -1
        let tilt = (hash3(cycle, 3, 9) - 0.5) * 0.3
        let v = (W + 10 * F) / crossing
        let travel = p * crossing * v
        let x0 = d > 0 ? -5 * F + travel : W + 5 * F - travel, y0 = H * (0.15 + 0.7 * hash3(cycle, 2, 9))
        for i in 0..<n {
            // Each fish surges and drops back a little in the school and bobs gently; it faces the way it is actually
            // moving, and its tail beats faster while it surges.
            let di = Double(i)
            let x = x0 + d * ((hash3(i, 4, 9) - 0.5) * 6 * F + 0.8 * F * sin(t * 0.7 + di))
            let y = y0 + (hash3(i, 5, 9) - 0.5) * 4 * F + tilt * travel + 0.3 * F * sin(t * 1.3 + di * 1.7)
            let dx = d * (v + 0.56 * F * cos(t * 0.7 + di))
            let dy = tilt * v + 0.39 * F * cos(t * 1.3 + di * 1.7)
            let sw = sin(t * 5 + 1.2 * sin(t * 0.7 + di) + di * 2.1)
            let head = atan2(dy, dx) + 0.03 * sw  // the head yaws only slightly against the tail
            g.shape(x, y, head, F, 0.8, { u, v in
                let v = v - sw * 0.12 * pow(max(0, -u) / 0.5, 2)  // the tail swishes more than the head
                if -0.45 < u && u < 0.5 {
                    let half = 0.15 * max(0, 1 - pow((u - 0.02) / 0.48, 2)).squareRoot()
                    if abs(v) < half { return abs(v) < 0.3 * half ? (0.95, ":", true) : (0.6, ".:", true) }
                }
                let k = (-0.4 - u) / 0.3
                return 0 <= k && k <= 1 && abs(v) < 0.03 + 0.16 * k ? (0.5, "~", true) : nil
            })
        }
    }

    static func frame(_ c: OceanSwimmer, cols: Int, rows: Int, style: String, colour: String, background: String, zoom: Double = 1) -> OceanFrame {
        let W = Double(cols) * CW, H = Double(rows) * CH
        let g = OceanGrid(cols, rows)
        drawSnow(g, W, H, c)
        g.layer = 1
        drawSchool(g, W, H, min(0.7 * H, 0.8 * W) * 0.11, c.t)
        g.layer = 2
        let S = size(W, H, c) * zoom
        let k = c.center * S  // keep the creature's visual middle centred whichever way it faces
        c.draw(g, W * 0.5 - c.cx - k * cos(c.heading), H * 0.5 - c.cy - k * sin(c.heading), S)
        return render(g, style: style, colour: colour, background: background, t: c.t)
    }

    /// Turns coverage into cells: a glyph and its colour, a block colour (lit), or braille dots.
    static func render(_ g: OceanGrid, style: String, colour: String, background: String, t: Double) -> OceanFrame {
        let bg = backgrounds[background] ?? backgrounds["night"]!
        let light = bg.luma > 128
        // Per layer: (deep, bright, ink, faint ink). Ink is whichever tone reads against the background.
        let pens = [SNOW_INK, SCHOOL_INK, colours[colour] ?? colours["teal"]!].map { d, b in
            (d, b, light ? d : b, mix(bg, light ? d : b, 0.3))
        }
        var out = OceanFrame(cols: g.cols, rows: g.rows, style: style)
        for i in 0..<(g.cols * g.rows) where g.cov[i] != 0 {
            let avg = g.sum[i] / Double(g.n[i]), k = g.key[i]
            let (deep, bright, ink, faint) = pens[g.who[i]]
            let count = g.cov[i].nonzeroBitCount
            switch style {
            case "glyph":  // more material = denser glyph, stronger ink
                let d = avg * pow(Double(count) / 8, 0.35)
                if d > 0.05 {
                    let roll = hash3(Double(k), (t * 2.4 + Double(k % 997) / 97).rounded(.down), 7)  // slow, staggered shimmer
                    let idx = Int(d * Double(RAMP.count)) + Int(roll * 3) - 1
                    out.cells[i] = .glyph(RAMP[max(0, min(RAMP.count - 1, idx))], mix(faint, ink, d))
                }
            case "lit":  // deep block of the colour, bright glyph on top
                let c = mix(deep, bright, avg), s = g.hint[i]
                if g.lit[i] >= 5 {
                    let block = RGB((c.r * 0.55).rounded(.towardZero), (c.g * 0.55).rounded(.towardZero), (c.b * 0.55).rounded(.towardZero))
                    let sparkle = hash3(Double(k), (t * 2.4 + Double(k % 997) / 97).rounded(.down), 7) < 0.1
                    let f = sparkle ? SPARKLES[k % 3] : RGB(min(255, (c.r * 1.05 + 50).rounded(.towardZero)),
                                                              min(255, (c.g * 1.05 + 50).rounded(.towardZero)), min(255, (c.b * 1.05 + 50).rounded(.towardZero)))
                    out.blocks.append((i, block))
                    out.cells[i] = .glyph(pick(s, k >> 8), f)
                } else if g.lit[i] > 0 {  // soft anti-aliased edge
                    let e = count >= 4 ? ":;" : ".',`"
                    out.cells[i] = .glyph(pick(e, k >> 8), mix(bg, c, 0.2 + 0.08 * Double(count)))
                } else {
                    out.cells[i] = .glyph(pick(s, k >> 8), mix(bg, c, 0.35 + 0.65 * avg))
                }
            default:  // dots
                if g.dots[i] != 0 {
                    // ponytail: colour quantised to 8 steps so dots batch into a few paths; exact per-cell colour if banding shows.
                    out.cells[i] = .dots(g.dots[i], mix(bg, ink, 0.35 + 0.65 * (avg * 8).rounded() / 8))
                }
            }
        }
        return out
    }

    private static func pick(_ s: String, _ i: Int) -> Character {
        guard !s.isEmpty else { return " " }
        return s[s.index(s.startIndex, offsetBy: i % s.count)]
    }

    // MARK: Painting

    private static let fontCache = NSCache<NSNumber, CTFont>()

    /// Menlo Bold sized so one glyph advance is exactly one cell.
    static func font(cell: CGFloat) -> CTFont {
        let k = NSNumber(value: Double(cell))
        if let f = fontCache.object(forKey: k) { return f }
        let unit = CTFontCreateWithName("Menlo-Bold" as CFString, 1, nil)
        var glyph = CGGlyph(), ch = UniChar(77)  // "M"
        CTFontGetGlyphsForCharacters(unit, &ch, &glyph, 1)
        let advance = CTFontGetAdvancesForGlyphs(unit, .horizontal, &glyph, nil, 1)
        let f = CTFontCreateWithName("Menlo-Bold" as CFString, cell / CGFloat(advance), nil)
        fontCache.setObject(f, forKey: k)
        return f
    }

    static func paint(_ f: OceanFrame, in g: GraphicsContext, origin: CGPoint, cell: CGFloat) {
        let cw = cell, ch = cell * 2
        func rect(_ i: Int) -> CGRect { CGRect(x: origin.x + CGFloat(i % f.cols) * cw, y: origin.y + CGFloat(i / f.cols) * ch, width: cw, height: ch) }
        if f.style == "dots" {
            var paths: [Int: (Path, RGB)] = [:]
            let r = cw * 0.2
            for (i, c) in f.cells.enumerated() {
                guard case let .dots(bits, color)? = c else { continue }
                let box = rect(i)
                var p = paths[color.packed]?.0 ?? Path()
                for sy in 0..<4 {
                    for sx in 0..<2 where bits & BIT[sy][sx] != 0 {
                        let cx = box.minX + (CGFloat(sx) + 0.5) * cw / 2, cy = box.minY + (CGFloat(sy) + 0.5) * ch / 4
                        p.addEllipse(in: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r))
                    }
                }
                paths[color.packed] = (p, color)
            }
            for (p, color) in paths.values { g.fill(p, with: .color(color.color)) }
            return
        }
        for (i, color) in f.blocks { g.fill(Path(rect(i).insetBy(dx: -0.25, dy: -0.25)), with: .color(color.color)) }
        let font = font(cell: cell)
        let baseline = (ch + CTFontGetAscent(font) - CTFontGetDescent(font)) / 2
        g.withCGContext { cg in
            cg.textMatrix = CGAffineTransform(scaleX: 1, y: -1)  // the context is flipped; glyphs must not be
            for r in 0..<f.rows {
                let text = NSMutableAttributedString()
                var run = "", runColor: RGB?
                func flush() {
                    guard !run.isEmpty else { return }
                    let c = runColor ?? RGB(0, 0, 0)
                    text.append(NSAttributedString(string: run, attributes: [
                        NSAttributedString.Key(kCTFontAttributeName as String): font,
                        NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(srgbRed: c.r / 255, green: c.g / 255, blue: c.b / 255, alpha: 1),
                    ]))
                    run = ""
                }
                var any = false
                for c in 0..<f.cols {
                    if case let .glyph(chr, color)? = f.cells[r * f.cols + c] {
                        if runColor != color { flush(); runColor = color }
                        run.append(chr)
                        any = true
                    } else {
                        run.append(" ")
                    }
                }
                guard any else { continue }
                flush()
                let line = CTLineCreateWithAttributedString(text)
                cg.textPosition = CGPoint(x: origin.x, y: origin.y + CGFloat(r) * ch + baseline)
                CTLineDraw(line, cg)
            }
        }
    }
}

/// One rasterized frame.
struct OceanFrame {
    enum Cell { case glyph(Character, Ocean.RGB), dots(Int, Ocean.RGB) }
    let cols: Int, rows: Int, style: String
    var cells: [Cell?]
    var blocks: [(Int, Ocean.RGB)] = []  // lit style: cell index, block colour

    init(cols: Int, rows: Int, style: String) {
        self.cols = cols
        self.rows = rows
        self.style = style
        cells = Array(repeating: nil, count: cols * rows)
    }
}
