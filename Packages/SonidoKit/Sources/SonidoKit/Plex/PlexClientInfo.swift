import Foundation

/// Identifies this app install to Plex. Sent as `X-Plex-*` headers on every request.
public struct PlexClientInfo: Sendable, Equatable {
    /// Stable per install; Plex uses it to tell devices apart.
    public var identifier: String
    public var product: String
    public var version: String
    public var platform: String
    /// Human-readable name shown in Plex's device list (e.g. "Alex's iPhone").
    public var deviceName: String

    public init(
        identifier: String,
        deviceName: String,
        product: String = "Sonido",
        version: String = SonidoKit.version,
        platform: String = PlexClientInfo.currentPlatform
    ) {
        self.identifier = identifier
        self.deviceName = deviceName
        self.product = product
        self.version = version
        self.platform = platform
    }

    public static var currentPlatform: String {
        #if os(tvOS)
            "tvOS"
        #elseif os(iOS)
            "iOS"
        #else
            "macOS"
        #endif
    }

    /// Headers for a request; `token` is added when present.
    func headers(token: String?) -> [String: String] {
        var headers = [
            "Accept": "application/json",
            "X-Plex-Client-Identifier": identifier,
            "X-Plex-Product": product,
            "X-Plex-Version": version,
            "X-Plex-Platform": platform,
            "X-Plex-Device-Name": deviceName,
        ]
        if let token { headers["X-Plex-Token"] = token }
        return headers
    }
}
