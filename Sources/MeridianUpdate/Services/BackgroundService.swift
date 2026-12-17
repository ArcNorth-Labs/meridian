import SwiftUI

@MainActor @Observable
final class BackgroundService {
    private struct Status: Decodable {
        let finished: String?
        let timestamp: Double
        let code: Int?
        let attempts: Int
    }

    let home = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Meridian")
    private var helper: URL { home.appendingPathComponent("Meridian 信号.app") }
    private var marker: URL { home.appendingPathComponent("paused") }
    private(set) var installed = false
    private(set) var paused = false
    private(set) var permission = "等待检查"
    private(set) var lastRun = "暂无记录"
    private(set) var completed = 0.0
    private(set) var error = ""

    func refresh() {
        let fm = FileManager.default
        let agent = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents/local.meridian.daily.plist")
        installed = fm.fileExists(atPath:agent.path) && fm.fileExists(atPath:helper.path)
        paused = fm.fileExists(atPath:marker.path)
        switch try? String(contentsOf:home.appendingPathComponent("permission"), encoding:.utf8) {
        case "enabled": permission = "已允许"
        case "disabled": permission = "未开启"
        default: permission = "待授权"
        }
        guard let data = try? Data(contentsOf:home.appendingPathComponent("status.json")),
              let status = try? JSONDecoder().decode(Status.self, from:data) else { return }
        guard let end = status.finished else {
            lastRun = Date().timeIntervalSince1970 - status.timestamp < 660 ? "正在更新…" : "上次运行中断"
            return
        }
        completed = status.timestamp
        let result: String
        switch status.code {
        case 0: result = "更新完成"
        case 2: result = "等待前台更新结束"
        default: result = status.attempts < 3 ? "未完成，等待重试" : "未完成，请查看日志"
        }
        lastRun = "\(end) · \(result)"
    }

    func watch() async {
        while !Task.isCancelled {
            refresh()
            do { try await Task.sleep(for:.seconds(15)) } catch { return }
        }
    }

    func togglePause() {
        error = ""
        do {
            if paused { try FileManager.default.removeItem(at:marker) }
            else { try Data().write(to:marker,options:.atomic) }
            refresh()
        } catch { self.error = error.localizedDescription }
    }

    func test() async {
        error = ""
        let config = NSWorkspace.OpenConfiguration()
        config.arguments = ["--test"]
        config.activates = false
        config.createsNewApplicationInstance = true
        do {
            _ = try await NSWorkspace.shared.openApplication(at:helper,configuration:config)
            try await Task.sleep(for:.seconds(3))
            refresh()
        } catch { self.error = error.localizedDescription }
    }
}
