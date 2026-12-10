import AppKit
import SwiftUI

/// Sticky Note (140 pt): a handwritten note on lined, dotted or blank paper. Click to write on the full square page.
struct AmbientStickyTile: View {
    let w: WidgetInstance
    @Environment(\.metrics) private var m

    var body: some View {
        let text = w.string("text")
        let size = m.u(11.5)
        Tile(width: w.kind.spec.width, padding: EdgeInsets(top: 5, leading: 8, bottom: 3, trailing: 9),
             fill: AnyShapeStyle(AmbientSticky.paper(w.string("color"))), alignment: .topLeading, radius: 2.5) {
            ZStack(alignment: .topLeading) {
                AmbientSticky.Pattern(page: w.string("page"), size: size)
                Text(verbatim: text.isEmpty ? L("Click to write a note…") : text)
                    .font(AmbientSticky.font(size))
                    .foregroundStyle(AmbientSticky.ink.opacity(text.isEmpty ? 0.4 : 1))
                    .lineLimit(3)
                    .padding(.leading, AmbientSticky.textInset)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .overlay(alignment: .bottomTrailing) {
            AmbientSticky.Fold()
                .fill(LinearGradient(colors: [.black.opacity(0.2), .black.opacity(0.06)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: m.u(9), height: m.u(9))
                .allowsHitTesting(false)
        }
        .overlay(alignment: .top) {
            Rectangle().fill(.white.opacity(0.4))
                .frame(width: m.u(24), height: m.u(5))
                .rotationEffect(.degrees(-3))
                .offset(y: m.u(-1.5))
                .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .onTapGesture { Panels.shared.toggle(w.id) { AmbientStickyPage(w: w) } }
        .accessibilityAddTraits(.isButton)
    }
}

/// The full square page; every keystroke is saved (AppStore debounces the write).
private struct AmbientStickyPage: View {
    let w: WidgetInstance
    @State private var text: String
    @FocusState private var focused: Bool
    private let size: CGFloat = 17

    init(w: WidgetInstance) {
        self.w = w
        _text = State(initialValue: w.string("text"))
    }

    var body: some View {
        let live = AppStore.shared.widget(w.id) ?? w
        // ponytail: the pattern is fixed while the text scrolls; past a full page the lines drift from the text.
        // Draw the pattern inside the NSTextView if long notes become common.
        ZStack(alignment: .topLeading) {
            AmbientSticky.Pattern(page: live.string("page"), size: size)
            TextEditor(text: $text)
                .font(AmbientSticky.font(size))
                .foregroundStyle(AmbientSticky.ink)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.never)
                .focused($focused)
        }
        .padding(EdgeInsets(top: 24, leading: 18, bottom: 18, trailing: 18))
        .frame(width: 320, height: 320)
        .background(AmbientSticky.paper(live.string("color")))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .environment(\.colorScheme, .light)  // dark ink and caret on light paper in every dock style
        .onAppear { DispatchQueue.main.async { focused = true } }
        .onChange(of: text) { _, v in AppStore.shared.updateWidget(w.id) { $0.config["text"] = v } }
    }
}

enum AmbientSticky {
    static let ink = Color(white: 0.16)
    /// NSTextView's line fragment padding; the tile's Text matches it so both start at the same x.
    static let textInset: CGFloat = 5

    static func paper(_ name: String) -> Color {
        switch name {
        case "pink": return Color(red: 1, green: 0.76, blue: 0.83)
        case "blue": return Color(red: 0.71, green: 0.86, blue: 1)
        case "green": return Color(red: 0.79, green: 0.93, blue: 0.68)
        default: return Color(red: 1, green: 0.92, blue: 0.56)
        }
    }

    static func nsFont(_ size: CGFloat) -> NSFont { NSFont(name: "Noteworthy-Bold", size: size) ?? .systemFont(ofSize: size) }
    static func font(_ size: CGFloat) -> Font { Font(nsFont(size)) }

    /// Ruled lines under each text line, a dot grid, or nothing.
    struct Pattern: View {
        let page: String
        let size: CGFloat

        var body: some View {
            let font = AmbientSticky.nsFont(size)
            let lh = NSLayoutManager().defaultLineHeight(for: font)
            let rule = font.ascender - font.descender * 0.6  // a little under the baseline
            Canvas { g, canvas in
                switch page {
                case "blank":
                    break
                case "dotted":
                    let step = lh * 0.75, r = max(0.6, size * 0.06)
                    var dots = Path()
                    for y in stride(from: step / 2, to: canvas.height, by: step) {
                        for x in stride(from: step / 2, to: canvas.width, by: step) {
                            dots.addEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
                        }
                    }
                    g.fill(dots, with: .color(.black.opacity(0.2)))
                default:
                    var lines = Path()
                    for y in stride(from: rule, to: canvas.height, by: lh) {
                        lines.move(to: CGPoint(x: 0, y: y))
                        lines.addLine(to: CGPoint(x: canvas.width, y: y))
                    }
                    g.stroke(lines, with: .color(Color(red: 0.3, green: 0.45, blue: 0.8).opacity(0.3)), lineWidth: max(0.5, size * 0.05))
                }
            }
            .allowsHitTesting(false)
        }
    }

    /// Turned-up corner: the upper-left half of the corner square.
    struct Fold: Shape {
        func path(in r: CGRect) -> Path {
            var p = Path()
            p.addLines([CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.minX, y: r.minY)])
            p.closeSubpath()
            return p
        }
    }
}
