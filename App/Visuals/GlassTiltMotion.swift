import CoreMotion
import SwiftUI
import UIKit

/// Inspired by YinDuo's `GlassTiltMotion`:
/// Reads 30Hz device gyroscope/gravity tilt with auto-recentering zero-point (tau ~3s),
/// low-pass smoothing, and soft `tanh` clamping (±10°) to give album art & vinyl realistic crystal light refraction.
@MainActor
final class GlassTiltMotion: ObservableObject {
    static let shared = GlassTiltMotion()

    @Published private(set) var tiltX: Double = 0 // -1...1 (left/right roll)
    @Published private(set) var tiltY: Double = 0 // -1...1 (up/down pitch)

    private let manager = CMMotionManager()
    private var zeroRoll: Double = 0
    private var zeroPitch: Double = 0
    private var initializedZero = false
    private var running = false

    private init() {}

    func startIfAllowed() {
        guard !running,
              manager.isDeviceMotionAvailable,
              !ProcessInfo.processInfo.isLowPowerModeEnabled,
              !UIAccessibility.isReduceMotionEnabled else { return }

        running = true
        initializedZero = false
        manager.deviceMotionUpdateInterval = 1.0 / 30.0
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let gravity = motion?.gravity else { return }
            let rawX = gravity.x
            let rawY = gravity.y

            if !self.initializedZero {
                self.zeroRoll = rawX
                self.zeroPitch = rawY
                self.initializedZero = true
            }

            // Gently drift zero-point toward current holding posture (~3s tau)
            let zeroAlpha = 0.015
            self.zeroRoll += (rawX - self.zeroRoll) * zeroAlpha
            self.zeroPitch += (rawY - self.zeroPitch) * zeroAlpha

            let relX = tanh((rawX - self.zeroRoll) * 2.6)
            let relY = tanh((rawY - self.zeroPitch) * 2.6)

            // Low-pass smooth for silky refraction
            self.tiltX += (relX - self.tiltX) * 0.22
            self.tiltY += (relY - self.tiltY) * 0.22
        }
    }

    func stop() {
        guard running else { return }
        running = false
        manager.stopDeviceMotionUpdates()
        withAnimation(.easeOut(duration: 0.4)) {
            tiltX = 0
            tiltY = 0
        }
    }
}
