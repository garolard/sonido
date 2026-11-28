import CoreGraphics
import Foundation

/// Artwork → `AmbientPalette`. Shrinks the image to 32×32, clusters the pixels in OKLab
/// (k-means, k = 5) and picks the dominant, secondary and deep colours.
public enum PaletteExtractor {
    static let side = 32
    static let clusterCount = 5
    static let iterations = 8

    struct Cluster: Equatable {
        var center: OKLab
        var count: Int
    }

    public static func extract(from image: CGImage) -> AmbientPalette {
        let pixels = samples(of: image)
        guard !pixels.isEmpty else { return .fallback }
        return palette(from: kMeans(pixels), total: pixels.count)
    }

    static func samples(of image: CGImage) -> [OKLab] {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return [] }
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                    bytesPerRow: side * 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return [] }
        return stride(from: 0, to: bytes.count, by: 4).map { i in
            OKLab(RGBA(red: Double(bytes[i]) / 255, green: Double(bytes[i + 1]) / 255, blue: Double(bytes[i + 2]) / 255))
        }
    }

    /// Deterministic: initial centres are evenly spaced lightness quantiles.
    static func kMeans(_ points: [OKLab]) -> [Cluster] {
        let k = min(clusterCount, points.count)
        let sorted = points.sorted { $0.l < $1.l }
        var centers = (0..<k).map { sorted[(2 * $0 + 1) * sorted.count / (2 * k)] }
        var assignment = [Int](repeating: 0, count: points.count)

        for _ in 0..<iterations {
            for (i, point) in points.enumerated() {
                assignment[i] = nearest(point, in: centers)
            }
            var sums = [(l: Double, a: Double, b: Double, n: Int)](repeating: (0, 0, 0, 0), count: k)
            for (i, point) in points.enumerated() {
                let c = assignment[i]
                sums[c].l += point.l
                sums[c].a += point.a
                sums[c].b += point.b
                sums[c].n += 1
            }
            for c in 0..<k where sums[c].n > 0 {
                let n = Double(sums[c].n)
                centers[c] = OKLab(l: sums[c].l / n, a: sums[c].a / n, b: sums[c].b / n)
            }
        }

        var counts = [Int](repeating: 0, count: k)
        for c in assignment { counts[c] += 1 }
        return (0..<k).compactMap { counts[$0] > 0 ? Cluster(center: centers[$0], count: counts[$0]) : nil }
    }

    static func nearest(_ point: OKLab, in centers: [OKLab]) -> Int {
        var best = 0
        var bestDistance = Double.infinity
        for (i, center) in centers.enumerated() {
            let d = point.distance(to: center)
            if d < bestDistance {
                best = i
                bestDistance = d
            }
        }
        return best
    }

    static func palette(from clusters: [Cluster], total: Int) -> AmbientPalette {
        let byCount = clusters.sorted { $0.count > $1.count }
        guard let largest = byCount.first else { return .fallback }
        let dominant = byCount.first { $0.center.chroma >= 0.03 } ?? largest

        let minimumShare = Int((Double(total) * 0.08).rounded(.up))
        let secondary =
            byCount
            .filter { $0 != dominant && $0.count >= minimumShare }
            .max { $0.center.distance(to: dominant.center) < $1.center.distance(to: dominant.center) }?
            .center
            ?? OKLab(l: min(dominant.center.l + 0.2, 1), a: dominant.center.a, b: dominant.center.b)

        let deep =
            clusters
            .filter { $0.center.chroma >= 0.02 }
            .min { $0.center.l < $1.center.l }?
            .center
            ?? OKLab(l: dominant.center.l / 2, a: dominant.center.a, b: dominant.center.b)

        return AmbientPalette(dominant: dominant.center.rgba, secondary: secondary.rgba, deep: deep.rgba)
    }
}
