import Foundation
import Observation

/// Searches that led somewhere, newest first. Kept on this device only.
@Observable
@MainActor
public final class RecentSearches {
    public private(set) var items: [String]

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let key: String

    public static let limit = 8

    public init(defaults: UserDefaults = .standard, key: String = "recentSearches") {
        self.defaults = defaults
        self.key = key
        items = defaults.stringArray(forKey: key) ?? []
    }

    /// Moves `query` to the top. The same search typed differently ("Dónde", "donde") is one entry,
    /// shown as last typed.
    public func add(_ query: String) {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        items.removeAll { $0.compare(query, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
        items.insert(query, at: 0)
        if items.count > Self.limit { items.removeLast(items.count - Self.limit) }
        defaults.set(items, forKey: key)
    }

    public func clear() {
        items = []
        defaults.removeObject(forKey: key)
    }
}
