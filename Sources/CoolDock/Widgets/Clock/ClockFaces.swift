import SwiftUI

// MARK: - Braun finish

/// Dieter Rams-era Braun: matte plastic housing (white in light themes, black in dark), a recessed smoked
/// window, and the signature yellow as the one accent.
enum ClockBraun {
    static let yellow = Color(red: 0.98, green: 0.72, blue: 0.08)
    /// Accent for text: the yellow on the dark housing; on the light one it washes out, so a burnt orange
    /// (≈ 4.5 : 1 against the off-white) in the same warm family.
    static func accent(light: Bool) -> Color { light ? Color(red: 0.72, green: 0.28, blue: 0) : yellow }

    /// White housing? The widget's "appearance" setting, or the dock style when it's "auto".
    static func isLight(_ w: WidgetInstance, _ p: DockPalette) -> Bool {
        switch w.string("appearance", "auto") {
        case "light": true
        case "dark": false
        default: p.isLight
        }
    }

    /// Warm off-white or charcoal plastic, lit from above.
    static func housing(_ light: Bool) -> AnyShapeStyle {
        AnyShapeStyle(light
            ? LinearGradient(colors: [Color(red: 0.95, green: 0.94, blue: 0.91), Color(red: 0.82, green: 0.81, blue: 0.78)], startPoint: .top, endPoint: .bottom)
            : LinearGradient(colors: [Color(white: 0.21), Color(white: 0.1)], startPoint: .top, endPoint: .bottom))
    }

    /// Moulded edge on the housing, the same in both finishes: highlight along the top, shade along the bottom,
    /// and a hairline silhouette so the white housing still reads on a white dock.
    static func bevel(radius: CGFloat, light: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return shape.strokeBorder(LinearGradient(stops: [
                .init(color: .white.opacity(light ? 1 : 0.28), location: 0),
                .init(color: .white.opacity(0), location: 0.35),
                .init(color: .black.opacity(0), location: 0.65),
                .init(color: .black.opacity(light ? 0.22 : 0.5), location: 1),
            ], startPoint: .top, endPoint: .bottom), lineWidth: 1.2)
            .overlay(shape.strokeBorder(.black.opacity(light ? 0.18 : 0.55), lineWidth: 0.5))
            .allowsHitTesting(false)
    }

    /// Recessed display window: a chamfered opening (shaded top, lit bottom), then the smoked glass with an inner shadow.
    static func window(radius: CGFloat, light: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return shape.fill(Color(white: 0.05).shadow(.inner(color: .black.opacity(0.9), radius: 2, y: 1.5)))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.black.opacity(0.5), .white.opacity(0.12)], startPoint: .top, endPoint: .bottom), lineWidth: 0.75))
            .background(RoundedRectangle(cornerRadius: radius + 1.5, style: .continuous)
                .fill(LinearGradient(colors: [.black.opacity(light ? 0.3 : 0.6), .white.opacity(light ? 0.95 : 0.2)], startPoint: .top, endPoint: .bottom))
                .padding(-1.5))
    }
}

// MARK: - Flip clock

/// Braun-style flip clock: one split-flap card per hours / minutes (/ seconds) pair behind a chrome-framed
/// glossy window, a snooze bar with a red lamp on top and a knurled knob on the right.
struct ClockFlipView: View {
    let w: WidgetInstance
    @Environment(\.metrics) private var m
    @Environment(\.palette) private var p

    var body: some View {
        let light = ClockBraun.isLight(w, p)
        let seconds = w.bool("seconds", false)
        // Window 50 pt tall from y 8 leaves 42 pt cards; digits are sized to the card, not the tile.
        let card = m.u(44)
        let digits = m.u(seconds ? 29 : 33)  // three narrower cards need a little margin around two digits
        Tile(width: w.kind.spec.width, fill: ClockBraun.housing(light)) {
            ZStack(alignment: .topLeading) {
                ClockFlipSnoozeBar(light: light)
                    .frame(width: m.u(44), height: m.u(6))
                    .offset(x: m.u(60), y: 0)
                ClockFlipKnob()
                    .frame(width: m.u(9), height: m.u(24))
                    .offset(x: m.u(156), y: m.u(21))
                ClockTicker(seconds: seconds) { date in
                    HStack(spacing: m.u(4)) {
                        ForEach(Array(Self.groups(Fmt.clock(date, seconds: seconds)).enumerated()), id: \.offset) { _, g in
                            ClockFlipCard(glyph: g, height: card, size: digits).frame(width: m.u(seconds ? 44 : 62))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(width: m.u(146), height: m.u(50))
                    .background(ClockFlipWindow())
                    // 44 pt cards centered inside the 50 pt window: equal 3 pt top/bottom margin.
                    .offset(x: m.u(6), y: m.u(8))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .overlay(ClockBraun.bevel(radius: m.tileRadius, light: light))
        .environment(\.layoutDirection, .leftToRight)
    }

    /// "21:11:55" → ["21", "11", "55"]; "9:41" → ["9", "41"].
    static func groups(_ s: String) -> [String] { s.split(separator: ":").map(String.init) }
}

/// Glossy black glass inside a polished chrome bezel.
struct ClockFlipWindow: View {
    @Environment(\.metrics) private var m
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: m.u(5), style: .continuous)
        shape.fill(LinearGradient(colors: [Color(white: 0.13), Color(white: 0.03)], startPoint: .top, endPoint: .bottom))
            .overlay(shape.strokeBorder(LinearGradient(stops: [
                .init(color: Color(white: 0.95), location: 0), .init(color: Color(white: 0.45), location: 0.45),
                .init(color: Color(white: 0.25), location: 0.6), .init(color: Color(white: 0.8), location: 1),
            ], startPoint: .top, endPoint: .bottom), lineWidth: m.u(1.5)))
            .overlay(shape.inset(by: m.u(1.5)).stroke(.black.opacity(0.8), lineWidth: m.u(0.75)))
            .shadow(color: .black.opacity(0.5), radius: m.u(1), y: m.u(0.5))
    }
}

/// Snooze bar along the top edge with a small red lamp.
private struct ClockFlipSnoozeBar: View {
    var light: Bool
    @Environment(\.metrics) private var m
    var body: some View {
        let shape = UnevenRoundedRectangle(bottomLeadingRadius: m.u(2), bottomTrailingRadius: m.u(2))
        shape.fill(LinearGradient(colors: light ? [Color(white: 0.78), Color(white: 0.7)] : [Color(white: 0.07), Color(white: 0.03)], startPoint: .top, endPoint: .bottom))
            .overlay(shape.stroke(.black.opacity(light ? 0.15 : 0.6), lineWidth: m.u(0.5)))
            .overlay {
                Capsule().fill(Color(red: 0.95, green: 0.2, blue: 0.12))
                    .frame(width: m.u(4), height: m.u(2))
                    .shadow(color: .red.opacity(0.8), radius: m.u(1.5))
            }
    }
}

/// Knurled side knob peeking out of the right edge.
private struct ClockFlipKnob: View {
    @Environment(\.metrics) private var m
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 1.5), with: .color(Color(white: 0.08)))
            let step = size.height / 10
            for i in 0..<10 {
                ctx.fill(Path(CGRect(x: 0, y: CGFloat(i) * step + step * 0.25, width: size.width, height: step * 0.4)), with: .color(Color(white: 0.28)))
            }
        }
        .accessibilityHidden(true)
    }
}

struct ClockFlipCard: View {
    var glyph: String
    var height: CGFloat
    var size: CGFloat
    @State private var from: String?
    @State private var progress: Double = 1
    @Environment(\.metrics) private var m

    var body: some View {
        ClockFlipStack(old: from ?? glyph, new: glyph, progress: progress, height: height, size: size)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .clipShape(RoundedRectangle(cornerRadius: m.u(3.5), style: .continuous))
            .onChange(of: glyph) { old, _ in
                from = old
                progress = 0
                withAnimation(.easeIn(duration: 0.5)) { progress = 1 }
            }
    }
}

/// Static halves plus the falling flap; `progress` 0 → 1 drives the flip.
private struct ClockFlipStack: View, Animatable {
    var old: String
    var new: String
    var progress: Double
    var height: CGFloat
    var size: CGFloat
    @Environment(\.metrics) private var m

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let flipping = progress < 1
        ZStack {
            VStack(spacing: 0) {
                ClockFlipHalf(glyph: new, top: true, height: height, size: size)
                ClockFlipHalf(glyph: flipping ? old : new, top: false, height: height, size: size)
            }
            if flipping {
                if progress < 0.5 {
                    ClockFlipHalf(glyph: old, top: true, height: height, size: size)
                        .rotation3DEffect(.degrees(progress * 180), axis: (x: -1, y: 0, z: 0), anchor: .bottom, perspective: 0.45)
                        .frame(maxHeight: .infinity, alignment: .top)
                } else {
                    ClockFlipHalf(glyph: new, top: false, height: height, size: size)
                        .rotation3DEffect(.degrees((1 - progress) * 180), axis: (x: 1, y: 0, z: 0), anchor: .top, perspective: 0.45)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
            // The split: a dark gap with a faint highlight on the lower flap's edge.
            VStack(spacing: 0) {
                Rectangle().fill(.black).frame(height: m.u(1))
                Rectangle().fill(.white.opacity(0.08)).frame(height: m.u(0.5))
            }
        }
    }
}

/// One half of a flap: matte black card, white grotesque numeral, a slight sheen on the upper half.
private struct ClockFlipHalf: View {
    var glyph: String
    var top: Bool
    var height: CGFloat
    var size: CGFloat

    var body: some View {
        ZStack {
            LinearGradient(colors: top ? [Color(white: 0.2), Color(white: 0.15)] : [Color(white: 0.14), Color(white: 0.11)],
                           startPoint: .top, endPoint: .bottom)
            Text(verbatim: glyph)
                .font(.dock(size, .semibold, mono: true))
                .foregroundStyle(Color(white: 0.98))
                .shadow(color: .black.opacity(0.5), radius: 0.5, y: 0.5)
                .offset(y: ClockFormat.digitDrop(size))
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .frame(height: height / 2, alignment: top ? .top : .bottom)
                .padding(.vertical, 1.5)
                .clipped()
        }
        .frame(height: height / 2)
    }
}

// MARK: - Analog clocks

struct ClockAnalogView: View {
    let w: WidgetInstance
    let light: Bool
    @Environment(\.metrics) private var m
    @Environment(\.palette) private var p

    var body: some View {
        let seconds = w.bool("seconds", true)
        let diameter = m.u(50)
        // The reference faces sit a little right of and below the tile centre.
        let shift = CGSize(width: light ? 1 : 0.5, height: 0.5)
        Tile(width: w.kind.spec.width) {
            ClockTicker(seconds: seconds) { date in
                let hands = ClockHands(date)
                Canvas { ctx, size in
                    if light {
                        ClockAnalogDraw.light(ctx, size: size, hands: hands, seconds: seconds)
                    } else {
                        ClockAnalogDraw.dark(ctx, size: size, hands: hands, seconds: seconds, ink: p.clockInk,
                                             ring: p.primary.opacity(0.151), second: p.accent(ClockTint.stopwatch),
                                             hub: p.primary.opacity(0.87))
                    }
                }
                .frame(width: diameter, height: diameter)
                .offset(x: m.u(shift.width), y: m.u(shift.height))
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// Hand angles in degrees, clockwise from 12.
private struct ClockHands {
    var hour: Double
    var minute: Double
    var second: Double

    init(_ date: Date) {
        let c = Calendar.current.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        let s = Double(c.second ?? 0), mi = Double(c.minute ?? 0), h = Double((c.hour ?? 0) % 12)
        if ReferenceScene.isActive {
            // The reference frames pose a quartz movement: hour and minute hands on their marks,
            // the seconds hand at a fractional second.
            second = (s + Double(c.nanosecond ?? 0) / 1e9) * 6
            minute = mi * 6
            hour = (h + mi / 60) * 30
            return
        }
        second = s * 6
        minute = (mi + s / 60) * 6
        hour = (h + mi / 60 + s / 3600) * 30
    }
}

private enum ClockAnalogDraw {
    static let lightHand = Color(white: 0.12)
    static let lightHub = Color(white: 0.18)
    static let lightTick = Color(white: 0.28)
    static let lightDot = Color(white: 0.75)
    static let lightRing = Color(white: 0.95)
    static let lightEdge = Color(white: 0.9)
    static let lightRed = Color(red: 232 / 255, green: 61 / 255, blue: 51 / 255)

    /// Point at `radius` along `degrees` (clockwise from 12) from `c`.
    static func point(_ c: CGPoint, _ degrees: Double, _ radius: CGFloat) -> CGPoint {
        let a = (degrees - 90) * .pi / 180
        return CGPoint(x: c.x + radius * CGFloat(cos(a)), y: c.y + radius * CGFloat(sin(a)))
    }

    /// Point `radius` along the hand and `side` across it (positive = clockwise side).
    static func point(_ c: CGPoint, _ degrees: Double, _ radius: CGFloat, side: CGFloat) -> CGPoint {
        let p = point(c, degrees, radius)
        let a = degrees * .pi / 180
        return CGPoint(x: p.x + side * CGFloat(cos(a)), y: p.y + side * CGFloat(sin(a)))
    }

    static func hand(_ ctx: GraphicsContext, _ c: CGPoint, _ degrees: Double, length: CGFloat, tail: CGFloat, width: CGFloat, color: Color, cap: CGLineCap = .round) {
        var path = Path()
        path.move(to: point(c, degrees + 180, tail))
        path.addLine(to: point(c, degrees, length))
        ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: cap))
    }

    /// A hand that narrows from `base` at the hub to `tip`, with a straight counterweight of `tailWidth`.
    static func taperedHand(_ ctx: GraphicsContext, _ c: CGPoint, _ degrees: Double, length: CGFloat, base: CGFloat, tip: CGFloat,
                            tail: CGFloat, tailWidth: CGFloat, color: Color) {
        var path = Path()
        path.move(to: point(c, degrees, -tail, side: -tailWidth / 2))
        path.addLine(to: point(c, degrees, 0, side: -base / 2))
        path.addLine(to: point(c, degrees, length, side: -tip / 2))
        path.addLine(to: point(c, degrees, length, side: tip / 2))
        path.addLine(to: point(c, degrees, 0, side: base / 2))
        path.addLine(to: point(c, degrees, -tail, side: tailWidth / 2))
        path.closeSubpath()
        ctx.fill(path, with: .color(color))
    }

    static func disc(_ ctx: GraphicsContext, _ c: CGPoint, _ r: CGFloat, _ color: Color) {
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(color))
    }

    /// Classic white face: a soft rim, a faint inner ring, minute dots, hour ticks (longer quarters),
    /// tapered black hour/minute hands and a thin red seconds hand.
    static func light(_ ctx: GraphicsContext, size: CGSize, hands: ClockHands, seconds: Bool) {
        let d = min(size.width, size.height)
        let k = d / 50 // design units → points
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let face = CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d)
        ctx.fill(Path(ellipseIn: face), with: .radialGradient(
            Gradient(stops: [.init(color: .white, location: 0), .init(color: .white, location: 0.94),
                             .init(color: lightEdge, location: 0.98), .init(color: lightEdge, location: 1)]),
            center: c, startRadius: 0, endRadius: d / 2))
        let ringR = 21.55 * k
        ctx.stroke(Path(ellipseIn: CGRect(x: c.x - ringR, y: c.y - ringR, width: ringR * 2, height: ringR * 2)),
                   with: .color(lightRing), lineWidth: 0.7 * k)

        // Minute dots.
        let dot = 1.1 * k
        for i in 0..<60 where i % 5 != 0 {
            let pt = point(c, Double(i) * 6, 19.2 * k)
            ctx.fill(Path(CGRect(x: pt.x - dot / 2, y: pt.y - dot / 2, width: dot, height: dot)), with: .color(lightDot))
        }
        // Hour ticks: the quarters are longer and heavier.
        for i in 0..<12 {
            let quarter = i % 3 == 0
            var path = Path()
            path.move(to: point(c, Double(i) * 30, (quarter ? 17.3 : 17.6) * k))
            path.addLine(to: point(c, Double(i) * 30, (quarter ? 21.5 : 21.1) * k))
            ctx.stroke(path, with: .color(lightTick),
                       style: StrokeStyle(lineWidth: (quarter ? 2 : 1) * k, lineCap: .round))
        }

        taperedHand(ctx, c, hands.hour, length: 13.35 * k, base: 3 * k, tip: 1.05 * k,
                    tail: 3.65 * k, tailWidth: 1.3 * k, color: lightHand)
        taperedHand(ctx, c, hands.minute, length: 19.35 * k, base: 1.9 * k, tip: 1.1 * k,
                    tail: 4.75 * k, tailWidth: 1.4 * k, color: lightHand)
        disc(ctx, c, 2.5 * k, lightHub)
        if seconds {
            taperedHand(ctx, c, hands.second, length: 20.75 * k, base: 0.75 * k, tip: 0.2 * k,
                        tail: 5.5 * k, tailWidth: 0.7 * k, color: lightRed)
        }
        disc(ctx, c, 1.05 * k, lightRed)
    }

    /// Minimal dark face: a faint ring, white hour and minute hands, a long blue seconds hand.
    static func dark(_ ctx: GraphicsContext, size: CGSize, hands: ClockHands, seconds: Bool, ink: Color, ring: Color, second: Color, hub: Color) {
        let d = min(size.width, size.height)
        let k = d / 50
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        ctx.stroke(Path(ellipseIn: CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d).insetBy(dx: 0.5 * k, dy: 0.5 * k)),
                   with: .color(ring), lineWidth: 1 * k)
        hand(ctx, c, hands.hour, length: 11 * k, tail: 1 * k, width: 2 * k, color: ink)
        hand(ctx, c, hands.minute, length: 18 * k, tail: 1.8 * k, width: 0.85 * k, color: ink, cap: .butt)
        if seconds {
            hand(ctx, c, hands.second, length: 20 * k, tail: 1.85 * k, width: 0.95 * k, color: second, cap: .butt)
        }
        disc(ctx, c, 1.5 * k, hub)
    }
}

// MARK: - Pixel clock

/// Braun-style LED clock: dot-matrix time in the widget's colour (yellow colon) behind a smoked window
/// set in the plastic housing.
struct ClockPixelView: View {
    let w: WidgetInstance
    @Environment(\.metrics) private var m
    @Environment(\.palette) private var p

    var body: some View {
        let accent = p.accent(Color(hex: w.string("color", "#30D158")))
        let light = ClockBraun.isLight(w, p)
        Tile(width: w.kind.spec.width, padding: .all(6), fill: ClockBraun.housing(light)) {
            ClockTicker { date in
                let text = Fmt.clock(date)
                Canvas { ctx, size in
                    ClockDotMatrix.draw(text, in: ctx, size: size, on: accent, off: accent.opacity(0.1), colon: ClockBraun.yellow)
                }
                // LED glow
                .shadow(color: accent.opacity(0.6), radius: m.u(2.5))
                .padding(.horizontal, m.u(6))
                .padding(.vertical, m.u(7))
                .background(ClockBraun.window(radius: m.u(6), light: light))
            }
        }
        .overlay(ClockBraun.bevel(radius: m.tileRadius, light: light))
        .environment(\.layoutDirection, .leftToRight)
    }
}

enum ClockDotMatrix {
    /// Column bitmaps (5 wide × 7 tall) for Latin, Persian (۰–۹) and Arabic-Indic (٠–٩) digits.
    private static let glyphs: [Character: [String]] = {
        var g: [Character: [String]] = [
            "0": [".###.", "#...#", "#...#", "#...#", "#...#", "#...#", ".###."],
            "1": ["..#..", ".##..", "..#..", "..#..", "..#..", "..#..", ".###."],
            "2": [".###.", "#...#", "....#", "...#.", "..#..", ".#...", "#####"],
            "3": [".###.", "#...#", "....#", "..##.", "....#", "#...#", ".###."],
            "4": ["...#.", "..##.", ".#.#.", "#..#.", "#####", "...#.", "...#."],
            "5": ["#####", "#....", "####.", "....#", "....#", "#...#", ".###."],
            "6": ["..##.", ".#...", "#....", "####.", "#...#", "#...#", ".###."],
            "7": ["#####", "....#", "...#.", "..#..", ".#...", ".#...", ".#..."],
            "8": [".###.", "#...#", "#...#", ".###.", "#...#", "#...#", ".###."],
            "9": [".###.", "#...#", "#...#", ".####", "....#", "...#.", ".##.."]
        ]
        let persian: [[String]] = [
            [".....", ".....", "..#..", ".#.#.", "..#..", ".....", "....."], // ۰
            [".#...", "..#..", "..#..", "..#..", "..#..", "..#..", "..#.."], // ۱
            ["#...#", "#...#", ".###.", ".#...", "..#..", "..#..", "..#.."], // ۲
            ["#.#.#", "#.#.#", ".#.#.", ".#...", "..#..", "..#..", "..#.."], // ۳
            ["..###", ".#...", "..##.", ".#...", "#....", "#....", ".###."], // ۴
            ["..#..", ".#.#.", "#...#", "#...#", "#...#", "#.#.#", ".#.#."], // ۵
            ["####.", "....#", "....#", "...#.", "..#..", ".#...", "#...."], // ۶
            ["#...#", "#...#", ".#.#.", ".#.#.", ".#.#.", "..#..", "..#.."], // ۷
            ["..#..", "..#..", ".#.#.", ".#.#.", ".#.#.", "#...#", "#...#"], // ۸
            [".###.", "#...#", "#...#", ".####", "....#", "....#", "....#"]  // ۹
        ]
        for (i, rows) in persian.enumerated() {
            g[Character(UnicodeScalar(0x06F0 + i)!)] = rows
            g[Character(UnicodeScalar(0x0660 + i)!)] = rows
        }
        // Arabic-Indic 4, 5, 6 differ from the Persian forms.
        g["٤"] = ["...##", "..#..", ".#...", "..##.", ".#...", "#....", ".####"]
        g["٥"] = [".....", "..#..", ".#.#.", "#...#", "#...#", ".#.#.", "..#.."]
        g["٦"] = ["####.", "....#", "....#", "....#", "....#", "....#", "....#"]
        return g
    }()

    private static func columns(_ ch: Character) -> Int { ch == ":" ? 1 : 5 }

    /// `colon` lights the separator dots in their own colour (nil = `on`).
    static func draw(_ text: String, in ctx: GraphicsContext, size: CGSize, on: Color, off: Color, colon: Color? = nil) {
        let chars = Array(text)
        guard !chars.isEmpty else { return }
        let cols = chars.reduce(0) { $0 + columns($1) } + chars.count - 1
        let pitch = min(size.width / CGFloat(cols), size.height / 7)
        let d = pitch * 0.78
        let x0 = (size.width - pitch * CGFloat(cols)) / 2
        let y0 = (size.height - pitch * 7) / 2

        var lit = Path()
        var sep = Path()
        var dim = Path()
        var col = 0
        for (i, ch) in chars.enumerated() {
            let w = columns(ch)
            let rows: [String]
            if ch == ":" {
                rows = [".", ".", "#", ".", "#", ".", "."]
            } else {
                rows = glyphs[ch] ?? Array(repeating: ".....", count: 7)
            }
            for r in 0..<7 {
                let bits = Array(rows[r])
                for c in 0..<w {
                    let rect = CGRect(x: x0 + CGFloat(col + c) * pitch + (pitch - d) / 2, y: y0 + CGFloat(r) * pitch + (pitch - d) / 2, width: d, height: d)
                    if c < bits.count, bits[c] == "#" { if ch == ":" { sep.addEllipse(in: rect) } else { lit.addEllipse(in: rect) } } else { dim.addEllipse(in: rect) }
                }
            }
            col += w
            // Dim spacer column between characters keeps the matrix uniform.
            if i < chars.count - 1 {
                for r in 0..<7 {
                    dim.addEllipse(in: CGRect(x: x0 + CGFloat(col) * pitch + (pitch - d) / 2, y: y0 + CGFloat(r) * pitch + (pitch - d) / 2, width: d, height: d))
                }
                col += 1
            }
        }
        ctx.fill(dim, with: .color(off))
        ctx.fill(lit, with: .color(on))
        ctx.fill(sep, with: .color(colon ?? on))
    }
}
