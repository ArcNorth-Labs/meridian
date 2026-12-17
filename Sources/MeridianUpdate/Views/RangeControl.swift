import SwiftUI

struct RangeControl: View {
    @Binding var range: WindowRange
    let dates: (String,String)
    @State private var editing = false

    var body: some View {
        HStack(spacing:3) {
            ForEach(Horizon.allCases,id: \.self) { horizon in
                let selected = range.horizon == horizon
                Button {
                    if horizon == .custom { editing = true }
                    else { range.horizon = horizon }
                } label: {
                    Text(horizon.rawValue).font(.system(size:12,weight:.medium)).padding(.horizontal,8).padding(.vertical,5)
                        .foregroundStyle(selected ? Ink.accent : Color.secondary)
                        .background(RoundedRectangle(cornerRadius:6).fill(selected ? Ink.accent.opacity(0.12) : Color.clear))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }.fixedSize().popover(isPresented:$editing) {
            DateEditor(range:$range, start:TradingDate.parse(dates.0), end:TradingDate.parse(dates.1))
        }
    }
}

private struct DateEditor: View {
    @Binding var range: WindowRange
    @State var start: Date
    @State var end: Date
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Text("自选日期").font(.headline)
            DatePicker("起始日期",selection:$start,displayedComponents:.date)
            DatePicker("结束日期",selection:$end,displayedComponents:.date)
            if start >= end { Text("结束日期须晚于起始日期").font(.caption).foregroundStyle(.orange) }
            HStack {
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("应用") {
                    range = .init(horizon:.custom,start:TradingDate.label(start),end:TradingDate.label(end))
                    dismiss()
                }.disabled(start >= end).keyboardShortcut(.defaultAction)
            }
        }.environment(\.timeZone,TradingDate.calendar.timeZone)
         .environment(\.calendar,TradingDate.calendar)
         .padding(18).frame(width:276)
    }
}
