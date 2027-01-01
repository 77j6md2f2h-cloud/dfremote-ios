import Foundation

/// 连接串前缀，和安卓端 NetUi.SCHEME 保持一致
let schemeName = "BTR2"

// MARK: - 点位

struct Point: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String = "新点位"
    /// tap / longpress / swipe
    var type: String = "tap"
    var x: Double = 0.5
    var y: Double = 0.5
    var x2: Double = 0.5
    var y2: Double = 0.5
    var dur: Int = 60
    var inRadial: Bool = true
}

// MARK: - 联动

struct MacroStep: Codable, Equatable {
    var label: String = ""
    var type: String = "tap"
    var x: Double = 0.5
    var y: Double = 0.5
    var x2: Double = 0.5
    var y2: Double = 0.5
    var dur: Int = 60
}

struct Macro: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String = "联动"
    /// 号码牌 A~H：微信发这个字母就执行这条联动；留空 = 不占号
    var slot: String? = nil
    var intervalMs: Int = 2000
    /// 是否占被控端悬浮盘的一个位置（安卓控制端同一字段）
    var inRadial: Bool? = nil
    var steps: [MacroStep] = []

    var slotUp: String { (slot ?? "").uppercased() }
    var isRadial: Bool { inRadial ?? false }
}

// MARK: - 连接串

struct ConnPayload {
    var endpoints: [(String, UInt16)]
    var code: String
    var error: String?
}

enum Payload {

    /// 解析 `BTR2|端口|配对码|地址1;地址2`
    static func parse(_ raw: String) -> ConnPayload {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "")
        // 被控端短信带「DF远程 」这类前缀，从 BTR2| 处截到结尾，前缀直接丢掉
        if let r = text.range(of: schemeName + "|"), r.lowerBound != text.startIndex {
            text = String(text[r.lowerBound...])
        }
        if text.isEmpty {
            return ConnPayload(endpoints: [], code: "", error: "先把被控端复制的连接串粘进来")
        }
        guard text.hasPrefix(schemeName + "|") else {
            // 只粘了地址的情况，用默认端口
            let addrs = text.split(separator: ";").map { String($0) }.filter { !$0.isEmpty }
            guard !addrs.isEmpty else {
                return ConnPayload(endpoints: [], code: "", error: "没识别出地址")
            }
            for a in addrs where a.filter({ $0 == ":" }).count < 2 {
                return ConnPayload(endpoints: [], code: "", error: "地址「\(a)」不像 IPv6，请整块复制")
            }
            return ConnPayload(endpoints: addrs.map { ($0, 38800) }, code: "", error: nil)
        }
        let parts = text.components(separatedBy: "|")
        if parts.count < 4 {
            return ConnPayload(endpoints: [], code: "", error: "连接串不完整，请整块重新复制")
        }
        guard let port = UInt16(parts[1]), port > 0 else {
            return ConnPayload(endpoints: [], code: "", error: "连接串里的端口不对")
        }
        let code = parts[2]
        if code.count < 4 {
            return ConnPayload(endpoints: [], code: "", error: "连接串里的配对码不对")
        }
        let addrs = parts[3].split(separator: ";").map { String($0) }.filter { !$0.isEmpty }
        if addrs.isEmpty {
            return ConnPayload(endpoints: [], code: code, error: "连接串里没有可用地址，被控端可能还没联网")
        }
        return ConnPayload(endpoints: addrs.map { ($0, port) }, code: code, error: nil)
    }
}
