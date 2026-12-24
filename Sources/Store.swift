import Foundation

/// 本地持久化：点位、联动、上次用的连接串。
final class Store {
    static let shared = Store()

    private let d = UserDefaults.standard

    var points: [Point] {
        get { decode([Point].self, key: "points") ?? [] }
        set { encode(newValue, key: "points") }
    }

    var macros: [Macro] {
        get { decode([Macro].self, key: "macros") ?? [] }
        set { encode(newValue, key: "macros") }
    }

    /// 短信指令：口令 + 最多 5 个号码，和被控端同步的是同一份
    var smsToken: String {
        get { d.string(forKey: "sms_token") ?? "" }
        set { d.set(newValue, forKey: "sms_token") }
    }

    var smsNumbers: [String] {
        get { d.stringArray(forKey: "sms_numbers") ?? [] }
        set { d.set(newValue, forKey: "sms_numbers") }
    }

    /// 微信指令：长口令 / 短口令 / 只认谁，和被控端同步的是同一份
    var wxToken: String {
        get { d.string(forKey: "wx_token") ?? "" }
        set { d.set(newValue, forKey: "wx_token") }
    }

    var wxShort: String {
        get { d.string(forKey: "wx_short") ?? "" }
        set { d.set(newValue, forKey: "wx_short") }
    }

    var wxSender: String {
        get { d.string(forKey: "wx_sender") ?? "" }
        set { d.set(newValue, forKey: "wx_sender") }
    }

    var lastPayload: String {
        get { d.string(forKey: "last_payload") ?? "" }
        set { d.set(newValue, forKey: "last_payload") }
    }

    private func decode<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = d.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func encode<T: Encodable>(_ value: T, key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        d.set(data, forKey: key)
    }
}
