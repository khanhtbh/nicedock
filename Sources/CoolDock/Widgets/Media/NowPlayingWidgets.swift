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

    var body: some View {
        let track = MediaTrack.current
        // `--scene reference` frame `vinylPlayer-panel` draws the panel (Panels needs the running dock).
        if ReferenceScene.isActive && ReferenceScene.variant == "panel" {
            PanelChrome { MediaVinylPanel() }
        } else {
            tile(track)
        }
    }

    private func tile(_ track: MediaTrack?) -> some View {
        Tile(width: w.kind.spec.width, fill: AnyShapeStyle(Deck.silver)) {
            MediaTurntable(track: track, height: DockMetrics.baseTileHeight)
        }
        .onTapGesture { Panels.shared.toggle(w.id) { MediaVinylPanel() } }
        .help(track.map { $0.artist.isEmpty ? $0.title : "\($0.title) — \($0.artist)" } ?? L("Nothing playing"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: track?.isPlaying == true ? L("Pause") : L("Play")) { MediaTurntable.playPause(track) }
        .onAppear { if !MediaEnv.isRender { NowPlayingService.shared.start() } }
    }
}

/// DJ-deck finish: brushed aluminium plinth, dark rubber controls. Fixed in every theme.
private enum Deck {
    static let silver = LinearGradient(stops: [
        .init(color: Color(white: 0.9), location: 0),
        .init(color: Color(white: 0.82), location: 0.3),
        .init(color: Color(white: 0.88), location: 0.55),
        .init(color: Color(white: 0.78), location: 1),
    ], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let chrome = Gradient(colors: [Color(white: 0.5), Color(white: 0.97), Color(white: 0.66)])
    static let rubber = Color(white: 0.24)
}

/// Expanded turntable: the whole deck at 2.6× with START/STOP and skip buttons on the plinth, open-player button top right.
private struct MediaVinylPanel: View {
    /// Which way the record swaps on the next track change: next slides it out left, previous out right.
    @State private var forward = true
    private static let scale: CGFloat = 2.6

    var body: some View {
        let track = MediaTrack.current
        let np = NowPlayingService.shared
        let playing = track?.isPlaying == true
        let open = np.appName.isEmpty ? L("Open Music") : L("Open %@", np.appName)
        VStack(spacing: 14) {
            PanelHeader(title: track?.title ?? L("Nothing playing"), subtitle: track?.artist) {
                Button { if track == nil { Open.bundle("com.apple.Music") } else { np.openPlayer() } } label: {
                    Image(systemName: "arrow.up.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Color(white: 0.2))
                }
                .buttonStyle(MediaDeckButton(fill: AnyShapeStyle(RadialGradient(colors: [.white, Color(white: 0.72)], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 22)),
                                             shape: Circle(), width: 30, height: 30))
                .help(open)
                .accessibilityLabel(open)
            }
            VStack(spacing: 0) {
                MediaTurntable(track: track, height: 95, forward: forward)
                    .environment(\.metrics, DockMetrics(scale: Self.scale))
                HStack(spacing: 12) {
                    Button { MediaTurntable.playPause(track) } label: {
                        Image(systemName: "playpause.fill").font(.system(size: 16, weight: .semibold))
                    }
                    .buttonStyle(MediaDeckButton(fill: AnyShapeStyle(Deck.rubber), shape: RoundedRectangle(cornerRadius: 3), width: 64, height: 46))
                    .help(playing ? L("Pause") : L("Play")).accessibilityLabel(playing ? L("Pause") : L("Play"))
                    HStack(spacing: 3) {
                        Button { forward = false; np.previous() } label: { Image(systemName: "backward.end.fill").font(.system(size: 11, weight: .semibold)) }
                            .buttonStyle(MediaDeckButton(fill: AnyShapeStyle(Deck.rubber), shape: RoundedRectangle(cornerRadius: 2), width: 46, height: 24))
                            .help(L("Previous Track")).accessibilityLabel(L("Previous Track"))
                        Button { forward = true; np.next() } label: { Image(systemName: "forward.end.fill").font(.system(size: 11, weight: .semibold)) }
                            .buttonStyle(MediaDeckButton(fill: AnyShapeStyle(Deck.rubber), shape: RoundedRectangle(cornerRadius: 2), width: 46, height: 24))
                            .help(L("Next Track")).accessibilityLabel(L("Next Track"))
                    }
                    .padding(3)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Color(white: 0.12)))
                    Spacer()
                    // Power lamp, lit while playing.
                    Circle().fill(playing ? Color(red: 1, green: 0.2, blue: 0.15) : Color(white: 0.35))
                        .frame(width: 8, height: 8)
                        .shadow(color: playing ? .red : .clear, radius: 5)
                        .overlay(Circle().strokeBorder(.black.opacity(0.4), lineWidth: 0.5))
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .padding(.bottom, 18)
            }
            .background(Deck.silver)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.5), lineWidth: 1))
            .shadow(color: .black.opacity(0.4), radius: 10, y: 5)
        }
        .frame(width: Self.scale * 120)
    }
}

/// Hardware key: raised with a top highlight and drop shadow; pressing sinks and darkens it.
private struct MediaDeckButton<S: Shape>: ButtonStyle {
    var fill: AnyShapeStyle
    var shape: S
    var width: CGFloat
    var height: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .foregroundStyle(.white.opacity(0.85))
            .frame(width: width, height: height)
            .background(shape.fill(fill)
                .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.18), .clear], startPoint: .top, endPoint: .center)))
                .overlay(shape.stroke(.black.opacity(0.45), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.45), radius: pressed ? 0.5 : 1.5, y: pressed ? 0.5 : 1.5))
            .brightness(pressed ? -0.08 : 0)
            .offset(y: pressed ? 1 : 0)
            .contentShape(shape)
            .animation(.easeOut(duration: 0.08), value: pressed)
    }
}

/// The turntable itself, `height` pt tall at scale 1 (62 crops the platter's bottom third; 95 shows it whole):
/// brushed plinth, strobe-dot platter, S-shaped arm on a round base. With `forward` set (the panel), the record slides out and back in on a track change; the dock tile just swaps it.
private struct MediaTurntable: View {
    @Environment(\.metrics) private var m
    var track: MediaTrack?
    var height: CGFloat
    var forward: Bool? = nil

    @MainActor static func playPause(_ track: MediaTrack?) {
        if track == nil { Open.bundle("com.apple.Music") } else { NowPlayingService.shared.playPause() }
    }

    var body: some View {
        let playing = track?.isPlaying == true
        let platter: CGFloat = 87  // top 4 pt inset + 2/3 of 87 = the 62 pt tile
        let record = platter * 0.86
        let key = track.map { "\($0.title)\u{1}\($0.artist)" } ?? ""
        let away = m.u(130)
        // Overlay so the 87 pt platter doesn't size the frame; it just gets clipped.
        Color.clear.frame(width: m.u(120), height: m.u(height)).overlay(alignment: .topLeading) { ZStack(alignment: .topLeading) {
                MediaStrobePlatter()
                    .frame(width: m.u(platter), height: m.u(platter))
                    .shadow(color: .black.opacity(0.35), radius: m.u(1.5), y: m.u(1))
                    .offset(x: m.u(8), y: m.u(4))
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !playing)) { ctx in
                    // 33⅓ rpm = 200°/s, driven by the track position so pausing freezes it in place.
                    MediaVinylDisc(art: track?.artwork, size: record, angle: (track?.position(ctx.date) ?? 0) * 200)
                }
                .offset(x: m.u(8 + (platter - record) / 2), y: m.u(4 + (platter - record) / 2))
                .id(key)
                .transition(.asymmetric(insertion: .offset(x: forward ?? true ? away : -away), removal: .offset(x: forward ?? true ? -away : away)))
                // Round arm base around the pivot (108, 14): chrome ring on a dark well.
                Circle().fill(RadialGradient(colors: [Color(white: 0.96), Color(white: 0.62)], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: m.u(14)))
                    .overlay(Circle().fill(Color(white: 0.3)).padding(m.u(4.5)))
                    .overlay(Circle().strokeBorder(.black.opacity(0.25), lineWidth: m.u(0.5)))
                    .frame(width: m.u(20), height: m.u(20))
                    .shadow(color: .black.opacity(0.3), radius: m.u(1), y: m.u(0.5))
                    .offset(x: m.u(98), y: m.u(4))
                // Arm rest, under the tube while paused.
                RoundedRectangle(cornerRadius: m.u(1)).fill(Color(white: 0.15))
                    .frame(width: m.u(4), height: m.u(5))
                    .offset(x: m.u(106), y: m.u(39.5))
                // On the record the stylus lands ~27 pt from the platter centre (51.5, 47.5), past the label.
                MediaTonearm(playing: playing)
                    .offset(x: m.u(108 - MediaTonearm.pivot.x), y: m.u(14 - MediaTonearm.pivot.y))
                    .onTapGesture { Self.playPause(track) }
                    .help(playing ? L("Pause") : L("Play"))
            }
            .animation(forward == nil ? nil : .spring(response: 0.6, dampingFraction: 0.9), value: key)
        }
        .accessibilityHidden(true)
    }
}

/// Platter rim with two staggered rows of strobe dots and a chrome edge; static (it's rotationally symmetric).
private struct MediaStrobePlatter: View {
    var body: some View {
        Canvas { ctx, size in
            let r = size.width / 2
            let c = CGPoint(x: r, y: r)
            let all = CGRect(origin: .zero, size: size)
            ctx.fill(Path(ellipseIn: all), with: .color(Color(white: 0.14)))
            let dot = r * 0.021
            for (row, ring) in [r * 0.955, r * 0.91].enumerated() {
                for i in 0..<90 {
                    let a = (Double(i) + Double(row) * 0.5) / 90 * 2 * .pi
                    let p = CGPoint(x: c.x + ring * cos(a), y: c.y + ring * sin(a))
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - dot, y: p.y - dot, width: dot * 2, height: dot * 2)), with: .color(Color(white: 0.8)))
                }
            }
            ctx.stroke(Path(ellipseIn: all.insetBy(dx: r * 0.012, dy: r * 0.012)), with: .color(Color(white: 0.88)), lineWidth: r * 0.024)
        }
    }
}

/// S-shaped chrome tonearm hanging down from its pivot: counterweight above, pivot cap, headshell with cartridge
/// and finger lift. Rotates clockwise onto the record while playing. Drawn in 18×60 pt units.
private struct MediaTonearm: View {
    static let pivot = CGPoint(x: 9, y: 14)
    static let size = CGSize(width: 18, height: 60)
    @Environment(\.metrics) private var m
    var playing: Bool

    var body: some View {
        Canvas { ctx, size in
            ctx.scaleBy(x: size.width / Self.size.width, y: size.height / Self.size.height)
            func across(_ x0: CGFloat, _ x1: CGFloat) -> GraphicsContext.Shading {
                .linearGradient(Deck.chrome, startPoint: CGPoint(x: x0, y: 0), endPoint: CGPoint(x: x1, y: 0))
            }
            let thin = StrokeStyle(lineWidth: 0.35, lineCap: .round)
            // S-tube: soft outline, chrome body, then a specular line down its lit side.
            var tube = Path()
            tube.move(to: CGPoint(x: 9, y: 8))
            tube.addLine(to: CGPoint(x: 9, y: 20))
            tube.addCurve(to: CGPoint(x: 7.4, y: 46), control1: CGPoint(x: 9, y: 31), control2: CGPoint(x: 4.6, y: 36))
            ctx.stroke(tube, with: .color(.black.opacity(0.3)), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
            ctx.stroke(tube, with: across(6, 10.5), style: StrokeStyle(lineWidth: 1.7, lineCap: .round))
            ctx.stroke(tube.offsetBy(dx: -0.35, dy: 0), with: .color(.white.opacity(0.85)), style: thin)
            // Counterweight: knurled chrome drum on a dark stub, with a bevelled end cap.
            ctx.fill(Path(CGRect(x: 8.1, y: 6, width: 1.8, height: 4)), with: .color(Color(white: 0.25)))
            let cw = CGRect(x: 4.6, y: 0.4, width: 8.8, height: 6.4)
            ctx.fill(Path(roundedRect: cw, cornerRadius: 1.4), with: across(cw.minX, cw.maxX))
            for y in stride(from: 1.6, through: 4.4, by: 0.7) {
                ctx.fill(Path(CGRect(x: cw.minX + 0.4, y: y, width: cw.width - 0.8, height: 0.25)), with: .color(.black.opacity(0.22)))
            }
            ctx.fill(Path(roundedRect: CGRect(x: cw.minX, y: 5.2, width: cw.width, height: 1.6), cornerRadius: 0.8), with: .color(Color(white: 0.18)))
            ctx.stroke(Path(roundedRect: cw, cornerRadius: 1.4), with: .color(.black.opacity(0.3)), lineWidth: 0.3)
            // Gimbal: chrome yoke straddling the pivot with a dark bearing and a polished cap.
            let yoke = Path(roundedRect: CGRect(x: 4.2, y: 11.2, width: 9.6, height: 5.6), cornerRadius: 2.2)
            ctx.fill(yoke, with: across(4.2, 13.8))
            ctx.stroke(yoke, with: .color(.black.opacity(0.35)), lineWidth: 0.3)
            ctx.fill(Path(ellipseIn: CGRect(x: 6.3, y: 11.3, width: 5.4, height: 5.4)), with: .color(Color(white: 0.2)))
            ctx.fill(Path(ellipseIn: CGRect(x: 7, y: 12, width: 4, height: 4)),
                     with: .radialGradient(Gradient(colors: [.white, Color(white: 0.55)]), center: CGPoint(x: 8.3, y: 13.3), startRadius: 0, endRadius: 3))
            // Locking collar where the tube meets the headshell.
            var collar = ctx
            collar.translateBy(x: 7.4, y: 45.6)
            collar.rotate(by: .degrees(12))
            collar.fill(Path(roundedRect: CGRect(x: -1.5, y: -1.3, width: 3, height: 2.4), cornerRadius: 0.6), with: across(-1.5, 1.5))
            collar.fill(Path(CGRect(x: -1.5, y: -0.2, width: 3, height: 0.3)), with: .color(.black.opacity(0.35)))
            // Headshell: tapered chrome plate with a finger lift, black cartridge and stylus tip.
            var hs = ctx
            hs.translateBy(x: 6.8, y: 51.2)
            hs.rotate(by: .degrees(14))
            hs.stroke(Path { $0.move(to: CGPoint(x: 2, y: -3)); $0.addQuadCurve(to: CGPoint(x: 5.6, y: -3.2), control: CGPoint(x: 4, y: -4.4)) },
                      with: .color(Color(white: 0.4)), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
            hs.stroke(Path { $0.move(to: CGPoint(x: 2, y: -3)); $0.addQuadCurve(to: CGPoint(x: 5.6, y: -3.2), control: CGPoint(x: 4, y: -4.4)) },
                      with: .color(Color(white: 0.9)), style: StrokeStyle(lineWidth: 0.6, lineCap: .round))
            let shell = Path { p in
                p.move(to: CGPoint(x: -1.8, y: -4.2)); p.addLine(to: CGPoint(x: 1.8, y: -4.2))
                p.addLine(to: CGPoint(x: 3, y: 4)); p.addQuadCurve(to: CGPoint(x: -3, y: 4), control: CGPoint(x: 0, y: 4.8))
                p.closeSubpath()
            }
            hs.fill(shell, with: across(-3, 3))
            hs.stroke(shell, with: .color(.black.opacity(0.35)), lineWidth: 0.3)
            hs.fill(Path(roundedRect: CGRect(x: -2.2, y: 0.2, width: 4.4, height: 4.2), cornerRadius: 0.7), with: .color(Color(white: 0.1)))
            hs.fill(Path(CGRect(x: -2.2, y: 0.2, width: 4.4, height: 0.5)), with: .color(.white.opacity(0.15)))
            hs.fill(Path(ellipseIn: CGRect(x: -0.4, y: 3.6, width: 0.8, height: 0.8)), with: .color(Color(white: 0.75)))
        }
        .frame(width: m.u(Self.size.width), height: m.u(Self.size.height))
        .shadow(color: .black.opacity(0.4), radius: m.u(1.2), x: m.u(0.5), y: m.u(1.2))
        .rotationEffect(.degrees(playing ? 45 : -4), anchor: UnitPoint(x: Self.pivot.x / Self.size.width, y: Self.pivot.y / Self.size.height))
        .animation(.spring(response: 0.7, dampingFraction: 0.85), value: playing)
        .contentShape(Rectangle())
    }
}

/// Black record with grooves and sheen; only the album-art label turns (the rest is rotationally symmetric).
private struct MediaVinylDisc: View {
    @Environment(\.metrics) private var m
    var art: NSImage?
    var size: CGFloat
    var angle: Double

    var body: some View {
        let d = m.u(size)
        ZStack {
            Circle().fill(RadialGradient(colors: [Color(white: 0.14), Color(white: 0.05), Color(white: 0.09)], center: .center, startRadius: d * 0.2, endRadius: d * 0.5))
            ForEach(0..<8) { i in
                Circle().strokeBorder(Color.white.opacity(i % 3 == 0 ? 0.1 : 0.05), lineWidth: 0.5).padding(d * (0.04 + CGFloat(i) * 0.033))
            }
            Circle().fill(AngularGradient(colors: [.clear, .white.opacity(0.12), .clear, .clear, .white.opacity(0.12), .clear],
                                          center: .center, angle: .degrees(-30)))
            ZStack {
                if let art {
                    Image(nsImage: art).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                } else {
                    Color(white: 0.92)
                    Image(systemName: "music.note").font(.system(size: d * 0.13, weight: .semibold)).foregroundStyle(Color(white: 0.3))
                }
            }
            .frame(width: d * 0.4, height: d * 0.4)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(.black.opacity(0.5), lineWidth: 1))
            .rotationEffect(.degrees(angle))
            // Chrome spindle
            Circle().fill(RadialGradient(colors: [.white, Color(white: 0.5)], center: UnitPoint(x: 0.35, y: 0.35), startRadius: 0, endRadius: d * 0.025))
                .frame(width: d * 0.04, height: d * 0.04)
        }
        .frame(width: d, height: d)
        .compositingGroup()
        .shadow(color: .black.opacity(0.4), radius: m.u(0.8), y: m.u(0.5))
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
