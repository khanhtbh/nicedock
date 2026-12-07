import Foundation
import Testing
@testable import CoolDock

// A real login shell on a PTY: input typed into a tab reaches the shell and its output reaches the tile's tail.
@MainActor @Suite(.serialized) struct TerminalTests {
    @Test func tabsRunShellsAndTheTileSeesTheirOutput() async throws {
        let service = UtilTerminalService()
        let a = try #require(service.newTab())
        let b = try #require(service.newTab())
        #expect(service.active?.id == b.id)

        a.view.send(txt: "echo nice$((40+2))dock\r")
        var seen = false
        for _ in 0..<100 where !seen {
            try await Task.sleep(for: .milliseconds(100))
            seen = a.tail(8).contains { String($0.characters).contains("nice42dock") }
        }
        #expect(seen, "shell output: \(a.tail(8).map { String($0.characters) })")
        #expect(!b.tail(8).contains { String($0.characters).contains("nice42dock") }, "tabs are separate shells")

        service.close(b.id)
        #expect(service.active?.id == a.id)
        service.close(a.id)
        #expect(service.sessions.isEmpty && service.active == nil)
        for _ in 0..<UtilTerminalService.maxTabs { service.newTab() }
        #expect(service.newTab() == nil, "tab limit")
        service.closeAll()
        #expect(service.sessions.isEmpty)
    }

    @Test func tileKeepsTheShellsColours() throws {
        let session = try #require(UtilTerminalService().newTab())
        defer { session.close() }
        let t = session.view.getTerminal()
        t.feed(text: "\u{1b}[2J\u{1b}[H\u{1b}[31mred\u{1b}[0m plain \u{1b}[38;2;1;2;3mrgb\u{1b}[0m")
        let line = UtilTerminalSession.styled(try #require(t.getLine(row: 0)), in: t)
        let runs = line.runs.map { (String(line[$0.range].characters), $0.foregroundColor) }
        #expect(runs.map(\.0) == ["red", " plain ", "rgb"])
        #expect(runs[0].1 == UtilTerminalSession.color(.ansi256(code: 1), bold: false))
        #expect(runs[1].1 == UtilTerminalSession.defaultForeground)
        #expect(runs[2].1 == UtilTerminalSession.color(.trueColor(red: 1, green: 2, blue: 3), bold: false))
    }
}
