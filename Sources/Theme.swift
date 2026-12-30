import SwiftUI

enum Theme {
    static let green = Color(red: 0.094, green: 0.463, blue: 0.827)
    static let greenDeep = Color(red: 0.063, green: 0.361, blue: 0.675)
    static let bg = Color(red: 0.95, green: 0.96, blue: 0.95)
    static let sub = Color(red: 0.52, green: 0.57, blue: 0.55)
    static let stroke = Color(red: 0.859, green: 0.902, blue: 0.961)
    static let pillBg = Color(red: 0.918, green: 0.949, blue: 0.988)
    static let red = Color(red: 0.72, green: 0.24, blue: 0.22)
    static let orange = Color(red: 0.80, green: 0.52, blue: 0.10)
    static let pillText = Color(red: 0.078, green: 0.420, blue: 0.749)
    /// 全部正文/标题统一用这个深黑
    static let ink = Color(red: 0.067, green: 0.067, blue: 0.067)
}

struct CardView<Content: View>: View {
    private let content: Content
    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.stroke, lineWidth: 1))
    }
}

struct GreenButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundColor(.white)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.green))
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}

struct SoftButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundColor(Theme.ink)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.pillBg))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.stroke, lineWidth: 1))
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}

/// 小胶囊：系统动作、点位都长这样
struct ChipView: View {
    let title: String
    var highlight: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 38)
                .background(RoundedRectangle(cornerRadius: 19).fill(highlight ? Theme.green : Theme.pillBg))
                .foregroundColor(highlight ? .white : Theme.ink)
                .overlay(
                    RoundedRectangle(cornerRadius: 19)
                        .stroke(highlight ? Theme.green : Theme.stroke, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }
}

struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundColor(Theme.ink)
            .padding(.top, 4)
    }
}
