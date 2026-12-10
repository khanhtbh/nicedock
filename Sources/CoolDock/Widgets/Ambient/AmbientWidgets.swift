import AppKit
import SwiftUI

/// Ambient family: decorative, mostly animated widgets. Sticky Note lives in Notes (see `MediaWidgets`).
// ponytail: each animated tile redraws at 12–20 fps while on screen. Add a "Reduce motion" setting that pauses
// the TimelineViews if anyone reports battery drain.
enum AmbientWidgets {
    @MainActor @ViewBuilder
    static func view(_ w: WidgetInstance) -> some View {
        switch w.kind {
        case .ocean: AmbientOceanTile(w: w)
        case .aquarium: AmbientAquariumTile(w: w)
        case .lavaLamp: AmbientLavaTile(w: w)
        case .skyStrip: AmbientSkyTile(w: w)
        case .lofiWindow: AmbientLofiTile(w: w)
        default: Tile(width: w.kind.spec.width) { Text(w.kind.spec.localizedTitle).dock(11) }
        }
    }

    @MainActor @ViewBuilder
    static func menu(_ w: WidgetInstance) -> some View {
        EmptyView()
    }

    /// Animation time in seconds; frozen in reference renders.
    static func time(_ date: Date) -> Double { ReferenceScene.date(date).timeIntervalSinceReferenceDate }

    /// Deterministic 0…1 noise for scattering stars, drops and windows.
    static func hash(_ i: Int) -> CGFloat {
        let x = sin(Double(i) * 12.9898) * 43758.5453
        return CGFloat(x - x.rounded(.down))
    }
}

/// Integrates a speed that changes over time into a smooth phase (a plain `t * speed` jumps when speed changes).
/// Mutated while drawing; not observed, so it never triggers a redraw itself.
final class AmbientPhase {
    private(set) var value = 0.0
    private var last: Double?

    func advance(to t: Double, speed: Double) -> Double {
        if let last { value += min(max(t - last, 0), 0.25) * speed }
        last = t
        return value
    }
}

// MARK: - Aquarium (140 pt): fish swim faster while the Mac is busy

struct AmbientAquariumTile: View {
    let w: WidgetInstance
    @Environment(\.metrics) private var m
    @State private var swim = AmbientPhase()

    var body: some View {
        let cpu = SystemMonitor.shared.cpu
        let water = LinearGradient(colors: [Color(red: 0.16, green: 0.55, blue: 0.68), Color(red: 0.04, green: 0.2, blue: 0.36)],
                                   startPoint: .top, endPoint: .bottom)
        Tile(width: w.kind.spec.width, fill: AnyShapeStyle(water)) {
            TimelineView(.animation(minimumInterval: 1.0 / 20, paused: ReferenceScene.isActive)) { ctx in
                let t = AmbientWidgets.time(ctx.date)
                let phase = ReferenceScene.isActive ? 40 : swim.advance(to: t, speed: 0.5 + cpu * 3)
                Canvas { g, size in AmbientAquarium.draw(g, size: size, u: m.u(1), t: t, swim: phase) }
            }
        }
        .demand(SystemMonitor.shared)
        .help(L("Fish swim faster while your Mac is busy"))
    }
}

enum AmbientAquarium {
    struct Fish { var color: Color; var size: CGFloat; var y: CGFloat; var speed: Double; var offset: Double }
    static let fish = [
        Fish(color: Color(red: 1, green: 0.55, blue: 0.2), size: 13, y: 0.36, speed: 1, offset: 0),
        Fish(color: Color(red: 1, green: 0.85, blue: 0.3), size: 9, y: 0.6, speed: 1.4, offset: 0.7),
        Fish(color: Color(red: 0.45, green: 0.75, blue: 1), size: 10, y: 0.2, speed: 0.8, offset: 1.3),
        Fish(color: Color(red: 1, green: 0.5, blue: 0.72), size: 8, y: 0.7, speed: 1.2, offset: 1.75),
    ]

    static func draw(_ g: GraphicsContext, size: CGSize, u: CGFloat, t: Double, swim: Double) {
        let W = size.width, H = size.height
        // Light rays
        for i in 0..<3 {
            let x0 = W * (0.2 + 0.3 * CGFloat(i)) + CGFloat(sin(t * 0.3 + Double(i))) * 4 * u
            var ray = Path()
            ray.addLines([CGPoint(x: x0, y: 0), CGPoint(x: x0 + 7 * u, y: 0), CGPoint(x: x0 - 6 * u, y: H), CGPoint(x: x0 - 16 * u, y: H)])
            ray.closeSubpath()
            g.fill(ray, with: .linearGradient(Gradient(colors: [.white.opacity(0.13), .clear]), startPoint: CGPoint(x: x0, y: 0), endPoint: CGPoint(x: x0, y: H)))
        }
        // Sand
        let sandTop = H - 7 * u
        var sand = Path()
        sand.move(to: CGPoint(x: 0, y: H))
        for x in stride(from: 0, through: W + 4 * u, by: 4 * u) { sand.addLine(to: CGPoint(x: x, y: sandTop + sin(x / u * 0.12) * 1.2 * u)) }
        sand.addLine(to: CGPoint(x: W + 4 * u, y: H))
        sand.closeSubpath()
        g.fill(sand, with: .linearGradient(Gradient(colors: [Color(red: 0.9, green: 0.8, blue: 0.6), Color(red: 0.68, green: 0.58, blue: 0.4)]),
                                           startPoint: CGPoint(x: 0, y: sandTop), endPoint: CGPoint(x: 0, y: H)))
        // Seaweed
        for (i, sx) in [0.1, 0.17, 0.86].enumerated() {
            let base = CGPoint(x: W * sx, y: sandTop + 2 * u)
            let height = H * (0.5 + 0.14 * CGFloat(i % 2))
            var weed = Path()
            weed.move(to: base)
            for k in 1...8 {
                let f = CGFloat(k) / 8
                weed.addLine(to: CGPoint(x: base.x + CGFloat(sin(t * 1.1 + Double(k) * 0.6 + Double(i))) * 3 * u * f, y: base.y - height * f))
            }
            g.stroke(weed, with: .color(Color(red: 0.22, green: 0.64, blue: 0.36)), style: StrokeStyle(lineWidth: 2.4 * u, lineCap: .round, lineJoin: .round))
        }
        // Bubbles
        for i in 0..<6 {
            let ph = (t * 0.18 + Double(i) * 0.37).truncatingRemainder(dividingBy: 1)
            let bx = W * (0.15 + 0.14 * CGFloat(i)) + CGFloat(sin(t * 2 + Double(i))) * 1.5 * u
            let by = sandTop * CGFloat(1 - ph)
            let r = (0.8 + CGFloat(i % 3) * 0.5) * u
            g.stroke(Path(ellipseIn: CGRect(x: bx - r, y: by - r, width: 2 * r, height: 2 * r)),
                     with: .color(.white.opacity(0.55 * (1 - ph * 0.6))), lineWidth: 0.6 * u)
        }
        // Fish: back and forth across the tank
        let margin = 10 * u, span = W - 2 * margin
        for f in fish {
            let s = (swim * 0.05 * f.speed + f.offset).truncatingRemainder(dividingBy: 2)
            let right = s < 1
            let at = CGPoint(x: margin + span * CGFloat(right ? s : 2 - s),
                             y: H * f.y + CGFloat(sin(swim * 0.4 * f.speed + f.offset * 3)) * 2 * u)
            drawFish(g, at: at, size: f.size * u, color: f.color, right: right, flap: sin(t * 8 + f.offset * 5))
        }
    }

    static func drawFish(_ g: GraphicsContext, at c: CGPoint, size bw: CGFloat, color: Color, right: Bool, flap: Double) {
        var g = g
        g.translateBy(x: c.x, y: c.y)
        if !right { g.scaleBy(x: -1, y: 1) }
        let bh = bw * 0.56
        let tx = -bw * 0.42, spread = bh * (0.45 + 0.12 * CGFloat(flap))
        var tail = Path()
        tail.addLines([CGPoint(x: tx, y: 0), CGPoint(x: tx - bw * 0.32, y: -spread), CGPoint(x: tx - bw * 0.24, y: 0), CGPoint(x: tx - bw * 0.32, y: spread)])
        tail.closeSubpath()
        g.fill(tail, with: .color(color.opacity(0.85)))
        var fin = Path()
        fin.addLines([CGPoint(x: -bw * 0.18, y: -bh * 0.4), CGPoint(x: -bw * 0.05, y: -bh * 0.78), CGPoint(x: bw * 0.12, y: -bh * 0.4)])
        g.fill(fin, with: .color(color.opacity(0.8)))
        g.fill(Path(ellipseIn: CGRect(x: -bw / 2, y: -bh / 2, width: bw, height: bh)),
               with: .linearGradient(Gradient(colors: [color, color.opacity(0.7)]), startPoint: CGPoint(x: 0, y: -bh / 2), endPoint: CGPoint(x: 0, y: bh / 2)))
        let e = bh * 0.26
        g.fill(Path(ellipseIn: CGRect(x: bw * 0.24 - e / 2, y: -bh * 0.16 - e / 2, width: e, height: e)), with: .color(.white))
        g.fill(Path(ellipseIn: CGRect(x: bw * 0.27 - e * 0.3, y: -bh * 0.16 - e * 0.3, width: e * 0.6, height: e * 0.6)), with: .color(.black))
    }
}

// MARK: - Lava Lamp (64 pt): wax blobs rise and sink (metaballs: blur + alpha threshold)

struct AmbientLavaTile: View {
    let w: WidgetInstance
    @Environment(\.metrics) private var m

    var body: some View {
        let wax = Color(hex: w.string("color"))
        Tile(width: w.kind.spec.width) {
            TimelineView(.animation(minimumInterval: 1.0 / 20, paused: ReferenceScene.isActive)) { ctx in
                let t = AmbientWidgets.time(ctx.date)
                Canvas { g, size in AmbientLava.draw(g, size: size, u: m.u(1), t: t, wax: wax) }
            }
        }
    }
}

enum AmbientLava {
    static func draw(_ g: GraphicsContext, size: CGSize, u: CGFloat, t: Double, wax: Color) {
        let cx = size.width / 2
        let glassTop = 13 * u, glassBottom = 46 * u
        var glass = Path()
        glass.move(to: CGPoint(x: cx - 7 * u, y: glassTop))
        glass.addLine(to: CGPoint(x: cx + 7 * u, y: glassTop))
        glass.addQuadCurve(to: CGPoint(x: cx + 11 * u, y: glassBottom), control: CGPoint(x: cx + 15 * u, y: 37 * u))
        glass.addLine(to: CGPoint(x: cx - 11 * u, y: glassBottom))
        glass.addQuadCurve(to: CGPoint(x: cx - 7 * u, y: glassTop), control: CGPoint(x: cx - 15 * u, y: 37 * u))
        glass.closeSubpath()

        // Glow, liquid
        g.fill(Path(ellipseIn: CGRect(x: cx - 30 * u, y: 2 * u, width: 60 * u, height: 58 * u)),
               with: .radialGradient(Gradient(colors: [wax.opacity(0.32), .clear]), center: CGPoint(x: cx, y: 32 * u), startRadius: 0, endRadius: 29 * u))
        g.fill(glass, with: .color(Color(white: 0.08)))
        g.fill(glass, with: .linearGradient(Gradient(colors: [wax.opacity(0.12), wax.opacity(0.4)]),
                                            startPoint: CGPoint(x: cx, y: glassTop), endPoint: CGPoint(x: cx, y: glassBottom)))
        // Wax
        var inside = g
        inside.clip(to: glass)
        inside.drawLayer { layer in
            layer.addFilter(.alphaThreshold(min: 0.5, color: wax))
            layer.addFilter(.blur(radius: 2.5 * u))
            layer.drawLayer { l in
                l.fill(Path(ellipseIn: CGRect(x: cx - 14 * u, y: glassBottom - 4 * u, width: 28 * u, height: 9 * u)), with: .color(.black))
                for i in 0..<5 {
                    let d = Double(i)
                    let rise = 0.5 - 0.5 * cos(t * (0.11 + 0.035 * d) + d * 1.9)  // 0 bottom … 1 top
                    let by = glassBottom - 3 * u - CGFloat(rise) * (glassBottom - glassTop - 6 * u)
                    let bx = cx + CGFloat(sin(t * 0.23 + d * 2.3)) * 4 * u
                    let r = (3.2 + CGFloat(i % 3) * 0.9) * u
                    l.fill(Path(ellipseIn: CGRect(x: bx - r, y: by - r * 1.15, width: 2 * r, height: 2.3 * r)), with: .color(.black))
                }
            }
        }
        // Glass highlight and rim
        var shine = Path()
        shine.move(to: CGPoint(x: cx - 4.5 * u, y: glassTop + 3 * u))
        shine.addQuadCurve(to: CGPoint(x: cx - 8 * u, y: glassBottom - 4 * u), control: CGPoint(x: cx - 10 * u, y: 33 * u))
        g.stroke(shine, with: .color(.white.opacity(0.28)), style: StrokeStyle(lineWidth: 1.2 * u, lineCap: .round))
        g.stroke(glass, with: .color(.white.opacity(0.15)), lineWidth: 0.6 * u)
        // Cap and base
        let metal = Gradient(colors: [Color(white: 0.3), Color(white: 0.8), Color(white: 0.35)])
        var cap = Path()
        cap.addLines([CGPoint(x: cx - 4 * u, y: 4 * u), CGPoint(x: cx + 4 * u, y: 4 * u), CGPoint(x: cx + 7.5 * u, y: glassTop), CGPoint(x: cx - 7.5 * u, y: glassTop)])
        cap.closeSubpath()
        g.fill(cap, with: .linearGradient(metal, startPoint: CGPoint(x: cx - 7.5 * u, y: 0), endPoint: CGPoint(x: cx + 7.5 * u, y: 0)))
        var base = Path()
        base.addLines([CGPoint(x: cx - 11.5 * u, y: glassBottom), CGPoint(x: cx + 11.5 * u, y: glassBottom), CGPoint(x: cx + 15 * u, y: 58 * u), CGPoint(x: cx - 15 * u, y: 58 * u)])
        base.closeSubpath()
        g.fill(base, with: .linearGradient(metal, startPoint: CGPoint(x: cx - 15 * u, y: 0), endPoint: CGPoint(x: cx + 15 * u, y: 0)))
        g.fill(Path(CGRect(x: cx - 12.4 * u, y: 49 * u, width: 24.8 * u, height: 1 * u)), with: .color(.black.opacity(0.25)))
    }
}
