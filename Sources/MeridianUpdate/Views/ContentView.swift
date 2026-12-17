import SwiftUI

enum Study: String, CaseIterable {
    case candle = "K 线图", returns = "历史收益率", drawdown = "最大回撤", compare = "指数对比"
}

enum Ink {
    static let up = Color(red: 0.89, green: 0.24, blue: 0.29)
    static let down = Color(red: 0.02, green: 0.61, blue: 0.47)
    static let accent = Color(red: 0.18, green: 0.43, blue: 0.92)
    static func sign(_ v: Double) -> Color { v > 0 ? up : (v < 0 ? down : .secondary) }
    static func line(_ code: String) -> Color {
        switch code {
        case "NDX": accent
        case "GSPC": .orange
        case "DJI": .purple
        case "CSI300": down
        case "HSI": .pink
        default: .brown
        }
    }
    static func price(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(2))) }
    static func pct(_ v: Double) -> String { String(format: v == 0 ? "%.2f%%" : "%+.2f%%",v*100) }
}

struct ContentView: View {
    let service: UpdateService
    @State private var markets = [Market]()
    @State private var current = "NDX"
    @State private var chosen = Set(["NDX","GSPC","CSI300"])
    @State private var study = Study.candle
    @State private var range = WindowRange()
    @State private var showBackground = false
    @State private var showStatus = false
    @State private var showHistory = false
    @State private var showLab = false
    @State private var error = false
    private var file: URL { service.folder.appendingPathComponent("meridian.sqlite3") }
    private var comparing: Bool { study == .compare }

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 211).background(.regularMaterial)
            Divider()
            VStack(alignment: .leading, spacing: 15) {
                HStack {
                    Picker("分析",selection: $study) {
                        ForEach(Study.allCases,id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .labelsHidden().pickerStyle(.segmented).frame(maxWidth: 430).controlSize(.large)
                    Spacer()
                    Button("历史行情",systemImage:"tablecells") { showHistory = true }
                    Button("全部更新",systemImage:"arrow.clockwise") { service.start() }
                        .keyboardShortcut("r").disabled(service.running).buttonStyle(.borderedProminent)
                }
                Divider()
                if let market = markets.first(where: { $0.id == current }) ?? markets.first {
                    StudyView(market: market, selected: markets.filter { chosen.contains($0.id) },
                              study: study, range: $range)
                } else if error {
                    ContentUnavailableView("暂无可用日线",systemImage:"externaldrive.badge.exclamationmark",
                                           description:Text("请查看左下角更新详情，或点「全部更新」同步本地行情。"))
                } else { ProgressView("读取行情…").frame(maxWidth:.infinity,maxHeight:.infinity) }
                if error && !markets.isEmpty { Text("数据库暂时不可读，当前显示上次载入的行情。").foregroundStyle(.orange) }
            }.padding(.horizontal,23).padding(.vertical,18).frame(maxWidth:.infinity,maxHeight:.infinity)
        }
        .frame(minWidth: 976, minHeight: 604)
        .sheet(isPresented: $showHistory) { HistoryView(file: file) }
        .sheet(isPresented: $showLab) { StrategyLab(service:service, markets:markets, initial:current) }
        .task { await service.background.watch() }
        .task(id: service.revision) {
            if service.running && !markets.isEmpty { return }
            let url = file
            let rows = await Task.detached { try? HistoryReader.markets(url) }.value
            guard !Task.isCancelled else { return }
            if let rows, !rows.isEmpty { markets = rows; error = false } else { error = true }
        }
    }

    private var sidebar: some View {
        VStack(alignment:.leading,spacing: 12) {
            HStack {
                Image(systemName:"globe.asia.australia.fill").font(.title).foregroundStyle(Ink.accent)
                Text("Meridian").font(.system(size:21,weight:.bold,design:.rounded))
            }.padding(.horizontal,8).padding(.bottom,5)
            Button("策略实验室", systemImage:"chart.line.uptrend.xyaxis") { showLab = true }
                .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut("b")
                .disabled(markets.isEmpty).padding(.horizontal,6)
            HStack {
                Text(comparing ? "对比指数 · 至少两项" : "全球指数 · 最新日涨跌")
                    .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                Spacer()
                if comparing { Button("全选") { chosen = Set(markets.map(\.id)) }.buttonStyle(.link) }
            }.padding(.horizontal,7)
            ScrollView {
                VStack(spacing: 5) {
                    ForEach(markets) { m in
                        let active = comparing ? chosen.contains(m.id) : current == m.id
                        Button {
                            if !comparing { current = m.id }
                            else if active { if chosen.count > 2 { chosen.remove(m.id) } }
                            else { chosen.insert(m.id) }
                        } label: {
                            MarketRow(market:m, active:active, comparing:comparing)
                        }.buttonStyle(.plain)
                        .disabled(comparing && active && chosen.count <= 2)
                        .help("\(m.name) · \(m.latest.day) · \(m.source == "yahoo" ? "Yahoo Finance" : "AKShare 新浪")")
                    }
                }
            }
            Divider()
            Button { showBackground.toggle() } label: {
                HStack {
                    Label("后台与通知", systemImage: service.background.paused ? "pause.circle" : "bell")
                    Spacer()
                    Image(systemName:"chevron.right").font(.caption).foregroundStyle(.secondary)
                }.padding(.horizontal,7).contentShape(Rectangle())
            }.buttonStyle(.plain).popover(isPresented:$showBackground,arrowEdge:.trailing) {
                BackgroundView(service:service.background)
            }
            Button { showStatus.toggle() } label: {
                HStack {
                    if service.running { ProgressView().controlSize(.small) }
                    else {
                        Image(systemName: service.failure.isEmpty ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                            .foregroundStyle(service.failure.isEmpty ? Ink.down : .orange)
                    }
                    Text(service.running ? "更新中  \(service.complete) / \(service.items.count)" : service.message)
                    Spacer()
                    Image(systemName:"chevron.right").font(.caption).foregroundStyle(.secondary)
                }.padding(7).contentShape(Rectangle())
            }.buttonStyle(.plain).popover(isPresented:$showStatus,arrowEdge:.trailing) { UpdateView(service:service) }
            .help("查看数据源、更新详情和文件夹")
        }.padding(.horizontal,11).padding(.vertical,18)
    }
}

private struct MarketRow: View {
    let market: Market
    let active, comparing: Bool
    var body: some View {
        let change = market.change ?? 0
        VStack(alignment:.leading,spacing: 6) {
            HStack(spacing: 5) {
                if comparing {
                    Image(systemName:active ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(active ? Ink.line(market.id) : .secondary)
                }
                Text(market.name).font(.system(size:13,weight:.semibold)).lineLimit(1)
                Spacer(minLength: 2)
                Text(market.id).font(.caption.monospaced()).foregroundStyle(.secondary)
            }
            HStack {
                Text(Ink.price(market.latest.close)).monospacedDigit()
                Spacer()
                Text(Ink.pct(change)).foregroundStyle(Ink.sign(change)).monospacedDigit()
            }
        }
        .padding(.horizontal,10).padding(.vertical,10).contentShape(Rectangle())
        .background(RoundedRectangle(cornerRadius:9).fill(active ? Ink.accent.opacity(0.11) : Color.clear))
    }
}
