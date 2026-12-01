import Foundation

/// Where the language pair and the theme are kept.
public protocol SettingsStore: AnyObject {
    func string(_ key: String) -> String?
    func bool(_ key: String) -> Bool
    func set(_ value: String, for key: String)
    func set(_ value: Bool, for key: String)
}

/// Settings in a small JSON file in private storage, excluded from backups like the imported model. (UserDefaults
/// would be backed up.)
public final class FileSettings: SettingsStore, @unchecked Sendable {
    private let url: URL
    private let lock = NSLock()
    private var values: [String: Any]

    public init(url: URL) {
        self.url = url
        if let data = try? Data(contentsOf: url),
           let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            values = json
        } else {
            values = [:]
        }
    }

    public func string(_ key: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return values[key] as? String
    }

    public func bool(_ key: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return (values[key] as? Bool) ?? false
    }

    public func set(_ value: String, for key: String) { update(key, value) }

    public func set(_ value: Bool, for key: String) { update(key, value) }

    private func update(_ key: String, _ value: Any) {
        lock.lock()
        values[key] = value
        let data = try? JSONSerialization.data(withJSONObject: values, options: [.sortedKeys])
        lock.unlock()
        guard let data else { return }
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: url, options: [.atomic])
        #if canImport(Darwin)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var u = url
        try? u.setResourceValues(values)
        #endif
    }
}

/// Settings that last as long as the process (tests).
public final class MemorySettings: SettingsStore, @unchecked Sendable {
    private var values: [String: Any] = [:]

    public init() {}

    public func string(_ key: String) -> String? { values[key] as? String }
    public func bool(_ key: String) -> Bool { (values[key] as? Bool) ?? false }
    public func set(_ value: String, for key: String) { values[key] = value }
    public func set(_ value: Bool, for key: String) { values[key] = value }
}
