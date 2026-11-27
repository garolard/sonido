import CoreGraphics
import Foundation

/// Artwork path → palette, cached in memory. Concurrent requests for the same artwork share
/// one extraction. Extraction runs off the actor (it's pure CPU work).
public actor PaletteStore {
    public typealias ImageSource = @Sendable (_ path: String) async -> CGImage?

    private let source: ImageSource
    private let limit: Int
    private var cache: [String: AmbientPalette] = [:]
    private var order: [String] = []
    private var inFlight: [String: Task<AmbientPalette?, Never>] = [:]

    public init(limit: Int = 300, source: @escaping ImageSource) {
        self.limit = limit
        self.source = source
    }

    /// Palettes from the small artwork the lists already load.
    public init(artwork: ArtworkLoader) {
        self.init { await artwork.image(path: $0, size: .small) }
    }

    /// `.fallback` when there's no artwork or it couldn't be loaded. Failures aren't cached,
    /// so the next request tries again.
    public func palette(for path: String?) async -> AmbientPalette {
        guard let path else { return .fallback }
        if let cached = cache[path] { return cached }
        if let task = inFlight[path] { return await task.value ?? .fallback }

        let task = Task.detached(priority: .utility) { [source] () -> AmbientPalette? in
            guard let image = await source(path) else { return nil }
            return PaletteExtractor.extract(from: image)
        }
        inFlight[path] = task
        let palette = await task.value
        inFlight[path] = nil
        guard let palette else { return .fallback }
        remember(palette, for: path)
        return palette
    }

    private func remember(_ palette: AmbientPalette, for path: String) {
        if cache.updateValue(palette, forKey: path) == nil { order.append(path) }
        while order.count > limit {
            cache[order.removeFirst()] = nil
        }
    }
}
