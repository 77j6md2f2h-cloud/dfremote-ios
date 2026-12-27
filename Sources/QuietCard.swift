import SwiftUI

/// 静音仓远程控制：顶部居中静音总开关，下方并排微信1/微信2 两张卡，各含封网+同步。
/// 点胶囊立刻下发给被控端，再由被控端转给静音仓执行。
struct QuietCard: View {
    @ObservedObject var client: RemoteClient

    @State private var mute = false
    @State private var wx1 = false
    @State private var sync1 = false
    @State private var wx2 = false
    @State private var sync2 = false

    var body: some View {
        CardView {
            SectionTitle(text: "静音仓（远程控制本机）")
            Text("点胶囊立刻下发，被控端再转给静音仓执行。")
                .font(.system(size: 11))
                .foregroundColor(Theme.sub)
                .fixedSize(horizontal: false, vertical: true)

            // 顶部居中：静音总开关
            HStack {
                Spacer()
                LabeledPill(label: "静音总开关", isOn: $mute) {
                    client.quietSet(target: "mute", on: $0)
                }
                Spacer()
            }

            // 两张微信卡并排
            HStack(alignment: .top, spacing: 10) {
                wechatBox("微信1", wx: $wx1, sync: $sync1,
                          wxTarget: "wx1", syncTarget: "sync1")
                wechatBox("微信2", wx: $wx2, sync: $sync2,
                          wxTarget: "wx2", syncTarget: "sync2")
            }
        }
    }

    private func wechatBox(
        _ title: String,
        wx: Binding<Bool>,
        sync: Binding<Bool>,
        wxTarget: String,
        syncTarget: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(Theme.pillText)

            HStack {
                Text("封网")
                    .font(.system(size: 16))
                    .foregroundColor(Theme.pillText)
                Spacer()
                // 同步打开后封网置灰，听圆盘指挥
                PillSwitch(isOn: wx, enabled: !sync.wrappedValue) {
                    client.quietSet(target: wxTarget, on: $0)
                }
            }

            HStack {
                Text("同步")
                    .font(.system(size: 16))
                    .foregroundColor(Theme.pillText)
                Spacer()
                PillSwitch(isOn: sync) { client.quietSet(target: syncTarget, on: $0) }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.bg))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.stroke, lineWidth: 1))
    }
}

/// 带文字标签的胶囊开关小框（静音总开关用）
private struct LabeledPill: View {
    let label: String
    @Binding var isOn: Bool
    var onChange: (Bool) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(Theme.pillText)
            PillSwitch(isOn: $isOn, onChange: onChange)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.bg))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.stroke, lineWidth: 1))
    }
}

/// 胶囊开关：圆点在左=关（灰），圆点在右=开（蓝），按下即切换；禁用时置灰不响应。
struct PillSwitch: View {
    @Binding var isOn: Bool
    var onChange: (Bool) -> Void
    var enabled: Bool = true

    private let onColor = Color(red: 0.0, green: 0.4, blue: 0.988)   // #0066FC
    private let offColor = Color(red: 0.847, green: 0.847, blue: 0.847) // #D8D8D8
    private let disabledTrack = Color(red: 0.784, green: 0.784, blue: 0.784) // #C8C8C8
    private let disabledThumb = Color(red: 0.788, green: 0.788, blue: 0.788) // #C9C9C9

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
                    .padding(3)
                    .offset(x: isOn ? 15 : -15)
            }
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .frame(width: 56, height: 26)
        .animation(.easeOut(duration: 0.16), value: isOn)
    }
}
