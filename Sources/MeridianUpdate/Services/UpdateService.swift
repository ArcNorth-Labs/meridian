import SwiftUI

struct Item: Decodable, Identifiable {
    let id, name, source, interval, state: String
    let end: String?
    let added: Int?
    let error: String?
    var done: Bool { state != "waiting" && state != "running" }
    var sourceName: String {
        switch source {
        case "yahoo": return "Yahoo Finance"
        case "csindex": return "中证指数"
        case "akshare_sina": return "AKShare · 新浪"
        default: return source
        }
    }
}

@Observable @MainActor
final class UpdateService {
    private(set) var items: [Item] = []
    private(set) var running = false
    private(set) var message = "准备更新"
    private(set) var failure = ""
    private(set) var database = ""
    private(set) var paper = ""
    let background = BackgroundService()
    var revision: String { "\(running)-\(background.completed)" }
    private var process: Process?
    let root: URL = {
        let local = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
        if FileManager.default.fileExists(atPath: local.appendingPathComponent("meridian_002.py").path) {
            return local
        }
        let path = Bundle.main.infoDictionary?["MeridianProject"] as? String ?? local.path
        return URL(fileURLWithPath: path)
    }()
    var folder: URL { root.appendingPathComponent("data") }
    var complete: Int { items.filter(\.done).count }
    var failed: Int { items.filter { $0.state == "error" }.count }

    func start() {
        guard !running else { return }
        running = true
        items = []
        failure = ""
        database = ""
        paper = ""
        message = "正在连接数据源"
        Task { await launch() }
    }

    func stop() {
        if let process, process.isRunning { process.terminate() }
    }

    private func launch() async {
        defer { running = false; process = nil }
        let job = Process()
        let output = Pipe()
        process = job
        let python = Bundle.main.infoDictionary?["MeridianPython"] as? String ?? "/usr/bin/python3"
        job.executableURL = URL(fileURLWithPath: python)
        job.arguments = ["-u", root.appendingPathComponent("meridian_002.py").path, "--events"]
        job.environment = ProcessInfo.processInfo.environment.merging(["PYTHONUTF8": "1"]) { _, new in new }
        job.standardOutput = output
        job.standardError = output
        var diagnostic = ""
        do {
            try job.run()
            for try await line in output.fileHandleForReading.bytes.lines {
                if line.hasPrefix("PAPER ") {
                    paper = String(line.dropFirst(6))
                    continue
                }
                if line.hasPrefix("SQLITE ") {
                    database = String(line.dropFirst(7))
                    continue
                }
                let prefix = "MERIDIAN "
                guard line.hasPrefix(prefix) else { diagnostic = line; continue }
                let item = try JSONDecoder().decode(Item.self, from: Data(line.dropFirst(prefix.count).utf8))
                if let index = items.firstIndex(where: { $0.id == item.id }) {
                    items[index] = item
                } else { items.append(item) }
                if item.state == "running" { message = "正在更新" + item.name }
                if complete == items.count { message = "正在同步 SQLite" }
            }
            job.waitUntilExit()
            if job.terminationStatus == 0 && !items.isEmpty && complete == items.count && !database.isEmpty {
                message = "更新完成"
            } else if job.terminationStatus == 1 && failed > 0 && complete == items.count && !database.isEmpty {
                message = "有 \(failed) 项更新失败"
                failure = "失败项保留原有文件，点按失败提示查看原因。"
            } else {
                message = "未完成更新"
                failure = diagnostic.isEmpty ? "请检查网络和文件访问权限后重试。" : diagnostic
            }
        } catch {
            stop()
            message = "更新中断"
            failure = error.localizedDescription
        }
    }
}
