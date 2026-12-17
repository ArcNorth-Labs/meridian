import AppKit
import UserNotifications
import SQLite3

// A separate LSUIElement bundle gives macOS a stable Notification Center identity.
let bundle = Bundle.main
let root = URL(fileURLWithPath: bundle.object(forInfoDictionaryKey: "MeridianRoot") as! String)
let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Meridian")
let logURL = home.appendingPathComponent("notifications.log")
let center = UNUserNotificationCenter.current()
let args = CommandLine.arguments

final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}

func log(_ line: String) {
    let data = Data((ISO8601DateFormatter().string(from: Date()) + " " + line + "\n").utf8)
    if let handle = try? FileHandle(forWritingTo: logURL) {
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf:data)
    } else { try? data.write(to:logURL) }
}

func send(_ id: String, _ title: String, _ body: String) async throws {
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    content.sound = .default
    try await center.add(UNNotificationRequest(identifier:id, content:content, trigger:nil))
}

func deliver() async throws {
    let fd = open(home.appendingPathComponent("notify.lock").path,O_CREAT | O_RDWR,0o600)
    guard fd >= 0 else { log("lock error"); return }
    defer { close(fd) }
    guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { return }
    var settings = await center.notificationSettings()
    if args.contains("--test") && settings.authorizationStatus == .notDetermined {
        log("requesting notification permission")
        do { _ = try await center.requestAuthorization(options:[.alert,.sound]) }
        catch { log(error.localizedDescription) }
        settings = await center.notificationSettings()
    }
    let allowed = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
    let status = allowed && settings.notificationCenterSetting == .enabled ? "enabled" :
        (settings.authorizationStatus == .notDetermined ? "undetermined" : "disabled")
    try Data(status.utf8).write(to:home.appendingPathComponent("permission"),options:.atomic)
    guard allowed && settings.notificationCenterSetting != .disabled else {
        log("notification permission: " + status)
        return
    }
    if args.contains("--test") {
        let id = "meridian-test-" + UUID().uuidString
        try await send(id, "Meridian · 通知测试", "模拟交易提醒已连接。这是一条测试通知，没有买卖信号。")
        for _ in 0..<12 {
            try await Task.sleep(for:.milliseconds(500))
            if await center.deliveredNotifications().contains(where: { $0.request.identifier == id }) {
                log("test accepted, in Notification Center: true")
                return
            }
        }
        log("test accepted, not found in Notification Center after 6s")
        return
    }
    var db: OpaquePointer?
    let file = root.appendingPathComponent("data/strategies.sqlite3")
    defer { sqlite3_close(db) }
    guard sqlite3_open_v2(file.path,&db,SQLITE_OPEN_READWRITE,nil) == SQLITE_OK else { log("cannot open ledger"); return }
    sqlite3_busy_timeout(db,10000)
    let sql = """
    SELECT n.rowid,n.run_id,n.day,n.title,n.body,
      EXISTS(SELECT 1 FROM ledger d WHERE d.run_id=n.run_id AND d.day>n.day)
    FROM signal_outbox n JOIN runs r ON n.run_id=r.id
    WHERE n.sent IS NULL AND r.active=1 AND r.mode='paper' ORDER BY n.day,n.run_id LIMIT 128
    """
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db,sql,-1,&stmt,nil) == SQLITE_OK else {
        log("outbox unavailable: " + String(cString:sqlite3_errmsg(db))); return
    }
    var events = [(Int64,String,String,String)]()
    while sqlite3_step(stmt) == SQLITE_ROW {
        func text(_ i:Int32) -> String { String(cString:sqlite3_column_text(stmt,i)) }
        let id = "paper-\(text(1))-\(text(2))"
        let prefix = sqlite3_column_int(stmt,5) == 1 ? "历史补记 · " : ""
        events.append((sqlite3_column_int64(stmt,0),id,prefix + text(3),text(4)))
    }
    sqlite3_finalize(stmt)
    for (row,id,title,body) in events {
        try await send(id,title,body)
        if sqlite3_exec(db,"UPDATE signal_outbox SET sent=datetime('now') WHERE rowid=\(row) AND sent IS NULL",nil,nil,nil) != SQLITE_OK {
            log("failed to mark " + id)
        } else { log("accepted " + id) }
    }
    if !events.isEmpty { try await Task.sleep(for:.milliseconds(400)) }
}

func tick() async throws {
    let job = Process()
    job.executableURL = URL(fileURLWithPath:bundle.object(forInfoDictionaryKey:"MeridianPython") as! String)
    job.arguments = ["-X","utf8",root.appendingPathComponent("meridian_background.py").path]
        + (args.contains("--force") ? ["--force"] : [])
    let status: Int32 = try await withCheckedThrowingContinuation { cont in
        job.terminationHandler = { p in cont.resume(returning:p.terminationStatus) }
        do { try job.run() } catch { cont.resume(throwing:error) }
    }
    if status != 0 { log("background update exit \(status)") }
}

let app = NSApplication.shared
let delegate = NotificationDelegate()
center.delegate = delegate
app.setActivationPolicy(.accessory)
Task { @MainActor in
    do {
        if args.contains("--tick") { try await tick() }
        try await deliver()
    } catch { log(error.localizedDescription) }
    app.terminate(nil)
}
app.run()
