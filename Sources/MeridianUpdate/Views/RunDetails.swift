import SwiftUI

struct RunDetails: View {
    let report: StrategyReport
    let run: StrategyRun
    @State private var tab = "收益对比"
    @State private var cursor: Int?
    private var tabs: [String] {
        ["收益对比","回撤曲线","绩效指标","交易记录","每日持仓"] + (run.paper ? [] : ["均线比较"])
    }
    private var stats: [String:Double] { report.stats }
    private var rows: [AccountDay] { report.rows }
    private var config: StrategyConfig { run.config }

    var body: some View {
        let last = rows.last
        HStack {
            Text("\(rows.first?.day ?? config.start) — \(last?.day ?? "等待首个收盘")")
            Spacer()
            Text("本金 \(Ink.price(config.capital))  ·  费率 \(config.fee.formatted())%  ·  滑点 \(config.slip.formatted())%")
        }.font(.callout).foregroundStyle(.secondary)
        Divider()
        HStack {
            metric("账户权益",Ink.price(last?.equity ?? config.capital))
            metric("策略收益率",pct("total"))
            metric("持有基准",pct("benchmark"))
            metric("最大回撤",pct("worst"))
        }
        if let last {
            HStack {
                Text(run.paper ? "末次信号" : "期末信号").foregroundStyle(.secondary)
                Text(last.signal).fontWeight(.semibold)
                if let f = last.fast, let s = last.slow {
                    Text((config.strategy == "ma" ? "收盘 " : "短均 ") + Ink.price(f) +
                         (f > s ? " > " : " ≤ ") + "MA\(config.slow) " + Ink.price(s))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text("仓位 " + String(format:"%.1f%%",last.units*last.close/last.equity*100))
                Text("现金 " + Ink.price(last.cash))
            }.monospacedDigit().padding(9).background(Ink.accent.opacity(0.08),in:RoundedRectangle(cornerRadius:7))
            Picker("报告",selection:$tab) {
                ForEach(tabs,id:\.self) { Text($0).tag($0) }
            }.labelsHidden().pickerStyle(.segmented)
            switch tab {
            case "绩效指标": measures
            case "交易记录": trades
            case "每日持仓": positions
            case "均线比较": comparisons
            default: plot
            }
        } else {
            ContentUnavailableView(run.active ? "等待新的收盘行情" : "已归档",systemImage:"clock",
                description:Text("最早信号日 \(config.start)（交易所当地日期）\n首次信号只做记录，下一交易日才可能成交。\n历史价格仅用于均线预热。"))
        }
        HStack {
            Text(config.code == "CSI300" ? "AKShare · 新浪" : "Yahoo Finance")
            Spacer()
            Text("\(rows.count) 个交易日 · 不含分红、利息、税费与汇率变动")
        }.font(.caption).foregroundStyle(.secondary)
    }

    private var comparisons: some View {
        VStack(alignment:.leading, spacing:13) {
            HStack {
                Text("策略").frame(width:74,alignment:.leading)
                ForEach(["累计收益","年化收益","最大回撤","夏普比率","成交笔数"],id:\.self) {
                    Text($0).frame(maxWidth:.infinity,alignment:.trailing)
                }
            }.foregroundStyle(.secondary)
            ForEach(report.alternatives,id:\.period) { option in
                Divider()
                let stats = option.stats
                HStack {
                    Text(option.period == 0 ? "买入持有" : "MA\(option.period)")
                        .fontWeight(.semibold).frame(width:74,alignment:.leading)
                    ForEach(["total","annual","worst"],id:\.self) { key in
                        Text(stats[key].map(Ink.pct) ?? "—").frame(maxWidth:.infinity,alignment:.trailing)
                    }
                    Text(stats["sharpe"].map(Ink.price) ?? "—").frame(maxWidth:.infinity,alignment:.trailing)
                    Text(String(Int(stats["trades"] ?? 0))).frame(maxWidth:.infinity,alignment:.trailing)
                }.monospacedDigit()
            }
            Text("使用本次回测的行情、日期、本金与成本。预热数据不足的周期自动略过。")
                .foregroundStyle(.secondary).font(.caption)
        }.frame(maxHeight:.infinity)
    }

    private func pct(_ key: String) -> String { stats[key].map(Ink.pct) ?? "—" }
    private func num(_ key: String) -> String { stats[key].map(Ink.price) ?? "—" }
    private func integer(_ key: String) -> String { String(Int(stats[key] ?? 0)) }
    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Text(title).font(.callout).foregroundStyle(.secondary)
            Text(value).font(.system(size:19,weight:.semibold,design:.rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.65)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }

    @ViewBuilder private var plot: some View {
        if rows.count < 2 {
            ContentUnavailableView("等待第二个交易日",systemImage:"chart.xyaxis.line")
        } else {
            let risk = tab == "回撤曲线"
            let index = min(cursor ?? (rows.count-1),rows.count-1)
            let strategy = PlotLine(color:risk ? .orange : Ink.accent,
                                    points:rows.map { risk ? $0.drawdown : $0.equity/config.capital-1 })
            let base = PlotLine(color:.secondary,points:baseline(drawdown:risk))
            HStack {
                Text(rows[index].day)
                Text((risk ? "回撤 " : "策略 ") + Ink.pct(strategy.points[index])).foregroundStyle(strategy.color)
                Text("买入持有 " + Ink.pct(base.points[index])).foregroundStyle(.secondary)
                Spacer()
                Text("权益 " + Ink.price(rows[index].equity))
            }.monospacedDigit().font(.callout)
            MarketPlot(days:rows.map(\.day),lines:[strategy,base],cursor:$cursor)
            if risk {
                Text("最大回撤   策略 " + pct("worst") + "   ·   买入持有 " + Ink.pct(base.points.min() ?? 0))
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private func baseline(drawdown: Bool) -> [Double] {
        var peak = config.capital
        return rows.map { row in
            if drawdown { peak = max(peak,row.benchmark) }
            return row.benchmark/peak-1
        }
    }

    private var measures: some View {
        VStack(spacing:12) {
            HStack {
                metric("年化收益",pct("annual"))
                metric("年化波动",pct("volatility"))
                metric("收益差（百分点）",stats["excess"].map { String(format:"%+.2f",$0*100) } ?? "—")
            }
            HStack {
                metric("夏普比率",num("sharpe"))
                metric("索提诺比率",num("sortino"))
                metric("卡玛比率",num("calmar"))
            }
            HStack {
                metric("平仓胜率",pct("win"))
                metric("盈亏比",num("payoff"))
                metric("最长水下交易日",integer("underwater"))
            }
            HStack {
                metric("成交笔数",integer("trades"))
                metric("已平仓笔数",integer("closed"))
                metric("手续费与滑点",num("costs"))
            }
            Text("年化波动按 252 个交易日计算，无风险收益率为 0。未满一年不展示年化收益和卡玛比率。")
                .foregroundStyle(.secondary).font(.caption)
        }.frame(maxHeight:.infinity)
    }

    @ViewBuilder private var trades: some View {
        let fills = rows.reversed().filter { $0.quantity != nil }
        if fills.isEmpty {
            ContentUnavailableView("暂无模拟成交",systemImage:"list.bullet.rectangle")
        } else {
            Table(fills) {
                TableColumn("成交日",value:\.day).width(86)
                TableColumn("方向",value:\.action).width(40)
                TableColumn("成交价") { r in Text(r.price.map(Ink.price) ?? "—") }
                TableColumn("单位数") { r in Text(String(format:"%.4f",r.quantity ?? 0)) }
                TableColumn("总成本") { r in Text(r.cost.map(Ink.price) ?? "—") }
                TableColumn("平仓盈亏") { r in Text(r.pnl.map(Ink.price) ?? "—") }
                TableColumn("收盘权益") { r in Text(Ink.price(r.equity)) }
            }.font(.callout).monospacedDigit()
        }
    }

    private var positions: some View {
        Table(Array(rows.reversed())) {
            TableColumn("日期",value:\.day).width(84)
            TableColumn("收盘") { r in Text(Ink.price(r.close)) }
            TableColumn("仓位") { r in Text(String(format:"%.0f%%",r.units*r.close/r.equity*100)) }.width(42)
            TableColumn("现金") { r in Text(Ink.price(r.cash)) }
            TableColumn("权益") { r in Text(Ink.price(r.equity)) }
            TableColumn("回撤") { r in Text(Ink.pct(r.drawdown)) }.width(64)
            TableColumn("收盘信号",value:\.signal).width(100)
        }.font(.callout).monospacedDigit()
    }
}
