import SwiftUI
import Combine

struct StartView: View {
    @ObservedObject var client: RemoteClient

    @State private var autoRefresh = false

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
        .onReceive(Timer.publish(every: 3, on: .main, in: .common).autoconnect()) { _ in
            if autoRefresh && client.connected {
                client.shot(preview: true)
            }
        }
    }

    // MARK: 顶部细头

    private var headRow: some View {
        HStack(spacing: 6) {
            Text("日志")
                .font(.system(size: 10.5))
                .foregroundColor(Theme.sub)
            Spacer(minLength: 0)
            Text("被控端画面")
                .font(.system(size: 10.5))
                .foregroundColor(Theme.sub)
            Toggle("", isOn: $autoRefresh)
                .labelsHidden()
                .scaleEffect(0.7)
                .frame(width: 36)
            Text("自动")
                .font(.system(size: 10.5))
                .foregroundColor(Theme.sub)
        }
        .frame(height: 18)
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
                        Text("连上后点「抓一张」或打开自动")
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.4))
                            .multilineTextAlignment(.center)
                    }
                    .padding(8)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onEnded { value in
                        sendTap(at: value.location, box: geo.size)
                    }
            )
        }
    }

    /// 把点到的位置换算成 0~1 的坐标发给被控端（图片按 fit 显示，要扣掉黑边）
    private func sendTap(at point: CGPoint, box: CGSize) {
        guard let img = client.image else { return }
        let imageAspect = img.size.width / max(img.size.height, 1)
        let boxAspect = box.width / max(box.height, 1)
        var w = box.width
        var h = box.height
        if imageAspect > boxAspect {
            h = box.width / imageAspect
        } else {
            w = box.height * imageAspect
        }
        let ox = (box.width - w) / 2
        let oy = (box.height - h) / 2
        let nx = Double((point.x - ox) / w)
        let ny = Double((point.y - oy) / h)
        guard nx >= 0, nx <= 1, ny >= 0, ny <= 1 else { return }
        client.tap(x: nx, y: ny)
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
                TinyChip(title: "唤醒解锁") { client.unlock() }
                TinyChip(title: "截图一张", accent: true) { client.shot(preview: false) }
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
