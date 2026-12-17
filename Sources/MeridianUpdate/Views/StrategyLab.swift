import SwiftUI

struct StrategyLab: View {
    let service: UpdateService
    let markets: [Market]
    let initial: String
    @Environment(\.dismiss) private var dismiss
    @State private var lab = StrategyService()
    @State private var config = StrategyConfig()
    @State private var from = Date()
    @State private var to = Date()
    @State private var paper = false
    @State private var archiving = false

    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:12) {
                Image(systemName:"chart.line.uptrend.xyaxis").foregroundStyle(Ink.accent)
                Text("策略实验室").font(.title2.bold())
                if lab.busy { ProgressView().controlSize(.small) }
                Spacer()
                if let report = lab.report, !report.runs.isEmpty {
                    Menu("已保存 · \(report.runs.count)") {
                        ForEach(report.runs) { run in
                            Button("\(run.title)  ·  \(run.status)  ·  \(run.created.prefix(10))") {
                                Task {
                                    await lab.send("load",root:service.root,id:run.id)
                                    if lab.error.isEmpty { configure(run) }
                                }
                            }
                        }
                    }.fixedSize().disabled(lab.busy)
                }
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(.horizontal,20).frame(height:53)
            Divider()
            HStack(spacing:0) {
                inputs.frame(width:249).background(.regularMaterial)
                Divider()
                VStack(alignment:.leading,spacing:11) {
                    if !lab.error.isEmpty { Text(lab.error).foregroundStyle(.red).textSelection(.enabled) }
                    if let report = lab.report, let run = report.selected {
                        HStack {
                            Text(run.title).font(.title3.bold())
                            Text(run.status).font(.callout).foregroundStyle(run.active ? Ink.down : .secondary)
                            Spacer()
                            Button("载入参数") { configure(run) }.disabled(lab.busy)
                            if run.active { Button("停止跟踪") { archiving = true }.disabled(lab.busy) }
                        }
                        RunDetails(report:report,run:run).id(run.id)
                    } else if !lab.busy {
                        ContentUnavailableView("选择策略并运行",systemImage:"chart.xyaxis.line",
                            description:Text("历史回测使用本地日线。前向模拟从新收盘数据开始记账。\n每次实验独立保存，不会发出真实订单。"))
                    }
                }
                .padding(18).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            }
        }
        .frame(width:952,height:608)
        .task {
            config.code = initial
            resetDates()
            await lab.send("load",root:service.root)
            if let run = lab.report?.selected, run.config.code == initial { configure(run) }
        }
        .onChange(of:service.revision) {
            if !service.running { Task { await lab.send("load",root:service.root,id:lab.report?.selected?.id) } }
        }
        .alert("停止跟踪这个模拟账户？",isPresented:$archiving) {
            Button("保留运行",role:.cancel) {}
            Button("停止并归档") {
                Task { await lab.send("archive",root:service.root,id:lab.report?.selected?.id) }
            }
        } message: { Text("保留全部记录，归档后这个账户将不再追加交易。") }
    }

    private func resetDates() {
        guard let last = markets.first(where: { $0.id == config.code })?.latest.day else { return }
        to = TradingDate.parse(last)
        from = TradingDate.parse(TradingDate.offset(last,by:-240))
    }

    private func configure(_ run: StrategyRun) {
        config = run.config
        paper = run.paper
        if !paper {
            from = TradingDate.parse(config.start)
            to = TradingDate.parse(config.end)
        } else { resetDates() }
    }

    private var inputs: some View {
        VStack(alignment:.leading,spacing:13) {
            Picker("运行方式",selection:$paper) {
                Text("历史回测").tag(false)
                Text("前向模拟").tag(true)
            }.labelsHidden().pickerStyle(.segmented)
            Picker("标的",selection:$config.code) {
                ForEach(markets) { Text($0.name).tag($0.id) }
            }
            Picker("策略",selection:$config.strategy) {
                Text("买入持有").tag("hold")
                Text("按月定投").tag("monthly")
                Text("单均线").tag("ma")
                Text("双均线").tag("cross")
            }
            if config.strategy == "cross" { number("短均线（天）",$config.fast) }
            if ["ma","cross"].contains(config.strategy) { number(config.strategy == "cross" ? "长均线（天）" : "均线（天）",$config.slow) }
            if config.strategy == "monthly" { amount("每月投入本金 %",$config.monthly) }
            Divider()
            amount("初始资金", $config.capital)
            amount("单边费率 %", $config.fee)
            amount("单边滑点 %", $config.slip)
            Divider()
            if paper {
                Text("创建后等待新收盘行情。定时同步和信号提醒可在主窗口左下角「后台与通知」查看。")
                    .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal:false,vertical:true)
                Button(service.running ? "正在更新行情…" : "立即同步全部账户") { service.start() }
                    .disabled(service.running)
                if !service.failure.isEmpty {
                    Text("更新未全部成功，请在主窗口左下角查看详情。").font(.caption).foregroundStyle(.orange)
                }
            } else {
                Group {
                    DatePicker("开始",selection:$from,displayedComponents:.date)
                    DatePicker("结束",selection:$to,displayedComponents:.date)
                }.environment(\.timeZone,TradingDate.calendar.timeZone).environment(\.calendar,TradingDate.calendar)
                Button("最近 20 年") { resetDates() }.buttonStyle(.link)
            }
            Spacer(minLength:0)
            Text("指数点位模拟 · 无杠杆\n收盘判断，下一交易日开盘模拟成交。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            Button {
                var request = config
                request.start = TradingDate.label(from)
                request.end = TradingDate.label(to)
                let action = paper ? "paper" : "backtest"
                Task { await lab.send(action,root:service.root,config:request) }
            } label: {
                Label(paper ? "创建模拟账户" : "开始回测",systemImage:paper ? "plus.circle" : "play.fill")
                    .frame(maxWidth:.infinity)
            }.buttonStyle(.borderedProminent).controlSize(.large).disabled(lab.busy)
        }.padding(16)
    }

    private func amount(_ title: String,_ binding: Binding<Double>) -> some View {
        LabeledContent(title) {
            TextField(title,value:binding,format:.number.grouping(.never).precision(.fractionLength(0...5)))
                .labelsHidden().multilineTextAlignment(.trailing).frame(width:96)
        }
    }
    private func number(_ title: String,_ binding: Binding<Int>) -> some View {
        LabeledContent(title) {
            TextField(title,value:binding,format:.number.grouping(.never))
                .labelsHidden().multilineTextAlignment(.trailing).frame(width:96)
        }
    }
}
