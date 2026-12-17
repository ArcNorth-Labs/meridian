import SwiftUI

struct HistoryView: View {
    let file: URL
    @Environment(\.dismiss) private var dismiss
    @State private var choices: [QuoteSeries] = []
    @State private var selected: Int64 = 0
    @State private var filter = ""
    @State private var quotes: [Quote] = []
    @State private var problem = false

    var body: some View {
        let rows = filter.isEmpty ? quotes : quotes.filter { $0.id.hasPrefix(filter) }
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("历史行情").font(.title2.bold())
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            HStack {
                Picker("行情", selection: $selected) {
                    if choices.isEmpty { Text("载入中").tag(Int64(0)) }
                    ForEach(choices) { Text($0.title).tag($0.id) }
                }.labelsHidden().frame(width: 318)
                Spacer()
                TextField("日期，如 2025、2025-04 或 2025-04-09", text: $filter)
                    .textFieldStyle(.roundedBorder).frame(width: 310)
            }
            Table(rows) {
                TableColumn("交易时间", value: \.id).width(min: 155, ideal: 164)
                TableColumn("开盘", value: \.open)
                TableColumn("最高", value: \.high)
                TableColumn("最低", value: \.low)
                TableColumn("收盘", value: \.close)
                TableColumn("成交量", value: \.volume).width(min: 106, ideal: 112)
            }
            .monospacedDigit()
            .overlay {
                if problem { Text("暂时无法读取数据库，请在更新完成后重试。") }
                else if rows.isEmpty { Text("没有匹配的行情").foregroundStyle(.secondary) }
            }
            HStack {
                Text("共 \(rows.count.formatted()) 条").monospacedDigit()
                Spacer()
                Text("交易所当地时间 · 按最新日期排序").foregroundStyle(.secondary)
            }
        }
        .padding(22).frame(width: 830, height: 530)
        .onAppear {
            do {
                choices = try HistoryReader.series(file)
                selected = choices.first?.id ?? 0
            } catch { problem = true }
        }
        .onChange(of: selected) {
            do {
                problem = false
                quotes = try HistoryReader.prices(file, id: selected)
            } catch { problem = true; quotes = [] }
        }
    }
}
