import MetalKit
import QuartzCore
import SwiftUI
import UIKit
import simd

public enum ShaderStagePreset: Int, CaseIterable, Identifiable, Codable, Sendable {
    case auraMesh = 0
    case inkRipple = 1
    case stardustPulse = 2
    case harmonicWave = 3

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .auraMesh: return "极光流沙"
        case .inkRipple: return "水墨涟漪"
        case .stardustPulse: return "星尘微光"
        case .harmonicWave: return "声波丝带"
        }
    }
}

public struct StagePalette: Equatable, Sendable {
    public var c0: SIMD4<Float>
    public var c1: SIMD4<Float>
    public var c2: SIMD4<Float>
    public var c3: SIMD4<Float>

    public static let obsidianRose = StagePalette(
        c0: SIMD4<Float>(0.92, 0.22, 0.36, 1.0), // Apple Rose Crimson
        c1: SIMD4<Float>(0.85, 0.14, 0.22, 1.0), // NetEase Vermilion
        c2: SIMD4<Float>(0.42, 0.16, 0.52, 1.0), // Midnight Plum
        c3: SIMD4<Float>(0.16, 0.18, 0.32, 1.0)  // Deep Slate
    )

    public init(c0: SIMD4<Float>, c1: SIMD4<Float>, c2: SIMD4<Float>, c3: SIMD4<Float>) {
        self.c0 = c0
        self.c1 = c1
        self.c2 = c2
        self.c3 = c3
    }
}

private struct StageUniforms {
    var time: Float
    var bass: Float
    var mid: Float
    var treble: Float
    var resolution: SIMD2<Float>
    var touchPoint: SIMD2<Float>
    var touchImpulse: Float
    var mode: Int32
    var color0: SIMD4<Float>
    var color1: SIMD4<Float>
    var color2: SIMD4<Float>
    var color3: SIMD4<Float>
}

/// 60/120fps ProMotion GPU Metal background renderer that reacts to real-time audio spectrum & touch ripples.
public struct MetalStageView: UIViewRepresentable {
    public var preset: ShaderStagePreset
    public var palette: StagePalette
    public var bass: Float
    public var mid: Float
    public var treble: Float
    public var isPaused: Bool

    public init(
        preset: ShaderStagePreset,
        palette: StagePalette,
        bass: Float,
        mid: Float,
        treble: Float,
        isPaused: Bool = false
    ) {
        self.preset = preset
        self.palette = palette
        self.bass = bass
        self.mid = mid
        self.treble = treble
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
        mtkView.clearColor = MTLClearColor(red: 0.03, green: 0.03, blue: 0.04, alpha: 1.0)

        context.coordinator.setup(view: mtkView)
        mtkView.delegate = context.coordinator

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.cancelsTouchesInView = false
        mtkView.addGestureRecognizer(tap)
        return mtkView
    }

    public func updateUIView(_ uiView: MTKView, context: Context) {
        uiView.isPaused = isPaused
        context.coordinator.targetPreset = preset
        context.coordinator.targetPalette = palette
        context.coordinator.targetBass = bass
        context.coordinator.targetMid = mid
        context.coordinator.targetTreble = treble
    }

    public final class Coordinator: NSObject, MTKViewDelegate {
        private var commandQueue: MTLCommandQueue?
        private var pipelineState: MTLRenderPipelineState?
        private var startTime = CACurrentMediaTime()

        var targetPreset: ShaderStagePreset = .auraMesh
        var targetPalette: StagePalette = .obsidianRose
        var currentPalette: StagePalette = .obsidianRose
        var targetBass: Float = 0
        var targetMid: Float = 0
        var targetTreble: Float = 0

        private var smoothBass: Float = 0
        private var smoothMid: Float = 0
        private var smoothTreble: Float = 0
        private var touchPoint = SIMD2<Float>(0.5, 0.5)
        private var touchImpulse: Float = 0

        func setup(view: MTKView) {
            guard let device = view.device else { return }
            self.commandQueue = device.makeCommandQueue()

            let library: MTLLibrary?
            if let modLib = try? device.makeDefaultLibrary(bundle: Bundle.module) {
                library = modLib
            } else {
                library = device.makeDefaultLibrary()
            }

            guard let lib = library,
                  let vFunc = lib.makeFunction(name: "duotoneFullscreenVertex"),
                  let fFunc = lib.makeFunction(name: "duotoneStageFragment") else {
                return
            }

            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = vFunc
            desc.fragmentFunction = fFunc
            desc.colorAttachments[0].pixelFormat = view.colorPixelFormat
            self.pipelineState = try? device.makeRenderPipelineState(descriptor: desc)
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view, view.bounds.width > 0, view.bounds.height > 0 else { return }
            let loc = gesture.location(in: view)
            touchPoint = SIMD2<Float>(
                Float(loc.x / view.bounds.width),
                Float(1.0 - loc.y / view.bounds.height)
            )
            touchImpulse = 1.0
        }

        public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        public func draw(in view: MTKView) {
            guard let pipelineState,
                  let commandQueue,
                  let drawable = view.currentDrawable,
                  let descriptor = view.currentRenderPassDescriptor,
                  let commandBuffer = commandQueue.makeCommandBuffer(),
                  let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else {
                return
            }

            // Smooth palette & spectrum interpolation for velvet transitions
            let lerpSpeed: Float = 0.04
            currentPalette.c0 = mix(currentPalette.c0, targetPalette.c0, t: lerpSpeed)
            currentPalette.c1 = mix(currentPalette.c1, targetPalette.c1, t: lerpSpeed)
            currentPalette.c2 = mix(currentPalette.c2, targetPalette.c2, t: lerpSpeed)
            currentPalette.c3 = mix(currentPalette.c3, targetPalette.c3, t: lerpSpeed)

            smoothBass += (targetBass - smoothBass) * 0.18
            smoothMid += (targetMid - smoothMid) * 0.18
            smoothTreble += (targetTreble - smoothTreble) * 0.22
            touchImpulse = max(0, touchImpulse * 0.94 - 0.005)

            var uniforms = StageUniforms(
                time: Float(CACurrentMediaTime() - startTime),
                bass: smoothBass,
                mid: smoothMid,
                treble: smoothTreble,
                resolution: SIMD2<Float>(Float(view.drawableSize.width), Float(view.drawableSize.height)),
                touchPoint: touchPoint,
                touchImpulse: touchImpulse,
                mode: Int32(targetPreset.rawValue),
                color0: currentPalette.c0,
                color1: currentPalette.c1,
                color2: currentPalette.c2,
                color3: currentPalette.c3
            )

            encoder.setRenderPipelineState(pipelineState)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<StageUniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()

            commandBuffer.present(drawable)
            commandBuffer.commit()
        }

        private func mix(_ a: SIMD4<Float>, _ b: SIMD4<Float>, t: Float) -> SIMD4<Float> {
            a + (b - a) * t
        }
    }
}
