import MetalKit
import QuartzCore
import SwiftUI
import UIKit
import simd

/// 6 MineRadio & YinDuo 120Hz GPU Visual Presets (including ported Sonic Topography!).
public enum ShaderStagePreset: Int, CaseIterable, Identifiable, Codable, Sendable {
    case coverRelief = 0
    case sonicTopography = 1
    case planetOrbit = 2
    case vinylVortex = 3
    case starRiver = 4
    case inkRipple = 5

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .coverRelief: return "封面粒子"
        case .sonicTopography: return "声景地形"
        case .planetOrbit: return "3D 星球"
        case .vinylVortex: return "唱片漩涡"
        case .starRiver: return "粒子星河"
        case .inkRipple: return "水墨涟漪"
        }
    }

    public var iconName: String {
        switch self {
        case .coverRelief: return "circle.grid.3x3.fill"
        case .sonicTopography: return "mountain.2.fill"
        case .planetOrbit: return "globe.asia.australia.fill"
        case .vinylVortex: return "opticaldisc"
        case .starRiver: return "sparkles"
        case .inkRipple: return "drop.halffull"
        }
    }

    public func nextPreset() -> ShaderStagePreset {
        let all = Self.allCases
        let idx = all.firstIndex(of: self) ?? 0
        return all[(idx + 1) % all.count]
    }
}

public struct StagePalette: Equatable, Sendable {
    public var c0: SIMD4<Float>
    public var c1: SIMD4<Float>
    public var c2: SIMD4<Float>
    public var c3: SIMD4<Float>

    /// Authentic MineRadio dark cyan + champagne obsidian palette.
    public static let obsidianCyan = StagePalette(
        c0: SIMD4<Float>(0.0, 0.96, 0.83, 1.0),  // MineRadio #00F5D4 Arctic Mint-Cyan
        c1: SIMD4<Float>(0.56, 0.91, 1.0, 1.0),  // #8FE9FF Ice Cyan
        c2: SIMD4<Float>(0.96, 0.82, 0.54, 1.0), // #F4D28A Champagne Gold
        c3: SIMD4<Float>(0.08, 0.14, 0.22, 1.0)  // Deep Slate
    )

    public static let obsidianRose = obsidianCyan

    public init(c0: SIMD4<Float>, c1: SIMD4<Float>, c2: SIMD4<Float>, c3: SIMD4<Float>) {
        self.c0 = c0
        self.c1 = c1
        self.c2 = c2
        self.c3 = c3
    }
}

private struct ParticleUniforms {
    var time: Float
    var bass: Float
    var mid: Float
    var treble: Float
    var resolution: SIMD2<Float>
    var orbitAngles: SIMD2<Float>
    var touchNDC: SIMD2<Float>
    var touchActive: Float
    var formation: Int32
    var density: Float
    var bloom: Float
    var speed: Float
    var hasTexture: Float
    var stageCenterNDC: SIMD2<Float>
    var stageScale: Float
    var _pad0: Float
    var accentColor: SIMD4<Float>
    var secondaryColor: SIMD4<Float>
}

/// True 120Hz MineRadio 14,400-Particle 3D Cover Point Cloud + Deep Obsidian Space renderer.
/// Supports direct fingertip drag-to-orbit 3D rotation & real-time particle repulsion waves.
public struct MetalStageView: UIViewRepresentable {
    public var preset: ShaderStagePreset
    public var palette: StagePalette
    public var artwork: UIImage?
    public var showParticles: Bool
    public var bass: Float
    public var mid: Float
    public var treble: Float
    public var density: Float
    public var bloom: Float
    public var speed: Float
    public var tiltX: Float
    public var tiltY: Float
    public var stageCenterNDC: SIMD2<Float>
    public var stageScale: Float
    public var isPaused: Bool

    public init(
        preset: ShaderStagePreset,
        palette: StagePalette,
        artwork: UIImage? = nil,
        showParticles: Bool = true,
        bass: Float,
        mid: Float,
        treble: Float,
        density: Float = 1.0,
        bloom: Float = 1.0,
        speed: Float = 1.0,
        tiltX: Float = 0,
        tiltY: Float = 0,
        stageCenterNDC: SIMD2<Float> = SIMD2<Float>(0, 0.14),
        stageScale: Float = 1.0,
        isPaused: Bool = false
    ) {
        self.preset = preset
        self.palette = palette
        self.artwork = artwork
        self.showParticles = showParticles
        self.bass = bass
        self.mid = mid
        self.treble = treble
        self.density = density
        self.bloom = bloom
        self.speed = speed
        self.tiltX = tiltX
        self.tiltY = tiltY
        self.stageCenterNDC = stageCenterNDC
        self.stageScale = stageScale
        self.isPaused = isPaused
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    public func makeUIView(context: Context) -> MTKView {
        let mtkView = MTKView()
        mtkView.device = MTLCreateSystemDefaultDevice()
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.preferredFramesPerSecond = 120
        mtkView.isPaused = isPaused
        mtkView.enableSetNeedsDisplay = false
        mtkView.framebufferOnly = true
        mtkView.clearColor = MTLClearColor(red: 0.014, green: 0.018, blue: 0.026, alpha: 1.0)

        context.coordinator.setup(view: mtkView)
        mtkView.delegate = context.coordinator

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.cancelsTouchesInView = false
        mtkView.addGestureRecognizer(pan)

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.cancelsTouchesInView = false
        mtkView.addGestureRecognizer(tap)

        return mtkView
    }

    public func updateUIView(_ uiView: MTKView, context: Context) {
        uiView.isPaused = isPaused
        let c = context.coordinator
        c.targetPreset = preset
        c.targetPalette = palette
        c.showParticles = showParticles
        c.targetBass = bass
        c.targetMid = mid
        c.targetTreble = treble
        c.density = density
        c.bloom = bloom
        c.speed = speed
        c.tiltX = tiltX
        c.tiltY = tiltY
        c.stageCenterNDC = stageCenterNDC
        c.stageScale = stageScale
        c.uploadTextureIfChanged(artwork: artwork, device: uiView.device)
    }

    public final class Coordinator: NSObject, MTKViewDelegate {
        private var commandQueue: MTLCommandQueue?
        private var bgPipeline: MTLRenderPipelineState?
        private var particlePipeline: MTLRenderPipelineState?
        private var coverTexture: MTLTexture?
        private var lastArtworkID: ObjectIdentifier?
        private var startTime = CACurrentMediaTime()

        var targetPreset: ShaderStagePreset = .coverRelief
        var targetPalette: StagePalette = .obsidianCyan
        var currentAccent: SIMD4<Float> = StagePalette.obsidianCyan.c0
        var currentSecondary: SIMD4<Float> = StagePalette.obsidianCyan.c2
        var showParticles: Bool = true
        var targetBass: Float = 0
        var targetMid: Float = 0
        var targetTreble: Float = 0
        var density: Float = 1.0
        var bloom: Float = 1.0
        var speed: Float = 1.0
        var tiltX: Float = 0
        var tiltY: Float = 0
        var stageCenterNDC = SIMD2<Float>(0, 0.14)
        var stageScale: Float = 1.0

        private var smoothBass: Float = 0
        private var smoothMid: Float = 0
        private var smoothTreble: Float = 0

        // Interactive 3D Orbit & Particle Repulsion state
        private var targetOrbit = SIMD2<Float>(0, 0)
        private var currentOrbit = SIMD2<Float>(0, 0)
        private var touchNDC = SIMD2<Float>(0, 0)
        private var touchStrength: Float = 0

        func setup(view: MTKView) {
            guard let device = view.device else { return }
            self.commandQueue = device.makeCommandQueue()

            let library: MTLLibrary?
            if let modLib = try? device.makeDefaultLibrary(bundle: Bundle.module) {
                library = modLib
            } else {
                library = device.makeDefaultLibrary()
            }
            guard let lib = library else { return }

            // 1. Deep Obsidian Space Background Pipeline
            if let vBg = lib.makeFunction(name: "duotoneFullscreenVertex"),
               let fBg = lib.makeFunction(name: "duotoneStageFragment") {
                let desc = MTLRenderPipelineDescriptor()
                desc.vertexFunction = vBg
                desc.fragmentFunction = fBg
                desc.colorAttachments[0].pixelFormat = view.colorPixelFormat
                self.bgPipeline = try? device.makeRenderPipelineState(descriptor: desc)
            }

            // 2. 14,400-Point 3D Cover Particle Point Cloud Pipeline (additive luminous blend)
            if let vPt = lib.makeFunction(name: "mineRadioParticleVertex"),
               let fPt = lib.makeFunction(name: "mineRadioParticleFragment") {
                let desc = MTLRenderPipelineDescriptor()
                desc.vertexFunction = vPt
                desc.fragmentFunction = fPt
                if let att = desc.colorAttachments[0] {
                    att.pixelFormat = view.colorPixelFormat
                    att.isBlendingEnabled = true
                    att.rgbBlendOperation = .add
                    att.alphaBlendOperation = .add
                    att.sourceRGBBlendFactor = .sourceAlpha
                    att.destinationRGBBlendFactor = .oneMinusSourceAlpha
                    att.sourceAlphaBlendFactor = .one
                    att.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                }
                self.particlePipeline = try? device.makeRenderPipelineState(descriptor: desc)
            }
        }

        func uploadTextureIfChanged(artwork: UIImage?, device: MTLDevice?) {
            guard let device else { return }
            guard let artwork else {
                if lastArtworkID != nil {
                    lastArtworkID = nil
                    coverTexture = nil
                }
                return
            }
            let objID = ObjectIdentifier(artwork)
            guard objID != lastArtworkID else { return }
            lastArtworkID = objID

            // Downsample cleanly to 256x256 RGBA8 for instant GPU texture upload & silky sampling
            let side = 256
            let bytesPerRow = side * 4
            var rawBytes = [UInt8](repeating: 0, count: bytesPerRow * side)
            guard let cgImage = artwork.cgImage,
                  let ctx = CGContext(
                    data: &rawBytes,
                    width: side,
                    height: side,
                    bitsPerComponent: 8,
                    bytesPerRow: bytesPerRow,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return }
            ctx.interpolationQuality = .medium
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))

            let texDesc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba8Unorm,
                width: side,
                height: side,
                mipmapped: false
            )
            texDesc.usage = [.shaderRead]
            guard let tex = device.makeTexture(descriptor: texDesc) else { return }
            tex.replace(
                region: MTLRegionMake2D(0, 0, side, side),
                mipmapLevel: 0,
                withBytes: rawBytes,
                bytesPerRow: bytesPerRow
            )
            self.coverTexture = tex
        }

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view, view.bounds.width > 0, view.bounds.height > 0 else { return }
            let loc = gesture.location(in: view)
            touchNDC = SIMD2<Float>(
                Float((loc.x / view.bounds.width) * 2.0 - 1.0),
                Float(1.0 - (loc.y / view.bounds.height) * 2.0)
            )
            let delta = gesture.translation(in: view)
            switch gesture.state {
            case .began, .changed:
                touchStrength = 1.0
                targetOrbit.x = max(-0.85, min(0.85, targetOrbit.x + Float(delta.x) * 0.0055))
                targetOrbit.y = max(-0.65, min(0.65, targetOrbit.y + Float(delta.y) * 0.0055))
                gesture.setTranslation(.zero, in: view)
            default:
                break
            }
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view, view.bounds.width > 0, view.bounds.height > 0 else { return }
            let loc = gesture.location(in: view)
            touchNDC = SIMD2<Float>(
                Float((loc.x / view.bounds.width) * 2.0 - 1.0),
                Float(1.0 - (loc.y / view.bounds.height) * 2.0)
            )
            touchStrength = 1.0
        }

        public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        public func draw(in view: MTKView) {
            guard let commandQueue,
                  let drawable = view.currentDrawable,
                  let descriptor = view.currentRenderPassDescriptor,
                  let commandBuffer = commandQueue.makeCommandBuffer(),
                  let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else {
                return
            }

            currentAccent += (targetPalette.c0 - currentAccent) * 0.05
            currentSecondary += (targetPalette.c2 - currentSecondary) * 0.05

            smoothBass += (targetBass - smoothBass) * 0.18
            smoothMid += (targetMid - smoothMid) * 0.18
            smoothTreble += (targetTreble - smoothTreble) * 0.22

            // Gently spring orbit back toward center + gyroscope tilt
            targetOrbit *= 0.988
            let goalOrbit = targetOrbit + SIMD2<Float>(tiltX * 0.22, -tiltY * 0.18)
            currentOrbit += (goalOrbit - currentOrbit) * 0.12
            touchStrength = max(0, touchStrength * 0.93 - 0.004)

            var uniforms = ParticleUniforms(
                time: Float(CACurrentMediaTime() - startTime),
                bass: smoothBass,
                mid: smoothMid,
                treble: smoothTreble,
                resolution: SIMD2<Float>(Float(view.drawableSize.width), Float(view.drawableSize.height)),
                orbitAngles: currentOrbit,
                touchNDC: touchNDC,
                touchActive: touchStrength,
                formation: Int32(targetPreset.rawValue),
                density: density,
                bloom: bloom,
                speed: speed,
                hasTexture: coverTexture != nil ? 1.0 : 0.0,
                stageCenterNDC: stageCenterNDC,
                stageScale: stageScale,
                _pad0: 0,
                accentColor: currentAccent,
                secondaryColor: currentSecondary
            )

            // Pass 1: Deep Obsidian Backdrop
            if let bgPipeline {
                encoder.setRenderPipelineState(bgPipeline)
                encoder.setFragmentBytes(&uniforms, length: MemoryLayout<ParticleUniforms>.stride, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }

            // Pass 2: 14,400-Point 3D Album Cover Particle Cloud
            if showParticles, let particlePipeline {
                encoder.setRenderPipelineState(particlePipeline)
                encoder.setVertexBytes(&uniforms, length: MemoryLayout<ParticleUniforms>.stride, index: 0)
                if let coverTexture {
                    encoder.setVertexTexture(coverTexture, index: 0)
                }
                encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: 120 * 120)
            }

            encoder.endEncoding()
            commandBuffer.present(drawable)
            commandBuffer.commit()
        }
    }
}
