import AppKit
import Observation
import SwiftTerm
import SwiftUI

/// One shell on a pseudo-terminal. The SwiftTerm view owns the PTY and the screen buffer, so it is kept alive
/// while the panel is closed: the shell keeps running and the Dock tile reads its last lines.
@MainActor
final class UtilTerminalSession: Identifiable, LocalProcessTerminalViewDelegate {
    let id = UUID()
    let view: LocalProcessTerminalView
    var title: String
    var exited = false
    /// Bumped on every output chunk so the tile redraws; `UtilTerminalService` is the observable owner.
    var onChange: (() -> Void)?

    init(index: Int) {
        title = L("Shell %d", index)
        view = UtilTerminalOutputView(frame: NSRect(x: 0, y: 0, width: UtilTerminalPanelView.size.width, height: UtilTerminalPanelView.size.height))
        view.font = .monospacedSystemFont(ofSize: 11.5, weight: .regular)
        view.nativeBackgroundColor = .clear
        view.nativeForegroundColor = NSColor(white: 0.92, alpha: 1)
        view.caretColor = .systemGray
        view.optionAsMetaKey = false
        view.processDelegate = self
        (view as? UtilTerminalOutputView)?.onData = { [weak self] in self?.onChange?() }
        let shell = ProcessInfo.processInfo.environment["SHELL"].flatMap { $0.isEmpty ? nil : $0 } ?? "/bin/zsh"
        // Login shell (argv[0] "-zsh") so the user's profile, PATH and prompt load like in Terminal.app.
        var env = Terminal.getEnvironmentVariables(termName: "xterm-256color")
        env.append("PATH=\(ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")")
        view.startProcess(executable: shell, environment: env, execName: "-" + (shell as NSString).lastPathComponent,
                          currentDirectory: NSHomeDirectory())
        // SwiftTerm owns an NSScroller internally; hide it after setup so scrolling still works with the wheel.
        DispatchQueue.main.async { [weak view] in
            view?.subviews.compactMap { $0 as? NSScroller }.forEach { $0.isHidden = true }
        }
    }

    /// The last non-empty visible lines with the shell's colours, oldest first — what the Dock tile shows.
    func tail(_ count: Int) -> [AttributedString] {
        let t = view.getTerminal()
        var lines = (0..<t.rows).map { row in t.getLine(row: row).map { Self.styled($0, in: t) } ?? AttributedString() }
        while lines.last?.characters.isEmpty == true { lines.removeLast() }
        return Array(lines.suffix(count))
    }

    static let defaultForeground = SwiftUI.Color(white: 0.92)

    /// One screen line as runs of equal attributes: colour, background, bold, dim, inverse.
    static func styled(_ line: BufferLine, in t: Terminal) -> AttributedString {
        var cells: [(char: Character, attr: Attribute)] = []
        for col in 0..<line.count {
            let cell = line[col]
            guard cell.width > 0 else { continue } // right half of a wide character
            let ch = t.getCharacter(for: cell)
            cells.append((ch == "\u{0}" ? " " : ch, cell.attribute))
        }
        while let last = cells.last, last.char == " ", !last.attr.style.contains(.inverse), color(last.attr.bg, bold: false) == nil {
            cells.removeLast()
        }
        var out = AttributedString()
        var i = 0
        while i < cells.count {
            let attr = cells[i].attr
            var j = i
            while j < cells.count, cells[j].attr == attr { j += 1 }
            var run = AttributedString(String(cells[i..<j].map(\.char)))
            let bold = attr.style.contains(.bold)
            var fg = color(attr.fg, bold: bold) ?? defaultForeground
            var bg = color(attr.bg, bold: false)
            if attr.style.contains(.inverse) { (fg, bg) = (bg ?? .black, fg) }
            run.foregroundColor = attr.style.contains(.dim) ? fg.opacity(0.6) : fg
            run.backgroundColor = bg
            if bold { run.inlinePresentationIntent = .stronglyEmphasized }
            out += run
            i = j
        }
        return out
    }

    /// SwiftTerm's default palette (the panel installs no other): 16 ANSI colours, the 6×6×6 cube, 24 greys.
    /// Bold uses the bright variant of the first eight, as the panel does. nil means the default colour.
    static func color(_ c: Attribute.Color, bold: Bool) -> SwiftUI.Color? {
        func rgb(_ r: Int, _ g: Int, _ b: Int) -> SwiftUI.Color { SwiftUI.Color(red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255) }
        switch c {
        case .defaultColor, .defaultInvertedColor: return nil
        case .trueColor(let r, let g, let b): return rgb(Int(r), Int(g), Int(b))
        case .ansi256(let code):
            let i = Int(code) < 8 && bold ? Int(code) + 8 : Int(code)
            if i < 16 {
                let p = SwiftTerm.Color.defaultInstalledColors[i]
                return SwiftUI.Color(red: Double(p.red) / 65535, green: Double(p.green) / 65535, blue: Double(p.blue) / 65535)
            }
            if i < 232 {
                let v = [0, 95, 135, 175, 215, 255], n = i - 16
                return rgb(v[n / 36], v[n / 6 % 6], v[n % 6])
            }
            let g = 8 + (i - 232) * 10
            return rgb(g, g, g)
        }
    }

    func close() {
        view.processDelegate = nil
        if !exited { view.terminate() }
    }

    nonisolated func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    nonisolated func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

    nonisolated func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        MainActor.assumeIsolated {
            let trimmed = title.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty { self.title = String(trimmed.prefix(40)) }
            onChange?()
        }
    }

    nonisolated func processTerminated(source: TerminalView, exitCode: Int32?) {
        MainActor.assumeIsolated {
            exited = true
            view.feed(text: "\r\n[" + L("Process exited") + "]\r\n")
            onChange?()
        }
    }
}

/// Reports output so the Dock tile can follow along without polling.
private final class UtilTerminalOutputView: LocalProcessTerminalView {
    var onData: (() -> Void)?
    override func dataReceived(slice: ArraySlice<UInt8>) {
        super.dataReceived(slice: slice)
        onData?()
    }
}

/// Shell sessions shared by every Terminal tile (one set of tabs, like a Terminal window).
@Observable
@MainActor
final class UtilTerminalService {
    static let shared = UtilTerminalService()
    static let maxTabs = 8

    private(set) var sessions: [UtilTerminalSession] = []
    var activeID: UUID?
    /// Changes on output; the tile reads it so SwiftUI re-renders the tail.
    private(set) var revision = 0
    @ObservationIgnored private var nextIndex = 1
    @ObservationIgnored private var redrawPending = false

    var active: UtilTerminalSession? { sessions.first { $0.id == activeID } ?? sessions.last }

    @discardableResult
    func newTab() -> UtilTerminalSession? {
        guard sessions.count < Self.maxTabs else { return nil }
        let s = UtilTerminalSession(index: nextIndex)
        nextIndex += 1
        // ponytail: coalesces output to one tile redraw per 0.1 s; a busy `yes` stays cheap. Lower if it feels laggy.
        s.onChange = { [weak self] in self?.scheduleRedraw() }
        sessions.append(s)
        activeID = s.id
        return s
    }

    func close(_ id: UUID) {
        guard let i = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions.remove(at: i).close()
        if activeID == id { activeID = sessions[safe: max(0, i - 1)]?.id }
        if sessions.isEmpty { nextIndex = 1 }
    }

    func closeAll() { sessions.map(\.id).forEach(close) }

    /// The tab to show when the panel opens: the active one, or a fresh shell.
    func ensureSession() -> UtilTerminalSession? { active ?? newTab() }

    private func scheduleRedraw() {
        guard !redrawPending else { return }
        redrawPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self else { return }
            redrawPending = false
            revision &+= 1
        }
    }
}

// MARK: - Dock tile

struct UtilTerminalTile: View {
    let w: WidgetInstance
    @Environment(\.metrics) private var m
    private var service: UtilTerminalService { .shared }

    var body: some View {
        let _ = service.revision
        let lines = service.active?.tail(4) ?? []
        // Top-aligned with a small inset: a short prompt sits at the top instead of floating above empty rows.
        Tile(width: w.kind.spec.width, padding: EdgeInsets(top: 4, leading: 9, bottom: 4, trailing: 9),
             fill: AnyShapeStyle(Color.black.opacity(0.82)), alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                if lines.isEmpty {
                    Label(L("Click to open a shell"), systemImage: "terminal")
                        .font(.system(size: m.u(11), weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.6))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Text(line.characters.isEmpty ? AttributedString(" ") : line)
                            .font(.system(size: m.u(9.5), design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.head)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Shell output is left-to-right even in Persian and Arabic.
            .environment(\.layoutDirection, .leftToRight)
        }
        .contentShape(Rectangle())
        .onTapGesture { UtilTerminalPanel.toggle(w) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L("Terminal"))
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Panel

@MainActor
enum UtilTerminalPanel {
    static func toggle(_ w: WidgetInstance) {
        guard !UtilEnv.rendering, UtilTerminalService.shared.ensureSession() != nil else { return }
        Panels.shared.toggle(w.id) { UtilTerminalPanelView() }
        focusActive()
    }

    /// The panel is key once shown; hand the keyboard to the shell.
    static func focusActive() {
        DispatchQueue.main.async {
            guard let v = UtilTerminalService.shared.active?.view else { return }
            v.window?.makeFirstResponder(v)
        }
    }
}

struct UtilTerminalPanelView: View {
    /// Same footprint as the other large widget panels.
    static let size = CGSize(width: 340, height: 300)
    @Environment(\.palette) private var p
    private var service: UtilTerminalService { .shared }

    var body: some View {
        let _ = service.revision // tab titles follow the shell
        VStack(alignment: .leading, spacing: 8) {
            tabs
            if let s = service.active {
                UtilTerminalHost(session: s)
                    .id(s.id)
                    .frame(width: Self.size.width, height: Self.size.height)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black.opacity(0.85)))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .environment(\.layoutDirection, .leftToRight)
            }
        }
    }

    private var tabs: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(service.sessions) { s in tab(s) }
                }
            }
            Button {
                service.newTab()
                UtilTerminalPanel.focusActive()
            } label: {
                Image(systemName: "plus").font(.system(size: 11, weight: .bold)).frame(width: 24, height: 22).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(p.secondary)
            .disabled(service.sessions.count >= UtilTerminalService.maxTabs)
            .help(L("New Tab"))
            .keyboardShortcut("t", modifiers: .command)
        }
        .frame(width: Self.size.width)
    }

    private func tab(_ s: UtilTerminalSession) -> some View {
        let active = s.id == service.active?.id
        return HStack(spacing: 4) {
            Text(verbatim: s.title).font(.dock(11, .semibold)).lineLimit(1).frame(maxWidth: 110)
            Button { service.close(s.id); UtilTerminalPanel.focusActive() } label: {
                Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).frame(width: 14, height: 14).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L("Close Tab"))
        }
        .padding(.leading, 9).padding(.trailing, 4).frame(height: 22)
        .foregroundStyle(active ? p.primary : p.secondary)
        .background(Capsule().fill(active ? p.control : Color.clear))
        .contentShape(Capsule())
        .onTapGesture { service.activeID = s.id; UtilTerminalPanel.focusActive() }
    }
}

/// Puts the session's live SwiftTerm view in the panel (the view moves between panel openings, never recreated).
private struct UtilTerminalHost: NSViewRepresentable {
    let session: UtilTerminalSession
    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        session.view.removeFromSuperview()
        session.view.frame = container.bounds
        session.view.autoresizingMask = [.width, .height]
        container.addSubview(session.view)
        return container
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
