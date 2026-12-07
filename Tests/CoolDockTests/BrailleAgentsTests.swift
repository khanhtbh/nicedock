import CoreGraphics
import Foundation
import Testing
@testable import CoolDock

@Suite struct BrailleAgentsTests {
    @Test func brailleChartStacksDotsFromTheBaseline() {
        // 2 cells × 1 row = 4 samples at 4 levels: empty, full, quarter, half.
        #expect(Braille.chart([0, 4, 1, 2], cols: 2, rows: 1) == ["\u{28B8}\u{28E0}"])
        // Two rows: 8 levels; a full column fills the bottom row and reaches the top row.
        #expect(Braille.chart([8, 0], cols: 1, rows: 2, top: 8) == ["\u{2847}", "\u{2847}"])
        #expect(Braille.chart([1, 0], cols: 1, rows: 2, top: 8) == ["\u{2800}", "\u{2840}"])
        #expect(Braille.chart([5], cols: 2, rows: 1) == ["\u{2800}\u{28B8}"], "short series pads the left")
        #expect(Braille.chart([1, 3], cols: 2, rows: 1, stretch: true) == ["\u{28C0}\u{28FF}"], "stretch spreads it")
    }

    @Test func agentProcessesAreRecognisedAndCountedOncePerSession() {
        #expect(ConnAgent.match(name: "claude.exe", path: "/opt/homebrew/lib/node_modules/@anthropic-ai/claude-code/bin/claude.exe") == .claude)
        #expect(ConnAgent.match(name: "node", path: "/opt/homebrew/lib/node_modules/@openai/codex/bin/codex.js") == .codex)
        #expect(ConnAgent.match(name: "codex", path: "/opt/homebrew/lib/node_modules/@openai/codex/vendor/aarch64-apple-darwin/codex/codex") == .codex)
        #expect(ConnAgent.match(name: "copilot", path: "/usr/local/bin/copilot") == .copilot)
        #expect(ConnAgent.match(name: "agy", path: "/Users/me/.local/bin/agy") == .antigravity)
        #expect(ConnAgent.match(name: "Claude", path: "/Applications/Claude.app/Contents/MacOS/Claude") == nil, "the desktop app is not an agent")
        #expect(ConnAgent.match(name: "node", path: "/opt/homebrew/bin/node") == nil)

        let counted = ConnAgentMonitor.count([10: (.codex, 1), 11: (.codex, 10), 20: (.claude, 1), 21: (.claude, 5)])
        #expect(counted == [.codex: 1, .claude: 2], "codex.js and its binary are one session")
    }

    @Test func runningAppsKeepTheDraggedOrder() {
        let launch = ["a", "b", "c", "d"]
        #expect(AppsRunningOrder.sorted(launch, key: { $0 }, order: ["c", "a"]) == ["c", "a", "b", "d"])
        let moved = AppsRunningOrder.moving(launch, from: 0, to: 2, saved: ["x", "a"])
        #expect(moved == ["b", "c", "a", "d", "x"], "saved apps that aren't running stay after")
        #expect(AppsRunningOrder.moving(launch, from: 3, to: -4, saved: []) == ["d", "a", "b", "c"])
    }

    @Test func windowsCountOnTheDisplayHoldingTheirCentre() {
        // Primary 1440×900 at the origin, a second display to its right (AppKit frames, bottom-left origin).
        let screens = [(id: "A", frame: CGRect(x: 0, y: 0, width: 1440, height: 900)),
                       (id: "B", frame: CGRect(x: 1440, y: 0, width: 1920, height: 1080))]
        func win(_ pid: Int32, _ x: CGFloat, _ y: CGFloat, layer: Int = 0) -> [String: Any] {
            [kCGWindowOwnerPID as String: pid, kCGWindowLayer as String: layer,
             kCGWindowBounds as String: ["X": x, "Y": y, "Width": 400, "Height": 300] as [String: CGFloat]]
        }
        let map = RunningApps.pidsByScreen([win(1, 100, 100), win(2, 1600, 100), win(3, 1300, 100), win(4, 100, 100, layer: 25)],
                                           screens: screens, primaryHeight: 900)
        #expect(map["A"] == [1], "pid 3 straddles both but its centre is on B; layer 25 (menu extras) never counts")
        #expect(map["B"] == [2, 3])
    }
}
