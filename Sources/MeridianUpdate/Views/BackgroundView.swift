import SwiftUI

struct BackgroundView: View {
    let service: BackgroundService

    var body: some View {
        VStack(alignment:.leading, spacing:13) {
            Label("后台与通知", systemImage:"bell").font(.title3.bold())
            LabeledContent("每日更新", value: !service.installed ? "未安装" :
                (service.paused ? "已暂停" : "08:30 和 17:30 · 北京时间"))
            LabeledContent("最近运行", value:service.lastRun)
            Text("登录 Mac 后可退出 Meridian。睡眠期间错过的行情会在唤醒后补算。")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Button(service.paused ? "恢复定时更新" : "暂停定时更新") { service.togglePause() }
                    .disabled(!service.installed)
                Button("查看日志", systemImage:"folder") { NSWorkspace.shared.open(service.home) }
            }
            Divider()
            LabeledContent("模拟交易通知", value:service.permission)
            Text(service.permission == "已允许" ?
                "运行中的模拟账户有买卖信号、首次定投信号或后续定投成交时提醒。不会下单。" :
                "请在「系统设置 → 通知 → Meridian 信号」中允许通知，并勾选通知中心。")
                .font(.callout).foregroundStyle(.secondary)
            Button("测试通知", systemImage:"bell.badge") { Task { await service.test() } }
                .disabled(!service.installed)
            if !service.error.isEmpty { Text(service.error).foregroundStyle(.red) }
        }
        .fixedSize(horizontal:false,vertical:true)
        .padding(20).frame(width:360)
        .onAppear { service.refresh() }
    }
}
