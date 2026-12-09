import DuotoneShaders
import SwiftUI
import UIKit

/// Extracts a deep, jewel-toned, high-contrast 4-color editorial palette from album artwork
/// using HSV saturation & contrast normalization so neutral/skin-tone covers never turn muddy gray-brown.
@MainActor
final class AlbumColorExtractor: ObservableObject {
    @Published private(set) var palette: StagePalette = .obsidianCyan
    @Published private(set) var accentColor: Color = DuotoneDesign.cyanAccent
    @Published private(set) var artworkImage: UIImage?

    private var currentURL: URL?

    func setDirectArtwork(_ image: UIImage) {
        self.artworkImage = image
        let extracted = Self.samplePalette(from: image)
        self.palette = extracted.palette
        self.accentColor = extracted.accent
    }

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

        func jewelQuadrant(xRange: Range<Int>, yRange: Range<Int>, hueShift: Float, minSat: Float, targetVal: Float) -> SIMD4<Float> {
            var r: Float = 0, g: Float = 0, b: Float = 0, count: Float = 0
            for y in yRange {
                for x in xRange {
                    let i = (y * size + x) * 4
                    let rf = Float(buffer[i]) / 255.0
                    let gf = Float(buffer[i + 1]) / 255.0
                    let bf = Float(buffer[i + 2]) / 255.0
                    let maxC = max(rf, max(gf, bf))
                    let minC = min(rf, min(gf, bf))
                    let sat = maxC > 0 ? (maxC - minC) / maxC : 0
                    let weight = 0.25 + sat * 3.0
                    r += rf * weight
                    g += gf * weight
                    b += bf * weight
                    count += weight
                }
            }
            guard count > 0 else { return SIMD4<Float>(0.85, 0.22, 0.38, 1.0) }
            var (h, s, v) = rgbToHSV(r: r / count, g: g / count, b: b / count)
            // If cover is nearly monochrome/skin-neutral, shift delicately toward warm rose-indigo editorial tones
            if s < 0.22 {
                s = max(minSat, s + 0.32)
                h = fmodf(h + hueShift + 1.0, 1.0)
            } else {
                s = min(0.88, max(minSat, s * 1.38))
                h = fmodf(h + hueShift * 0.35 + 1.0, 1.0)
            }
            v = min(0.86, max(0.32, (v + targetVal) * 0.5))
            let (jr, jg, jb) = hsvToRGB(h: h, s: s, v: v)
            return SIMD4<Float>(jr, jg, jb, 1.0)
        }

        let c0 = jewelQuadrant(xRange: 0..<8, yRange: 0..<8, hueShift: 0.94, minSat: 0.52, targetVal: 0.78)
        let c1 = jewelQuadrant(xRange: 8..<16, yRange: 0..<8, hueShift: 0.06, minSat: 0.48, targetVal: 0.68)
        let c2 = jewelQuadrant(xRange: 0..<8, yRange: 8..<16, hueShift: 0.62, minSat: 0.46, targetVal: 0.56)
        let c3 = jewelQuadrant(xRange: 8..<16, yRange: 8..<16, hueShift: 0.74, minSat: 0.42, targetVal: 0.44)

        let palette = StagePalette(c0: c0, c1: c1, c2: c2, c3: c3)
        let accent = Color(red: Double(min(1.0, c0.x * 1.15)), green: Double(min(1.0, c0.y * 1.15)), blue: Double(min(1.0, c0.z * 1.15)))
        return (palette, accent)
    }

    private nonisolated static func rgbToHSV(r: Float, g: Float, b: Float) -> (Float, Float, Float) {
        let maxC = max(r, max(g, b))
        let minC = min(r, min(g, b))
        let delta = maxC - minC
        var h: Float = 0
        if delta > 0.0001 {
            if maxC == r {
                h = fmodf((g - b) / delta, 6.0) / 6.0
            } else if maxC == g {
                h = (((b - r) / delta) + 2.0) / 6.0
            } else {
                h = (((r - g) / delta) + 4.0) / 6.0
            }
            if h < 0 { h += 1.0 }
        }
        let s = maxC > 0.0001 ? delta / maxC : 0
        return (h, s, maxC)
    }

    private nonisolated static func hsvToRGB(h: Float, s: Float, v: Float) -> (Float, Float, Float) {
        let i = floor(h * 6.0)
        let f = h * 6.0 - i
        let p = v * (1.0 - s)
        let q = v * (1.0 - f * s)
        let t = v * (1.0 - (1.0 - f) * s)
        switch Int(i) % 6 {
        case 0: return (v, t, p)
        case 1: return (q, v, p)
        case 2: return (p, v, t)
        case 3: return (p, q, v)
        case 4: return (t, p, v)
        default: return (v, p, q)
        }
    }
}
