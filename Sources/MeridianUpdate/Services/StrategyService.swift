import SwiftUI

struct StrategyConfig: Codable {
    var code = "NDX"
    var strategy = "ma"
    var fast = 20
    var slow = 200
    var capital = 100000.0
    var monthly = 10.0
    var fee = 0.05
    var slip = 0.05
    var start = ""
    var end = ""

    var title: String {
        switch strategy {
        case "ma": "MA\(slow)"
        case "cross": "MA\(fast) / MA\(slow)"
        case "monthly": "每月定投 \(monthly.formatted())%"
        default: "买入持有"
        }
    }
}

struct StrategyRun: Decodable, Identifiable {
    let id: Int
    let mode, created, source: String
    let config: StrategyConfig
    let active: Bool
    var paper: Bool { mode == "paper" }
    var title: String { "#\(id)  \(config.code) · \(config.title)" }
    var status: String { paper ? (active ? "前向模拟" : "已归档") : "历史回测" }
}

struct AccountDay: Decodable, Identifiable {
    let day, action, signal, recorded: String
    let open, close, cash, units, equity, benchmark, drawdown: Double
    let price, quantity, cost, pnl, fast, slow: Double?
    var id: String { day }
}

struct StrategyReport: Decodable {
    struct Alternative: Decodable {
        let period: Int
        let stats: [String:Double]
    }
    let alternatives: [Alternative]
    let runs: [StrategyRun]
    let selected: StrategyRun?
    let rows: [AccountDay]
    let stats: [String:Double]
}

private struct Request: Encodable {
    let action: String
    let config: StrategyConfig
    let id: Int?
}

private struct Failure: Decodable, LocalizedError {
    let error: String
    var errorDescription: String? { error }
}

@MainActor @Observable
final class StrategyService {
    var report: StrategyReport?
    var error = ""
    var busy = false
    var reloadAfterRun = false

    func send(_ action: String, root: URL, config: StrategyConfig = .init(), id: Int? = nil) async {
        guard !busy else {
            if action == "load" { reloadAfterRun = true }
            return
        }
        busy = true
        error = ""
        let input = Request(action:action,config:config,id:id)
        do {
            report = try await Task.detached { try Self.execute(input, root:root) }.value
        } catch { self.error = error.localizedDescription }
        busy = false
        if reloadAfterRun {
            reloadAfterRun = false
            if error.isEmpty { await send("load",root:root,id:report?.selected?.id) }
        }
    }

    nonisolated private static func execute(_ request: Request, root: URL) throws -> StrategyReport {
        let job = Process(), input = Pipe(), output = Pipe()
        let python = Bundle.main.infoDictionary?["MeridianPython"] as? String ?? "/usr/bin/python3"
        job.executableURL = URL(fileURLWithPath:python)
        job.arguments = ["-X","utf8",root.appendingPathComponent("meridian_005.py").path]
        job.standardInput = input
        job.standardOutput = output
        let bytes = try JSONEncoder().encode(request)
        try job.run()
        try input.fileHandleForWriting.write(contentsOf:bytes)
        try input.fileHandleForWriting.close()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        job.waitUntilExit()
        if let failure = try? JSONDecoder().decode(Failure.self,from:data) { throw failure }
        guard job.terminationStatus == 0 else { throw Failure(error:"无法运行策略引擎，请检查项目文件和 Python 环境。") }
        return try JSONDecoder().decode(StrategyReport.self,from:data)
    }
}
