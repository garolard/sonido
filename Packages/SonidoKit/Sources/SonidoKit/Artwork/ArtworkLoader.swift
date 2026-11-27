import CoreGraphics
import Foundation
import ImageIO

/// Requested artwork sizes. Fixed buckets so the server and caches see few distinct URLs.
public enum ArtworkSize: Int, Sendable, CaseIterable {
    /// List rows, mini player.
    case small = 160
    /// Now Playing on iPhone, lock screen.
    case medium = 600
    /// Now Playing on Apple TV.
    case large = 1200
}

/// Loads, decodes and caches artwork. Two cache levels: decoded images in memory, and the
/// HTTP responses on disk (via the transport's `URLCache`). Concurrent requests for the same
/// image share one download.
public actor ArtworkLoader {
    public typealias URLBuilder = @Sendable (_ path: String, _ size: Int) -> URL?

    private let transport: any HTTPTransport
    private let urlFor: URLBuilder
    private let memory = NSCache<NSString, CGImageBox>()
    private var inFlight: [String: Task<CGImage?, Never>] = [:]

    public init(transport: any HTTPTransport = ArtworkLoader.cachingSession, urlFor: @escaping URLBuilder) {
        self.transport = transport
        self.urlFor = urlFor
        memory.countLimit = 300
    }

    /// A session whose disk cache keeps artwork across launches (~200 MB).
    public static let cachingSession: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache(memoryCapacity: 16 << 20, diskCapacity: 200 << 20, directory: cacheDirectory)
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: configuration)
    }()

    private static var cacheDirectory: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appending(path: "Artwork", directoryHint: .isDirectory)
    }

    /// `nil` when the track has no artwork or it couldn't be loaded; the UI shows a placeholder.
    public func image(path: String?, size: ArtworkSize) async -> CGImage? {
        guard let path else { return nil }
        let key = "\(size.rawValue)|\(path)"
        if let cached = memory.object(forKey: key as NSString) { return cached.image }
        if let task = inFlight[key] { return await task.value }

        let task = Task { [transport, urlFor] () -> CGImage? in
            guard let url = urlFor(path, size.rawValue) else { return nil }
            // A copy saved with a download: read it from disk.
            if url.isFileURL { return (try? Data(contentsOf: url)).flatMap(Self.decode) }
            guard let (data, response) = try? await transport.data(for: URLRequest(url: url)),
                (response as? HTTPURLResponse)?.statusCode == 200
            else { return nil }
            return Self.decode(data)
        }
        inFlight[key] = task
        let image = await task.value
        inFlight[key] = nil
        if let image { memory.setObject(CGImageBox(image), forKey: key as NSString) }
        return image
    }

    /// Decodes off the main thread, fully (so drawing it later doesn't stall scrolling).
    static func decode(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }
}

/// NSCache needs a class; CGImage is immutable and safe to share.
final class CGImageBox: @unchecked Sendable {
    let image: CGImage
    init(_ image: CGImage) { self.image = image }
}
