import SwiftUI

struct PointsView: View {
    @ObservedObject var client: RemoteClient

    @State private var points: [Point] = Store.shared.points
    @State private var macros: [Macro] = Store.shared.macros
    @State private var editing: Point? = nil
    @State private var isNew = false
    @State private var makingMacro = false

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                systemCard
                pointsCard
                macroCard
                Spacer(minLength: 20)
            }
            .padding(12)
        }
        .sheet(item: $editing) { p in
            let asNew = isNew
            PointEditor(original: p, isNew: asNew) { saved in
                apply(saved, asNew: asNew)
            }
        }
        .onAppear {
            points = Store.shared.points
            macros = Store.shared.macros
        }
        .sheet(isPresented: $makingMacro) {
            MacroEditor(points: points) { m in
                var list = macros
                list.append(m)
                macros = list
                Store.shared.macros = list
            }
        }
    }

    // MARK: 系统动作

    private var systemCard: some View {
        CardView {
            SectionTitle(text: "系统动作")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ChipView(title: "↑ 上滑") { client.swipe(0.5, 0.72, 0.5, 0.26) }
                ChipView(title: "↓ 下滑") { client.swipe(0.5, 0.28, 0.5, 0.74) }
                ChipView(title: "← 左滑") { client.swipe(0.84, 0.5, 0.18, 0.5) }
                ChipView(title: "右滑 →") { client.swipe(0.16, 0.5, 0.82, 0.5) }
                ChipView(title: "⌂ 主屏") { client.global("home") }
                ChipView(title: "↩ 返回") { client.global("back") }
                ChipView(title: "▢ 最近") { client.global("recents") }
                ChipView(title: "唤醒解锁") { client.unlock() }
                ChipView(title: "抓一张") { client.shot(preview: false) }
            }
        }
    }

    // MARK: 我的点位

    private var pointsCard: some View {
        CardView {
            HStack {
                SectionTitle(text: "我的点位")
                Spacer()
                Button {
                    isNew = true
                    editing = Point()
                } label: {
                    Text("＋ 添加")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Theme.pillText)
                }
            }

            if points.isEmpty {
                Text("还没有点位。可以点下面的「＋ 添加」手填 0~1 坐标，也可以回「开始」页开「取点」，直接在画面上点或拖一下就存一个点位。")
                    .font(.system(size: 11.5))
                    .foregroundColor(Theme.sub)
            } else {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(points) { point in
                        ChipView(title: point.name) {
                            send(point)
                        }
                        .contextMenu {
                            Button("发送一次") { send(point) }
                            Button("编辑") {
                                isNew = false
                                editing = point
                            }
                            Button("删除", role: .destructive) {
                                remove(point)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: 联动

    private var macroCard: some View {
        CardView {
            HStack {
                SectionTitle(text: "联动（多个点位按顺序自动连按）")
                Spacer()
                Button {
                    makingMacro = true
                } label: {
                    Text("＋ 新建")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Theme.pillText)
                }
            }
            if macros.isEmpty {
                Text("还没有联动。新建一个，把几个点位串起来自动连按。")
                    .font(.system(size: 11.5))
                    .foregroundColor(Theme.sub)
            } else {
                ForEach(macros) { m in
                    Button {
                        client.playMacro(m)
                    } label: {
                        HStack {
                            Text(m.name)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(Theme.pillText)
                            Spacer()
                            Text("\(m.steps.count) 步 · 间隔 \(Double(m.intervalMs) / 1000, specifier: "%.1f") 秒")
                                .font(.system(size: 11))
                                .foregroundColor(Theme.sub)
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 42)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.pillBg))
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("立即执行") { client.playMacro(m) }
                        Button("删除", role: .destructive) {
                            removeMacro(m)
                        }
                    }
                }
            }
        }
    }

    private func send(_ p: Point) {
        switch p.type {
        case "swipe":
            client.swipe(p.x, p.y, p.x2, p.y2, dur: p.dur)
        case "longpress":
            client.tap(x: p.x, y: p.y, dur: max(p.dur, 800), long: true)
        default:
            client.tap(x: p.x, y: p.y, dur: p.dur)
        }
    }

    /// 注意：参数不能叫 isNew，会和 @State isNew 撞名，函数里赋值就变成给 let 赋值
    private func apply(_ p: Point, asNew added: Bool) {
        var list = points
        if added || !list.contains(where: { $0.id == p.id }) {
            list.append(p)
        } else if let i = list.firstIndex(where: { $0.id == p.id }) {
            list[i] = p
        }
        points = list
        Store.shared.points = list
        self.isNew = false
        self.editing = nil
    }

    private func remove(_ p: Point) {
        var list = points
        list.removeAll { $0.id == p.id }
        points = list
        Store.shared.points = list
    }

    private func removeMacro(_ m: Macro) {
        var list = macros
        list.removeAll { $0.id == m.id }
        macros = list
        Store.shared.macros = list
    }
}

// MARK: - 点位编辑

struct PointEditor: View {
    let original: Point
    let isNew: Bool
    let onSave: (Point) -> Void

    @Environment(\.presentationMode) private var presentationMode
    @State private var name: String = ""
    @State private var type: String = "tap"
    @State private var xText = "0.5"
    @State private var yText = "0.5"
    @State private var x2Text = "0.5"
    @State private var y2Text = "0.5"
    @State private var durText = "60"

    private let types = [("tap", "点击"), ("longpress", "长按"), ("swipe", "滑动")]

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("名称")) {
                    TextField("点位名", text: $name)
                }
                Section(header: Text("动作")) {
                    Picker("类型", selection: $type) {
                        ForEach(types.indices, id: \.self) { i in
                            Text(types[i].1).tag(types[i].0)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                Section(header: Text("坐标（0~1，左上角是 0,0）")) {
                    HStack {
                        Text("X")
                        TextField("0.5", text: $xText).keyboardType(.decimalPad)
                        Text("Y")
                        TextField("0.5", text: $yText).keyboardType(.decimalPad)
                    }
                    if type == "swipe" {
                        HStack {
                            Text("到 X")
                            TextField("0.5", text: $x2Text).keyboardType(.decimalPad)
                            Text("Y")
                            TextField("0.5", text: $y2Text).keyboardType(.decimalPad)
                        }
                    }
                    HStack {
                        Text("时长 ms")
                        TextField("60", text: $durText).keyboardType(.numberPad)
                    }
                }
            }
            .navigationTitle(isNew ? "新增点位" : "编辑点位")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { presentationMode.wrappedValue.dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                }
            }
            .onAppear {
                name = original.name
                type = original.type
                xText = String(format: "%.3f", original.x)
                yText = String(format: "%.3f", original.y)
                x2Text = String(format: "%.3f", original.x2)
                y2Text = String(format: "%.3f", original.y2)
                durText = "\(original.dur)"
            }
        }
    }

    private func save() {
        var p = original
        p.name = name.isEmpty ? "未命名" : name
        p.type = type
        p.x = clamp(Double(xText) ?? 0.5)
        p.y = clamp(Double(yText) ?? 0.5)
        p.x2 = clamp(Double(x2Text) ?? 0.5)
        p.y2 = clamp(Double(y2Text) ?? 0.5)
        p.dur = max(Int(durText) ?? 60, 20)
        onSave(p)
        presentationMode.wrappedValue.dismiss()
    }

    private func clamp(_ v: Double) -> Double {
        min(max(v, 0), 1)
    }
}

// MARK: - 联动编辑

/// 新建 / 编辑联动：系统动作和点位都能往步骤列表里加，步骤按点的先后顺序执行，可以上下移动和删除。
struct MacroEditor: View {
    var original: Macro? = nil
    let points: [Point]
    /// 别的联动已经占掉的号码牌（大写），避免重复
    var takenSlots: [String] = []
    let onSave: (Macro) -> Void

    @Environment(\.presentationMode) private var presentationMode
    @State private var name = "联动"
    @State private var slot = ""
    @State private var interval = 2.0
    @State private var steps: [MacroStep] = []
    @State private var loaded = false

    private struct SysAct {
        let title: String
        let make: () -> MacroStep
    }

    private var sysActs: [SysAct] {
        [
            SysAct(title: "↑ 上滑") { MacroStep(label: "上滑", type: "swipe", x: 0.5, y: 0.72, x2: 0.5, y2: 0.26, dur: 260) },
            SysAct(title: "↓ 下滑") { MacroStep(label: "下滑", type: "swipe", x: 0.5, y: 0.28, x2: 0.5, y2: 0.74, dur: 260) },
            SysAct(title: "← 左滑") { MacroStep(label: "左滑", type: "swipe", x: 0.84, y: 0.5, x2: 0.18, y2: 0.5, dur: 260) },
            SysAct(title: "右滑 →") { MacroStep(label: "右滑", type: "swipe", x: 0.16, y: 0.5, x2: 0.82, y2: 0.5, dur: 260) },
            SysAct(title: "⌂ 主屏") { MacroStep(label: "主屏", type: "home") },
            SysAct(title: "↩ 返回") { MacroStep(label: "返回", type: "back") },
            SysAct(title: "▢ 最近") { MacroStep(label: "最近", type: "recents") }
        ]
    }

    private let chipCols = Array(repeating: GridItem(.flexible(), spacing: 4), count: 4)

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                Text("步骤 · 按顺序执行")
                    .font(.system(size: 11))
                    .foregroundColor(Theme.sub)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.top, 8)

                ScrollView {
                    VStack(spacing: 0) {
                        if steps.isEmpty {
                            Text("还没有步骤。下面点动作或点位，就按点的顺序排进来。")
                                .font(.system(size: 12))
                                .foregroundColor(Theme.sub)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 4)
                        } else {
                            ForEach(Array(steps.enumerated()), id: \.offset) { idx, st in
                                HStack(spacing: 3) {
                                    Text("\(idx + 1). \(st.label.isEmpty ? st.type : st.label)")
                                        .font(.system(size: 12))
                                        .foregroundColor(Color(red: 0.11, green: 0.13, blue: 0.11))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    Button(action: { moveUp(idx) }) {
                                        Image(systemName: "chevron.up")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundColor(idx == 0 ? Theme.stroke : Theme.pillText)
                                            .frame(width: 30, height: 28)
                                            .background(RoundedRectangle(cornerRadius: 6).fill(Theme.pillBg))
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(idx == 0)
                                    Button(action: { moveDown(idx) }) {
                                        Image(systemName: "chevron.down")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundColor(idx == steps.count - 1 ? Theme.stroke : Theme.pillText)
                                            .frame(width: 30, height: 28)
                                            .background(RoundedRectangle(cornerRadius: 6).fill(Theme.pillBg))
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(idx == steps.count - 1)
                                    Button(action: { steps.remove(at: idx) }) {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundColor(Color(red: 0.70, green: 0.15, blue: 0.12))
                                            .frame(width: 30, height: 28)
                                            .background(RoundedRectangle(cornerRadius: 6).fill(Theme.pillBg))
                                    }
                                    .buttonStyle(.plain)
                                }
                                .frame(height: 30)
                                if idx < steps.count - 1 {
                                    Divider().background(Theme.stroke)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider()

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .bottom, spacing: 6) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("联动名称").font(.system(size: 10)).foregroundColor(Theme.sub)
                            TextField("联动名", text: $name)
                                .font(.system(size: 14))
                                .textFieldStyle(.roundedBorder)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("号码牌 A~H").font(.system(size: 10)).foregroundColor(Theme.sub)
                            TextField("", text: $slot)
                                .font(.system(size: 14))
                                .textFieldStyle(.roundedBorder)
                                .textInputAutocapitalization(.characters)
                                .autocorrectionDisabled()
                                .onChange(of: slot) { v in
                                    let clean = String(v.uppercased().filter { $0 >= "A" && $0 <= "H" }.prefix(1))
                                    if clean != v { slot = clean }
                                }
                        }
                        .frame(width: 74)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("间隔（秒）").font(.system(size: 10)).foregroundColor(Theme.sub)
                            HStack(spacing: 4) {
                                Button(action: { interval = min(10, max(1, interval - 0.5)) }) {
                                    Text("−").font(.system(size: 16))
                                        .foregroundColor(Theme.pillText)
                                        .frame(width: 34, height: 32)
                                        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.pillBg))
                                }
                                .buttonStyle(.plain)
                                Text(String(format: "%.1f", interval))
                                    .font(.system(size: 13))
                                    .foregroundColor(Color(red: 0.11, green: 0.13, blue: 0.11))
                                    .frame(maxWidth: .infinity, minHeight: 32)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(.systemBackground)))
                                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.stroke, lineWidth: 1))
                                Button(action: { interval = min(10, max(1, interval + 0.5)) }) {
                                    Text("+").font(.system(size: 16))
                                        .foregroundColor(Theme.pillText)
                                        .frame(width: 34, height: 32)
                                        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.pillBg))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .frame(width: 118)
                    }

                    if slotConflict {
                        Text(slotNote)
                            .font(.system(size: 10))
                            .foregroundColor(Color(red: 0.70, green: 0.15, blue: 0.12))
                    }

                    Text("系统动作 · 点一下加到最后")
                        .font(.system(size: 11)).foregroundColor(Theme.sub).padding(.top, 2)
                    LazyVGrid(columns: chipCols, spacing: 4) {
                        ForEach(sysActs, id: \.title) { act in
                            Button { steps.append(act.make()) } label: {
                                Text(act.title)
                                    .font(.system(size: 11, weight: .semibold))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                    .frame(maxWidth: .infinity, minHeight: 30)
                                    .background(RoundedRectangle(cornerRadius: 7).fill(Theme.pillBg))
                                    .foregroundColor(Theme.pillText)
                                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(Theme.stroke, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if !points.isEmpty {
                        Text("我的点位 · 点一下加到最后")
                            .font(.system(size: 11)).foregroundColor(Theme.sub).padding(.top, 2)
                        LazyVGrid(columns: chipCols, spacing: 4) {
                            ForEach(points) { p in
                                Button {
                                    steps.append(MacroStep(label: p.name, type: p.type, x: p.x, y: p.y,
                                                           x2: p.x2, y2: p.y2, dur: p.dur))
                                } label: {
                                    Text(p.name)
                                        .font(.system(size: 11, weight: .semibold))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                        .frame(maxWidth: .infinity, minHeight: 30)
                                        .background(RoundedRectangle(cornerRadius: 7).fill(Color(.systemBackground)))
                                        .foregroundColor(Theme.pillText)
                                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Theme.stroke, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 6)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle(original == nil ? "新建联动" : "编辑联动")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { presentationMode.wrappedValue.dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(steps.isEmpty || slotConflict)
                }
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let m = original {
                name = m.name
                slot = m.slotUp
                interval = min(10, max(1, Double(m.intervalMs) / 1000.0))
                steps = m.steps
            }
        }
    }

    /// 号码牌说明：冲突了就红字提示，并挡住保存
    private var slotNote: String {
        if slot.isEmpty { return "A~H 一个字母。微信发这个字母就执行这条联动，留空则不占号。" }
        if takenSlots.contains(slot) { return "号码牌 \(slot) 已经被别的联动占用了，换一个。" }
        return "微信发 \(slot) 会执行这条联动。"
    }

    private var slotConflict: Bool { !slot.isEmpty && takenSlots.contains(slot) }

    private func moveUp(_ i: Int) {
        guard i > 0, i < steps.count else { return }
        steps.swapAt(i, i - 1)
    }

    private func moveDown(_ i: Int) {
        guard i >= 0, i < steps.count - 1 else { return }
        steps.swapAt(i, i + 1)
    }

    private func save() {
        let m = Macro(id: original?.id ?? UUID(),
                      name: name.isEmpty ? "联动" : name,
                      slot: slot.isEmpty ? nil : slot,
                      intervalMs: Int(interval * 1000),
                      inRadial: original?.inRadial,
                      steps: steps)
        onSave(m)
        presentationMode.wrappedValue.dismiss()
    }
}
