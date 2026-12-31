import SwiftUI

/// 短信指令配置：口令 + 最多 5 个号码，一键同步到被控端。
/// 界面上不显示口令和号码明文，只写「已设 / 未设」「N 个号码」；
/// 要改就点「修改」，在弹出的窗口里重新填。规则和安卓被控端口令库一致：看得见的只有结论。
struct SmsCard: View {
    @ObservedObject var client: RemoteClient

    @State private var token: String = Store.shared.smsToken
    @State private var nums: [String] = SmsCard.loadNums()
    @State private var editingToken = false
    @State private var editingNums = false
    @State private var draftToken = ""
    @State private var draftNums: [String] = []

    private static func loadNums() -> [String] {
        var a = Store.shared.smsNumbers
        while a.count < 5 { a.append("") }
        return Array(a.prefix(5))
    }

    private var cleanNums: [String] {
        nums.map { SmsUtil.normalize($0) }.filter { !$0.isEmpty }
    }

    var body: some View {
        CardView {
            SectionTitle(text: "短信指令（被控端回连接串）")

            Text("被控端收到名单里号码的短信、且正文带口令，就只回给发件人一条连接串；其他号码一概不理。")
                .font(.system(size: 11))
                .foregroundColor(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)

            Text("口令和号码都写成了看不出来的样子，只告诉你设没设、有几个。要改点右边「修改」。")
                .font(.system(size: 10.5))
                .foregroundColor(Theme.sub)
                .fixedSize(horizontal: false, vertical: true)

            // 口令：只显示已设/未设
            HStack(spacing: 8) {
                Text("口令")
                    .font(.system(size: 13))
                    .foregroundColor(Theme.ink)
                    .frame(width: 34, alignment: .leading)
                HStack {
                    Text(token.count == 4 ? "已设（4 位数字）" : "未设")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(token.count == 4 ? Theme.pillText : Theme.sub)
                    Spacer()
                }
                .padding(.horizontal, 9)
                .frame(height: 38)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.pillBg))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.stroke, lineWidth: 1))
                Button("修改") {
                    draftToken = token
                    editingToken = true
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Theme.pillText)
            }

            // 号码：只显示几个
            HStack(spacing: 8) {
                Text("号码")
                    .font(.system(size: 13))
                    .foregroundColor(Theme.ink)
                    .frame(width: 34, alignment: .leading)
                HStack {
                    Text(cleanNums.isEmpty ? "未设" : "已设 \(cleanNums.count) 个")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(cleanNums.isEmpty ? Theme.sub : Theme.pillText)
                    Spacer()
                }
                .padding(.horizontal, 9)
                .frame(height: 38)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.pillBg))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.stroke, lineWidth: 1))
                Button("修改") {
                    draftNums = nums
                    editingNums = true
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Theme.pillText)
            }

            Text(statusText)
                .font(.system(size: 11))
                .foregroundColor(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)

            Button("同步到被控端") { push() }
                .buttonStyle(GreenButtonStyle())
                .padding(.top, 2)
        }
        .onAppear { noteRemoteIfAny() }
        .sheet(isPresented: $editingToken) {
            FieldSheet(title: "短信口令", hint: "4 位数字",
                       value: $draftToken, numeric: true, maxLen: 4) {
                token = draftToken.trimmingCharacters(in: .whitespaces)
                save()
            }
        }
        .sheet(isPresented: $editingNums) {
            NumsSheet(nums: $draftNums) {
                nums = draftNums
                save()
            }
        }
    }

    // MARK: - 逻辑

    private var statusText: String {
        let base: String
        if token.count != 4 {
            base = "口令还没设好（要 4 位数字），同步不出去"
        } else if cleanNums.isEmpty {
            base = "还没填号码：被控端不会回任何短信"
        } else {
            base = "口令已设 · \(cleanNums.count) 个号码已填，点下面同步推给被控端"
        }
        return client.smsAckNote.isEmpty ? base : base + "\n" + client.smsAckNote
    }

    private func save() {
        Store.shared.smsToken = token.trimmingCharacters(in: .whitespaces)
        Store.shared.smsNumbers = nums.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// 连上以后被控端会回报一份配置——只报「有/没有、几个」，页面上一律不显示明文，也不回填覆盖
    private func noteRemoteIfAny() {
        guard client.connected, let remote = client.remoteSmsToken, remote.count == 4 else { return }
        let n = (client.remoteSmsNumbers ?? []).filter { !$0.isEmpty }.count
        client.logLine("被控端已有短信配置：口令已设 · \(n) 个号码（本机不改，只提示）")
    }

    private func push() {
        guard client.connected else {
            client.logLine("先连上被控端，再同步短信指令")
            return
        }
        let tk = token.trimmingCharacters(in: .whitespaces)
        guard tk.count == 4, tk.allSatisfy({ $0.isNumber }) else {
            client.logLine("口令要 4 位数字")
            return
        }
        let bad = nums.first { v in
            let n = SmsUtil.normalize(v)
            return !v.trimmingCharacters(in: .whitespaces).isEmpty && n.count < 5
        }
        if let bad = bad {
            client.logLine("有一个号码不像手机号（\(bad.count) 位），检查一下")
            return
        }
        save()
        client.smsSet(token: tk, numbers: nums)
    }
}

/// 一个字段的编辑窗口（口令这类，只在这里看得到）
struct FieldSheet: View {
    let title: String
    let hint: String
    @Binding var value: String
    var numeric: Bool = false
    var maxLen: Int = 8
    var onSave: () -> Void = {}

    @Environment(\.presentationMode) private var presentationMode

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text(hint)) {
                    TextField(hint, text: Binding(
                        get: { value },
                        set: { v in
                            let filtered = numeric ? v.filter { $0.isNumber } : v
                            value = String(filtered.prefix(maxLen))
                        }
                    ))
                    .font(.system(size: 16, design: .monospaced))
                    .keyboardType(numeric ? .numberPad : .default)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { presentationMode.wrappedValue.dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave()
                        presentationMode.wrappedValue.dismiss()
                    }
                }
            }
        }
    }
}

/// 5 个号码的编辑窗口
struct NumsSheet: View {
    @Binding var nums: [String]
    var onSave: () -> Void = {}

    @Environment(\.presentationMode) private var presentationMode

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("最多 5 个 11 位手机号，可空")) {
                    ForEach(0..<5, id: \.self) { i in
                        TextField("第 \(i + 1) 个", text: Binding(
                            get: { nums.indices.contains(i) ? nums[i] : "" },
                            set: { v in if nums.indices.contains(i) { nums[i] = v.filter { $0.isNumber } } }
                        ))
                        .font(.system(size: 15, design: .monospaced))
                        .keyboardType(.numberPad)
                    }
                }
            }
            .navigationTitle("号码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { presentationMode.wrappedValue.dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        while nums.count < 5 { nums.append("") }
                        onSave()
                        presentationMode.wrappedValue.dismiss()
                    }
                }
            }
        }
    }
}

/// 号码归一化与打码，和安卓端 SmsChannel 保持一致
enum SmsUtil {
    static func normalize(_ raw: String) -> String {
        var s = raw.filter { $0.isNumber }
        if s.hasPrefix("0086") { s = String(s.dropFirst(4)) }
        else if s.hasPrefix("86") && s.count > 11 { s = String(s.dropFirst(2)) }
        return s
    }

    static func mask(_ raw: String) -> String {
        let n = normalize(raw)
        if n.count < 7 { return "**" }
        return String(n.prefix(3)) + "****" + String(n.suffix(2))
    }
}
