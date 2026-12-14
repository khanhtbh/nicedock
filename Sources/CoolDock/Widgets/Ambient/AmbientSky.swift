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

// MARK: - Sky Strip (160 pt): flat illustrated weather card — big temperature over a scene that matches the weather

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
                Canvas { g, size in AmbientSkyCard.draw(g, size: size, u: m.u(1), t: AmbientWidgets.time(date), sky: sky, label: snap != nil) }
            }
            .overlay(alignment: .topLeading) {
                if let snap {
                    HStack(alignment: .top, spacing: m.u(4)) {
                        // Big numeral with a small raised degree sign, as on the reference cards.
                        HStack(alignment: .top, spacing: m.u(1)) {
                            Text(verbatim: Fmt.temp(snap.temp).replacingOccurrences(of: "°", with: ""))
                                .font(.system(size: m.u(27), weight: .heavy).width(.condensed)).monospacedDigit()
                            Text(verbatim: "°").font(.system(size: m.u(9), weight: .semibold)).padding(.top, m.u(2))
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            Text(WeatherCode.title(snap.code)).font(.system(size: m.u(8.5), weight: .semibold))
                            Text(snap.weatherPlace).font(.system(size: m.u(8), weight: .medium)).opacity(0.85)
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .padding(.top, m.u(9))
                    }
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.18), radius: m.u(1.5), y: m.u(0.5))
                    .padding(.leading, m.u(9))
                    .padding(.top, m.u(5))
                    .padding(.trailing, m.u(30))  // keep clear of the sun / moon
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

/// One flat palette per kind of weather (sunny, sunset, clear night, cloudy, haze, rain, thunder, snow), with soft
/// rolling hills, and the scene's own props: sun, moon and stars, drifting clouds, peaks, rain, snow or lightning.
enum AmbientSkyCard {
    typealias RGB = AmbientSky.RGB

    enum Scene: Equatable { case sunny, sunset, night, cloudy, haze, rain, thunder, snow }

    struct Look { var top: RGB; var bottom: RGB; var far: RGB; var near: RGB }

    static func scene(_ sky: AmbientSky.Conditions) -> Scene {
        let code = sky.code
        if code >= 95 { return .thunder }
        if AmbientSky.isSnow(code) { return .snow }
        if AmbientSky.isRain(code) { return .rain }
        if code == 45 || code == 48 { return .haze }
        if code == 3 { return .cloudy }
        let isDay = sky.now >= sky.rise && sky.now <= sky.set
        if min(abs(sky.now - sky.rise), abs(sky.now - sky.set)) < 45 * 60 { return .sunset }
        return isDay ? .sunny : .night
    }

    static func look(_ s: Scene) -> Look {
        func c(_ r: Double, _ g: Double, _ b: Double) -> RGB { RGB(r: r, g: g, b: b) }
        switch s {
        case .sunny: return Look(top: c(1, 0.6, 0.22), bottom: c(1, 0.8, 0.36), far: c(0.95, 0.62, 0.22), near: c(1, 0.8, 0.3))
        case .sunset: return Look(top: c(1, 0.5, 0.36), bottom: c(1, 0.66, 0.45), far: c(0.95, 0.4, 0.3), near: c(1, 0.5, 0.36))
        case .night: return Look(top: c(0.14, 0.32, 0.56), bottom: c(0.27, 0.5, 0.7), far: c(0.15, 0.36, 0.56), near: c(0.22, 0.46, 0.66))
        case .cloudy: return Look(top: c(0.36, 0.38, 0.42), bottom: c(0.52, 0.54, 0.57), far: c(0.42, 0.44, 0.48), near: c(0.33, 0.35, 0.39))
        case .haze: return Look(top: c(0.66, 0.7, 0.7), bottom: c(0.86, 0.8, 0.66), far: c(0.76, 0.74, 0.66), near: c(0.82, 0.76, 0.6))
        case .rain: return Look(top: c(0.2, 0.55, 0.55), bottom: c(0.34, 0.76, 0.6), far: c(0.3, 0.66, 0.58), near: c(0.24, 0.66, 0.5))
        case .thunder: return Look(top: c(0.36, 0.3, 0.78), bottom: c(0.55, 0.45, 0.95), far: c(0.48, 0.4, 0.88), near: c(0.38, 0.3, 0.8))
        case .snow: return Look(top: c(0.3, 0.6, 0.95), bottom: c(0.66, 0.84, 1), far: c(0.84, 0.92, 1), near: c(0.97, 0.99, 1))
        }
    }

    /// `label`: the temperature text is drawn over the top-left, so the sun / moon fades while passing behind it.
    static func draw(_ g: GraphicsContext, size: CGSize, u: CGFloat, t: Double, sky: AmbientSky.Conditions, label: Bool = false) {
        let scene = scene(sky)
        var look = look(scene)
        // Bad weather after dark: the same palette, dimmed.
        let isDay = sky.now >= sky.rise && sky.now <= sky.set
        if !isDay && scene != .night && scene != .sunset {
            look = Look(top: look.top.scaled(0.6), bottom: look.bottom.scaled(0.65), far: look.far.scaled(0.62), near: look.near.scaled(0.62))
        }
        let W = size.width, H = size.height
        let horizon = H * 0.66
        func disc(_ c: CGPoint, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)) }

        g.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(Gradient(colors: [look.top.color, look.bottom.color]),
                                                                          startPoint: .zero, endPoint: CGPoint(x: 0, y: H)))
        // Lightning flashes the whole sky for a moment every few seconds.
        let flash = scene == .thunder ? max(0, 1 - (t.truncatingRemainder(dividingBy: 4.5)) / 0.25) : 0
        if flash > 0 { g.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white.opacity(0.25 * flash))) }

        // Stars
        if scene == .night || scene == .snow && !isDay {
            for i in 0..<16 {
                let p = CGPoint(x: W * (0.3 + 0.7 * AmbientWidgets.hash(i)), y: horizon * 0.85 * AmbientWidgets.hash(i + 100))
                let s = (i % 4 == 0 ? 1.4 : 0.8) * u
                g.fill(disc(p, s / 2), with: .color(.white.opacity(0.5 + 0.4 * sin(t * 1.7 + Double(i) * 2.1))))
            }
        }

        // Sun by day, moon by night, each along its own arc: rising from the hills on the left, setting on the right.
        let dayLen = sky.set - sky.rise
        let prog = isDay ? (sky.now - sky.rise) / dayLen
                         : (sky.now - sky.set + 86400).truncatingRemainder(dividingBy: 86400) / (86400 - dayLen)
        // Twilight just after sunset / before sunrise: the sun stays half-down on the side it set or will rise.
        let orb = scene == .sunset && !isDay
            ? CGPoint(x: W * (sky.now > sky.set ? 0.92 : 0.08), y: horizon + 3 * u)
            : CGPoint(x: W * (0.08 + 0.84 * prog), y: horizon + 2 * u - horizon * 0.78 * CGFloat(sin(prog * .pi)))
        // Fade to 30 % inside the text block (≈ the left 70 %, top 44 pt), easing back in over 8 pt outside it.
        var o = g
        if label {
            let outside = max(orb.x - W * 0.7, orb.y - 44 * u)
            o.opacity = 0.3 + 0.7 * Double(max(0, min(1, outside / (8 * u))))
        }
        switch scene {
        case .sunny:
            o.fill(disc(orb, 13 * u), with: .radialGradient(Gradient(colors: [.white.opacity(0.55), .white.opacity(0)]), center: orb, startRadius: 4 * u, endRadius: 13 * u))
            o.fill(disc(orb, 6 * u), with: .color(Color(red: 1, green: 0.98, blue: 0.88)))
        case .night:
            o.fill(disc(orb, 10 * u), with: .radialGradient(Gradient(colors: [.white.opacity(0.22), .clear]), center: orb, startRadius: 0, endRadius: 10 * u))
            // Crescent cut out of the disc, so it fades cleanly (a sky-coloured cover disc would show through).
            let moon = disc(orb, 5.5 * u).subtracting(disc(CGPoint(x: orb.x + 3 * u, y: orb.y - 2.4 * u), 5 * u))
            o.fill(moon, with: .color(Color(red: 1, green: 0.98, blue: 0.9)))
        case .cloudy, .haze:
            o.fill(disc(orb, 5.5 * u), with: .color(.white.opacity(scene == .haze ? 0.55 : 0.35)))
        case .sunset:
            let sun = orb
            o.fill(disc(sun, 16 * u), with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.9, blue: 0.6).opacity(0.5), .clear]), center: sun, startRadius: 0, endRadius: 16 * u))
            o.fill(disc(sun, 8 * u), with: .color(Color(red: 0.98, green: 0.36, blue: 0.26)))
        default: break
        }

        // Flat clouds near the sun / moon, swaying gently (kept right of the text)
        let cloudCount: Int = switch scene {
        case .sunny: sky.code == 0 ? 0 : 2
        case .snow, .sunset, .night: sky.code == 0 ? 0 : 1
        case .cloudy: 2
        case .rain, .thunder, .haze: 0
        }
        for i in 0..<cloudCount {
            let x = W - (12 + 24 * CGFloat(i)) * u + CGFloat(sin(t * 0.25 + Double(i) * 2)) * 3 * u
            let y = (19 - 5 * CGFloat(i)) * u
            let w = (15 - 2 * CGFloat(i)) * u
            var cloud = Path()
            cloud.addRoundedRect(in: CGRect(x: x - w / 2, y: y, width: w, height: w * 0.32), cornerSize: CGSize(width: w * 0.16, height: w * 0.16))
            cloud.addEllipse(in: CGRect(x: x - w * 0.3, y: y - w * 0.2, width: w * 0.4, height: w * 0.4))
            cloud.addEllipse(in: CGRect(x: x - w * 0.02, y: y - w * 0.3, width: w * 0.46, height: w * 0.46))
            g.fill(cloud, with: .color(.white.opacity(scene == .cloudy ? 0.4 : 0.9)))
        }

        // Peaks behind the hills in wet, stormy and hazy weather
        if [.rain, .thunder, .haze, .cloudy].contains(scene) {
            for (i, peak) in [(W * 0.55, 20.0), (W * 0.72, 26.0), (W * 0.88, 17.0)].enumerated() {
                var m = Path()
                let h = CGFloat(peak.1) * u
                m.move(to: CGPoint(x: peak.0 - h * 1.1, y: horizon + 4 * u))
                m.addLine(to: CGPoint(x: peak.0, y: horizon - h + 6 * u))
                m.addLine(to: CGPoint(x: peak.0 + h * 1.1, y: horizon + 4 * u))
                m.closeSubpath()
                g.fill(m, with: .linearGradient(Gradient(colors: [look.far.scaled(1.08 - 0.04 * Double(i)).color, look.far.color.opacity(0.6)]),
                                                 startPoint: CGPoint(x: peak.0, y: horizon - h), endPoint: CGPoint(x: peak.0, y: horizon + 4 * u)))
            }
        }

        // Rolling hills: a far band, then a near one, each lit from above
        func hill(_ base: CGFloat, amp: CGFloat, freq: CGFloat, phase: CGFloat) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: 0, y: H))
            for x in stride(from: 0, through: W + 4 * u, by: 3 * u) {
                p.addLine(to: CGPoint(x: x, y: base - amp * sin(x / W * freq + phase)))
            }
            p.addLine(to: CGPoint(x: W + 4 * u, y: H))
            p.closeSubpath()
            return p
        }
        let farHill = hill(horizon, amp: 3 * u, freq: 5, phase: 0.6)
        g.fill(farHill, with: .linearGradient(Gradient(colors: [look.far.color, look.far.scaled(0.92).color]), startPoint: CGPoint(x: 0, y: horizon - 3 * u), endPoint: CGPoint(x: 0, y: H)))
        // Tiny farm on the far ridge on fair days and nights: two houses and a turning windmill.
        if scene == .sunny || scene == .night {
            let ink = look.far.scaled(0.72).color
            for hx in [W * 0.3, W * 0.38] {
                let y = horizon - 3 * u * sin(hx / W * 5 + 0.6)
                var house = Path()
                house.addRect(CGRect(x: hx, y: y - 3 * u, width: 3 * u, height: 3 * u))
                house.move(to: CGPoint(x: hx - 0.5 * u, y: y - 3 * u)); house.addLine(to: CGPoint(x: hx + 1.5 * u, y: y - 5 * u)); house.addLine(to: CGPoint(x: hx + 3.5 * u, y: y - 3 * u))
                g.fill(house, with: .color(ink))
                if scene == .night { g.fill(Path(CGRect(x: hx + 1 * u, y: y - 2 * u, width: 1 * u, height: 1 * u)), with: .color(Color(red: 1, green: 0.85, blue: 0.5))) }
            }
            let mx = W * 0.8, my = horizon - 3 * u * sin(mx / W * 5 + 0.6)
            var tower = Path()
            tower.addLines([CGPoint(x: mx - 1.6 * u, y: my), CGPoint(x: mx - 0.7 * u, y: my - 8 * u), CGPoint(x: mx + 0.7 * u, y: my - 8 * u), CGPoint(x: mx + 1.6 * u, y: my)])
            tower.closeSubpath()
            g.fill(tower, with: .color(ink))
            var blades = g
            blades.translateBy(x: mx, y: my - 8 * u)
            blades.rotate(by: .radians(t * 0.8))
            for k in 0..<4 {
                var b = blades
                b.rotate(by: .degrees(Double(k) * 90))
                b.fill(Path(CGRect(x: -0.4 * u, y: -5 * u, width: 0.8 * u, height: 5 * u)), with: .color(ink))
            }
        }
        let nearHill = hill(horizon + 8 * u, amp: 4 * u, freq: 3.4, phase: 2.2)
        g.fill(nearHill, with: .linearGradient(Gradient(colors: [look.near.color, look.near.scaled(0.9).color]), startPoint: CGPoint(x: 0, y: horizon + 4 * u), endPoint: CGPoint(x: 0, y: H)))
        // Soft light along the near ridge
        g.stroke(hill(horizon + 8 * u, amp: 4 * u, freq: 3.4, phase: 2.2), with: .color(.white.opacity(0.12)), lineWidth: 0.8 * u)

        // Weather on top
        switch scene {
        case .rain, .thunder:
            for i in 0..<26 {
                let x = W * AmbientWidgets.hash(i + 200)
                let y = (CGFloat(t) * 60 * u + AmbientWidgets.hash(i + 300) * H).truncatingRemainder(dividingBy: H + 8 * u) - 8 * u
                var drop = Path()
                drop.move(to: CGPoint(x: x, y: y)); drop.addLine(to: CGPoint(x: x - 1.6 * u, y: y + 6 * u))
                g.stroke(drop, with: .color(.white.opacity(0.35)), style: StrokeStyle(lineWidth: 0.6 * u, lineCap: .round))
            }
            if scene == .thunder, flash > 0 {
                var bolt = Path()
                let bx = W - 26 * u
                bolt.addLines([CGPoint(x: bx + 4 * u, y: 0), CGPoint(x: bx, y: 12 * u), CGPoint(x: bx + 5 * u, y: 12 * u),
                               CGPoint(x: bx - 2 * u, y: 32 * u), CGPoint(x: bx + 2 * u, y: 18 * u), CGPoint(x: bx - 3 * u, y: 18 * u), CGPoint(x: bx + 1.5 * u, y: 0)])
                bolt.closeSubpath()
                g.fill(bolt, with: .color(.white.opacity(0.9 * flash)))
            }
        case .snow:
            for i in 0..<18 {
                let y = (CGFloat(t) * 8 * u + AmbientWidgets.hash(i + 300) * H).truncatingRemainder(dividingBy: H)
                let x = W * AmbientWidgets.hash(i + 200) + CGFloat(sin(t + Double(i))) * 2 * u
                g.fill(disc(CGPoint(x: x, y: y), (i % 3 == 0 ? 1.1 : 0.7) * u), with: .color(.white.opacity(0.9)))
            }
        case .haze:
            for k in 0..<3 {
                g.fill(Path(CGRect(x: 0, y: horizon - CGFloat(k) * 6 * u, width: W, height: 3 * u)), with: .color(.white.opacity(0.14)))
            }
        default: break
        }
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
