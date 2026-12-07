import Darwin
import Observation
import SwiftUI

/// The AI coding agents NiceDock recognises among running processes.
enum ConnAgent: String, CaseIterable {
    case claude, codex, copilot, antigravity

    var title: String {
        switch self {
        case .claude: return "Claude Code"
        case .codex: return "Codex"
        case .copilot: return "Copilot"
        case .antigravity: return "Antigravity"
        }
    }

    var brand: ConnBrand {
        switch self {
        case .claude: return .claude
        case .codex: return .codex
        case .copilot: return .copilot
        case .antigravity: return .antigravity
        }
    }

    /// Which agent a process is, from its name and executable path. CLIs installed through npm run under node, so
    /// the path is matched too (`…/@openai/codex/…`, `…/@github/copilot/…`).
    static func match(name: String, path: String) -> ConnAgent? {
        let n = name.lowercased()
        let p = path.lowercased()
        // Desktop apps (Claude.app, ChatGPT.app, Antigravity.app) and their helpers are not agents at work.
        if p.contains(".app/") && !p.contains("antigravity.app/contents/resources/app/bin") { return nil }
        if n == "claude" || n == "claude.exe" || p.contains("/@anthropic-ai/claude-code/") || p.hasSuffix("/.claude/local/claude") { return .claude }
        if n == "codex" || p.contains("/@openai/codex/") || p.hasSuffix("/bin/codex") { return .codex }
        if n == "copilot" || p.contains("/@github/copilot/") || p.hasSuffix("/bin/copilot") { return .copilot }
        if n == "agy" || n == "antigravity" || p.hasSuffix("/bin/agy") { return .antigravity }
        return nil
    }
}

/// Polls the process table (cheap: one `proc_listallpids` plus a name per process) while an AI Processes tile is on
/// screen, and keeps a short history of the token totals from the agents' local logs.
@Observable
@MainActor
final class ConnAgentMonitor: DemandDriven {
    static let shared = ConnAgentMonitor()

    /// Running agent processes per agent (children of one agent, such as its MCP servers, are not counted).
    private(set) var counts: [ConnAgent: Int] = [:]
    /// Tokens per hour for today, oldest first (Claude Code and Codex logs).
    private(set) var tokenSeries: [Double] = []
    private(set) var tokensToday: Double = 0
    private(set) var hasTokenData = false

    @ObservationIgnored private var subscribers = Set<String>()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var tick = 0

    func subscribe(_ id: String) {
        subscribers.insert(id)
        guard timer == nil, !AppsEnv.rendering else { return }
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { _ in
            MainActor.assumeIsolated { ConnAgentMonitor.shared.sample() }
        }
    }

    func unsubscribe(_ id: String) {
        subscribers.remove(id)
        if subscribers.isEmpty { timer?.invalidate(); timer = nil }
    }

    var total: Int { counts.values.reduce(0, +) }

    private func sample() {
        counts = Self.scan()
        // Tokens: logs are append-only and scanned incrementally; the 10-minute cache in ConnLocalUsage bounds the work.
        if tick == 0 { Task { await refreshTokens() } }
        tick &+= 1
    }

    private func refreshTokens() async {
        var series: [Double] = []
        var total = 0.0
        for snap in [try? await ConnLocalUsage.shared.claudeCode(range: .day), try? await ConnLocalUsage.shared.codex(range: .day)] {
            guard let snap else { continue }
            total += snap.value ?? 0
            if series.count < snap.series.count { series += Array(repeating: 0, count: snap.series.count - series.count) }
            for (i, v) in snap.series.enumerated() { series[i] += v }
        }
        tokenSeries = series
        tokensToday = total
        hasTokenData = !series.isEmpty
    }

    /// Agent processes by kind, counting only the top process of each agent (not its node or MCP children).
    nonisolated static func scan() -> [ConnAgent: Int] {
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let n = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        var agents: [pid_t: (agent: ConnAgent, parent: pid_t)] = [:]
        for pid in pids.prefix(max(n, 0)) where pid > 0 {
            var name = [CChar](repeating: 0, count: 256)
            proc_name(pid, &name, UInt32(name.count))
            var path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
            proc_pidpath(pid, &path, UInt32(path.count))
            guard let agent = ConnAgent.match(name: String(cString: name), path: String(cString: path)) else { continue }
            var info = proc_bsdinfo()
            let ok = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0
            agents[pid] = (agent, ok ? pid_t(info.pbi_ppid) : 0)
        }
        return count(agents)
    }

    /// One per agent session: a process whose parent is the same agent (codex.js → codex binary) is its child.
    nonisolated static func count(_ agents: [pid_t: (agent: ConnAgent, parent: pid_t)]) -> [ConnAgent: Int] {
        var out: [ConnAgent: Int] = [:]
        for (_, a) in agents where agents[a.parent]?.agent != a.agent { out[a.agent, default: 0] += 1 }
        return out
    }
}

/// Dock tile: agent icons with their process counts above a Braille chart of today's tokens per hour.
struct ConnAIProcessesTile: View {
    @Environment(\.metrics) private var m
    @Environment(\.palette) private var p
    let w: WidgetInstance
    private var monitor: ConnAgentMonitor { .shared }

    var body: some View {
        Tile(width: w.kind.spec.width, padding: EdgeInsets(top: 7, leading: 9, bottom: 6, trailing: 9), alignment: .topLeading) {
            VStack(alignment: .leading, spacing: m.u(3)) {
                HStack(spacing: m.u(5)) {
                    ForEach(ConnAgent.allCases, id: \.self) { agent in
                        let count = monitor.counts[agent] ?? 0
                        HStack(spacing: m.u(2)) {
                            ConnBrandMark(brand: agent.brand, size: 15)
                            Text(verbatim: Fmt.int(count)).dock(10, .bold, count > 0 ? p.primary : p.tertiary, mono: true)
                        }
                        .opacity(count > 0 ? 1 : 0.45)
                        .help(agent.title)
                    }
                    Spacer(minLength: 0)
                }
                BrailleChart(values: monitor.tokenSeries, color: p.accent(.cdOrange), stretch: true)
                    .frame(height: m.u(20))
                HStack(spacing: m.u(4)) {
                    Text(L("today")).dock(8.5, .semibold, p.secondary)
                    Spacer(minLength: 0)
                    Text(monitor.hasTokenData ? Fmt.compact(monitor.tokensToday) + " " + L("tokens") : L("No token data")).dock(9.5, .bold, mono: true)
                }
            }
        }
        .demand(ConnAgentMonitor.shared)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("AI Processes"))
        .accessibilityValue(ConnAgent.allCases.map { "\($0.title) \(monitor.counts[$0] ?? 0)" }.joined(separator: ", "))
    }
}
