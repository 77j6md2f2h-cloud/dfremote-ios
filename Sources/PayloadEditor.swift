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
