import DuotoneShaders
import SwiftUI
import UIKit

/// Extracts 4 balanced, vibrant colors from an album artwork URL to tint the Liquid Glass & Metal canvas.
@MainActor
final class AlbumColorExtractor: ObservableObject {
    @Published private(set) var palette: StagePalette = .obsidianRose
    @Published private(set) var accentColor: Color = Color(red: 0.96, green: 0.24, blue: 0.36)
    @Published private(set) var artworkImage: UIImage?

    private var currentURL: URL?

    func update(artworkURL: URL?) {
        guard artworkURL != currentURL else { return }
        currentURL = artworkURL

        guard let url = artworkURL else {
            withAnimation(.easeInOut(duration: 0.7)) {
                self.artworkImage = nil
                self.palette = .obsidianRose
                self.accentColor = Color(red: 0.96, green: 0.24, blue: 0.36)
            }
            return
        }

        Task {
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let image = UIImage(data: data) else { return }
            let extracted = await Task.detached(priority: .utility) {
                Self.samplePalette(from: image)
            }.value

            guard self.currentURL == url else { return }
            withAnimation(.easeInOut(duration: 0.8)) {
                self.artworkImage = image
                self.palette = extracted.palette
                self.accentColor = extracted.accent
            }
        }
    }

    private nonisolated static func samplePalette(from image: UIImage) -> (palette: StagePalette, accent: Color) {
        let size = 16
        let bytesPerRow = size * 4
        var buffer = [UInt8](repeating: 0, count: bytesPerRow * size)
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        guard let cgImage = image.cgImage,
              let ctx = CGContext(
                data: &buffer,
                width: size,
                height: size,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return (.obsidianRose, Color(red: 0.96, green: 0.24, blue: 0.36))
        }

        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))

        // Sample four quadrants to capture rich color harmony
        func avgQuadrant(xRange: Range<Int>, yRange: Range<Int>) -> SIMD4<Float> {
            var r: Float = 0, g: Float = 0, b: Float = 0, count: Float = 0
            for y in yRange {
                for x in xRange {
                    let i = (y * size + x) * 4
                    let rf = Float(buffer[i]) / 255.0
                    let gf = Float(buffer[i + 1]) / 255.0
                    let bf = Float(buffer[i + 2]) / 255.0
                    let maxC = max(rf, max(gf, bf))
                    let minC = min(rf, min(gf, bf))
                    let weight = 0.4 + (maxC - minC) * 1.8
                    r += rf * weight
                    g += gf * weight
                    b += bf * weight
                    count += weight
                }
            }
            guard count > 0 else { return SIMD4<Float>(0.5, 0.2, 0.3, 1.0) }
            // Boost gentle saturation so dark covers remain luminous on OLED
            let cr = min(1.0, max(0.08, (r / count) * 1.15))
            let cg = min(1.0, max(0.06, (g / count) * 1.12))
            let cb = min(1.0, max(0.10, (b / count) * 1.15))
            return SIMD4<Float>(cr, cg, cb, 1.0)
        }

        let c0 = avgQuadrant(xRange: 0..<8, yRange: 0..<8)
        let c1 = avgQuadrant(xRange: 8..<16, yRange: 0..<8)
        let c2 = avgQuadrant(xRange: 0..<8, yRange: 8..<16)
        let c3 = avgQuadrant(xRange: 8..<16, yRange: 8..<16)

        let palette = StagePalette(c0: c0, c1: c1, c2: c2, c3: c3)
        let accent = Color(red: Double(c0.x), green: Double(c0.y), blue: Double(c0.z))
        return (palette, accent)
    }
}
