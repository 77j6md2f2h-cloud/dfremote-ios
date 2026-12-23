import SwiftUI
import Combine
import UIKit

struct StartView: View {
    @ObservedObject var client: RemoteClient

    @State private var autoRefresh = false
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

    var body: some View {
        VStack(spacing: 6) {
            headRow
            GeometryReader { geo in
                let logW = max(96, (geo.size.width - 8) / 3)
                HStack(spacing: 8) {
                    logColumn.frame(width: logW)
                    screenBox
                }
            }
            keyPad
        }
        .padding(.horizontal, 10)
        .padding(.top, 6)
        .padding(.bottom, 6)
        .overlay(alignment: .top) {
            if let t = toast {
                Text(t)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.78)))
                    .padding(.top, 26)
                    .transition(.opacity)
            }
        }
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
        .onReceive(Timer.publish(every: 3, on: .main, in: .common).autoconnect()) { _ in
            if autoRefresh && client.connected {
                client.shot(preview: true)
            }
        }
    }

    // MARK: 顶部细头

    private var headRow: some View {
        HStack(spacing: 6) {
            Button {
                pickMode.toggle()
                if pickMode {
                    say("取点中：点画面 = 取点击点位，拖画面 = 取滑动点位")
                } else {
                    mark = nil
                    say("取点已关，画面恢复直接遥控")
                }
            } label: {
                Text(pickMode ? "取点中" : "取点")
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 9)
                    .frame(height: 22)
                    .background(
                        RoundedRectangle(cornerRadius: 11)
                            .fill(pickMode ? Theme.green : Theme.pillBg)
                    )
                    .foregroundColor(pickMode ? .white : Theme.pillText)
                    .overlay(
                        RoundedRectangle(cornerRadius: 11)
                            .stroke(pickMode ? Theme.green : Theme.stroke, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)

            Spacer(minLength: 0)

            Text("自动")
                .font(.system(size: 10.5))
                .foregroundColor(Theme.sub)
            Toggle("", isOn: $autoRefresh)
                .labelsHidden()
                .scaleEffect(0.7)
                .frame(width: 36)
        }
        .frame(height: 22)
    }

    // MARK: 左 1/3 日志

    private var logColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Circle()
                    .fill(client.connected ? Color(red: 0.24, green: 0.86, blue: 0.52) : Color.orange)
                    .frame(width: 5, height: 5)
                Text(client.connected ? "已连接" : "未连接")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(Color(red: 0.56, green: 0.94, blue: 0.71))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 7)
            .padding(.top, 7)
            .padding(.bottom, 4)

            ScrollViewReader { sp in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(client.logLines.enumerated()), id: \.offset) { idx, line in
                            Text(line)
                                .font(.system(size: 8, design: .monospaced))
                                .foregroundColor(Color(red: 0.72, green: 0.96, blue: 0.82))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .id(idx)
                        }
                    }
                    .padding(.horizontal, 7)
                    .padding(.bottom, 6)
                }
                .onChange(of: client.logLines.count) { count in
                    guard count > 0 else { return }
                    withAnimation(.easeOut(duration: 0.15)) {
                        sp.scrollTo(count - 1, anchor: .bottom)
                    }
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(red: 0.06, green: 0.12, blue: 0.09)))
    }

    // MARK: 右 2/3 画面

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
                            .foregroundColor(.white.opacity(0.65))
                        Text("连上后点「自动」或「截图一张」")
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.4))
                            .multilineTextAlignment(.center)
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
    }

    // MARK: 手势判定

    private func handle(from: CGPoint, to: CGPoint, dist: CGFloat, heldMs: Int, box: CGSize) {
        guard client.image != nil else {
            if pickMode { say("先拿到画面再取点：点「自动」或「截图」") }
            return
        }
        if pickMode {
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
        guard let img = client.image else { return nil }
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

    /// 屏幕坐标 → 0~1 相对坐标
    private func norm(_ p: CGPoint, _ box: CGSize) -> (Double, Double)? {
        guard let r = imageRect(box) else { return nil }
        let nx = Double((p.x - r.ox) / max(r.w, 1))
        let ny = Double((p.y - r.oy) / max(r.h, 1))
        guard nx >= 0, nx <= 1, ny >= 0, ny <= 1 else { return nil }
        return (nx, ny)
    }

    /// 0~1 相对坐标 → 屏幕坐标（画红点用）
    private func denorm(_ p: (Double, Double), _ box: CGSize) -> CGPoint? {
        guard let r = imageRect(box) else { return nil }
        return CGPoint(x: r.ox + CGFloat(p.0) * r.w, y: r.oy + CGFloat(p.1) * r.h)
    }

    /// 取点：先记红点、弹确认面板，用户点保存才真的存进点位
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

    private func xy(_ v: Double) -> String {
        String(format: "%.3f", v)
    }

    private func typeCN(_ t: String) -> String {
        if t == "swipe" { return "滑动" }
        if t == "longpress" { return "长按" }
        return "点击"
    }

    private func say(_ s: String) {
        withAnimation(.easeOut(duration: 0.15)) { toast = s }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
            if toast == s {
                withAnimation(.easeOut(duration: 0.2)) { toast = nil }
            }
        }
    }

    // MARK: 底部按键（两行小胶囊）

    private var keyPad: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                TinyChip(title: "↑ 上滑") { client.swipe(0.5, 0.72, 0.5, 0.26) }
                TinyChip(title: "← 左滑") { client.swipe(0.84, 0.5, 0.18, 0.5) }
                TinyChip(title: "点中心") { client.tap(x: 0.5, y: 0.5) }
                TinyChip(title: "右滑 →") { client.swipe(0.16, 0.5, 0.82, 0.5) }
                TinyChip(title: "↓ 下滑") { client.swipe(0.5, 0.28, 0.5, 0.74) }
            }
            HStack(spacing: 6) {
                TinyChip(title: "⌂ 主屏") { client.global("home") }
                TinyChip(title: "↩ 返回") { client.global("back") }
                TinyChip(title: "▢ 最近") { client.global("recents") }
                TinyChip(title: "◉ 长按") {
                    let p = lastTouch ?? (0.5, 0.5)
                    client.tap(x: p.0, y: p.1, dur: 800, long: true)
                }
                TinyChip(title: "解锁") { client.unlock() }
                TinyChip(title: "截图", accent: true) { client.shot(preview: false) }
            }
        }
    }
}

/// 底部窄胶囊：比 ChipView 更矮更小，塞得下 5 个一行
struct TinyChip: View {
    let title: String
    var accent: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.66)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, minHeight: 34, maxHeight: 34)
                .background(
                    RoundedRectangle(cornerRadius: 17)
                        .fill(accent ? Theme.green : Theme.pillBg)
                )
                .foregroundColor(accent ? .white : Theme.pillText)
                .overlay(
                    RoundedRectangle(cornerRadius: 17)
                        .stroke(accent ? Theme.green : Theme.stroke, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }
}
