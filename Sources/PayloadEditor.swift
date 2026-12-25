import SwiftUI
import UIKit

/// 连接串输入框：右上角带一键清空（空着时自动隐藏）
struct PayloadEditor: View {
    @Binding var text: String
    var height: CGFloat = 78

    var body: some View {
        ZStack(alignment: .topTrailing) {
            TextEditor(text: $text)
                .font(.system(size: 12, design: .monospaced))
                .frame(height: height)
                .padding(4)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.bg))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.stroke, lineWidth: 1))

            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundColor(Theme.sub.opacity(0.6))
                        .padding(6)
                }
                .padding(.top, 3)
                .padding(.trailing, 4)
            }
        }
    }
}

/// 示例行：等宽字体示例（可长按复制）+ 一行说明
struct ExampleRow: View {
    let code: String
    let note: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(code)
                .font(.system(size: 14, design: .monospaced))
                .foregroundColor(Color(red: 0.07, green: 0.10, blue: 0.13))
                .textSelection(.enabled)
            Text(note)
                .font(.system(size: 10.5))
                .foregroundColor(Theme.sub)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9).fill(Theme.pillBg))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.stroke, lineWidth: 1))
    }
}

/// 输入框下面那行灰色小字
struct HintLine: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 10.5))
            .foregroundColor(Theme.sub)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
