import Foundation
import Observation

/// Items under one letter of an A–Z list.
public struct CatalogSection<Item: Identifiable & Sendable>: Identifiable, Sendable {
    /// "A"…"Z", or "#" for digits, symbols and empty titles.
    public let letter: String
    public let items: [Item]
    public var id: String { letter }
}

/// A full, sorted library list (all artists, albums or tracks) for a "See all" screen. Loads
/// every page, remembers the chosen sort, and groups A–Z sorts into lettered sections.
@Observable
@MainActor
public final class CatalogListStore<Item: Identifiable & Sendable, Sort: RawRepresentable & CaseIterable & Hashable & Sendable>
where Sort.RawValue == String, Item.ID: Sendable {
    public private(set) var items: [Item] = []
    public private(set) var state: LoadState = .idle
    /// A–Z sections, when the sort is alphabetical; empty otherwise.
    public private(set) var sections: [CatalogSection<Item>] = []
    /// Changing it reloads the list and is remembered.
    public var sort: Sort {
        didSet {
            guard sort != oldValue else { return }
            defaults.set(sort.rawValue, forKey: key)
            task?.cancel()
            task = Task { await refresh() }
        }
    }

    @ObservationIgnored private let alphabetical: Set<Sort>
    @ObservationIgnored private let title: @Sendable (Item) -> String
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let key: String
    @ObservationIgnored private let load: @MainActor (Sort) async throws(PlexError) -> [Item]
    @ObservationIgnored private var positions: [Item.ID: Int] = [:]
    @ObservationIgnored private var task: Task<Void, Never>?

    public init(
        defaultSort: Sort, alphabetical: Set<Sort>, title: @escaping @Sendable (Item) -> String,
        defaults: UserDefaults, key: String,
        load: @escaping @MainActor (Sort) async throws(PlexError) -> [Item]
    ) {
        self.alphabetical = alphabetical
        self.title = title
        self.defaults = defaults
        self.key = key
        self.load = load
        sort = defaults.string(forKey: key).flatMap(Sort.init(rawValue:)) ?? defaultSort
    }

    /// The current sort groups items under letters (and gets an A–Z index).
    public var isAlphabetical: Bool { alphabetical.contains(sort) }

    /// Where `item` is in `items` (to play the list from it).
    public func position(of item: Item) -> Int? { positions[item.id] }

    public func refresh() async {
        if items.isEmpty { state = .loading }
        let sort = sort
        do {
            let loaded = try await load(sort)
            guard sort == self.sort else { return }  // the sort changed meanwhile
            items = loaded
            positions = Dictionary(loaded.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
            sections = isAlphabetical ? Self.sections(loaded, title: title) : []
            state = .loaded
        } catch {
            guard sort == self.sort else { return }
            state = .failed(error)
        }
    }

    /// Groups by first letter, accents folded ("Á" under A), A–Z then "#". Keeps the server's
    /// order inside each letter.
    nonisolated static func sections(_ items: [Item], title: (Item) -> String) -> [CatalogSection<Item>] {
        var groups: [String: [Item]] = [:]
        for item in items {
            groups[letter(for: title(item)), default: []].append(item)
        }
        let letters = groups.keys.sorted { lhs, rhs in
            lhs == "#" ? false : rhs == "#" ? true : lhs < rhs
        }
        return letters.map { CatalogSection(letter: $0, items: groups[$0] ?? []) }
    }

    nonisolated static func letter(for title: String) -> String {
        guard let first = title.trimmingCharacters(in: .whitespaces).first else { return "#" }
        let folded = String(first).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).uppercased()
        guard folded.count == 1, let scalar = folded.unicodeScalars.first, ("A"..."Z").contains(Character(scalar))
        else { return "#" }
        return folded
    }

    /// Waits for a sort change's reload (tests).
    func settle() async {
        await task?.value
    }
}
