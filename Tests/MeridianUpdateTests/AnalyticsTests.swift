import XCTest
@testable import MeridianUpdate

final class AnalyticsTests: XCTestCase {
    func bars(_ values: [Double], _ dates: [String] = []) -> [Bar] {
        values.enumerated().map { i, x in
            Bar(day: dates.isEmpty ? "2025-04-0\(i+1)" : dates[i], open: x, high: x+1, low: x-1, close: x, volume: 5)
        }
    }

    func testDrawdown() {
        let p = Performance(bars([100,125,90,80,119,125,129]))!
        XCTAssertEqual(p.total, 0.29, accuracy: 1e-10)
        XCTAssertEqual(p.worst, -0.36, accuracy: 1e-10)
        XCTAssertEqual([p.peak,p.bottom,p.recovery!],[1,3,5])
        XCTAssertNil(Performance(bars([100,102,99]))?.recovery)
        XCTAssertNil(Performance(bars([100])))
        XCTAssertEqual(Performance(bars([10,11,12]))?.worst, 0)
    }

    func testCandles() {
        let source = bars([7,5,9,6],["2025-03-28","2025-03-31","2025-04-01","2025-04-02"])
        XCTAssertEqual(CandleUnit.week.group(source).last, Bar(day: "2025-04-02",open: 5,high: 10,low: 4,close: 6,volume: 15))
        XCTAssertEqual(CandleUnit.month.group(source).map(\.close),[5,6])
        XCTAssertEqual(CandleUnit.year.group(source).count,1)
    }

    func testCommonDatesAndLocalDrawdown() {
        let x = Market(id: "x", name: "", source: "", bars: bars([10,20,12,21,30]))
        let y = Market(id: "y", name: "", source: "", bars: bars([100,85],["2025-04-02","2025-04-04"]))
        let c = Comparison([x,y],range: WindowRange())!
        XCTAssertEqual(c.days, ["2025-04-02","2025-04-04"])
        XCTAssertEqual(c.values[0][1],0.05,accuracy: 1e-12)
        XCTAssertEqual(c.values[1][1],-0.15,accuracy: 1e-12)
        XCTAssertEqual(c.metrics[0].worst,-0.4,accuracy: 1e-12)
        XCTAssertNil(Comparison([x,y],range: .init(horizon:.custom,start:"2025-04-04",end:"2025-04-06")))
    }

    func testCalendar() {
        let years = ReturnYear.calendar(bars([100,90,110,99],["2024-12-30","2025-01-01","2025-01-31","2025-02-28"]))
        XCTAssertEqual(years[0].annual!,-0.01,accuracy: 1e-12)
        XCTAssertEqual(years[0].months[0]!,0.1,accuracy: 1e-12)
        XCTAssertEqual(years[0].months[1]!,-0.1,accuracy: 1e-12)
        XCTAssertNil(years[1].annual)
    }
}

extension AnalyticsTests {
    func testMonthEndAndCustomDates() {
        XCTAssertEqual(TradingDate.offset("2024-03-31",by:-1), "2024-02-29")
        let x = Market(id: "x", name: "", source: "", bars: bars([12,11,14,15,13]))
        let range = WindowRange(horizon:.custom,start:"2025-04-02",end:"2025-04-04")
        XCTAssertEqual(range.select([x])[0].map(\.close),[11,14,15])
        XCTAssertNil(Performance(WindowRange(horizon:.custom,start:"2024-01-01",end:"2024-02-01").select([x])[0]))
    }

    func testSQLiteDailyWhenAvailable() throws {
        let url = URL(fileURLWithPath:#filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("data/meridian.sqlite3")
        try XCTSkipUnless(FileManager.default.fileExists(atPath:url.path))
        let markets = try HistoryReader.markets(url)
        XCTAssertEqual(Set(markets.map(\.id)), Set(["NDX","CSI300","GSPC","DJI","HSI","N225"]))
        let ndx = try XCTUnwrap(markets.first { $0.id == "NDX" })
        let range = WindowRange(horizon:.custom,start:"2025-03-31",end:"2025-04-30")
        let p = try XCTUnwrap(Performance(range.select([ndx])[0]))
        XCTAssertEqual(p.total,0.015176,accuracy:0.00001)
        let sample = try XCTUnwrap(Comparison(markets,range:range))
        for i in sample.values.indices {
            XCTAssertEqual(sample.values[i].count,sample.days.count)
            XCTAssertEqual(sample.values[i][0],0)
            XCTAssertEqual(sample.values[i].last,sample.metrics[i].total)
        }
    }
}
