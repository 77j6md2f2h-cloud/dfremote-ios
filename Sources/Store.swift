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
