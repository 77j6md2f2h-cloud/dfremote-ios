import SwiftUI

/// 微信指令配置：长口令 + 短口令 + 只认谁，一键下发到被控端。
/// 和安卓控制端「点位」页那一栏一一对应：边填边存本机，点「同步」才推给被控端；
/// 连上后读一次被控端现有的口令，本机没填过才回填，不覆盖你已经填好的。
struct WxCard: View {
    @ObservedObject var client: RemoteClient

    @State private var token: String = Store.shared.wxToken
    @State private var short: String = Store.shared.wxShort
    @State private var sender: String = Store.shared.wxSender
    @FocusState private var focus: Bool

    private var note: String {
        client.wxAckNote.isEmpty ? "改完点下面同步，被控端自动保存；被控端界面上看不到这些内容。" : client.wxAckNote
    }

    var body: some View {
        CardView {
            SectionTitle(text: "微信指令（下发到被控端）")

            Text("被控端读微信通知里的口令执行动作。改完点下面同步，被控端自动保存。")
                .font(.system(size: 11))
                .foregroundColor(Theme.sub)
                .fixedSize(horizontal: false, vertical: true)

            ExampleRow(code: "BTR 3912 A", note: "长口令写法：BTR + 空格 + 口令 + 空格 + 编号")
            ExampleRow(code: "391A", note: "短口令写法：3 位短口令 + 编号，加空格 391 A 也认")
            Text("编号：0 解锁 · 1 主屏 · 2 返回 · 3 最近 · 4 上滑 · 5 下滑 · 6 左滑 · 7 右滑 · 8/9/A~H 联动 · OFF 停用")
                .font(.system(size: 10.5))
                .foregroundColor(Theme.sub)
                .fixedSize(horizontal: false, vertical: true)

            row("长口令") {
                TextField("例 3912（3~8 位）", text: $token)
                    .font(.system(size: 15, design: .monospaced))
                    .focused($focus)
                    .onChange(of: token) { v in
                        let clean = String(v.prefix(8))
                        if clean != v { token = clean }
                        save()
                    }
            }

            HintLine(text: "长口令：发微信时写成 BTR 3912 A 这种")

            row("短口令") {
                TextField("例 391（3 位数字）", text: $short)
                    .font(.system(size: 15, design: .monospaced))
                    .keyboardType(.numberPad)
                    .focused($focus)
                    .onChange(of: short) { v in
                        let clean = String(v.filter { $0.isNumber }.prefix(3))
                        if clean != v { short = clean }
                        save()
                    }
            }

            HintLine(text: "短口令：微信里直接发 391A，不用带 BTR")

            row("只认谁") {
                TextField("微信昵称或群名，留空=任何人", text: $sender)
                    .font(.system(size: 15))
                    .focused($focus)
                    .onChange(of: sender) { v in
                        let clean = String(v.prefix(20))
                        if clean != v { sender = clean }
                        save()
                    }
            }

            HintLine(text: "只认谁：消息里必须出现这几个字，否则不认；留空则任何人发都认")

            Button {
                focus = false
                sync()
            } label: {
                Text("同步到被控端")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.green))
            }
            .buttonStyle(.plain)
            .padding(.top, 2)

            Text(note)
                .font(.system(size: 11))
                .foregroundColor(note.hasPrefix("✗") ? Theme.red : Theme.sub)
                .fixedSize(horizontal: false, vertical: true)

            if client.connected && !client.remoteWxAccess {
                Text("提示：被控端还没给「通知使用权」，去被控端点「本机授权」里的「微信通知」。")
                    .font(.system(size: 11))
                    .foregroundColor(Theme.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onChange(of: client.remoteWxToken) { _ in fillFromRemoteIfEmpty() }
        .onChange(of: client.remoteWxShort) { _ in fillFromRemoteIfEmpty() }
        .onChange(of: client.remoteWxSender) { _ in fillFromRemoteIfEmpty() }
        .onAppear { fillFromRemoteIfEmpty() }
    }

    private func row<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 13))
                .foregroundColor(Theme.sub)
                .frame(width: 44, alignment: .leading)
            content()
                .padding(.horizontal, 8)
                .frame(height: 38)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.bg))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.stroke, lineWidth: 1))
        }
    }

    private func save() {
        Store.shared.wxToken = token.trimmingCharacters(in: .whitespaces)
        Store.shared.wxShort = short.trimmingCharacters(in: .whitespaces)
        Store.shared.wxSender = sender.trimmingCharacters(in: .whitespaces)
    }

    /// 本机一个都没填过，才拿被控端的值回填
    private func fillFromRemoteIfEmpty() {
        let localEmpty = token.isEmpty && short.isEmpty && sender.isEmpty
        guard localEmpty else { return }
        if !client.remoteWxToken.isEmpty { token = client.remoteWxToken }
        if !client.remoteWxShort.isEmpty { short = client.remoteWxShort }
        if !client.remoteWxSender.isEmpty { sender = client.remoteWxSender }
        save()
    }

    private func sync() {
        let tk = token.trimmingCharacters(in: .whitespaces)
        let sc = short.trimmingCharacters(in: .whitespaces)
        let who = sender.trimmingCharacters(in: .whitespaces)
        guard tk.count >= 3 && tk.count <= 8 else {
            Store.shared.wxToken = tk
            client.logLine("微信长口令要 3~8 位")
            return
        }
        guard sc.count == 3 && sc.allSatisfy({ $0.isNumber }) else {
            Store.shared.wxToken = tk
            client.logLine("微信短口令要 3 位数字")
            return
        }
        guard tk != sc else {
            Store.shared.wxToken = tk
            client.logLine("微信长短口令不能一样")
            return
        }
        save()
        _ = client.wxSet(token: tk, short: sc, sender: who)
    }
}
