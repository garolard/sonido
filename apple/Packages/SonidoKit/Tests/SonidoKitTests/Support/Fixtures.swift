import Foundation

/// Real Plex responses captured with `scripts/plex.sh` (tokens redacted).
enum Fixture {
    static func data(_ name: String, extension ext: String = "json") throws -> Data {
        guard let url = Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Fixtures")
        else { throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: name]) }
        return try Data(contentsOf: url)
    }

    /// A real fixture cut down to `range` of its `Metadata` items, with `totalSize` overridden.
    /// Used to simulate paging without handwriting JSON.
    static func slicing(_ name: String, _ range: Range<Int>, totalSize: Int) throws -> Data {
        var json = try JSONSerialization.jsonObject(with: data(name)) as! [String: Any]
        var container = json["MediaContainer"] as! [String: Any]
        let items = container["Metadata"] as! [Any]
        let slice = Array(items[range.clamped(to: 0..<items.count)])
        container["Metadata"] = slice
        container["size"] = slice.count
        container["totalSize"] = totalSize
        json["MediaContainer"] = container
        return try JSONSerialization.data(withJSONObject: json)
    }
}
