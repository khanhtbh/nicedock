import SwiftUI

/// Sky shared by Sky Strip and Lofi Window: time-of-day gradient, stars, sun or moon, and the current weather.
enum AmbientSky {
    struct RGB: Equatable {
        var r, g, b: Double
        func mix(_ o: RGB, _ t: Double) -> RGB { RGB(r: r + (o.r - r) * t, g: g + (o.g - g) * t, b: b + (o.b - b) * t) }
        func scaled(_ k: Double) -> RGB { RGB(r: r * k, g: g * k, b: b * k) }
        var color: Color { Color(red: r, green: g, blue: b) }
        var luma: Double { 0.3 * r + 0.59 * g + 0.11 * b }
    }

    struct Pair: Equatable { var top: RGB; var bottom: RGB }
    static let night = Pair(top: RGB(r: 0.02, g: 0.04, b: 0.12), bottom: RGB(r: 0.07, g: 0.1, b: 0.24))
    static let twilight = Pair(top: RGB(r: 0.18, g: 0.17, b: 0.42), bottom: RGB(r: 0.95, g: 0.55, b: 0.45))
    static let golden = Pair(top: RGB(r: 0.32, g: 0.45, b: 0.78), bottom: RGB(r: 1, g: 0.72, b: 0.45))
    static let day = Pair(top: RGB(r: 0.18, g: 0.48, b: 0.9), bottom: RGB(r: 0.58, g: 0.8, b: 0.98))

    /// What the sky needs, as seconds since local midnight at the location.
    struct Conditions { var now: Double; var rise: Double; var set: Double; var code: Int }

    /// Current conditions for `city`; without weather data, a clear sky with 6:30 sunrise and 18:30 sunset.
    @MainActor static func conditions(city: String, date: Date) -> Conditions {
        let snap = WeatherService.shared.snapshot(city)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = snap.flatMap { TimeZone(identifier: $0.timeZone) } ?? .current
        func tod(_ d: Date) -> Double { d.timeIntervalSince(cal.startOfDay(for: d)) }
        return Conditions(now: tod(date), rise: snap?.today?.sunrise.map(tod) ?? 6.5 * 3600,
                          set: snap?.today?.sunset.map(tod) ?? 18.5 * 3600, code: snap?.code ?? 0)
    }

    /// Keyframes are minutes from sunrise (before midday) or from sunset (after).
    static func colors(now: Double, rise: Double, set: Double) -> Pair {
        let (x, keys): (Double, [(Double, Pair)]) = now < (rise + set) / 2
            ? ((now - rise) / 60, [(-60, night), (-5, twilight), (35, golden), (100, day)])
            : ((now - set) / 60, [(-100, day), (-35, golden), (5, twilight), (60, night)])
        guard x > keys[0].0 else { return keys[0].1 }
        for (a, b) in zip(keys, keys.dropFirst()) where x <= b.0 {
            let f = (x - a.0) / (b.0 - a.0)
            return Pair(top: a.1.top.mix(b.1.top, f), bottom: a.1.bottom.mix(b.1.bottom, f))
        }
        return keys[keys.count - 1].1
    }

    /// 0 in daylight … 1 at night.
    static func darkness(_ p: Pair) -> Double { max(0, min(1, 1 - (p.top.luma - 0.05) / 0.2)) }

    static func isRain(_ code: Int) -> Bool { (51...67).contains(code) || (80...82).contains(code) || code >= 95 }
    static func isSnow(_ code: Int) -> Bool { (71...77).contains(code) || code == 85 || code == 86 }

    /// Draws the sky into `rect` (caller clips). Sun and moon rise from and set into `horizon`. Returns the colours used.
    @discardableResult
    static func draw(_ g: GraphicsContext, in rect: CGRect, horizon: CGFloat, u: CGFloat, t: Double, sky: Conditions) -> Pair {
        let pair = colors(now: sky.now, rise: sky.rise, set: sky.set)
        let dark = darkness(pair)
        let skyH = horizon - rect.minY
        g.fill(Path(rect), with: .linearGradient(Gradient(colors: [pair.top.color, pair.bottom.color]),
                                                 startPoint: CGPoint(x: rect.midX, y: rect.minY), endPoint: CGPoint(x: rect.midX, y: horizon)))
        // Stars
        if dark > 0.05 {
            for i in 0..<18 {
                let p = CGPoint(x: rect.minX + rect.width * AmbientWidgets.hash(i), y: rect.minY + skyH * 0.85 * AmbientWidgets.hash(i + 100))
                let s = (i % 4 == 0 ? 1.3 : 0.8) * u
                g.fill(Path(ellipseIn: CGRect(x: p.x - s / 2, y: p.y - s / 2, width: s, height: s)),
                       with: .color(.white.opacity(dark * (0.45 + 0.4 * sin(t * 1.7 + Double(i) * 2.1)))))
            }
        }
        // Sun by day, moon by night, each along its own arc
        let dayLen = sky.set - sky.rise
        let isDay = sky.now >= sky.rise && sky.now <= sky.set
        let prog = isDay ? (sky.now - sky.rise) / dayLen
                         : (sky.now - sky.set + 86400).truncatingRemainder(dividingBy: 86400) / (86400 - dayLen)
        let c = CGPoint(x: rect.minX + rect.width * (0.08 + 0.84 * prog), y: horizon + 2 * u - skyH * 0.78 * CGFloat(sin(prog * .pi)))
        func disc(_ r: CGFloat, at p: CGPoint = c) -> Path { Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)) }
        if isDay {
            let low = 1 - sin(prog * .pi)  // redder near the horizon
            let veil = sky.code >= 3 ? 0.35 : 1  // overcast or worse: a pale sun behind the clouds
            g.fill(disc(16 * u), with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.9, blue: 0.6).opacity(0.5 * veil), .clear]),
                                                       center: c, startRadius: 0, endRadius: 16 * u))
            g.fill(disc(4.5 * u), with: .color(Color(red: 1, green: 0.96 - 0.3 * low, blue: 0.72 - 0.45 * low).opacity(veil)))
        } else {
            g.fill(disc(10 * u), with: .radialGradient(Gradient(colors: [.white.opacity(0.18), .clear]), center: c, startRadius: 0, endRadius: 10 * u))
            g.fill(disc(4 * u), with: .color(Color(white: 0.94)))
            g.fill(disc(3.7 * u, at: CGPoint(x: c.x + 1.8 * u, y: c.y - 1 * u)), with: .color(pair.top.mix(pair.bottom, 0.3).color))
        }
        // Clouds
        let clouds = sky.code == 0 ? 0 : sky.code == 1 ? 1 : sky.code == 2 ? 2 : 3
        let grey = sky.code >= 3 ? 0.78 : 1.0
        let cloudColor = Color(white: grey * (1 - 0.6 * dark)).opacity(0.85)
        let span = rect.width + 30 * u
        for i in 0..<clouds {
            let x = rect.minX - 15 * u + (CGFloat(t) * 1.2 * u + CGFloat(i) * span / CGFloat(clouds)).truncatingRemainder(dividingBy: span)
            let y = rect.minY + skyH * (0.28 + 0.22 * CGFloat(i % 2))
            let w = (18 + 4 * CGFloat(i)) * u
            var cloud = Path()
            cloud.addEllipse(in: CGRect(x: x - w * 0.5, y: y - w * 0.1, width: w, height: w * 0.3))
            cloud.addEllipse(in: CGRect(x: x - w * 0.32, y: y - w * 0.3, width: w * 0.38, height: w * 0.38))
            cloud.addEllipse(in: CGRect(x: x - w * 0.02, y: y - w * 0.24, width: w * 0.3, height: w * 0.3))
            g.fill(cloud, with: .color(cloudColor))
        }
        // Fog, rain, snow
        if sky.code == 45 || sky.code == 48 {
            for k in 0..<2 {
                g.fill(Path(CGRect(x: rect.minX, y: horizon - CGFloat(k + 1) * 5 * u, width: rect.width, height: 3.5 * u)),
                       with: .color(.white.opacity(0.22)))
            }
        }
        let h = rect.height
        if isRain(sky.code) {
            for i in 0..<22 {
                let x = rect.minX + rect.width * AmbientWidgets.hash(i + 200)
                let y = rect.minY + (CGFloat(t) * 70 * u + AmbientWidgets.hash(i + 300) * h).truncatingRemainder(dividingBy: h)
                var drop = Path()
                drop.move(to: CGPoint(x: x, y: y))
                drop.addLine(to: CGPoint(x: x - 1 * u, y: y + 4 * u))
                g.stroke(drop, with: .color(.white.opacity(0.45)), lineWidth: 0.7 * u)
            }
        } else if isSnow(sky.code) {
            for i in 0..<16 {
                let y = rect.minY + (CGFloat(t) * 9 * u + AmbientWidgets.hash(i + 300) * h).truncatingRemainder(dividingBy: h)
                let x = rect.minX + rect.width * AmbientWidgets.hash(i + 200) + CGFloat(sin(t + Double(i))) * 2 * u
                g.fill(disc(0.9 * u, at: CGPoint(x: x, y: y)), with: .color(.white.opacity(0.85)))
            }
        }
        return pair
    }
}

// MARK: - Sky Strip (160 pt): the sky outside over rolling hills

struct AmbientSkyTile: View {
    let w: WidgetInstance
    @Environment(\.metrics) private var m

    var body: some View {
        let city = w.string("city")
        let snap = WeatherService.shared.snapshot(city)
        Tile(width: w.kind.spec.width) {
            TimelineView(.animation(minimumInterval: 1.0 / 15, paused: ReferenceScene.isActive)) { ctx in
                let date = ReferenceScene.date(ctx.date)
                let sky = AmbientSky.conditions(city: city, date: date)
                Canvas { g, size in
                    let u = m.u(1), horizon = size.height - 11 * u
                    let pair = AmbientSky.draw(g, in: CGRect(origin: .zero, size: size), horizon: horizon, u: u, t: AmbientWidgets.time(date), sky: sky)
                    let dark = AmbientSky.darkness(pair)
                    for k in 0..<2 {
                        var hill = Path()
                        hill.move(to: CGPoint(x: 0, y: size.height))
                        for x in stride(from: 0, through: size.width + 4 * u, by: 4 * u) {
                            let wave = sin(x / u * (0.045 + 0.02 * CGFloat(k)) + CGFloat(k) * 2) * 3 + 2
                            hill.addLine(to: CGPoint(x: x, y: horizon + CGFloat(k) * 5 * u - wave * u))
                        }
                        hill.addLine(to: CGPoint(x: size.width + 4 * u, y: size.height))
                        hill.closeSubpath()
                        let land = AmbientSky.RGB(r: 0.24, g: 0.42, b: 0.28).mix(pair.bottom, 0.3).scaled((k == 0 ? 0.8 : 0.55) * (1 - 0.7 * dark))
                        g.fill(hill, with: .color(land.color))
                    }
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { Panels.shared.toggle(w.id) { WeatherPanel(city: city) } }
        .task(id: city) { await WeatherService.shared.keepFresh(city) }
        .help(snap.flatMap { s in
            s.today.flatMap { d in d.sunrise.flatMap { r in d.sunset.map { L("Sunrise %@ · Sunset %@", WeatherFmt.time(r, s.timeZone), WeatherFmt.time($0, s.timeZone)) } } }
        } ?? L("Sky Strip"))
    }
}

// MARK: - Lofi Window (120 pt): a cozy room; the window shows the real sky over a city

struct AmbientLofiTile: View {
    let w: WidgetInstance
    @Environment(\.metrics) private var m

    var body: some View {
        let city = w.string("city")
        Tile(width: w.kind.spec.width) {
            TimelineView(.animation(minimumInterval: 1.0 / 15, paused: ReferenceScene.isActive)) { ctx in
                let date = ReferenceScene.date(ctx.date)
                let sky = AmbientSky.conditions(city: city, date: date)
                Canvas { g, size in AmbientLofi.draw(g, size: size, u: m.u(1), t: AmbientWidgets.time(date), sky: sky) }
            }
        }
        .task(id: city) { await WeatherService.shared.keepFresh(city) }
    }
}

enum AmbientLofi {
    typealias RGB = AmbientSky.RGB

    static func draw(_ g: GraphicsContext, size: CGSize, u: CGFloat, t: Double, sky: AmbientSky.Conditions) {
        let dark = AmbientSky.darkness(AmbientSky.colors(now: sky.now, rise: sky.rise, set: sky.set))
        let W = size.width, H = size.height
        let warm = Color(red: 1, green: 0.8, blue: 0.48)
        let wood = RGB(r: 0.5, g: 0.33, b: 0.22).scaled(1 - 0.45 * dark)

        // Wall, then the lamp's glow on it
        g.fill(Path(CGRect(origin: .zero, size: size)), with: .color(RGB(r: 0.44, g: 0.34, b: 0.32).mix(RGB(r: 0.12, g: 0.09, b: 0.15), dark).color))
        let lx = W - 16 * u, deskY = H - 9 * u, shadeY = deskY - 27 * u
        if dark > 0.05 {
            g.fill(Path(ellipseIn: CGRect(x: lx - 38 * u, y: shadeY - 30 * u, width: 76 * u, height: 76 * u)),
                   with: .radialGradient(Gradient(colors: [warm.opacity(0.42 * dark), .clear]), center: CGPoint(x: lx, y: shadeY + 8 * u), startRadius: 0, endRadius: 38 * u))
        }

        // Window: sky, city skyline, frame, sill
        let win = CGRect(x: 9 * u, y: 7 * u, width: 52 * u, height: 38 * u)
        var inside = g
        inside.clip(to: Path(win))
        AmbientSky.draw(inside, in: win, horizon: win.maxY - 4 * u, u: u, t: t, sky: sky)
        skyline(inside, in: win, u: u, dark: dark)
        let frame = wood.scaled(1.1).color
        g.stroke(Path(win.insetBy(dx: -1.2 * u, dy: -1.2 * u)), with: .color(frame), lineWidth: 2.4 * u)
        var bars = Path()
        bars.move(to: CGPoint(x: win.midX, y: win.minY)); bars.addLine(to: CGPoint(x: win.midX, y: win.maxY))
        bars.move(to: CGPoint(x: win.minX, y: win.midY)); bars.addLine(to: CGPoint(x: win.maxX, y: win.midY))
        g.stroke(bars, with: .color(frame), lineWidth: 1.4 * u)
        g.fill(Path(roundedRect: CGRect(x: win.minX - 4 * u, y: win.maxY + 0.8 * u, width: win.width + 8 * u, height: 3 * u), cornerRadius: 0.8 * u),
               with: .color(wood.scaled(1.25).color))

        // Plant on the sill
        let potX = win.maxX - 12 * u, potTop = win.maxY - 5 * u
        var pot = Path()
        pot.addLines([CGPoint(x: potX - 0.5 * u, y: potTop), CGPoint(x: potX + 7.5 * u, y: potTop),
                      CGPoint(x: potX + 6.3 * u, y: win.maxY + 0.8 * u), CGPoint(x: potX + 0.7 * u, y: win.maxY + 0.8 * u)])
        pot.closeSubpath()
        for (i, angle) in [-38.0, -14, 10, 34].enumerated() {
            var leaf = g
            leaf.translateBy(x: potX + 3.5 * u, y: potTop)
            leaf.rotate(by: .degrees(angle + sin(t * 0.8 + Double(i)) * 3))
            leaf.fill(Path(ellipseIn: CGRect(x: -1.4 * u, y: -9 * u, width: 2.8 * u, height: 9 * u)),
                      with: .color(RGB(r: 0.3, g: 0.6, b: 0.32).scaled((i % 2 == 0 ? 0.85 : 1) * (1 - 0.5 * dark)).color))
        }
        g.fill(pot, with: .color(RGB(r: 0.78, g: 0.42, b: 0.28).scaled(1 - 0.45 * dark).color))

        // Desk
        g.fill(Path(CGRect(x: 0, y: deskY, width: W, height: H - deskY)), with: .color(wood.scaled(0.8).color))
        g.fill(Path(CGRect(x: 0, y: deskY, width: W, height: 0.8 * u)), with: .color(wood.scaled(1.2).color))

        // Mug with steam
        let mx = W - 40 * u
        g.stroke(Path(ellipseIn: CGRect(x: mx + 5 * u, y: deskY - 6 * u, width: 3.4 * u, height: 3.6 * u)), with: .color(Color(white: 0.85 - 0.35 * dark)), lineWidth: 1 * u)
        g.fill(Path(roundedRect: CGRect(x: mx, y: deskY - 7.5 * u, width: 6.5 * u, height: 7.5 * u), cornerRadius: 1.2 * u),
               with: .color(Color(white: 0.9 - 0.35 * dark)))
        for k in 0..<2 {
            var steam = Path()
            let sx = mx + 2 * u + CGFloat(k) * 2.5 * u
            steam.move(to: CGPoint(x: sx, y: deskY - 9 * u))
            for s in 1...8 {
                let yy = CGFloat(s) * 1.2 * u
                steam.addLine(to: CGPoint(x: sx + CGFloat(sin(Double(yy / u) * 0.6 - t * 2 + Double(k) * 1.5)) * 1.1 * u, y: deskY - 9 * u - yy))
            }
            g.stroke(steam, with: .linearGradient(Gradient(colors: [.white.opacity(0.45), .clear]), startPoint: CGPoint(x: sx, y: deskY - 9 * u),
                                                  endPoint: CGPoint(x: sx, y: deskY - 19 * u)), style: StrokeStyle(lineWidth: 0.8 * u, lineCap: .round))
        }

        // Desk lamp: lit cone at night
        if dark > 0.05 {
            var cone = Path()
            cone.addLines([CGPoint(x: lx - 7 * u, y: shadeY + 8 * u), CGPoint(x: lx + 7 * u, y: shadeY + 8 * u),
                           CGPoint(x: lx + 15 * u, y: deskY), CGPoint(x: lx - 15 * u, y: deskY)])
            cone.closeSubpath()
            g.fill(cone, with: .linearGradient(Gradient(colors: [warm.opacity(0.4 * dark), warm.opacity(0.05 * dark)]),
                                               startPoint: CGPoint(x: lx, y: shadeY), endPoint: CGPoint(x: lx, y: deskY)))
        }
        let metal = Color(white: 0.25 + 0.2 * (1 - dark))
        g.fill(Path(ellipseIn: CGRect(x: lx - 5 * u, y: deskY - 1.6 * u, width: 10 * u, height: 3 * u)), with: .color(metal))
        var stem = Path()
        stem.move(to: CGPoint(x: lx, y: deskY - 1 * u)); stem.addLine(to: CGPoint(x: lx, y: shadeY + 6 * u))
        g.stroke(stem, with: .color(metal), lineWidth: 1.2 * u)
        var shade = Path()
        shade.addLines([CGPoint(x: lx - 4 * u, y: shadeY), CGPoint(x: lx + 4 * u, y: shadeY), CGPoint(x: lx + 7.5 * u, y: shadeY + 8 * u), CGPoint(x: lx - 7.5 * u, y: shadeY + 8 * u)])
        shade.closeSubpath()
        g.fill(shade, with: .color(RGB(r: 0.86, g: 0.62, b: 0.4).mix(RGB(r: 1, g: 0.85, b: 0.55), dark).scaled(1 - 0.2 * (1 - dark)).color))
    }

    /// City silhouette along the bottom of the window; windows light up after dark.
    static func skyline(_ g: GraphicsContext, in win: CGRect, u: CGFloat, dark: Double) {
        let body = RGB(r: 0.3, g: 0.33, b: 0.42).mix(RGB(r: 0.05, g: 0.05, b: 0.1), dark).color
        let lit = Color(red: 1, green: 0.85, blue: 0.5).opacity(0.9 * dark)
        var x = win.minX, i = 0
        while x < win.maxX {
            let bw = (5 + 5 * AmbientWidgets.hash(i)) * u, bh = (6 + 12 * AmbientWidgets.hash(i + 50)) * u
            let b = CGRect(x: x, y: win.maxY - bh, width: bw, height: bh)
            g.fill(Path(b), with: .color(body))
            if dark > 0.3 {
                var n = 0
                for wy in stride(from: b.minY + 2 * u, to: b.maxY - 1.5 * u, by: 2.6 * u) {
                    for wx in stride(from: b.minX + 1.2 * u, to: b.maxX - 1.2 * u, by: 2.2 * u) {
                        n += 1
                        if AmbientWidgets.hash(i * 31 + n) > 0.6 { g.fill(Path(CGRect(x: wx, y: wy, width: 0.9 * u, height: 0.9 * u)), with: .color(lit)) }
                    }
                }
            }
            x += bw + 0.6 * u
            i += 1
        }
    }
}
