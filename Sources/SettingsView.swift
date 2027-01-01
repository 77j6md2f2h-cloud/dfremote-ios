import SwiftUI
import Combine
import UIKit

/// 设置页：一排两张卡片，点哪张就弹出那一块的完整内容。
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
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10),
                                        GridItem(.flexible(), spacing: 10)],
                              spacing: 10) {
                        ForEach(tiles) { t in
                            tileView(t)
                        }
                    }
                    .padding(12)
                    .padding(.bottom, 24)
                }

                if let id = open {
                    Color.black.opacity(0.45)
                        .ignoresSafeArea()
                        .onTapGesture { withAnimation(.easeOut(duration: 0.16)) { open = nil } }
                        .transition(.opacity)

                    detailPanel(id, height: geo.size.height * (id == "about" ? 0.72 : 0.93))
                        .transition(.move(edge: .bottom))
                }
            }
            .animation(.easeOut(duration: 0.2), value: open)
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

    // MARK: 卡片网格

    private struct Tile: Identifiable {
        let id: String
        let title: String
        let sub: String
        /// 名字下面的小提示：这一块是干什么用的
        let hint: String
        let icon: String
        let color: Color
    }

    private var tiles: [Tile] {
        [
            Tile(id: "conn", title: "链接", sub: connSummary,
                 hint: "粘被控端连接串，连上就能遥控", icon: "链",
                 color: Color(red: 0.094, green: 0.463, blue: 0.827)),
            Tile(id: "sms", title: "短信", sub: smsSummary,
                 hint: "读被控端短信，按号码发指令", icon: "信",
                 color: Color(red: 0.94, green: 0.63, blue: 0.17)),
            Tile(id: "macro", title: "联动 · 微信", sub: macroSummary,
                 hint: "串点位自动连按，微信发字母触发", icon: "动",
                 color: Color(red: 0.23, green: 0.50, blue: 0.88)),
            Tile(id: "points", title: "我的点位", sub: "\(points.count) 个",
                 hint: "画面上取点，点一下就能重放", icon: "点",
                 color: Color(red: 0.54, green: 0.36, blue: 0.96)),
            // 系统动作卡先隐藏：功能与 actionsBody 全部保留，只是不显示入口
            Tile(id: "log", title: "日志", sub: "最近 \(client.logLines.count) 条",
                 hint: "连接和本机动作的记录", icon: "记",
                 color: Color(red: 0.79, green: 0.29, blue: 0.35)),
            Tile(id: "about", title: "关于", sub: versionText,
                 hint: "版本、签名与设备信息", icon: "版",
                 color: Color(red: 0.49, green: 0.55, blue: 0.59)),
        ]
    }

    private func tileView(_ t: Tile) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.18)) { open = t.id }
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    Text(t.icon)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 27, height: 27)
                        .background(RoundedRectangle(cornerRadius: 8).fill(t.color))
                    Text(t.title)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(Theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                }
                Text(t.sub.isEmpty ? " " : t.sub)
                    .font(.system(size: 11))
                    .foregroundColor(Theme.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(t.hint)
                    .font(.system(size: 10))
                    .foregroundColor(Theme.sub)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.white))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.stroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func detailPanel(_ id: String, height: CGFloat) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(tiles.first { $0.id == id }?.title ?? "设置")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(Theme.ink)
                Spacer()
                Button("完成") {
                    withAnimation(.easeOut(duration: 0.16)) { open = nil }
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(Theme.ink)
            }
            .padding(.horizontal, 16)
            .frame(height: 52)

            Divider().background(Theme.stroke)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    detailBody(id)
                }
                .padding(16)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background(
            RoundedCorner(radius: 20, corners: [.topLeft, .topRight])
                .fill(Color.white)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    @ViewBuilder
    private func detailBody(_ id: String) -> some View {
        switch id {
        case "conn": connBody
        case "sms": SmsCard(client: client)
        case "macro": macroAndWxBody
        case "points": pointsBody
        case "actions": actionsBody
        case "quiet": QuietCard(client: client)
        case "log": logBody
        default: aboutBody
        }
    }


    // MARK: 连接

    private var connSummary: String {
        client.connected ? "已连接" : "未连接"
    }

    private var connBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("网络连接（IPv6 · 不用同一个 Wi-Fi）")
                .font(.system(size: 11.5))
                .foregroundColor(Theme.ink)

            PayloadEditor(text: $text)

            HStack(spacing: 8) {
                Button("粘贴") { paste() }
                    .buttonStyle(SoftButtonStyle())
                Button(client.connected ? "重新连接" : "连接") { connect() }
                    .buttonStyle(GreenButtonStyle())
            }

            HStack(spacing: 8) {
                Text(client.connected ? "已连接：\(client.hostText)" : "未连接")
                    .font(.system(size: 12))
                    .foregroundColor(client.connected ? Theme.ink : Theme.sub)
                Spacer()
                if client.connected {
                    Button("断开") { client.disconnect() }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.red)
                }
            }

            Divider().background(Theme.stroke).padding(.vertical, 4)

            Text(client.wifiHoldOn
                 ? "被控端 Wi-Fi 已关闭，剩 \(clock(remain)) 后自动恢复"
                 : "被控端 Wi-Fi 现在开着")
                .font(.system(size: 12.5))
                .foregroundColor(client.wifiHoldOn ? Theme.ink : Theme.sub)

            HStack(spacing: 8) {
                wifiChip(15, "重计 15 分钟")
                wifiChip(60, "重计 1 小时")
                wifiChip(180, "重计 3 小时")
            }

            Text("点一下＝从现在重新计时（不累加）；再点同一颗＝撤销这次重计，Wi-Fi 保持关闭，按被控端自己的档位到点恢复。被控端的 5 / 10 / 15 分钟档位不会被改动。")
                .font(.system(size: 11))
                .foregroundColor(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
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

    // MARK: 被控端 Wi-Fi（已并入「链接」卡）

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
            if points.isEmpty {
                Text("还没有点位。回「开始」页开「取点」，直接在画面上点或拖一下就存一个。")
                    .font(.system(size: 11.5))
                    .foregroundColor(Theme.ink)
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

    // MARK: 联动 · 微信（同一块）

    private var macroAndWxBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            WxCard(client: client, onSyncAll: syncAll)

            Divider().background(Theme.stroke)

            macroBody
        }
    }

    private var macroBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("联动")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(Theme.ink)
                    Text("点卡片立即执行 · 长按编辑")
                        .font(.system(size: 10))
                        .foregroundColor(Theme.sub)
                }
                Spacer()
                Button {
                    editingMacro = Macro()
                } label: {
                    Text("＋ 新建")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Theme.pillText)
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.pillBg))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.stroke, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            if macros.isEmpty {
                Text("还没有联动。新建一个，把几个点位串起来自动连按；填了号码牌，微信发这个字母就能触发。")
                    .font(.system(size: 11.5))
                    .foregroundColor(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(macros) { m in
                        Button {
                            client.playMacro(m)
                        } label: {
                            HStack(spacing: 8) {
                                Text(m.slotUp.isEmpty ? "·" : m.slotUp)
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(m.slotUp.isEmpty ? Theme.sub : Theme.pillText)
                                    .frame(width: 26, height: 26)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.white))
                                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.stroke, lineWidth: 1))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(m.name)
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundColor(Theme.ink)
                                        .lineLimit(1)
                                    Text("\(m.steps.count) 步 · 间隔 \(Double(m.intervalMs) / 1000, specifier: "%.1f") 秒")
                                        .font(.system(size: 9.5))
                                        .foregroundColor(Theme.sub)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 8)
                            .frame(height: 50)
                            .background(RoundedRectangle(cornerRadius: 11).fill(Theme.pillBg))
                            .overlay(RoundedRectangle(cornerRadius: 11).stroke(Theme.stroke, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("立即执行") { client.playMacro(m) }
                            Button("编辑") { editingMacro = m }
                            Button("删除", role: .destructive) { removeMacro(m) }
                        }
                    }
                }
            }

            Text("号码牌 A~H 只给被控端用：点上面那颗同步，点位和联动一起推过去，微信发字母才找得到。")
                .font(.system(size: 10.5))
                .foregroundColor(Theme.sub)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 一键同步：微信口令 + 点位 + 联动，一次全推给被控端
    private func syncAll() {
        guard client.connected else {
            client.logLine("还没连上，先连上再同步")
            return
        }
        let sc = Store.shared.wxShort.trimmingCharacters(in: .whitespaces)
        if sc.count == 3 && sc.allSatisfy({ $0.isNumber }) {
            _ = client.wxSet(token: "", short: sc,
                             sender: Store.shared.wxSender.trimmingCharacters(in: .whitespaces))
        } else {
            client.logLine("微信短口令还没填好（3 位数字），这部分跳过")
        }
        client.syncToCtl(points: points, macros: macros)
    }

    // MARK: 日志

    private var logBody: some View {
        ScrollView {
            Text(client.logLines.joined(separator: "\n"))
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
        .frame(height: 210)
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.bg))
    }
}

// MARK: - 关于

extension SettingsView {
    /// 版本号：取 Info.plist 里的 1.6 (16)
    var versionText: String {
        let info = Bundle.main.infoDictionary
        let v = (info?["CFBundleShortVersionString"] as? String) ?? "1.6"
        let b = (info?["CFBundleVersion"] as? String) ?? "?"
        return "v\(v)(\(b))"
    }

    @ViewBuilder
    var aboutBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("版")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.green))
                VStack(alignment: .leading, spacing: 2) {
                    Text("DF远程控制")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(Theme.ink)
                    Text("\(versionText) · \(UIDevice.current.name)")
                        .font(.system(size: 11))
                        .foregroundColor(Theme.ink)
                }
                Spacer()
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.pillBg))

            aboutLine("连上被控端", "「连接」里粘被控端复制的连接串，点「连接」。走 IPv6，两部手机不用同一个 Wi-Fi，被控端用移动数据就行。")
            aboutLine("开始页", "固定一屏。左边窄列上面是日志窗，下面是连接胶囊和静音/同步、摄像头、微信1、微信2 四张小卡；右边是被控端实时画面；底部一排七颗键：解锁、锁屏、主屏、长按、返回、最近、取点。")
            aboutLine("画面手势", "画面上短按=单击、按住不动=长按、手指拖动=上下左右滑动；点底部「取点」进入取点模式，点画面存点位、拖画面存滑动点位，再点一次退出。")
            aboutLine("静音与微信封网", "静音总开关打开后，被控端除蓝牙耳机外所有声音都静音。微信1、微信2各有封网和同步两个开关：同步打开时封网开关跟着静音总开关走并置灰，关掉同步后可独立控制。")
            aboutLine("锁屏 / 熄屏", "底排「锁屏」单击是锁屏，长按只熄屏。只有控制端能锁被控端，被控端不会自己锁。")
            aboutLine("联动 · 微信", "这一块里填 3 位短口令和只认谁，再新建点位、把几个点位串成联动并给一个号码牌 A~H。点顶部「同步到被控端」，口令、点位、联动一次全推过去；之后微信发「短口令 + 号码牌」就能触发，例如 391A。长口令已去掉，只认短口令。")
            aboutLine("短信指令", "「短信」里填 4 位口令和最多 5 个号码，点同步；被控端只回名单里的号码，别人发一概不理。")
            aboutLine("日志颜色", "日志按结果上色：绿=正常或成功，灰=进行中或等待，红=失败。像「画面统计」这种累计行，只要成功过就是绿，一次都没成功才红，「抓图几秒未返回」也算失败。")
            aboutLine("日志", "出问题先看日志，点「日志」这块，内容可以长按选中复制。")
            aboutLine("注意", "控制端不会自己锁屏、不会替你点任何界面；所有指令只发给被控端执行，被控端执行完回一条结果。")
        }
    }

    private func aboutLine(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Theme.ink)
            Text(text)
                .font(.system(size: 11.5))
                .foregroundColor(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// 只要上面两个角是圆的
struct RoundedCorner: Shape {
    var radius: CGFloat = 18
    var corners: UIRectCorner = [.topLeft, .topRight]

    func path(in rect: CGRect) -> Path {
        let p = UIBezierPath(roundedRect: rect,
                             byRoundingCorners: corners,
                             cornerRadii: CGSize(width: radius, height: radius))
        return Path(p.cgPath)
    }
}
