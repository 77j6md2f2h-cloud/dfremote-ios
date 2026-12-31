import Foundation
import Combine
import Network
import UIKit

/// 遥控端网络链路：TCP + 一行一个 JSON，协议和安卓端完全一致。
///
/// 连接串里可能有多个 IPv6 地址，只有一部分被运营商做了路由，
/// 所以所有地址同时试，谁先握手成功用谁。
final class RemoteClient: ObservableObject {

    static let shared = RemoteClient()

    @Published private(set) var connected = false
    @Published private(set) var statusText = "未连接"
    @Published private(set) var hostText = ""
    @Published private(set) var wifiHoldOn = false
    @Published private(set) var wifiRemain = 0
    @Published private(set) var captureOK = true
    /// 静音仓当前真实状态（被控端连上后推过来）：mute/gray/graysync/wx1/sync1/wx2/sync2
    @Published private(set) var quietState: [String: Bool] = [:]
    /// 同步短信配置的结果说明，显示在短信卡片状态行
    @Published private(set) var smsAckNote = ""
    /// 「同步微信指令」的回执说明
    @Published private(set) var wxAckNote = ""
    /// 被控端现有的微信口令（只用于首次回填）
    @Published private(set) var remoteWxToken = ""
    @Published private(set) var remoteWxShort = ""
    @Published private(set) var remoteWxSender = ""
    @Published private(set) var remoteWxAccess = false
    private var wxPendingId = -1
    /// 被控端当前存的短信配置（连上后自动拉一次）
    @Published private(set) var remoteSmsToken: String?
    @Published private(set) var remoteSmsNumbers: [String]?
    @Published var image: UIImage?
    /// 每收到一帧就 +1，界面上用来判断画面有没有在动
    @Published private(set) var frameSeq = 0
    @Published var logLines: [String] = []

    private let queue = DispatchQueue(label: "dfremote.net")
    private var conn: NWConnection?
    private var authed = false
    private var connecting = false
    private var code = ""
    private var hostName = ""
    private var buffer = Data()
    private var lastRecv = Date()
    private var seq = 0
    private let seqLock = NSLock()
    private var shots: [Int: ShotBuf] = [:]

    // 连接层：和安卓一样「多条地址竞速认证」，谁先认证通过用谁
    private final class Probe {
        let conn: NWConnection
        let host: String
        var buf = Data()
        init(conn: NWConnection, host: String) {
            self.conn = conn
            self.host = host
        }
    }
    private var probes: [Probe] = []
    private var pendingEndpoints: [(String, UInt16)] = []
    private var roundTimer: DispatchWorkItem?
    private var reconnectTimer: DispatchWorkItem?
    private var roundNo = 0
    private var manualClose = false
    private var reconnectTries = 0
    private var sessionGen = 0
    private let lastGoodKey = "last_good_host"

    private struct ShotBuf {
        var total: Int
        var parts: [String?]
        var auto: Bool
        var preview: Bool
    }

    private init() {}

    // MARK: - 连接

    func connect(payload: ConnPayload) {
        if let e = payload.error {
            logLine(e)
            return
        }
        connect(endpoints: payload.endpoints, code: payload.code)
    }

    func connect(endpoints: [(String, UInt16)], code: String) {
        teardown()
        reconnectTimer?.cancel()
        reconnectTimer = nil
        manualClose = false
        reconnectTries = 0
        guard !endpoints.isEmpty else {
            logLine("没有可用的地址")
            return
        }
        self.code = code
        // 上次连上的地址排最前，先试它
        let good = UserDefaults.standard.string(forKey: lastGoodKey) ?? ""
        pendingEndpoints = endpoints.sorted { a, b in
            (a.0 == good ? 0 : 1) < (b.0 == good ? 0 : 1)
        }
        roundNo = 0
        startRound()
    }

    /// 一轮 = 所有候选地址同时连、各自认证，谁先回 ok 用谁
    private func startRound() {
        roundNo += 1
        roundTimer?.cancel()
        roundTimer = nil
        for p in probes { p.conn.cancel() }
        probes.removeAll()
        authed = false
        connecting = true
        buffer.removeAll()

        let n = pendingEndpoints.count
        if roundNo == 1 {
            setStatus("正在连接 \(n) 个地址…")
            logLine("正在连接 \(n) 个地址…")
        } else {
            setStatus("第 \(roundNo) 轮重试…")
            logLine("第 \(roundNo) 轮重试 \(n) 个地址…")
        }

        for (host, port) in pendingEndpoints {
            guard let p = NWEndpoint.Port(rawValue: port) else { continue }
            let c = NWConnection(host: NWEndpoint.Host(host), port: p, using: .tcp)
            let probe = Probe(conn: c, host: host)
            probes.append(probe)
            c.stateUpdateHandler = { [weak self] state in
                guard let self = self else { return }
                switch state {
                case .ready:
                    self.authOn(probe)
                case .failed(let err):
                    self.logLine("地址 \(host) 连不上：\(err.localizedDescription)")
                default:
                    break
                }
            }
            c.start(queue: queue)
            // 单条 4 秒：这条没认证成功就丢掉，不拖累别的地址
            queue.asyncAfter(deadline: .now() + 4) { [weak self] in
                guard let self = self, !self.authed else { return }
                probe.conn.cancel()
            }
        }

        let t = DispatchWorkItem { [weak self] in self?.roundFailed() }
        roundTimer = t
        queue.asyncAfter(deadline: .now() + 5, execute: t)
    }

    /// 连上了就立刻发配对码，不等别的地址
    private func authOn(_ probe: Probe) {
        guard !authed else {
            probe.conn.cancel()
            return
        }
        if !sendRaw(probe.conn, ["cmd": "auth", "code": code]) {
            probe.conn.cancel()
            return
        }
        readAuth(probe)
    }

    private func readAuth(_ probe: Probe) {
        probe.conn.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, complete, error in
            guard let self = self else { return }
            if let d = data, !d.isEmpty {
                probe.buf.append(d)
                while let idx = probe.buf.firstIndex(of: 0x0A) {
                    let line = Data(probe.buf.prefix(upTo: idx))
                    probe.buf.removeSubrange(probe.buf.startIndex...idx)
                    guard !line.isEmpty else { continue }
                    guard let obj = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { continue }
                    guard (obj["cmd"] as? String) == "auth" else { continue }
                    if (obj["ok"] as? Bool) == true {
                        self.win(probe)
                    } else {
                        // 配对码不对，换哪条地址都一样，直接停
                        self.logLine("被控端拒绝了：\((obj["msg"] as? String) ?? "配对码不对")")
                        self.teardown()
                        self.setConnected(false)
                        self.setStatus("连接失败")
                    }
                    return
                }
            }
            if error != nil || complete {
                probe.conn.cancel()
                return
            }
            if self.authed { return }
            self.readAuth(probe)
        }
    }

    /// 第一个认证通过的地址胜出，其余立刻关掉
    private func win(_ probe: Probe) {
        guard conn == nil, !authed else {
            probe.conn.cancel()
            return
        }
        authed = true
        connecting = false
        roundNo = 0
        reconnectTries = 0
        roundTimer?.cancel()
        roundTimer = nil
        conn = probe.conn
        hostName = probe.host
        UserDefaults.standard.set(probe.host, forKey: lastGoodKey)
        for p in probes where p !== probe { p.conn.cancel() }
        probes.removeAll()

        // 认证回执后面可能已经跟了数据，接过来
        buffer = probe.buf
        probe.buf.removeAll()

        let shown = hostName
        DispatchQueue.main.async { self.hostText = shown }
        setConnected(true)
        logLine("已连上 \(shown)，配对码核对通过")
        drain()
        sessionGen += 1
        receiveLoop(probe.conn, gen: sessionGen)
        startBeat(gen: sessionGen)
        smsGet()
        wxGet()
    }

    /// 这一轮没戏：没连上就再来一轮，最多 3 轮
    private func roundFailed() {
        guard !authed else { return }
        for p in probes { p.conn.cancel() }
        probes.removeAll()
        if roundNo < 3 {
            logLine("这一轮没连上，1 秒后自动重试")
            queue.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let self = self, !self.authed, !self.manualClose else { return }
                self.startRound()
            }
            return
        }
        connecting = false
        setConnected(false)
        setStatus("连接失败")
        logLine("3 轮都没连上：被控端可能没开网络监听，或地址变了（重新复制一次连接串）")
    }

    private func receiveLoop(_ c: NWConnection, gen: Int) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, complete, error in
            guard let self = self, self.sessionGen == gen else { return }
            if let d = data, !d.isEmpty {
                self.lastRecv = Date()
                self.buffer.append(d)
                self.drain()
            }
            if error != nil || complete {
                self.sessionDropped()
                return
            }
            self.receiveLoop(c, gen: gen)
        }
    }

    /// 已连上的会话断了：断线原因写日志，然后自动重连
    private func sessionDropped() {
        let wasAuth = authed
        teardown()
        setConnected(false)
        guard wasAuth else { return }
        logLine("连接已断开")
        if !manualClose { scheduleReconnect() }
    }

    private func scheduleReconnect() {
        guard !manualClose, !pendingEndpoints.isEmpty, reconnectTries < 6 else {
            setStatus("未连接")
            logLine("自动重连没成功，点一下「连接」手动再试")
            return
        }
        reconnectTries += 1
        setStatus("已断开，2 秒后自动重连（第 \(reconnectTries) 次）")
        logLine("2 秒后自动重连（第 \(reconnectTries) 次）")
        let t = DispatchWorkItem { [weak self] in
            guard let self = self, !self.authed, !self.manualClose else { return }
            self.roundNo = 0
            self.startRound()
        }
        reconnectTimer?.cancel()
        reconnectTimer = t
        queue.asyncAfter(deadline: .now() + 2, execute: t)
    }

    private func drain() {
        while let idx = buffer.firstIndex(of: 0x0A) {
            let line = Data(buffer.prefix(upTo: idx))
            buffer.removeSubrange(buffer.startIndex...idx)
            guard !line.isEmpty else { continue }
            if let obj = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] {
                handle(obj)
            } else if let text = String(data: line, encoding: .utf8) {
                logLine("收到非 JSON：\(text)")
            }
        }
    }

    private func handle(_ obj: [String: Any]) {
        guard authed else { return }

        guard let cmd = obj["cmd"] as? String else { return }
        switch cmd {
        case "pong":
            break
        case "ack":
            let ok = (obj["ok"] as? Bool) ?? false
            if obj["smsauth"] != nil || obj["smsready"] != nil {
                // 这是「同步短信指令」的回执，单独说清楚
                let auth = (obj["smsauth"] as? Bool) ?? false
                let ready = (obj["smsready"] as? Bool) ?? false
                let note = ok
                    ? "✓ 被控端已保存（短信权限：\(auth ? "有" : "没有")，回信就绪：\(ready ? "是" : "否")）"
                    : "✗ 被控端拒绝：口令要 4 位数字"
                DispatchQueue.main.async { self.smsAckNote = note }
                logLine(note)
                if !auth {
                    logLine("提示：被控端还没给短信权限，去被控端点「本机授权」里的「短信」")
                }
                break
            }
            if let wid = obj["id"] as? Int, wid == wxPendingId {
                wxPendingId = -1
                let note = ok ? "✓ 被控端已保存微信口令" : "✗ 被控端拒绝：长口令 3~8 位、短口令 3 位数字"
                DispatchQueue.main.async { self.wxAckNote = note }
                logLine(note)
                break
            }
            logLine(ok ? "✓ 指令执行成功" : "✗ 执行失败（无障碍没开，或被系统拒绝）")
            if let hold = obj["hold"] as? Bool {
                setWifi(hold, remain: (obj["remain"] as? Int) ?? 0)
            }
            if let cap = obj["capture"] as? Bool { setCapture(cap) }
            if let msg = obj["msg"] as? String, !msg.isEmpty { logLine(msg) }
        case "wxinfo":
            let tk = (obj["token"] as? String) ?? ""
            let sc = (obj["short"] as? String) ?? ""
            let who = (obj["sender"] as? String) ?? ""
            let access = (obj["access"] as? Bool) ?? false
            DispatchQueue.main.async {
                self.remoteWxToken = tk
                self.remoteWxShort = sc
                self.remoteWxSender = who
                self.remoteWxAccess = access
            }
            logLine("被控端现有微信口令：已" + (sc.isEmpty ? "未设置" : "设置") +
                    "、只认 " + (who.isEmpty ? "任何人" : "\(who.split(whereSeparator: { $0 == "," || $0 == "，" || $0 == " " }).count) 人") +
                    (access ? "、通知使用权已给" : "、通知使用权没给"))
        case "smsinfo":
            let tk = (obj["token"] as? String) ?? ""
            let arr = (obj["numbers"] as? [String]) ?? []
            let ready = (obj["ready"] as? Bool) ?? false
            let access = (obj["access"] as? Bool) ?? false
            DispatchQueue.main.async {
                self.remoteSmsToken = tk
                self.remoteSmsNumbers = arr
            }
            logLine("被控端现有短信口令：已" + (tk.count == 4 ? "设置" : "未设置") +
                    "、号码 \(arr.filter { !$0.isEmpty }.count) 个" +
                    (access ? "、短信权限已给" : "、短信权限没给"))
            _ = ready
        case "state":
            if let cap = obj["capture"] as? Bool { setCapture(cap) }
            if let q = obj["quiet"] as? [String: Any] {
                applyQuiet(q)
            }
        case "shot_begin":
            let id = (obj["id"] as? Int) ?? 0
            let total = max((obj["total"] as? Int) ?? 0, 0)
            let preview = (obj["preview"] as? Bool) ?? false
            let auto = (obj["auto"] as? Bool) ?? false
            shots[id] = ShotBuf(total: total,
                                parts: [String?](repeating: nil, count: total),
                                auto: auto, preview: preview)
            if !preview && !auto {
                logLine("收到画面：\((obj["w"] as? Int) ?? 0)×\((obj["h"] as? Int) ?? 0)，\(total) 片")
            }
        case "shot_data":
            let id = (obj["id"] as? Int) ?? 0
            let index = (obj["seq"] as? Int) ?? -1
            guard var b = shots[id], index >= 0, index < b.parts.count else { return }
            b.parts[index] = obj["data"] as? String
            shots[id] = b
        case "shot_end":
            let id = (obj["id"] as? Int) ?? 0
            guard let b = shots.removeValue(forKey: id) else {
                logLine("画面数据缺失")
                return
            }
            guard !b.parts.contains(where: { $0 == nil }) else {
                logLine("画面有缺片，丢弃这一帧")
                return
            }
            let joined = b.parts.compactMap { $0 }.joined()
            guard let data = Data(base64Encoded: joined), let img = UIImage(data: data) else {
                logLine("画面解码失败")
                return
            }
            DispatchQueue.main.async {
                self.image = img
                self.frameSeq += 1
            }
            if !b.auto && !b.preview {
                logLine("画面已收齐 \(Int(img.size.width))×\(Int(img.size.height))")
            }
        case "error":
            logLine("被控端报错：\((obj["msg"] as? String) ?? "")")
        default:
            break
        }
    }

    private func startBeat(gen: Int) {
        let w = DispatchWorkItem { [weak self] in
            guard let self = self, self.authed, self.sessionGen == gen else { return }
            if Date().timeIntervalSince(self.lastRecv) > 12 {
                self.logLine("心跳超时")
                self.sessionDropped()
                return
            }
            self.send(["cmd": "ping"])
            self.queue.asyncAfter(deadline: .now() + 4) { [weak self] in self?.startBeat(gen: gen) }
        }
        queue.asyncAfter(deadline: .now() + 4, execute: w)
    }

    func disconnect() {
        manualClose = true
        reconnectTimer?.cancel()
        reconnectTimer = nil
        let was = authed || connecting
        teardown()
        setConnected(false)
        setStatus("未连接")
        if was { logLine("连接已断开") }
    }

    private func teardown() {
        sessionGen += 1
        authed = false
        connecting = false
        roundTimer?.cancel()
        roundTimer = nil
        for p in probes { p.conn.cancel() }
        probes.removeAll()
        conn?.cancel()
        conn = nil
        buffer.removeAll()
        shots.removeAll()
    }

    // MARK: - 发送

    @discardableResult
    func send(_ obj: [String: Any]) -> Bool {
        guard let c = conn, authed else { return false }
        return sendRaw(c, obj)
    }

    private func sendRaw(_ c: NWConnection, _ obj: [String: Any]) -> Bool {
        guard let data = try? JSONSerialization.data(withJSONObject: obj),
              let text = String(data: data, encoding: .utf8),
              let out = (text + "\n").data(using: .utf8) else { return false }
        c.send(content: out, completion: .contentProcessed { [weak self] error in
            if let error = error {
                self?.logLine("发送失败：\(error.localizedDescription)")
            }
        })
        return true
    }

    private func nextId() -> Int {
        seqLock.lock()
        defer { seqLock.unlock() }
        seq += 1
        return seq
    }

    // MARK: - 指令

    func tap(x: Double, y: Double, dur: Int = 60, long: Bool = false) {
        let obj: [String: Any] = [
            "cmd": long ? "longpress" : "tap",
            "x": x, "y": y, "dur": long ? max(dur, 500) : dur,
            "id": nextId()
        ]
        if !send(obj) { logLine("还没连上，发不出去") }
    }

    func swipe(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, dur: Int = 300) {
        let obj: [String: Any] = [
            "cmd": "swipe", "x1": x1, "y1": y1, "x2": x2, "y2": y2,
            "dur": dur, "id": nextId()
        ]
        if !send(obj) { logLine("还没连上，发不出去") }
    }

    func global(_ name: String) {
        if !send(["cmd": name, "id": nextId()]) { logLine("还没连上，发不出去") }
    }

    /// 本机在口令库里的名字：iOS + 设备名，被控端按它分档
    var devTag: String {
        let n = UIDevice.current.name.trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? "iOS 控制端" : "iOS \(n)"
    }

    /// 把口令和号码同步到被控端。返回是否成功写出去
    @discardableResult
    func smsSet(token: String, numbers: [String]) -> Bool {
        let arr = numbers.map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let id = nextId()
        let ok = send([
            "cmd": "smsset",
            "id": id,
            "dev": devTag,
            "token": token,
            "numbers": arr
        ])
        if !ok {
            DispatchQueue.main.async { self.smsAckNote = "✗ 发送失败：先连上被控端" }
            logLine("同步短信指令失败：还没连上")
            return false
        }
        DispatchQueue.main.async { self.smsAckNote = "已发给被控端，等确认…" }
        logLine("短信口令已下发（\(token.isEmpty ? "未设" : "已设")）· \(arr.count) 个号码")
        return true
    }

    /// 把微信口令同步到被控端
    @discardableResult
    func wxSet(token: String, short: String, sender: String) -> Bool {
        let id = nextId()
        wxPendingId = id
        let ok = send([
            "cmd": "wxset",
            "id": id,
            "dev": devTag,
            "token": token,
            "short": short,
            "sender": sender
        ])
        if !ok {
            wxPendingId = -1
            DispatchQueue.main.async { self.wxAckNote = "✗ 发送失败：先连上被控端" }
            logLine("同步微信指令失败：还没连上")
            return false
        }
        DispatchQueue.main.async { self.wxAckNote = "已发给被控端，等确认…" }
        logLine("微信口令已下发（已设）· 只认 " + (sender.isEmpty ? "任何人" : "\(sender.split(whereSeparator: { $0 == "," || $0 == "，" || $0 == " " }).count) 人"))
        return true
    }

    /// 读被控端现在存的口令
    func wxGet() {
        if send(["cmd": "wxget", "id": nextId(), "dev": devTag]) {
            logLine("正在读取被控端的微信口令…")
        }
    }

    /// 被控端推来的静音仓真实状态：只刷新本机显示，绝不回发，避免两端来回打环
    private func applyQuiet(_ raw: [String: Any]) {
        var q: [String: Bool] = [:]
        for (k, v) in raw {
            if let b = v as? Bool { q[k] = b }
            else if let n = v as? Int { q[k] = (n != 0) }
        }
        guard !q.isEmpty else { return }
        DispatchQueue.main.async { self.quietState = q }
        let onOff = { (b: Bool?) in b == nil ? "?" : (b! ? "开" : "关") }
        logLine("已按静音仓真实状态刷新：静音 " + onOff(q["mute"]) +
                "、微信1 " + onOff(q["wx1"]) + "、微信2 " + onOff(q["wx2"]))
    }

    /// 远程控制本机静音仓：target = mute / gray / graysync / wx1 / wx2 / sync1 / sync2
    func quietSet(target: String, on: Bool) {
        let ok = send(["cmd": "quiet", "target": target, "on": on, "id": nextId()])
        if !ok {
            logLine("还没连上，发不出去")
            return
        }
        logLine("→ 静音仓 \(target)=\(on ? "开" : "关")")
    }

    /// 问一下被控端现在存的是什么
    func smsGet() {
        if send(["cmd": "smsget", "id": nextId(), "dev": devTag]) {
            logLine("正在读取被控端的短信配置…")
        }
    }

    /// 把点位和联动（含号码牌）整份推到被控端保存，之后微信发 A~H 才能触发
    @discardableResult
    func syncToCtl(points: [Point], macros: [Macro]) -> Bool {
        var pArr: [[String: Any]] = []
        for (i, p) in points.enumerated() {
            pArr.append(["id": i + 1, "name": p.name, "type": p.type,
                         "x": p.x, "y": p.y, "x2": p.x2, "y2": p.y2,
                         "dur": p.dur, "inRadial": p.inRadial])
        }
        var mArr: [[String: Any]] = []
        for (i, m) in macros.enumerated() {
            var steps: [[String: Any]] = []
            for st in m.steps {
                steps.append(["label": st.label, "type": st.type,
                              "x": st.x, "y": st.y, "x2": st.x2, "y2": st.y2,
                              "dur": st.dur])
            }
            mArr.append(["id": i + 1, "name": m.name, "slot": m.slotUp,
                         "intervalMs": m.intervalMs, "inRadial": m.isRadial, "steps": steps])
        }
        // 带上设备名：被控端的联动指令库靠它分组，能看出这批联动是哪台控制端推的
        let ok = send(["cmd": "sync", "id": nextId(), "dev": devTag,
                       "points": pArr, "macros": mArr])
        if !ok {
            logLine("同步失败：还没连上被控端")
            return false
        }
        let slots = macros.map { $0.slotUp }.filter { !$0.isEmpty }
        logLine("已下发同步：\(points.count) 个点位、\(macros.count) 个联动" +
                (slots.isEmpty ? "（没有号码牌）" : "，号码牌 \(slots.joined(separator: " "))"))
        return true
    }

    func unlock() {
        if !send(["cmd": "unlock", "id": nextId()]) { logLine("还没连上，发不出去") }
    }

    /// 立刻锁屏（被控端走无障碍全局动作）
    func lockScreen() {
        if !send(["cmd": "lock", "id": nextId()]) { logLine("还没连上，发不出去") }
    }

    /// 只熄屏，不锁（被控端走 root）
    func sleepScreen() {
        if !send(["cmd": "sleep", "id": nextId()]) { logLine("还没连上，发不出去") }
    }

    func capture() {
        if !send(["cmd": "cap", "id": nextId()]) { logLine("还没连上，发不出去") }
    }

    func shot(preview: Bool) {
        if !send(["cmd": "shot", "preview": preview, "id": nextId()]) {
            logLine("还没连上，发不出去")
        }
    }

    func locate(x: Double, y: Double) {
        _ = send(["cmd": "locate", "x": x, "y": y, "id": nextId()])
    }

    func wifiHold(_ minutes: Int) {
        if !send(["cmd": "wifi_hold", "minutes": minutes, "id": nextId()]) {
            logLine("还没连上，发不出去")
        }
    }

    func wifiRestore() {
        if !send(["cmd": "wifi_restore", "id": nextId()]) {
            logLine("还没连上，发不出去")
        }
    }

    func wifiStatus() {
        _ = send(["cmd": "wifi_status", "id": nextId()])
    }

    func playMacro(_ m: Macro) {
        guard connected else {
            logLine("还没连上，发不出去")
            return
        }
        guard !m.steps.isEmpty else {
            logLine("这个联动还没有步骤")
            return
        }
        // 和安卓控制端一致：整条打包一次发走，中间插 delay，节奏由被控端自己掐
        var arr: [[String: Any]] = []
        for (i, s) in m.steps.enumerated() {
            if i > 0 { arr.append(["cmd": "delay", "ms": m.intervalMs]) }
            switch s.type {
            case "swipe":
                arr.append(["cmd": "swipe", "x1": s.x, "y1": s.y, "x2": s.x2, "y2": s.y2,
                            "dur": s.dur])
            case "home", "back", "recents", "unlock":
                arr.append(["cmd": s.type])
            default:
                arr.append(["cmd": s.type, "x": s.x, "y": s.y, "dur": s.dur])
            }
        }
        let secs = Double(m.intervalMs) / 1000.0
        let secText = secs == secs.rounded() ? "\(Int(secs))" : String(format: "%.1f", secs)
        logLine("联动「\(m.name)」下发：\(m.steps.count) 步，间隔 \(secText) 秒")
        let ok = send(["cmd": "macro", "id": nextId(), "steps": arr])
        if !ok {
            logLine("联动发送失败，连接可能已断开")
            return
        }
        for (i, s) in m.steps.enumerated() {
            let detail: String
            if ["home", "back", "recents", "unlock"].contains(s.type) {
                detail = s.type
            } else if s.type == "swipe" {
                detail = String(format: "%.2f,%.2f→%.2f,%.2f", s.x, s.y, s.x2, s.y2)
            } else {
                detail = String(format: "%.2f,%.2f", s.x, s.y)
            }
            logLine("  第 \(i + 1) 步 \(s.label.isEmpty ? s.type : s.label) (\(detail))")
        }
    }

    // MARK: - 状态与日志

    func logLine(_ s: String) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        let line = "[" + f.string(from: Date()) + "] " + s
        DispatchQueue.main.async {
            self.logLines.append(line)
            if self.logLines.count > 200 {
                self.logLines.removeFirst(self.logLines.count - 200)
            }
        }
    }

    private func setConnected(_ on: Bool) {
        DispatchQueue.main.async {
            self.connected = on
            self.statusText = on ? "已连接" : "未连接"
        }
    }

    private func setStatus(_ s: String) {
        DispatchQueue.main.async { self.statusText = s }
    }

    private func setWifi(_ hold: Bool, remain: Int) {
        DispatchQueue.main.async {
            self.wifiHoldOn = hold
            self.wifiRemain = remain
        }
    }

    private func setCapture(_ v: Bool) {
        DispatchQueue.main.async { self.captureOK = v }
    }
}
