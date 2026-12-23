import SwiftUI
import Combine

struct StartView: View {
    @ObservedObject var client: RemoteClient

    @State private var autoRefresh = false

    var body: some View {
        VStack(spacing: 10) {
            logStrip
            screenBox
            dPad
            systemKeys
            bottomRow
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .onReceive(Timer.publish(every: 3, on: .main, in: .common).autoconnect()) { _ in
            if autoRefresh && client.connected {
                client.shot(preview: true)
            }
        }
    }

    // MARK: 日志条

    private var logStrip: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(client.logLines.suffix(2).joined(separator: "\n"))
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(Color(red: 0.72, green: 0.96, blue: 0.82))
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(10)
        .frame(height: 58, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(red: 0.06, green: 0.12, blue: 0.09)))
    }

    // MARK: 画面

    private var screenBox: some View {
        VStack(spacing: 6) {
            HStack {
                Text("被控端画面")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.sub)
                Spacer()
                Toggle("自动刷新", isOn: $autoRefresh)
                    .labelsHidden()
                    .scaleEffect(0.75)
                    .frame(width: 42)
                Text("自动")
                    .font(.system(size: 11))
                    .foregroundColor(Theme.sub)
            }

            GeometryReader { geo in
                ZStack {
                    RoundedRectangle(cornerRadius: 12).fill(Color.black)
                    if let img = client.image {
                        Image(uiImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: geo.size.width, height: geo.size.height)
                    } else {
                        VStack(spacing: 6) {
                            Text("还没有画面")
                                .font(.system(size: 13))
                                .foregroundColor(.white.opacity(0.65))
                            Text("连上后点「抓一张」或打开自动")
                                .font(.system(size: 11))
                                .foregroundColor(.white.opacity(0.4))
                        }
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
            .frame(height: 268)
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

    // MARK: 方向

    private var dPad: some View {
        VStack(spacing: 8) {
            ChipView(title: "↑ 上滑") {
                client.swipe(0.5, 0.72, 0.5, 0.26)
            }
            HStack(spacing: 8) {
                ChipView(title: "← 左滑") {
                    client.swipe(0.84, 0.5, 0.18, 0.5)
                }
                ChipView(title: "点中心") {
                    client.tap(x: 0.5, y: 0.5)
                }
                ChipView(title: "右滑 →") {
                    client.swipe(0.16, 0.5, 0.82, 0.5)
                }
            }
            ChipView(title: "↓ 下滑") {
                client.swipe(0.5, 0.28, 0.5, 0.74)
            }
        }
    }

    // MARK: 三键

    private var systemKeys: some View {
        HStack(spacing: 8) {
            ChipView(title: "⌂ 主屏") { client.global("home") }
            ChipView(title: "↩ 返回") { client.global("back") }
            ChipView(title: "▢ 最近") { client.global("recents") }
        }
    }

    // MARK: 底部

    private var bottomRow: some View {
        HStack(spacing: 8) {
            Button("唤醒解锁") { client.unlock() }
                .buttonStyle(SoftButtonStyle())
            Button("抓一张") { client.shot(preview: false) }
                .buttonStyle(GreenButtonStyle())
        }
    }
}
