import SwiftUI
import Combine
import UIKit

/// 开始页：左边窄日志条 + 右边被控端画面（贴右、不留黑边），底部两排各三颗胶囊。
/// 「自动」常开：只在页面可见、App 在前台、且没开取点时每 3 秒要一帧预览。
struct StartView: View {
    @ObservedObject var client: RemoteClient
    @Environment(\.scenePhase) private var scenePhase

    @State private var live = false
    @State private var pickMode = false
    @State private var toast: String? = nil
    @State private var dragFrom: CGPoint? = nil
    @State private var dragTo: CGPoint? = nil
    @State private var pressAt: Date? = nil
    /// 最近一次点击/长按落在被控端的位置（0~1），底部「长按」胶囊用它
    @State private var lastTouch: (Double, Double)? = nil
    /// 取点后留在画面上的红点（0~1）
    @State private var mark: (Double, Double)? = nil
    /// 取点确认面板
    @State private var editingPick: Point? = nil
    /// 连续几次要帧都没回来（用来一次性提示原因）
    @State private var missFrames = 0
    @State private var warnedNoFrame = false
    /// 锁屏胶囊刚被长按过：吞掉这次抬起触发的单击
    @State private var lockLongPressed = false

    // 静音仓快捷块状态
    @State private var qMute = false
    @State private var qGray = false
    @State private var qGraySync = true
    @State private var qWx1 = false
    @State private var qSync1 = false
    @State private var qWx2 = false
    @State private var qSync2 = false

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { _ in
                HStack(spacing: 8) {
                    leftColumn.frame(width: 65)
                    screenBox
                }
            }
            keyPad
        }
        .padding(.horizontal, 10)
        .padding(.top, 6)
        .padding(.bottom, 6)
        .overlay(alignment: .top) { toastView }
        .sheet(item: $editingPick) { p in
            PointEditor(original: p, isNew: true) { saved in
                var list = Store.shared.points
                list.append(saved)
                Store.shared.points = list
                mark = (saved.x, saved.y)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                say("已存点位：\(saved.name)（\(typeCN(saved.type))）")
                editingPick = nil
            }
        }
        .onAppear {
            live = true
            applyQuiet(client.quietState)
        }
        .onChange(of: client.quietState) { q in applyQuiet(q) }
        .onDisappear { live = false }
        .onReceive(Timer.publish(every: 3, on: .main, in: .common).autoconnect()) { _ in
            // 自动刷新：页面可见 + App 在前台 + 已连接 + 没在取点
            guard live, scenePhase == .active, client.connected, !pickMode else { return }
            client.shot(preview: true)
            missFrames += 1
            if missFrames >= 3 && client.image == nil && !warnedNoFrame {
                warnedNoFrame = true
                say("被控端没回画面：去被控端点「本机授权」看截屏权限")
                client.logLine("连着但一直没收到画面：被控端可能没给截屏权限（root 或投屏授权），也可能屏幕锁着")
            }
        }
        .onChange(of: client.connected) { on in
            if on {
                missFrames = 0
                warnedNoFrame = false
                client.shot(preview: true)
            }
        }
        .onChange(of: client.frameSeq) { _ in
            missFrames = 0
            warnedNoFrame = false
        }
    }

    private var toastView: some View {
        Group {
            if let t = toast {
                Text(t)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.78)))
                    .padding(.top, 8)
                    .transition(.opacity)
            }
        }
    }

    // MARK: 左列：上面日志（填满剩余），下面静音仓块（底部对齐）

    private var leftColumn: some View {
        VStack(spacing: 6) {
            logBox
            quietBlock
        }
    }

    /// 底部固定留两行文字高：露出来的就是窗自身的底色，不另画任何色块
    private var logBottomGap: CGFloat { 20 }
    private let logBottomAnchor = "logBottomAnchor"

    private var logBox: some View {
        GeometryReader { geo in
            ScrollViewReader { sp in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(tailLines.enumerated()), id: \.offset) { idx, line in
                            Text(line)
                                .font(.system(size: 8, design: .monospaced))
                                .foregroundColor(logColor(line))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .id(idx)
                        }
                        // 末尾这块真实空视图就是底部两行留白（露窗自身底色）
                        // 滚动锚点指向它，所以它一直占住最底下两行，不会被滚出去
                        Color.clear
                            .frame(height: logBottomGap)
                            .id(logBottomAnchor)
                    }
                    .padding(.horizontal, 7)
                    .padding(.top, 6)
                    // 内容不满一屏时靠底排，底部这两行留白恒定不变
                    .frame(minHeight: geo.size.height, alignment: .bottom)
                }
                .onChange(of: client.logLines.count) { _ in
                    guard !tailLines.isEmpty else { return }
                    withAnimation(.easeOut(duration: 0.15)) {
                        sp.scrollTo(logBottomAnchor, anchor: .bottom)
                    }
                }
            }
        }
        .frame(maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(red: 0.06, green: 0.12, blue: 0.09)))
    }

    // 静音仓块：已连接 + 静音 + 微信1 + 微信2
    private var quietBlock: some View {
        VStack(spacing: 5) {
            connectCapsule
            muteMiniCard
            wechatMiniCard("摄像头", wx: $qGray, sync: $qGraySync, wxTarget: "gray",
                           syncTarget: "graysync", blockLabel: "灰度")
            wechatMiniCard("微信1", wx: $qWx1, sync: $qSync1, wxTarget: "wx1", syncTarget: "sync1")
            wechatMiniCard("微信2", wx: $qWx2, sync: $qSync2, wxTarget: "wx2", syncTarget: "sync2")
        }
    }

    private var connectCapsule: some View {
        Button(action: toggleConnect) {
            HStack(spacing: 3) {
                Circle()
                    .fill(client.connected ? Theme.green : Color.orange)
                    .frame(width: 5, height: 5)
                Text(client.statusText)
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity)
            .background(Capsule().fill(Color(red: 0.12, green: 0.24, blue: 0.18)))
            .overlay(
                Capsule().stroke(Color(red: 0.35, green: 0.7, blue: 0.5).opacity(0.55), lineWidth: 1)
            )
            .foregroundColor(Color(red: 0.56, green: 0.94, blue: 0.71))
        }
        .buttonStyle(.plain)
    }

    private var muteMiniCard: some View {
        VStack(spacing: 6) {
            Text("静音/同步")
                .font(.system(size: 11, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .foregroundColor(Theme.ink)
            MiniSwitch(isOn: $qMute) { client.quietSet(target: "mute", on: $0) }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.pillBg))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.stroke, lineWidth: 1))
    }

    private func wechatMiniCard(
        _ title: String,
        wx: Binding<Bool>,
        sync: Binding<Bool>,
        wxTarget: String,
        syncTarget: String,
        blockLabel: String = "封网"
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundColor(Theme.ink)
            HStack(spacing: 2) {
                Text(blockLabel)
                    .font(.system(size: 9))
                    .lineLimit(1)
                    .foregroundColor(Theme.ink)
                Spacer(minLength: 0)
                MiniSwitch(isOn: wx, enabled: !sync.wrappedValue) {
                    client.quietSet(target: wxTarget, on: $0)
                }
            }
            HStack(spacing: 2) {
                Text("同步")
                    .font(.system(size: 9))
                    .lineLimit(1)
                    .foregroundColor(Theme.ink)
                Spacer(minLength: 0)
                MiniSwitch(isOn: sync) { client.quietSet(target: syncTarget, on: $0) }
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.pillBg))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.stroke, lineWidth: 1))
    }

    /// 被控端推来的真实状态直接拨到开关上（只显示，不回发）
    private func applyQuiet(_ q: [String: Bool]) {
        guard !q.isEmpty else { return }
        // 静音仓单子里总开关叫 enabled，协议里叫 mute，两个都认
        if let v = q["mute"] ?? q["enabled"] { qMute = v }
        if let v = q["gray"] { qGray = v }
        if let v = q["graysync"] { qGraySync = v }
        if let v = q["wx1"] { qWx1 = v }
        if let v = q["sync1"] { qSync1 = v }
        if let v = q["wx2"] { qWx2 = v }
        if let v = q["sync2"] { qSync2 = v }
    }

    private var tailLines: [String] {
        Array(client.logLines.suffix(40))
    }

    /// 日志按真实结果上色：绿=成功/正常，灰=进行中或等待，红=失败
    private func logColor(_ line: String) -> Color {
        let green = Color(red: 0.482, green: 0.941, blue: 0.651)   // #7BF0A6
        let grey = Color(red: 0.839, green: 0.871, blue: 0.910)    // #D6DEE8
        let red = Color(red: 1.0, green: 0.376, blue: 0.376)       // #FF6060
        // 累计统计行按结果判：抓到过一次就绿，成功 0 且请求非 0 才红
        if line.contains("画面统计") {
            if line.contains("请求 0") { return green }
            return line.contains("抓图成功 0") ? red : green
        }
        let fails = ["失败", "错误", "异常", "无法", "超时", "拒绝", "没", "断开", "未返回"]
        if fails.contains(where: { line.contains($0) }) { return red }
        let waits = ["中", "正在", "重试", "等待"]
        if waits.contains(where: { line.contains($0) }) { return grey }
        return green
    }

    // MARK: 右侧画面（300pt 宽，按高度撑满，不留左右黑边）

    private var screenBox: some View {
        GeometryReader { geo in
            ZStack {
                RoundedRectangle(cornerRadius: 12).fill(Color.black)
                if let img = client.image {
                    Image(uiImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                } else {
                    VStack(spacing: 6) {
                        Text("还没有画面")
                            .font(.system(size: 13))
                            .foregroundColor(.white.opacity(0.75))
                        Text("已连上就每 3 秒自动要一帧\n一直没有：查被控端截屏权限")
                            .font(.system(size: 10))
                            .multilineTextAlignment(.center)
                            .foregroundColor(.white.opacity(0.45))
                    }
                    .padding(8)
                }
                if let a = dragFrom, let b = dragTo, len(a, b) > 8 {
                    Path { path in
                        path.move(to: a)
                        path.addLine(to: b)
                    }
                    .stroke(Color.white.opacity(0.5), style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
                    Circle()
                        .fill(Color.white.opacity(0.65))
                        .frame(width: 12, height: 12)
                        .position(b)
                }
                if let m = mark, let pos = denorm(m, geo.size) {
                    ZStack {
                        Circle()
                            .stroke(Color(red: 1, green: 0.23, blue: 0.19), lineWidth: 1.5)
                            .frame(width: 20, height: 20)
                        Circle()
                            .fill(Color(red: 1, green: 0.23, blue: 0.19))
                            .frame(width: 5, height: 5)
                    }
                    .position(pos)
                    .allowsHitTesting(false)
                }
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Theme.green, lineWidth: 2)
                    .opacity(pickMode ? 1 : 0)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        if pressAt == nil { pressAt = Date() }
                        dragFrom = v.startLocation
                        dragTo = v.location
                    }
                    .onEnded { v in
                        let dist = len(v.startLocation, v.location)
                        let held = Int(Date().timeIntervalSince(pressAt ?? Date()) * 1000)
                        pressAt = nil
                        withAnimation(.easeOut(duration: 0.12)) {
                            dragFrom = nil
                            dragTo = nil
                        }
                        handle(from: v.startLocation, to: v.location, dist: dist, heldMs: held, box: geo.size)
                    }
            )
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: 手势判定

    private func handle(from: CGPoint, to: CGPoint, dist: CGFloat, heldMs: Int, box: CGSize) {
        if pickMode {
            guard client.image != nil else {
                say("先拿到画面再取点：稍等自动刷新，或去「设置」里抓一张")
                return
            }
            guard let a = norm(from, box) else {
                say("起点在画面外面了")
                return
            }
            if dist < 8 {
                makePick(type: "tap", x1: a.0, y1: a.1, x2: a.0, y2: a.1, dur: 60)
                return
            }
            guard let b = norm(to, box) else {
                say("终点在画面外面了")
                return
            }
            makePick(type: "swipe", x1: a.0, y1: a.1, x2: b.0, y2: b.1,
                     dur: max(120, min(1200, heldMs)))
            return
        }
        guard let a = norm(from, box) else { return }
        lastTouch = a
        if dist < 8 {
            if heldMs >= 600 {
                client.tap(x: a.0, y: a.1, dur: max(800, heldMs), long: true)
            } else {
                client.tap(x: a.0, y: a.1)
            }
            return
        }
        guard let b = norm(to, box) else { return }
        client.swipe(a.0, a.1, b.0, b.1, dur: max(120, min(1200, heldMs)))
    }

    private func len(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        return (dx * dx + dy * dy).squareRoot()
    }

    /// 图片按 fit 显示后，在 box 里占的实际位置（要扣掉黑边）
    private func imageRect(_ box: CGSize) -> (w: CGFloat, h: CGFloat, ox: CGFloat, oy: CGFloat)? {
        // 没有画面时按整块区域换算：滑动/点击照样能发，只是位置按整块估
        guard let img = client.image else { return (box.width, box.height, 0, 0) }
        let ia = img.size.width / max(img.size.height, 1)
        let ba = box.width / max(box.height, 1)
        var w = box.width
        var h = box.height
        if ia > ba {
            h = box.width / ia
        } else {
            w = box.height * ia
        }
        return (w, h, (box.width - w) / 2, (box.height - h) / 2)
    }

    private func norm(_ p: CGPoint, _ box: CGSize) -> (Double, Double)? {
        guard let r = imageRect(box) else { return nil }
        let nx = Double((p.x - r.ox) / max(r.w, 1))
        let ny = Double((p.y - r.oy) / max(r.h, 1))
        guard nx >= 0, nx <= 1, ny >= 0, ny <= 1 else { return nil }
        return (nx, ny)
    }

    private func denorm(_ p: (Double, Double), _ box: CGSize) -> CGPoint? {
        guard let r = imageRect(box) else { return nil }
        return CGPoint(x: r.ox + CGFloat(p.0) * r.w, y: r.oy + CGFloat(p.1) * r.h)
    }

    private func makePick(type: String, x1: Double, y1: Double, x2: Double, y2: Double, dur: Int) {
        var p = Point()
        p.name = "点位 \(Store.shared.points.count + 1)"
        p.type = type
        p.x = xy3(x1)
        p.y = xy3(y1)
        p.x2 = xy3(x2)
        p.y2 = xy3(y2)
        p.dur = dur
        mark = (p.x, p.y)
        editingPick = p
    }

    private func xy3(_ v: Double) -> Double {
        (v * 1000).rounded() / 1000
    }

    private func typeCN(_ t: String) -> String {
        if t == "swipe" { return "滑动" }
        if t == "longpress" { return "长按" }
        return "点击"
    }

    /// 点状态胶囊：没连就用上次的连接串去连，已连就断开
    private func toggleConnect() {
        if client.connected {
            client.disconnect()
            say("已断开")
            return
        }
        let raw = Store.shared.lastPayload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            say("先去「连接」页粘一次连接串，之后这里点一下就能连")
            return
        }
        let payload = Payload.parse(raw)
        if let err = payload.error {
            say(err)
            return
        }
        client.connect(payload: payload)
        say("正在连接…")
    }

    private func say(_ s: String) {
        withAnimation(.easeOut(duration: 0.15)) { toast = s }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
            if toast == s {
                withAnimation(.easeOut(duration: 0.2)) { toast = nil }
            }
        }
    }

    // MARK: 底部一排 7 颗圆角方块（图标 + 14pt 文字）

    private var keyPad: some View {
        HStack(spacing: 4) {
            KeySquare(icon: "lock.open", title: "解锁") { client.unlock() }
            KeySquare(icon: "lock.fill", title: "锁屏") {
                if lockLongPressed {
                    lockLongPressed = false
                } else {
                    client.lockScreen()
                }
            }
            .onLongPressGesture(minimumDuration: 0.5) {
                lockLongPressed = true
                client.sleepScreen()
                say("已发熄屏（只黑屏不上锁）")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    lockLongPressed = false
                }
            }
            KeySquare(icon: "arrow.uturn.backward", title: "返回") { client.global("back") }
            KeySquare(icon: "house.fill", title: "主屏") { client.global("home") }
            KeySquare(icon: "square.on.square", title: "最近") { client.global("recents") }
            KeySquare(icon: "hand.tap.fill", title: "长按") {
                let p = lastTouch ?? (0.5, 0.5)
                client.tap(x: p.0, y: p.1, dur: 800, long: true)
            }
            KeySquare(icon: "scope", title: "取点", accent: pickMode) {
                pickMode.toggle()
                if pickMode {
                    say("取点中：点画面存点位，拖画面存滑动点位")
                } else {
                    mark = nil
                    say("取点已关，画面恢复直接遥控")
                }
            }
        }
    }
}

/// 底部圆角方块：图标在上、14pt 文字在下，一行 7 颗平均分宽
struct KeySquare: View {
    let icon: String
    let title: String
    var accent: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity, minHeight: 64, maxHeight: 64)
            .background(
                RoundedRectangle(cornerRadius: 15)
                    .fill(accent ? Theme.green : Theme.pillBg)
            )
            .foregroundColor(accent ? .white : Theme.ink)
            .overlay(
                RoundedRectangle(cornerRadius: 15)
                    .stroke(accent ? Theme.green : Theme.stroke, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

/// 开始页静音仓用的小胶囊开关：圆点在左=关（灰），在右=开（蓝），按下即切；禁用置灰。
struct MiniSwitch: View {
    @Binding var isOn: Bool
    var enabled: Bool = true
    let onChange: (Bool) -> Void

    private let onColor = Color(red: 0.0, green: 0.4, blue: 0.988)     // #0066FC
    private let offColor = Color(red: 0.847, green: 0.847, blue: 0.847) // #D8D8D8
    private let disabledTrack = Color(red: 0.784, green: 0.784, blue: 0.784)
    private let disabledThumb = Color(red: 0.788, green: 0.788, blue: 0.788)

    var body: some View {
        Button {
            guard enabled else { return }
            isOn.toggle()
            onChange(isOn)
        } label: {
            ZStack {
                Capsule().fill(enabled ? (isOn ? onColor : offColor) : disabledTrack)
                Circle()
                    .fill(enabled ? Color.white : disabledThumb)
                    .frame(width: 13, height: 13)
                    .offset(x: isOn ? 10 : -10)
            }
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .frame(width: 38, height: 20)
        .animation(.easeOut(duration: 0.16), value: isOn)
    }
}