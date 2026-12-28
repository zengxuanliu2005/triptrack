import SwiftUI
import TripCore

struct DesktopPreferences: View {
    @Binding var theme: String
    @ObservedObject var plan: Planner
    @Environment(\.dismiss) var dismiss
    @AppStorage("bill.currency") private var currency = "CNY"
    @AppStorage("bill.reuse") private var reuse = true
    @AppStorage("journal.offline") private var offline = false
    @AppStorage("journal.scope") private var scope = "day"
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("设置").font(.title2.bold())
                Spacer()
                Button("完成") { dismiss() }.buttonStyle(Primary()).keyboardShortcut(.defaultAction)
            }
            Form {
                Section("外观") {
                    Picker("主题", selection: $theme) {
                        Text("跟随系统").tag("system")
                        Text("浅色").tag("light")
                        Text("深色").tag("dark")
                    }.pickerStyle(.segmented).frame(width: 300)
                }
                Section("记录") {
                    Picker("默认币种", selection: $currency) {
                        ForEach(Money.supported, id: \.self) { Text($0) }
                    }
                    Toggle("沿用上次的付款人和分摊", isOn: $reuse)
                    Picker("新记录默认关联", selection: $scope) {
                        Text("当天").tag("day")
                        Text("整趟旅行").tag("trip")
                    }
                    Toggle("默认离线暂存照片", isOn: $offline)
                }
                Section("Agent") {
                    LabeledContent("规划技能", value: "triptrack-plan")
                    HStack {
                        Text("本机 MCP")
                        Spacer()
                        Button("复制启动命令") {
                            let embedded = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/triptrack")
                            let url =
                                FileManager.default.isExecutableFile(atPath: embedded.path)
                                ? embedded
                                : Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(
                                    "bin/triptrack")
                            guard FileManager.default.isExecutableFile(atPath: url.path) else {
                                plan.error = "当前版本没有安装命令行工具。"
                                return
                            }
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(
                                "'" + url.path.replacingOccurrences(of: "'", with: "'\\''") + "' mcp", forType: .string)
                            plan.toast("已复制 MCP 命令")
                            dismiss()
                        }
                    }
                }
            }.formStyle(.grouped).scrollContentBackground(.hidden)
        }.padding(22).frame(width: 490, height: 480)
    }
}
