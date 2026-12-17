import SwiftUI

struct StudyView: View {
    let market: Market
    let selected: [Market]
    let study: Study
    @Binding var range: WindowRange

    var body: some View {
        let compare = study == .compare
        let series = compare ? selected : [market]
        let latest = series.map { $0.latest.day }.min() ?? market.latest.day
        let earliest = series.map { $0.bars[0].day }.max() ?? market.bars[0].day
        let dates = (range.horizon == .custom ? range.start :
                     range.horizon.months.map { TradingDate.offset(latest,by: -$0) } ?? earliest,
                     range.horizon == .custom ? range.end : latest)
        HStack {
            Text(compare ? "指数对比" : market.name).font(.system(size:23,weight:.bold))
            if !compare { Text(market.id).font(.system(.body,design:.monospaced)).foregroundStyle(.secondary) }
            Spacer()
            RangeControl(range:$range, dates:dates)
        }
        if compare {
            if let data = Comparison(selected,range:range) {
                ComparisonPanel(data:data)
            } else { unavailable }
        } else if let subset = range.select([market]).first, let p = Performance(subset) {
            HStack(spacing:20) {
                Metric(title:"期末收盘",value:Ink.price(p.bars.last!.close))
                Metric(title:"区间收益率",value:Ink.pct(p.total),color:Ink.sign(p.total))
                Metric(title:"最大回撤",value:Ink.pct(p.worst),color:Ink.sign(p.worst))
                Spacer()
                VStack(alignment:.trailing,spacing:6) {
                    Text("\(p.first) — \(p.last)").monospacedDigit()
                    Text("\(p.bars.count) 个交易日 · \(market.source == "yahoo" ? "Yahoo Finance" : "AKShare 新浪")")
                        .foregroundStyle(.secondary)
                }.font(.callout)
            }
            SinglePanel(study:study, data:p)
                .id("\(market.id)-\(study.rawValue)-\(p.first)-\(p.last)")
            if study == .returns { CalendarGrid(bars:market.bars).id(market.id) }
        } else { unavailable }
    }

    private var unavailable: some View {
        ContentUnavailableView("区间内没有足够的交易日",systemImage:"calendar.badge.exclamationmark",
                               description:Text("请选择更长区间。指数对比至少需要两个共同交易日。"))
    }
}

private struct Metric: View {
    let title, value: String
    var color: Color = .primary
    var body: some View {
        VStack(alignment:.leading,spacing:5) {
            Text(title).foregroundStyle(.secondary).font(.callout)
            Text(value).font(.system(size:23,weight:.semibold,design:.rounded)).monospacedDigit().foregroundStyle(color)
        }.frame(minWidth:110,alignment:.leading)
    }
}

private struct SinglePanel: View {
    let study: Study
    let data: Performance
    @State private var cursor: Int?
    @State private var unit = CandleUnit.auto

    var body: some View {
        if study == .candle {
            let best = CandleUnit.best(data.bars.count)
            let effective = unit == .auto ? best : unit
            let candles = effective.group(data.bars)
            let i = min(cursor ?? (candles.count-1),candles.count-1)
            let b = candles[i]
            HStack(spacing:13) {
                Text(b.day).fontWeight(.medium)
                Text("开 \(Ink.price(b.open))")
                Text("高 \(Ink.price(b.high))")
                Text("低 \(Ink.price(b.low))")
                Text("收 \(Ink.price(b.close))").foregroundStyle(Ink.sign(b.close-b.open))
                Spacer(minLength:2)
                Picker("周期",selection:$unit) {
                    ForEach(CandleUnit.allCases,id: \.self) { c in
                        Text(c == .auto ? "自动 · \(best.rawValue)" : c.rawValue).tag(c)
                            .disabled(tooDense(c))
                    }
                }.labelsHidden().frame(width:110).onChange(of:unit) { cursor = nil }
            }.font(.callout).monospacedDigit().lineLimit(1).minimumScaleFactor(0.86)
            MarketPlot(days:candles.map(\.day),candles:candles,cursor:$cursor)
            HStack(spacing:16) {
                Label("上涨",systemImage:"square.fill").foregroundStyle(Ink.up)
                Label("下跌",systemImage:"square.fill").foregroundStyle(Ink.down)
                Text("成交量  " + (b.volume.map { $0.formatted(.number.precision(.fractionLength(0))) } ?? "—"))
                Spacer()
                Text(effective == .day ? "移动鼠标查看每日行情" : "按区间内交易日合并 · 标注周期最后交易日")
            }.font(.callout).foregroundStyle(.secondary)
        } else {
            let risk = study == .drawdown
            let line = PlotLine(color:risk ? .orange : Ink.accent,points:risk ? data.drawdowns : data.returns)
            let i = min(cursor ?? (risk ? data.bottom : data.bars.count-1),data.bars.count-1)
            HStack(spacing:16) {
                Text(data.bars[i].day)
                Text("收盘  \(Ink.price(data.bars[i].close))")
                Text((risk ? "当日回撤  " : "累计收益  ") + Ink.pct(line.points[i])).foregroundStyle(line.color)
                Spacer()
                Text(risk ? "按区间内收盘高点计算" : "起点收盘为基准 · 不含分红")
                    .foregroundStyle(.secondary)
            }.monospacedDigit().font(.callout)
            MarketPlot(days:data.bars.map(\.day),lines:[line],highlight:risk ? data.bottom : nil,cursor:$cursor)
            if risk {
                Divider()
                if data.worst < 0 {
                    HStack {
                        point("前期高点",data.peak)
                        Image(systemName:"arrow.right").foregroundStyle(.secondary)
                        point("回撤低点",data.bottom)
                        Image(systemName:"arrow.right").foregroundStyle(.secondary)
                        point("重回前高",data.recovery)
                    }
                } else { Text("这段时间的每日收盘价没有出现回撤。") }
            }
        }
    }

    private func tooDense(_ c: CandleUnit) -> Bool {
        switch c {
        case .day: data.bars.count > 270
        case .week: data.bars.count > 1260
        case .month: data.bars.count > 5100
        case .quarter: data.bars.count > 15500
        default: false
        }
    }

    private func point(_ label: String, _ index: Int?) -> some View {
        VStack(alignment:.leading,spacing:5) {
            Text(label).foregroundStyle(.secondary).font(.caption)
            if let index {
                Text(data.bars[index].day + "   " + Ink.price(data.bars[index].close)).monospacedDigit()
            } else { Text("区间内尚未恢复") }
        }.frame(maxWidth:.infinity,alignment:.center)
    }
}

private struct CalendarGrid: View {
    let bars: [Bar]
    var body: some View {
        let rows = ReturnYear.calendar(bars)
        VStack(alignment:.leading,spacing:6) {
            HStack {
                Text("历年收益率 (%)").fontWeight(.semibold)
                Spacer()
                Text("全部年份 · 月末对上月末 · 末月、末年截至最新收盘").font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing:3) {
                Text("年度").frame(width:39)
                ForEach(1...12,id:\.self) { m in Text("\(m)月").frame(maxWidth:.infinity) }
                Text("全年").frame(width:54)
            }.font(.caption).foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(spacing:3) {
                    ForEach(rows) { r in
                        HStack(spacing:3) {
                            Text(r.id).frame(width:39)
                            ForEach(0..<12,id:\.self) { cell(r.months[$0]) }
                            cell(r.annual).frame(width:54).fontWeight(.semibold)
                        }.font(.system(size:11)).monospacedDigit()
                    }
                }
            }.frame(height:72)
        }
    }
    private func cell(_ v: Double?) -> some View {
        Text(v.map { String(format:"%.2f",$0*100) } ?? "—")
            .lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth:.infinity).frame(height:21)
            .background((v.map(Ink.sign) ?? .gray).opacity(v.map { min(0.42,0.07+abs($0)*2) } ?? 0.04),
                        in:RoundedRectangle(cornerRadius:3))
    }
}

private struct ComparisonPanel: View {
    let data: Comparison
    @State private var cursor: Int?

    var body: some View {
        let lines = data.markets.indices.map { PlotLine(color:Ink.line(data.markets[$0].id),points:data.values[$0]) }
        let index = min(cursor ?? data.days.count-1,data.days.count-1)
        HStack {
            Text("\(data.days[0]) — \(data.days.last!)").monospacedDigit()
            Spacer()
            Text("\(data.days.count) 个共同交易日 · 起点归零 · 本币价格收益").foregroundStyle(.secondary)
        }.font(.callout)
        MarketPlot(days:data.days,lines:lines,cursor:$cursor)
        HStack {
            Text("指数").frame(maxWidth:.infinity,alignment:.leading)
            Text(data.days[index]).frame(width:120,alignment:.trailing)
            Text("区间收益率").frame(width:120,alignment:.trailing)
            Text("最大回撤").frame(width:120,alignment:.trailing)
        }.foregroundStyle(.secondary).font(.callout)
        VStack(spacing:0) {
            ForEach(data.markets.indices,id:\.self) { i in
                Divider()
                HStack {
                    HStack {
                        Capsule().fill(lines[i].color).frame(width:20,height:4)
                        Text(data.markets[i].name).fontWeight(.medium)
                    }.frame(maxWidth:.infinity,alignment:.leading)
                    value(lines[i].points[index])
                    value(data.metrics[i].total)
                    value(data.metrics[i].worst)
                }.frame(height:26)
            }
        }
        Text("在左侧选择指数。折线按共同交易日对齐，回撤保留同一区间内各市场的所有交易日。")
            .foregroundStyle(.secondary).font(.caption)
    }
    private func value(_ v: Double) -> some View {
        Text(Ink.pct(v)).foregroundStyle(Ink.sign(v)).monospacedDigit().frame(width:120,alignment:.trailing)
    }
}
