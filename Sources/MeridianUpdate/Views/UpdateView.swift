import SwiftUI

struct UpdateView: View {
    let service: UpdateService
    @State private var errorDetails: Item?
    @State private var showHistory = false

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 13) {
                Image(systemName: "globe.asia.australia.fill")
                    .font(.system(size: 36)).foregroundStyle(.teal)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Meridian").font(.headline).foregroundStyle(.secondary)
                    Text(service.message).font(.title2.bold())
                }
                Spacer()
                Text("\(service.complete) / \(service.items.count)")
                    .font(.title3.monospacedDigit()).foregroundStyle(.secondary)
            }
            ProgressView(value: Double(service.complete), total: Double(max(1, service.items.count)))
                .tint(.teal)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(service.items) { item in
                        HStack(spacing: 8) {
                            Text(item.name).fontWeight(.medium).frame(width: 106, alignment: .leading)
                            Text(item.interval == "1h" ? "小时" : "日线").foregroundStyle(.secondary)
                            Text(item.sourceName).frame(width: 120, alignment: .leading)
                            Spacer()
                            Text(item.end ?? "—").monospacedDigit().foregroundStyle(.secondary)
                            status(item).frame(width: 108, alignment: .trailing)
                        }
                        .frame(height: 35)
                        Divider()
                    }
                }
            }.frame(height: 326)
            if !service.failure.isEmpty {
                Text(service.failure).foregroundStyle(.red).lineLimit(3).textSelection(.enabled)
            } else {
                Text(service.database.isEmpty ? "按交易所当地时间显示。Yahoo 的沪深 300 日线覆盖有限。" : "SQLite · " + service.database)
                    .font(.callout).foregroundStyle(.secondary)
            }
            if !service.paper.isEmpty { Text(service.paper).font(.callout).foregroundStyle(.secondary) }
            HStack {
                Button("历史行情", systemImage: "tablecells") { showHistory = true }
                Button("打开数据文件夹", systemImage: "folder") {
                    NSWorkspace.shared.open(service.folder)
                }
                Spacer()
                Button("全部更新", systemImage: "arrow.clockwise") { service.start() }
                    .buttonStyle(.borderedProminent).disabled(service.running)
                    .keyboardShortcut("r", modifiers: .command)
            }.controlSize(.large)
        }
        .padding(22).frame(width: 590)
        .sheet(isPresented: $showHistory) {
            HistoryView(file: service.folder.appendingPathComponent("meridian.sqlite3"))
        }
        .alert(item: $errorDetails) { item in
            Alert(title: Text(item.name + " · " + item.sourceName), message: Text(item.error ?? "未知错误"))
        }
    }

    @ViewBuilder
    func status(_ item: Item) -> some View {
        switch item.state {
        case "waiting": Text("等待").foregroundStyle(.tertiary)
        case "running": ProgressView().controlSize(.small)
        case "error":
            Button("失败", systemImage: "exclamationmark.circle") { errorDetails = item }
                .buttonStyle(.plain).foregroundStyle(.red)
        default:
            let count = item.added ?? 0
            Label(count == 0 ? "无新增" : "+\(count) 条", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.teal)
        }
    }
}
