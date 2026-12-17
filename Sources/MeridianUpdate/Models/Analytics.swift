import Foundation

struct Bar: Equatable {
    let day: String
    let open, high, low, close: Double
    let volume: Double?
}

struct Market: Identifiable {
    let id, name, source: String
    let bars: [Bar]
    var latest: Bar { bars[bars.count - 1] }
    var change: Double? {
        guard bars.count >= 2 else { return nil }
        return latest.close / bars[bars.count - 2].close - 1
    }
}

enum TradingDate {
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        c.timeZone = TimeZone(secondsFromGMT: 0)!
        return c
    }()
    static func parse(_ day: String) -> Date {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        return calendar.date(from: .init(year: parts[0], month: parts[1], day: parts[2]))!
    }
    static func label(_ date: Date) -> String {
        let c = calendar.dateComponents([.year,.month,.day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    static func offset(_ day: String, by months: Int) -> String {
        label(calendar.date(byAdding: .month, value: months, to: parse(day))!)
    }
}

enum Horizon: String, CaseIterable {
    case month = "1个月", quarter = "3个月", half = "6个月", year = "1年", three = "3年", five = "5年", all = "全部", custom = "自选"
    var months: Int? {
        switch self {
        case .month: 1
        case .quarter: 3
        case .half: 6
        case .year: 12
        case .three: 36
        case .five: 60
        default: nil
        }
    }
}

struct WindowRange: Equatable {
    var horizon = Horizon.quarter
    var start = "2025-01-01"
    var end = "2025-12-31"

    func select(_ markets: [Market]) -> [[Bar]] {
        guard !markets.isEmpty, markets.allSatisfy({ !$0.bars.isEmpty }) else { return [] }
        let last = markets.map { $0.latest.day }.min()!
        let until = horizon == .custom ? min(last, end) : last
        let from = horizon.months.map { TradingDate.offset(until, by: -$0) }
            ?? (horizon == .custom ? start : "")
        return markets.map { market in
            market.bars.filter { $0.day >= from && $0.day <= until }
        }
    }
}

enum CandleUnit: String, CaseIterable {
    case auto = "自动", day = "日K", week = "周K", month = "月K", quarter = "季K", year = "年K"
    func key(_ bar: Bar) -> String {
        switch self {
        case .auto, .day: return bar.day
        case .week:
            let monday = TradingDate.calendar.dateInterval(of: .weekOfYear, for: TradingDate.parse(bar.day))!.start
            return TradingDate.label(monday)
        case .month: return String(bar.day.prefix(7))
        case .quarter:
            let m = Int(bar.day.dropFirst(5).prefix(2))!
            return String(bar.day.prefix(4)) + "-Q" + String((m-1)/3+1)
        case .year: return String(bar.day.prefix(4))
        }
    }
    static func best(_ n: Int) -> CandleUnit {
        switch n {
        case ...145: .day
        case ...640: .week
        case ...2800: .month
        case ...8200: .quarter
        default: .year
        }
    }
    func group(_ bars: [Bar]) -> [Bar] {
        if self == .auto { return Self.best(bars.count).group(bars) }
        if self == .day { return bars }
        var last = ""
        var result: [Bar] = []
        for b in bars {
            let period = key(b)
            if period == last, let first = result.popLast() {
                let volume = first.volume.flatMap { v in b.volume.map { $0 + v } }
                result.append(Bar(day: b.day, open: first.open, high: max(first.high,b.high),
                                  low: min(first.low,b.low), close: b.close, volume: volume))
            } else { result.append(b) }
            last = period
        }
        return result
    }
}

struct Performance {
    let bars: [Bar]
    let returns, drawdowns: [Double]
    let peak, bottom: Int
    let recovery: Int?
    var total: Double { returns.last! }
    var worst: Double { drawdowns[bottom] }
    var first: String { bars[0].day }
    var last: String { bars.last!.day }

    // Input is transactionally read from daily, in ascending local date order.
    init?(_ bars: [Bar]) {
        guard bars.count >= 2 else { return nil }
        self.bars = bars
        var top = 0, high = 0, low = 0
        var dd: [Double] = []
        for (i, bar) in bars.enumerated() {
            if bar.close >= bars[top].close { top = i }
            dd.append(bar.close / bars[top].close - 1)
            if dd[i] < dd[low] { high = top; low = i }
        }
        peak = high
        bottom = low
        recovery = low == high ? nil : bars.indices.dropFirst(low+1).first { bars[$0].close >= bars[high].close }
        drawdowns = dd
        returns = bars.map { $0.close / bars[0].close - 1 }
    }
}

struct Comparison {
    let markets: [Market]
    let days: [String]
    let values: [[Double]]
    let metrics: [Performance]

    init?(_ markets: [Market], range: WindowRange) {
        let lists = range.select(markets)
        guard markets.count >= 2, let first = lists.first else { return nil }
        var common = Set(first.map(\.day))
        for list in lists.dropFirst() { common.formIntersection(list.map(\.day)) }
        guard common.count >= 2 else { return nil }
        let days = common.sorted()
        self.markets = markets
        self.days = days
        // Plot common dates. Include every local trading day between those endpoints for risk.
        self.metrics = lists.map { list in
            Performance(list.filter { $0.day >= days[0] && $0.day <= days.last! })!
        }
        self.values = metrics.map { p in
            zip(p.bars, p.returns).compactMap { common.contains($0.0.day) ? $0.1 : nil }
        }
    }
}

struct ReturnYear: Identifiable {
    let id: String
    var months = [Double?](repeating: nil, count: 12)
    var annual: Double?

    static func calendar(_ bars: [Bar]) -> [ReturnYear] {
        var ends: [Bar] = []
        for bar in bars {
            if ends.last?.day.prefix(7) == bar.day.prefix(7) { ends.removeLast() }
            ends.append(bar)
        }
        var rows: [ReturnYear] = []
        var previous: Bar?, priorDecember: Bar?
        for bar in ends {
            let year = String(bar.day.prefix(4))
            let month = Int(bar.day.dropFirst(5).prefix(2))!
            if rows.last?.id != year {
                rows.append(ReturnYear(id: year))
                priorDecember = previous
            }
            let i = rows.count - 1
            if let prev = previous, TradingDate.offset(bar.day, by: -1).prefix(7) == prev.day.prefix(7) {
                rows[i].months[month-1] = bar.close / prev.close - 1
            }
            if let base = priorDecember, base.day.prefix(7) == "\(Int(year)! - 1)-12" {
                rows[i].annual = bar.close / base.close - 1
            }
            previous = bar
        }
        return rows.reversed()
    }
}
