import SwiftUI
import Combine
import UIKit

/// 设置页：原来「连接」「点位」两页合并到这里，全部做成可折叠分区。
/// 一次只展开一块，收起时右侧显示一行摘要。
struct SettingsView: View {
    @ObservedObject var client: RemoteClient

    @State private var open: String? = nil

    @State private var text = Store.shared.lastPayload
    @State private var points: [Point] = Store.shared.points
    @State private var macros: [Macro] = Store.shared.macros
    @State private var editing: Point? = nil
    @State private var isNewPoint = false
    @State private var editingMacro: Macro? = nil

    /// 当前生效的重计档位（15 / 60 / 180），nil 表示没在重计
    @State private var wifiActive: Int? = nil
    /// 第一次重计前，被控端原本还剩多少秒（撤销时要退回到这个点）
    @State private var wifiBaseRemain = 0
    @State private var remain = 0

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                card("conn", "连接", connSummary) { connBody }
                card("sms", "短信", smsSummary) { SmsCard(client: client) }
                card("macro", "联动 · 微信指令", macroSummary) { macroAndWxBody }
                card("wifi", "被控端 Wi-Fi", wifiSummary) { wifiBody }
                card("points", "我的点位", "\(points.count) 个") { pointsBody }
                card("actions", "系统动作", nil) { actionsBody }
                card("log", "日志", "最近 \(client.logLines.count) 条") { logBody }
                Spacer(minLength: 24)
            }
            .padding(12)
        }
        .onAppear {
            points = Store.shared.points
            macros = Store.shared.macros
            remain = client.wifiRemain
        }
        .onChange(of: client.wifiRemain) { v in
            remain = v
        }
        .onChange(of: client.connected) { c in
            if !c { wifiActive = nil }
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            if client.wifiHoldOn && remain > 0 { remain -= 1 }
        }
        .sheet(item: $editing) { p in
            let asNew = isNewPoint
            PointEditor(original: p, isNew: asNew) { saved in
                apply(saved, asNew: asNew)
            }
        }
        .sheet(item: $editingMacro) { m in
            MacroEditor(original: m, points: points) { saved in
                var list = macros
                if let i = list.firstIndex(where: { $0.id == saved.id }) {
                    list[i] = saved
                } else {
                    list.append(saved)
                }
                macros = list
                Store.shared.macros = list
                editingMacro = nil
            }
        }
    }

    // MARK: 折叠分区

    @ViewBuilder
    private func card<C: View>(_ id: String, _ title: String, _ summary: String?,
                               @ViewBuilder body: () -> C) -> some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    open = (open == id) ? nil : id
                }
            } label: {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(Theme.green)
                    Spacer(minLength: 6)
                    if let s = summary, open != id, !s.isEmpty {
                        Text(s)
                            .font(.system(size: 11))
                            .foregroundColor(Theme.sub)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    Image(systemName: open == id ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(Theme.sub)
                        .frame(width: 14)
                }
                .padding(.horizontal, 12)
                .frame(height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if open == id {
                VStack(alignment: .leading, spacing: 8) {
                    body()
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
        }
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.stroke, lineWidth: 1))
    }

    // MARK: 连接

    private var connSummary: String {
        client.connected ? "已连接" : "未连接"
    }

    private var connBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("网络连接（IPv6 · 不用同一个 Wi-Fi）")
                .font(.system(size: 11.5))
                .foregroundColor(Theme.sub)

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

    // MARK: 短信

    private var macroSummary: String {
        let wx = Store.shared.wxToken.isEmpty ? "微信未设" : "微信已设"
        return "\(macros.count) 个联动 · \(wx)"
    }

    private var takenSlots: [String] {
        macros.compactMap { $0.slotUp.isEmpty ? nil : $0.slotUp }
    }

    private var wxSummary: String {
        let tk = Store.shared.wxToken
        let who = Store.shared.wxSender
        if tk.isEmpty { return "未设置" }
        return "长口令 " + String(repeating: "•", count: max(3, tk.count))
            + "、只认 " + (who.isEmpty ? "任何人" : who)
    }

    private var smsSummary: String {
        let tk = client.remoteSmsToken ?? ""
        let nums = client.remoteSmsNumbers ?? []
        let n = nums.filter { !$0.isEmpty }.count
        if tk.isEmpty && n == 0 { return "未同步" }
        return tk.isEmpty ? "号码 \(n) 个" : "口令 \(tk) · \(n) 个号码"
    }

    // MARK: 被控端 Wi-Fi

    private var wifiSummary: String {
        if client.wifiHoldOn {
            return "关闭中 · 剩 \(clock(remain))"
        }
        return "没在关闭"
    }

    private var wifiBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(client.wifiHoldOn
                 ? "被控端 Wi-Fi 已关闭，剩 \(clock(remain)) 后自动恢复"
                 : "被控端 Wi-Fi 现在开着")
                .font(.system(size: 12.5))
                .foregroundColor(client.wifiHoldOn ? Theme.pillText : Theme.sub)

            HStack(spacing: 8) {
                wifiChip(15, "重计 15 分钟")
                wifiChip(60, "重计 1 小时")
                wifiChip(180, "重计 3 小时")
            }

            Text("点一下＝从现在重新计时（不累加）；再点同一颗＝撤销这次重计，Wi-Fi 保持关闭，按被控端自己的档位到点恢复。被控端的 5 / 10 / 15 分钟档位不会被改动。")
                .font(.system(size: 11))
                .foregroundColor(Theme.sub)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func wifiChip(_ minutes: Int, _ label: String) -> some View {
        ChipView(title: label, highlight: wifiActive == minutes) {
            tapWifi(minutes)
        }
    }

    private func tapWifi(_ minutes: Int) {
        guard client.connected else {
            client.logLine("还没连上，发不出去")
            return
        }
        if wifiActive == minutes {
            // 撤销：退回到重计之前那个时间点；本来没在关就按 15 分钟兜底
            let back = wifiBaseRemain > 0 ? max(1, (wifiBaseRemain + 59) / 60) : 15
            client.wifiHold(back)
            client.logLine("已撤销重计，Wi-Fi 保持关闭，按被控端档位约 \(back) 分钟后恢复")
            wifiActive = nil
        } else {
            if wifiActive == nil { wifiBaseRemain = client.wifiRemain }
            client.wifiHold(minutes)
            wifiActive = minutes
        }
    }

    private func clock(_ s: Int) -> String {
        let v = max(s, 0)
        if v >= 3600 {
            return String(format: "%d:%02d:%02d", v / 3600, (v % 3600) / 60, v % 60)
        }
        return String(format: "%d:%02d", v / 60, v % 60)
    }

    // MARK: 我的点位

    private var pointsBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                isNewPoint = true
                editing = Point()
            } label: {
                Text("＋ 添加点位")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Theme.pillText)
            }

            if points.isEmpty {
                Text("还没有点位。可以点上面「＋ 添加点位」手填 0~1 坐标，也可以回「开始」页开「取点」，直接在画面上点或拖一下就存一个。")
                    .font(.system(size: 11.5))
                    .foregroundColor(Theme.sub)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(points) { point in
                        ChipView(title: point.name) {
                            send(point)
                        }
                        .contextMenu {
                            Button("发送一次") { send(point) }
                            Button("编辑") {
                                isNewPoint = false
                                editing = point
                            }
                            Button("删除", role: .destructive) {
                                remove(point)
                            }
                        }
                    }
                }
            }
        }
    }

    private func send(_ p: Point) {
        switch p.type {
        case "swipe":
            client.swipe(p.x, p.y, p.x2, p.y2, dur: p.dur)
        case "longpress":
            client.tap(x: p.x, y: p.y, dur: max(p.dur, 800), long: true)
        default:
            client.tap(x: p.x, y: p.y, dur: p.dur)
        }
    }

    private func apply(_ p: Point, asNew added: Bool) {
        var list = points
        if added || !list.contains(where: { $0.id == p.id }) {
            list.append(p)
        } else if let i = list.firstIndex(where: { $0.id == p.id }) {
            list[i] = p
        }
        points = list
        Store.shared.points = list
        isNewPoint = false
        editing = nil
    }

    private func remove(_ p: Point) {
        var list = points
        list.removeAll { $0.id == p.id }
        points = list
        Store.shared.points = list
    }

    private func removeMacro(_ m: Macro) {
        var list = macros
        list.removeAll { $0.id == m.id }
        macros = list
        Store.shared.macros = list
    }

    // MARK: 系统动作

    private var actionsBody: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
            ChipView(title: "↑ 上滑") { client.swipe(0.5, 0.72, 0.5, 0.26) }
            ChipView(title: "↓ 下滑") { client.swipe(0.5, 0.28, 0.5, 0.74) }
            ChipView(title: "← 左滑") { client.swipe(0.84, 0.5, 0.18, 0.5) }
            ChipView(title: "右滑 →") { client.swipe(0.16, 0.5, 0.82, 0.5) }
            ChipView(title: "⌂ 主屏") { client.global("home") }
            ChipView(title: "↩ 返回") { client.global("back") }
            ChipView(title: "▢ 最近") { client.global("recents") }
            ChipView(title: "唤醒解锁") { client.unlock() }
            ChipView(title: "抓一张") { client.shot(preview: false) }
        }
    }

    // MARK: 联动 + 微信指令（同一块）

    private var macroAndWxBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            WxCard(client: client)

            Divider().background(Theme.stroke)

            macroBody
        }
    }

    private var macroBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                editingMacro = Macro()
            } label: {
                Text("＋ 新建联动")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Theme.pillText)
            }
            if macros.isEmpty {
                Text("还没有联动。新建一个，把几个点位串起来自动连按；填了号码牌，微信发这个字母就能触发。")
                    .font(.system(size: 11.5))
                    .foregroundColor(Theme.sub)
            } else {
                ForEach(macros) { m in
                    HStack(spacing: 8) {
                        Button {
                            editingMacro = m
                        } label: {
                            HStack {
                                Text((m.slotUp.isEmpty ? "" : "[\(m.slotUp)] ") + m.name)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(Theme.pillText)
                                Spacer()
                                Text("\(m.steps.count) 步 · 间隔 \(Double(m.intervalMs) / 1000, specifier: "%.1f") 秒")
                                    .font(.system(size: 11))
                                    .foregroundColor(Theme.sub)
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 42)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.pillBg))
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("立即执行") { client.playMacro(m) }
                            Button("编辑") { editingMacro = m }
                            Button("删除", role: .destructive) { removeMacro(m) }
                        }

                        Button {
                            toggleRadial(m)
                        } label: {
                            Text(m.isRadial ? "悬浮 ✓" : "悬浮")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(m.isRadial ? Theme.greenDeep : Theme.sub)
                                .padding(.horizontal, 9)
                                .frame(height: 30)
                                .background(RoundedRectangle(cornerRadius: 8)
                                    .fill(m.isRadial ? Theme.green.opacity(0.16) : Theme.pillBg))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Text("号码牌只为被控端服务：下面的「同步到被控端」会把点位和联动整份推过去，之后微信发 A~H 才找得到它们。")
                .font(.system(size: 11))
                .foregroundColor(Theme.sub)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                syncAll()
            } label: {
                Text("同步点位与联动到被控端")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.greenDeep))
            }
            .buttonStyle(.plain)
        }
    }

    private func toggleRadial(_ m: Macro) {
        var list = macros
        guard let i = list.firstIndex(where: { $0.id == m.id }) else { return }
        list[i].inRadial = !list[i].isRadial
        macros = list
        Store.shared.macros = list
    }

    private func syncAll() {
        guard client.connected else {
            client.logLine("还没连上，先连上再同步")
            return
        }
        client.syncToCtl(points: points, macros: macros)
    }

    // MARK: 日志

    private var logBody: some View {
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
