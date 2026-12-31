import SwiftUI

/// 微信口令：短口令 + 只认谁，压成一张紧凑卡（和安卓「联动·微信」一致）。
/// 只认 3 位短口令 + 编号，长口令已去掉；
/// 只认谁点一下弹窗，一行填一个昵称/群名；边填边存本机，点顶部那颗同步才推给被控端
/// （口令、点位、联动一次性全推过去，联动卡里不再单独放同步按钮）。
struct WxCard: View {
    @ObservedObject var client: RemoteClient
    /// 顶部那颗「同步到被控端」：口令 + 点位 + 联动一起推
    var onSyncAll: () -> Void = {}

    @State private var short: String = Store.shared.wxShort
    @State private var sender: String = Store.shared.wxSender
    @State private var editingSenders = false
    @State private var draftSenders: [String] = []
    @FocusState private var focus: Bool

    private var names: [String] { Self.split(sender) }

    private static func split(_ s: String) -> [String] {
        s.split(whereSeparator: { $0 == "," || $0 == "，" || $0 == " " || $0 == "、" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private var summary: String {
        let list = names
        if list.isEmpty { return "任何人" }
        if list.count == 1 { return list[0] }
        return "\(list.count) 个：" + list.joined(separator: "、")
    }

    private var note: String {
        client.wxAckNote.isEmpty ? "改完点上面同步，被控端自动保存" : client.wxAckNote
    }

    var body: some View {
        CardView {
            SectionTitle(text: "微信口令")
            Text("被控端读微信通知里的口令执行动作")
                .font(.system(size: 10.5))
                .foregroundColor(Theme.sub)

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("短口令").font(.system(size: 9)).foregroundColor(Theme.sub)
                    TextField("例 391", text: $short)
                        .font(.system(size: 15, weight: .bold, design: .monospaced))
                        .foregroundColor(Theme.pillText)
                        .keyboardType(.numberPad)
                        .focused($focus)
                        .onChange(of: short) { v in
                            let clean = String(v.filter { $0.isNumber }.prefix(3))
                            if clean != v { short = clean }
                            save()
                        }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 9).fill(Theme.pillBg))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.stroke, lineWidth: 1))

                Button {
                    focus = false
                    draftSenders = names.isEmpty ? [""] : names
                    editingSenders = true
                } label: {
                    HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("只认谁").font(.system(size: 9)).foregroundColor(Theme.sub)
                            Text(summary)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(Theme.pillText)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(Theme.pillText)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Theme.pillBg))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.stroke, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            Text("3 位短口令 + 编号　0 解锁 · 1 主屏 · 2 返回 · 3 最近 · 4~7 滑动 · 8/9/A~H 联动 · OFF 停用")
                .font(.system(size: 9))
                .foregroundColor(Theme.sub)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                focus = false
                save()
                onSyncAll()
            } label: {
                Text("同步到被控端（口令 + 点位 + 联动）")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.green))
            }
            .buttonStyle(.plain)

            Text(note)
                .font(.system(size: 11))
                .foregroundColor(note.hasPrefix("✗") ? Theme.red : Theme.ink)
                .fixedSize(horizontal: false, vertical: true)

            if client.connected && !client.remoteWxAccess {
                Text("提示：被控端还没给「通知使用权」，去被控端点「本机授权」里的「微信通知」。")
                    .font(.system(size: 11))
                    .foregroundColor(Theme.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { fillFromRemoteIfEmpty() }
        .sheet(isPresented: $editingSenders) {
            SenderEditor(names: $draftSenders) {
                sender = draftSenders
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                    .joined(separator: ",")
                save()
            }
        }
    }

    private func save() {
        Store.shared.wxShort = short.trimmingCharacters(in: .whitespaces)
        Store.shared.wxSender = sender.trimmingCharacters(in: .whitespaces)
    }

    /// 本机没填过才拿被控端的回填
    private func fillFromRemoteIfEmpty() {
        guard sender.isEmpty && short.isEmpty else { return }
        if !client.remoteWxShort.isEmpty { short = client.remoteWxShort }
        if !client.remoteWxSender.isEmpty { sender = client.remoteWxSender }
        save()
    }

    /// 单发一次微信口令（顶部那颗同步会再走这条路）
    func pushWx() {
        let sc = short.trimmingCharacters(in: .whitespaces)
        guard sc.count == 3 && sc.allSatisfy({ $0.isNumber }) else {
            client.logLine("微信短口令要 3 位数字，先填好再同步")
            return
        }
        save()
        _ = client.wxSet(token: "", short: sc, sender: names.joined(separator: ","))
    }
}

/// 只认谁：一行填一个微信昵称/群名，可以加行、删行
struct SenderEditor: View {
    @Binding var names: [String]
    var onDone: () -> Void = {}

    @Environment(\.presentationMode) private var presentationMode

    var body: some View {
        NavigationView {
            List {
                Section(header: Text("一行一个微信昵称或群名，留空=任何人")) {
                    ForEach(names.indices, id: \.self) { i in
                        TextField("昵称 / 群名", text: Binding(
                            get: { names.indices.contains(i) ? names[i] : "" },
                            set: { v in if names.indices.contains(i) { names[i] = v } }
                        ))
                        .font(.system(size: 15))
                    }
                    .onDelete { idx in names.remove(atOffsets: idx) }

                    Button {
                        if names.count < 8 { names.append("") }
                    } label: {
                        Text("＋ 再加一个")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Theme.pillText)
                    }
                }
            }
            .navigationTitle("只认谁")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { presentationMode.wrappedValue.dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onDone()
                        presentationMode.wrappedValue.dismiss()
                    }
                }
            }
        }
    }
}
