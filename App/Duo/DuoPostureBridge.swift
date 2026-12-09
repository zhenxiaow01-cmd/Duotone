import DuotoneCore
import SwiftUI

/// Reads live iPhone Duo hinge state (`onHingeChange`) on iOS 27.1+ / 27.2 SDKs,
/// verified against Xcode 27 toolchain.
struct DuoHingeObserverModifier: ViewModifier {
    @Binding var hingeDegrees: Double?
    @Binding var isClosed: Bool

    func body(content: Content) -> some View {
        if #available(iOS 27.1, *) {
            content.onHingeChange(isEnabled: true) { _, newValue in
                guard let hinge = newValue.hinge else {
                    Task { @MainActor in
                        hingeDegrees = nil
                        isClosed = false
                    }
                    return
                }
                let degrees = hinge.angle.degrees
                let closed: Bool
                switch hinge.status {
                case .closed:
                    closed = true
                default:
                    closed = false
                }
                Task { @MainActor in
                    isClosed = closed
                    hingeDegrees = degrees
                }
            }
        } else {
            content
        }
    }
}

extension View {
    func observeDuoHinge(degrees: Binding<Double?>, isClosed: Binding<Bool>) -> some View {
        modifier(DuoHingeObserverModifier(hingeDegrees: degrees, isClosed: isClosed))
    }
}

/// Extracts hardware fold division & outer-screen camera occlusion regions from GeometryProxy on iOS 27.1+ / 27.2.
enum DuoHardwareProbe {
    static func divisionRect(from geo: GeometryProxy) -> CGRect? {
        if #available(iOS 27.1, *) {
            return geo.reservedRegions(kind: .division).first(where: { $0.isActive })?.frame
                ?? geo.reservedRegions(kind: .division).first?.frame
        }
        return nil
    }

    static func cameraOcclusionRect(from geo: GeometryProxy) -> CGRect? {
        if let raw = ProcessInfo.processInfo.environment["DUO_CAMERA"] {
            let nums = raw.split(separator: ",").compactMap { Double($0) }
            if nums.count == 4 {
                return CGRect(x: nums[0], y: nums[1], width: nums[2], height: nums[3])
            }
        }
        if #available(iOS 27.1, *) {
            return geo.reservedRegions(kind: .occlusion)
                .filter { $0.frame.width < 80 && $0.frame.height < 80 && $0.frame.minY < 130 }
                .map(\.frame)
                .first
        }
        return nil
    }

    static func resolveLayout(
        geo: GeometryProxy,
        hingeDegrees: Double?,
        isClosed: Bool,
        manualTabletopPreview: Bool
    ) -> DuoStageGeometry {
        let env = ProcessInfo.processInfo.environment
        return DuoStageGeometry.compute(
            size: geo.size,
            divisionRect: divisionRect(from: geo),
            cameraOcclusionRect: cameraOcclusionRect(from: geo),
            hingeDegrees: hingeDegrees,
            isClosed: isClosed,
            forceFoldOverride: manualTabletopPreview || env["DUO_FOLD"] == "1",
            forceFlatOverride: env["DUO_FLAT"] == "1"
        )
    }
}
