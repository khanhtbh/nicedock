import AppKit
import SwiftUI

/// Snapshot of the current track (from `NowPlayingService`, or sample data in demo renders).
private struct MediaTrack {
    var title: String
    var artist: String
    var artwork: NSImage?
    var isPlaying: Bool
    var duration: Double
    var position: (Date) -> Double

    @MainActor static var current: MediaTrack? {
        if ReferenceScene.isActive {
            guard let t = MediaScene.track else { return nil }
            return MediaTrack(title: t.name, artist: t.artist, artwork: t.artwork, isPlaying: t.isPlaying, duration: t.duration,
                              position: { _ in t.position })
        }
        if MediaEnv.demo {
            return MediaTrack(title: "First Person Shooter (feat. J. Cole)", artist: "Drake", artwork: nil,
                              isPlaying: false, duration: 247, position: { _ in 3 })
        }
        let np = NowPlayingService.shared
        guard np.hasTrack else { return nil }
        return MediaTrack(title: np.title, artist: np.artist.isEmpty ? np.album : np.artist, artwork: np.artwork,
                          isPlaying: np.isPlaying, duration: np.duration, position: { np.position(at: $0) })
    }
}

// MARK: - Now Playing (241 pt)

struct MediaNowPlayingTile: View {
    let w: WidgetInstance
    @Environment(\.metrics) private var m
    @Environment(\.palette) private var p

    var body: some View {
        Tile(width: w.kind.spec.width, padding: EdgeInsets(top: 0, leading: 5.85, bottom: 0, trailing: 5.6)) {
            if let track = MediaTrack.current {
                HStack(spacing: 0) {
                    MediaArtwork(image: track.artwork, size: 49.2, radius: 6)
                        .onTapGesture { NowPlayingService.shared.openPlayer() }
                    VStack(alignment: .leading, spacing: 0) {
                        // Title and artist are SF Pro (not Rounded) in the reference frame.
                        MediaMarquee(text: track.title, size: 11, weight: .medium, design: .default,
                                     frozenScroll: ReferenceScene.isActive ? MediaScene.track?.titleScroll : nil)
                        Text(track.artist).dock(9, .medium, p.secondary, design: .default)
                            .transformEffect(.init(translationX: m.u(-0.75), y: 0))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, m.u(2))
                        progress(track)
                            .offset(x: m.u(-0.5))
                            .padding(.top, m.u(3.5))
                    }
                    .frame(width: m.u(85))
                    .offset(y: m.u(-0.625))
                    .padding(.leading, m.u(8.45))
                    Spacer(minLength: 0)
                    MediaTransport(isPlaying: track.isPlaying, small: 19.5, large: 29.5, spacing: 5.1, smallIcon: 7.8, largeIcon: 12.3)
                }
            } else {
                MediaNothingPlaying(artSize: 49)
            }
        }
        .onAppear { if !MediaEnv.isRender { NowPlayingService.shared.start() } }
    }

    @ViewBuilder private func progress(_ t: MediaTrack) -> some View {
        if t.isPlaying {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                MediaProgressBar(fraction: t.duration > 0 ? t.position(ctx.date) / t.duration : 0)
            }
        } else {
            MediaProgressBar(fraction: t.duration > 0 ? t.position(Date()) / t.duration : 0)
        }
    }
}

// MARK: - Now Playing hero (232 pt): art | title/artist | controls

struct MediaNowPlayingHeroTile: View {
    let w: WidgetInstance
    @Environment(\.metrics) private var m
    @Environment(\.palette) private var p

    var body: some View {
        Tile(width: w.kind.spec.width, padding: EdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 7)) {
            if let track = MediaTrack.current {
                HStack(spacing: m.u(7.5)) {
                    MediaArtwork(image: track.artwork, size: 46.5, radius: 8)
                        .onTapGesture { NowPlayingService.shared.openPlayer() }
                    VStack(alignment: .leading, spacing: m.u(2)) {
                        MediaMarquee(text: track.title, size: 12, weight: .bold)
                        Text(track.artist).dock(9.5, .semibold, p.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxWidth: .infinity)
                    MediaTransport(isPlaying: track.isPlaying, small: 23, large: 31, spacing: 4)
                }
            } else {
                MediaNothingPlaying(artSize: 46.5)
            }
        }
        .onAppear { if !MediaEnv.isRender { NowPlayingService.shared.start() } }
    }
}

// MARK: - Vinyl Player (120 pt): record with the album art as its label, bottom third cut off;
// a tonearm on the right rests on the record while playing and swings off when paused.

struct MediaVinylTile: View {
    let w: WidgetInstance
    @Environment(\.metrics) private var m

    var body: some View {
        let track = MediaTrack.current
        let playing = track?.isPlaying == true
        let disc: CGFloat = 87  // top 4 pt inset + 2/3 of 87 = the 62 pt tile
        Tile(width: w.kind.spec.width) {
            // Overlay so the 87 pt disc doesn't size the 62 pt tile; it just gets clipped.
            Color.clear.overlay(alignment: .topLeading) { ZStack(alignment: .topLeading) {
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !playing)) { ctx in
                    // 33⅓ rpm = 200°/s, driven by the track position so pausing freezes it in place.
                    MediaVinylDisc(art: track?.artwork, size: disc, angle: (track?.position(ctx.date) ?? 0) * 200)
                }
                .onTapGesture { if track == nil { Open.bundle("com.apple.Music") } else { NowPlayingService.shared.openPlayer() } }
                .help(track.map { $0.artist.isEmpty ? $0.title : "\($0.title) — \($0.artist)" } ?? L("Nothing playing"))
                .offset(x: m.u(8), y: m.u(4))
                // Arm rest post, under the tube while paused.
                Circle().fill(Color(white: 0.18)).overlay(Circle().strokeBorder(Color(white: 0.65), lineWidth: m.u(0.75)))
                    .frame(width: m.u(5), height: m.u(5))
                    .offset(x: m.u(108), y: m.u(41.5))
                // Pivot at (108, 14): on the record the stylus lands ~27 pt from the disc centre (51.5, 47.5), past the label.
                MediaTonearm(playing: playing)
                    .offset(x: m.u(108 - MediaTonearm.pivot.x), y: m.u(14 - MediaTonearm.pivot.y))
                    .onTapGesture { if track == nil { Open.bundle("com.apple.Music") } else { NowPlayingService.shared.playPause() } }
                    .help(track.map { $0.isPlaying ? L("Pause") : L("Play") } ?? L("Open Music"))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel(playing ? L("Pause") : L("Play"))
            } }
        }
        .onAppear { if !MediaEnv.isRender { NowPlayingService.shared.start() } }
    }
}

/// Tonearm hanging down from its pivot: counterweight above, brushed tube with an end bend, angled headshell with
/// cartridge and finger lift. Rotates clockwise onto the record while playing. Drawn in 18×60 pt units.
private struct MediaTonearm: View {
    static let pivot = CGPoint(x: 9, y: 14)
    static let size = CGSize(width: 18, height: 60)
    @Environment(\.metrics) private var m
    var playing: Bool

    var body: some View {
        Canvas { ctx, size in
            ctx.scaleBy(x: size.width / Self.size.width, y: size.height / Self.size.height)
            let metal = Gradient(colors: [Color(white: 0.5), Color(white: 0.96), Color(white: 0.68)])
            func across(_ x0: CGFloat, _ x1: CGFloat) -> GraphicsContext.Shading {
                .linearGradient(metal, startPoint: CGPoint(x: x0, y: 0), endPoint: CGPoint(x: x1, y: 0))
            }
            // Base plinth
            let base = Path(ellipseIn: CGRect(x: 2, y: 7, width: 14, height: 14))
            ctx.fill(base, with: .radialGradient(Gradient(colors: [Color(white: 0.48), Color(white: 0.2)]),
                                                 center: CGPoint(x: 7.5, y: 12), startRadius: 0, endRadius: 9))
            ctx.stroke(base, with: .color(.white.opacity(0.18)), lineWidth: 0.5)
            // Tube, with the classic bend before the headshell
            var tube = Path()
            tube.move(to: CGPoint(x: 9, y: 6))
            tube.addLine(to: CGPoint(x: 9, y: 41))
            tube.addQuadCurve(to: CGPoint(x: 7.2, y: 47.5), control: CGPoint(x: 9, y: 45))
            ctx.stroke(tube, with: across(7.9, 10.1), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            // Counterweight with a knurl line
            let cw = CGRect(x: 5.5, y: 0.5, width: 7, height: 8.5)
            ctx.fill(Path(roundedRect: cw, cornerRadius: 1.6), with: across(cw.minX, cw.maxX))
            ctx.fill(Path(CGRect(x: cw.minX, y: 3.6, width: cw.width, height: 0.6)), with: .color(.black.opacity(0.22)))
            // Pivot bearing cap
            ctx.fill(Path(ellipseIn: CGRect(x: 6, y: 11, width: 6, height: 6)),
                     with: .radialGradient(Gradient(colors: [.white, Color(white: 0.55)]), center: CGPoint(x: 8, y: 13), startRadius: 0, endRadius: 4))
            // Headshell, cartridge and finger lift
            var hs = ctx
            hs.translateBy(x: 7, y: 51.5)
            hs.rotate(by: .degrees(12))
            hs.stroke(Path { $0.move(to: CGPoint(x: 2.5, y: -2.5)); $0.addLine(to: CGPoint(x: 5.5, y: -3.6)) },
                      with: .color(Color(white: 0.85)), style: StrokeStyle(lineWidth: 0.9, lineCap: .round))
            hs.fill(Path(roundedRect: CGRect(x: -3, y: -4.5, width: 6, height: 8.5), cornerRadius: 1.2), with: across(-3, 3))
            hs.fill(Path(roundedRect: CGRect(x: -2.1, y: 0.6, width: 4.2, height: 3.9), cornerRadius: 0.6), with: .color(Color(white: 0.1)))
        }
        .frame(width: m.u(Self.size.width), height: m.u(Self.size.height))
        .shadow(color: .black.opacity(0.4), radius: m.u(1.2), x: m.u(0.5), y: m.u(1.2))
        .rotationEffect(.degrees(playing ? 45 : -4), anchor: UnitPoint(x: Self.pivot.x / Self.size.width, y: Self.pivot.y / Self.size.height))
        .animation(.spring(response: 0.7, dampingFraction: 0.85), value: playing)
        .contentShape(Rectangle())
    }
}

/// Black record with fixed grooves and sheen; only the album-art label turns (the rest is rotationally symmetric).
private struct MediaVinylDisc: View {
    @Environment(\.metrics) private var m
    var art: NSImage?
    var size: CGFloat
    var angle: Double

    var body: some View {
        let d = m.u(size)
        ZStack {
            Circle().fill(Color(white: 0.08))
            ForEach(0..<5) { i in
                Circle().strokeBorder(Color.white.opacity(0.07), lineWidth: 0.5).padding(d * (0.06 + CGFloat(i) * 0.045))
            }
            Circle().fill(AngularGradient(colors: [.clear, .white.opacity(0.13), .clear, .clear, .white.opacity(0.13), .clear],
                                          center: .center, angle: .degrees(-30)))
            ZStack {
                if let art {
                    Image(nsImage: art).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                } else {
                    Color(red: 0.78, green: 0.22, blue: 0.2)  // classic label red; the disc is always black, so no palette colour
                    Image(systemName: "music.note").font(.system(size: d * 0.14, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                }
            }
            .frame(width: d * 0.42, height: d * 0.42)
            .clipShape(Circle())
            .rotationEffect(.degrees(angle))
            Circle().fill(Color(white: 0.08)).frame(width: d * 0.035, height: d * 0.035)
        }
        .frame(width: d, height: d)
        .contentShape(Circle())
    }
}

// MARK: - Pieces

private struct MediaNothingPlaying: View {
    @Environment(\.metrics) private var m
    @Environment(\.palette) private var p
    var artSize: CGFloat

    var body: some View {
        HStack(spacing: m.u(8)) {
            MediaArtwork(image: nil, size: artSize, radius: 6.5)
            VStack(alignment: .leading, spacing: m.u(2)) {
                Text(L("Nothing playing")).dock(12.5, .bold)
                Text(L("Open Music")).dock(10.5, .semibold, p.secondary)
            }
            Spacer(minLength: 0)
            CircleButton(symbol: "play.fill", size: 30, iconScale: 0.41) { Open.bundle("com.apple.Music") }
                .help(L("Open Music"))
        }
        .contentShape(Rectangle())
        .onTapGesture { Open.bundle("com.apple.Music") }
    }
}

/// Album artwork (rounded square) with a music-note placeholder.
private struct MediaArtwork: View {
    @Environment(\.metrics) private var m
    @Environment(\.palette) private var p
    var image: NSImage?
    var size: CGFloat
    var radius: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: m.u(radius), style: .continuous)
        ZStack {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
            } else {
                shape.fill(p.controlStrong)
                Image(systemName: "music.note")
                    .font(.system(size: m.u(size * 0.4), weight: .semibold))
                    .foregroundStyle(p.secondary)
            }
        }
        .frame(width: m.u(size), height: m.u(size))
        .clipShape(shape)
        .contentShape(shape)
    }
}

/// ◀◀ ▶ ▶▶ circles. Media transport always reads left-to-right.
private struct MediaTransport: View {
    @Environment(\.metrics) private var m
    @Environment(\.palette) private var p
    var isPlaying: Bool
    var small: CGFloat
    var large: CGFloat
    var spacing: CGFloat
    /// Glyph point sizes; default to a fixed share of the circle.
    var smallIcon: CGFloat? = nil
    var largeIcon: CGFloat? = nil

    var body: some View {
        let np = NowPlayingService.shared
        let icon = p.primary.opacity(0.9)
        HStack(spacing: m.u(spacing)) {
            CircleButton(symbol: "backward.fill", size: small, fill: p.control.opacity(0.7), foreground: icon, iconScale: smallIcon.map { $0 / small } ?? 0.39) { np.previous() }
                .help(L("Previous Track"))
            CircleButton(symbol: isPlaying ? "pause.fill" : "play.fill", size: large, fill: p.controlStrong.opacity(0.64), foreground: icon,
                         iconScale: largeIcon.map { $0 / large } ?? 0.41) { np.playPause() }
                .help(isPlaying ? L("Pause") : L("Play"))
            CircleButton(symbol: "forward.fill", size: small, fill: p.control.opacity(0.7), foreground: icon, iconScale: smallIcon.map { $0 / small } ?? 0.39) { np.next() }
                .help(L("Next Track"))
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// Thin capsule track with a white elapsed bar that starts as a dot.
private struct MediaProgressBar: View {
    @Environment(\.metrics) private var m
    @Environment(\.palette) private var p
    var fraction: Double

    var body: some View {
        let h = m.u(4.5)
        GeometryReader { g in
            let f = CGFloat(max(0, min(1, fraction.isFinite ? fraction : 0)))
            ZStack(alignment: .leading) {
                Capsule().fill(p.track)
                Capsule().fill(p.primary.opacity(0.7)).frame(width: max(h, g.size.width * f))
            }
        }
        .frame(height: h)
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// Single-line title clipped at the edge; scrolls to reveal the rest while hovered.
private struct MediaMarquee: View {
    @Environment(\.metrics) private var m
    @Environment(\.palette) private var p
    var text: String
    var size: CGFloat
    var weight: Font.Weight
    var design: Font.Design = .rounded
    /// Fixed scroll position (pt) for deterministic renders; nil = live hover marquee.
    var frozenScroll: CGFloat? = nil
    @State private var hovering = false
    @State private var textWidth: CGFloat = 0
    @State private var boxWidth: CGFloat = 0

    @Environment(\.layoutDirection) private var uiDirection

    var body: some View {
        let overflow = max(0, textWidth - boxWidth)
        let scrolling = hovering && overflow > 1
        // Lay out in the title's own direction so an overflowing title always shows its beginning
        // (an English title inside a Persian UI starts at the left).
        let textDirection: LayoutDirection = Self.isRTL(text) ? .rightToLeft : .leftToRight
        let alignment: Alignment = overflow > 1 || frozenScroll != nil || textDirection == uiDirection ? .leading : .trailing
        Text(text)
            .font(.dock(m.u(size), weight, design: design))
            .foregroundStyle(p.primary)
            .lineLimit(1)
            .fixedSize()
            .background(GeometryReader { g in Color.clear.preference(key: MediaWidthKey.self, value: g.size.width) })
            .offset(x: frozenScroll == nil && scrolling ? -overflow : 0)
            // A frozen phase may fall between device pixels (like the reference frame's); `.offset` would snap it.
            .transformEffect(.init(translationX: frozenScroll.map { -m.u($0) } ?? 0, y: 0))
            .animation(scrolling ? .linear(duration: Double(overflow / m.u(22))).delay(0.5).repeatForever(autoreverses: true)
                                 : .easeOut(duration: 0.2), value: scrolling)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: alignment)
            .background(GeometryReader { g in Color.clear.preference(key: MediaBoxWidthKey.self, value: g.size.width) })
            .clipped()
            .environment(\.layoutDirection, textDirection)
            .onPreferenceChange(MediaWidthKey.self) { textWidth = $0 }
            .onPreferenceChange(MediaBoxWidthKey.self) { boxWidth = $0 }
            .onHover { hovering = $0 }
    }

    /// Direction of the first strong character (Hebrew / Arabic script → right-to-left).
    static func isRTL(_ s: String) -> Bool {
        for u in s.unicodeScalars {
            switch u.value {
            case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF: return true
            default: if u.properties.isAlphabetic { return false }
            }
        }
        return false
    }
}

private struct MediaWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct MediaBoxWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
