import SwiftUI

/// 短信指令配置：口令 + 最多 5 个号码，一键同步到被控端。
/// 逻辑和安卓控制端一致：边填边存本机，只有点「同步」才推给被控端；
/// 连上被控端后自动读一次它现在存的是什么，本机没配过才回填，不覆盖你已经填好的。
struct SmsCard: View {
    @ObservedObject var client: RemoteClient

    @State private var token: String = Store.shared.smsToken
    @State private var nums: [String] = SmsCard.loadNums()
    @FocusState private var focus: Bool

    private static func loadNums() -> [String] {
        var a = Store.shared.smsNumbers
        while a.count < 5 { a.append("") }
        return Array(a.prefix(5))
    }

    var body: some View {
        CardView {
            SectionTitle(text: "短信指令（被控端回连接串）")

            Text("被控端收到名单里号码的短信、且正文带口令，就只回给发件人一条连接串；"
                 + "其他号码一概不理，也不执行任何动作。")
                .font(.system(size: 11))
                .foregroundColor(Theme.sub)
                .fixedSize(horizontal: false, vertical: true)

            ExampleRow(code: "1234", note: "短信正文这么发就行；写成 DF 1234、口令1234 也认")
            HintLine(text: "只回一条连接串，不执行任何动作；同一个号码 20 秒内只回一次")

            HStack(spacing: 8) {
                Text("口令")
                    .font(.system(size: 13))
                    .foregroundColor(Theme.sub)
                    .frame(width: 34, alignment: .leading)
                TextField("例 1234（4 位数字）", text: $token)
                    .font(.system(size: 15, design: .monospaced))
                    .keyboardType(.numberPad)
                    .focused($focus)
                    .padding(.horizontal, 8)
                    .frame(height: 38)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.bg))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.stroke, lineWidth: 1))
                    .onChange(of: token) { v in
                        let clean = String(v.filter { $0.isNumber }.prefix(4))
                        if clean != v { token = clean }
                        save()
                    }
            }

            ForEach(0..<5, id: \.self) { i in
                HStack(spacing: 8) {
                    Text("\(i + 1)")
                        .font(.system(size: 13))
                        .foregroundColor(Theme.sub)
                        .frame(width: 14, alignment: .leading)
                    TextField("例 13800000000（第 \(i + 1) 个，可空）", text: Binding(
                        get: { nums.indices.contains(i) ? nums[i] : "" },
                        set: { v in
                            if nums.indices.contains(i) { nums[i] = v }
                            save()
                        }
                    ))
                    .font(.system(size: 15, design: .monospaced))
                    .keyboardType(.phonePad)
                    .padding(.horizontal, 8)
                    .frame(height: 38)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.bg))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.stroke, lineWidth: 1))
                }
            }

            Text(statusText)
                .font(.system(size: 11))
                .foregroundColor(Theme.sub)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)

            Button("同步到被控端") { push() }
                .buttonStyle(GreenButtonStyle())
                .padding(.top, 2)
        }
        .onAppear { fillFromRemoteIfEmpty() }
        .onChange(of: client.remoteSmsToken) { _ in
            fillFromRemoteIfEmpty()
        }
        .onChange(of: client.remoteSmsNumbers) { _ in
            fillFromRemoteIfEmpty()
        }
    }

    // MARK: - 逻辑

    private var cleanNums: [String] {
        nums.map { SmsUtil.normalize($0) }.filter { !$0.isEmpty }
    }

    private var statusText: String {
        let base: String
        if token.count != 4 {
            base = "口令还没设好（要 4 位数字），同步不出去"
        } else if cleanNums.isEmpty {
            base = "还没填号码：被控端不会回任何短信"
        } else {
            base = "口令 \(token) · 已填 \(cleanNums.count) 个号码："
                + cleanNums.map { SmsUtil.mask($0) }.joined(separator: "、")
        }
        return client.smsAckNote.isEmpty ? base : base + "\n" + client.smsAckNote
    }

    private func save() {
        Store.shared.smsToken = token.trimmingCharacters(in: .whitespaces)
        Store.shared.smsNumbers = nums.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// 连上以后被控端会回报一份配置；本机从没配过才回填，已填的内容一律不动
    private func fillFromRemoteIfEmpty() {
        guard let remote = client.remoteSmsToken else { return }
        let localToken = Store.shared.smsToken
        if localToken.count == 4 { return }
        guard remote.count == 4 else { return }
        token = remote
        if let r = client.remoteSmsNumbers, !r.isEmpty {
            var a = r
            while a.count < 5 { a.append("") }
            nums = Array(a.prefix(5))
        }
        save()
        client.logLine("已从被控端回填短信配置：口令 \(remote)")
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
            client.logLine("「\(bad)」不像手机号，检查一下")
            return
        }
        save()
        client.smsSet(token: tk, numbers: nums)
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
