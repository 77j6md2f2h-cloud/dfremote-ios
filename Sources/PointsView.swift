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

struct MacroEditor: View {
    let points: [Point]
    let onSave: (Macro) -> Void

    @Environment(\.presentationMode) private var presentationMode
    @State private var name = "联动"
    @State private var interval = 2.0
    @State private var picked: Set<UUID> = []

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("名称")) {
                    TextField("联动名", text: $name)
                }
                Section(header: Text("间隔")) {
                    Stepper(value: $interval, in: 0.2...10, step: 0.5) {
                        Text("每步间隔 \(Double(interval), specifier: "%.1f") 秒")
                    }
                }
                Section(header: Text("选点位（按这里顺序连按）")) {
                    if points.isEmpty {
                        Text("先添加点位").foregroundColor(Theme.sub)
                    } else {
                        ForEach(points) { p in
                            Button {
                                if picked.contains(p.id) {
                                    picked.remove(p.id)
                                } else {
                                    picked.insert(p.id)
                                }
                            } label: {
                                HStack {
                                    Text(p.name).foregroundColor(.primary)
                                    Spacer()
                                    Image(systemName: picked.contains(p.id) ? "checkmark.circle.fill" : "circle")
                                        .foregroundColor(picked.contains(p.id) ? Theme.green : Theme.sub)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("新建联动")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { presentationMode.wrappedValue.dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(picked.isEmpty)
                }
            }
        }
    }

    private func save() {
        var steps: [MacroStep] = []
        for p in points where picked.contains(p.id) {
            steps.append(MacroStep(label: p.name, type: p.type, x: p.x, y: p.y,
                                   x2: p.x2, y2: p.y2, dur: p.dur))
        }
        let m = Macro(name: name.isEmpty ? "联动" : name,
                      intervalMs: Int(interval * 1000),
                      steps: steps)
        onSave(m)
        presentationMode.wrappedValue.dismiss()
    }
}
