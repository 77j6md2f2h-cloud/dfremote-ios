import SwiftUI
import Combine
import UIKit

struct ConnView: View {
    @ObservedObject var client: RemoteClient

    @State private var text = Store.shared.lastPayload
    @State private var remain = 0

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                connectCard
                SmsCard(client: client)
                wifiCard
                logCard
                Spacer(minLength: 20)
            }
            .padding(12)
        }
        .onChange(of: client.wifiRemain) { v in
            remain = v
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            if client.wifiHoldOn && remain > 0 {
                remain -= 1
            }
        }
    }

    // MARK: 连接

    private var connectCard: some View {
        CardView {
            SectionTitle(text: "网络连接（IPv6 · 不用同一个 Wi-Fi）")

            TextEditor(text: $text)
                .font(.system(size: 12, design: .monospaced))
                .frame(height: 78)
                .padding(4)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.bg))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.stroke, lineWidth: 1))

            HStack(spacing: 8) {
                Button("粘贴") { paste() }
                    .buttonStyle(SoftButtonStyle())
                Button(client.connected ? "重新连接" : "连接") { connect() }
                    .buttonStyle(GreenButtonStyle())
            }

            HStack(spacing: 8) {
                Text(client.connected ? "已连接：\(client.hostText)" : "未连接")
                    .font(.system(size: 12))
                    .foregroundColor(client.connected ? Theme.pillText : Theme.sub)
                Spacer()
                if client.connected {
                    Button("断开") { client.disconnect() }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.red)
                }
            }
        }
    }

    private func paste() {
        if let s = UIPasteboard.general.string, !s.isEmpty {
            text = s
            client.logLine("已粘贴连接串，点「连接」")
        } else {
            client.logLine("剪贴板里没有文字")
        }
    }

    private func connect() {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            client.logLine("先把被控端复制的连接串粘进来")
            return
        }
        Store.shared.lastPayload = raw
        let payload = Payload.parse(raw)
        if let e = payload.error {
            client.logLine(e)
            return
        }
        client.connect(payload: payload)
    }

    // MARK: Wi-Fi

    private var wifiCard: some View {
        CardView {
            SectionTitle(text: "限时关闭 Wi-Fi（被控端）")

            Text(client.wifiHoldOn
                 ? "已关闭，剩 \(clock(remain)) 后自动恢复"
                 : "当前没有在关闭")
                .font(.system(size: 13))
                .foregroundColor(client.wifiHoldOn ? Theme.pillText : Theme.sub)

            HStack(spacing: 8) {
                ChipView(title: "关 5 分钟") { client.wifiHold(5) }
                ChipView(title: "关 10 分钟") { client.wifiHold(10) }
                ChipView(title: "关 15 分钟") { client.wifiHold(15) }
            }

            Button("立即恢复 Wi-Fi") { client.wifiRestore() }
                .buttonStyle(SoftButtonStyle())
                .padding(.top, 2)

            Text("被控端会用 root 强制关 Wi-Fi，到点由开机守护恢复；这里只是下达和查看。")
                .font(.system(size: 11))
                .foregroundColor(Theme.sub)
        }
    }

    private func clock(_ s: Int) -> String {
        let v = max(s, 0)
        return String(format: "%d:%02d", v / 60, v % 60)
    }

    // MARK: 日志

    private var logCard: some View {
        CardView {
            HStack {
                SectionTitle(text: "日志")
                Spacer()
                Text("最近 \(client.logLines.count) 条")
                    .font(.system(size: 11))
                    .foregroundColor(Theme.sub)
            }
            ScrollView {
                Text(client.logLines.joined(separator: "\n"))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(Color(red: 0.24, green: 0.31, blue: 0.27))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(height: 210)
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.bg))
        }
    }
}
