import CoreGraphics
import Foundation

/// Foldable posture states for iPhone Duo (iOS 27.1+ / 27.2) and classic iPhone/iPad.
public enum DuoPosture: String, Equatable, Sendable {
    /// Outer 5.4" display (or standard single-screen iPhone).
    case compactOuter
    /// Unfolded 7.6" inner display (hinge >= 160°, or iPad wide canvas) — side-by-side editorial split.
    case unfoldedFlat
    /// Half-folded horizontally (hinge < 160°, horizontal fold line): top display stage + bottom Hi-Fi console.
    case tabletopHorizontal
    /// Half-folded vertically (hinge < 160°, vertical fold line): left stage + right panel.
    case bookVertical
}

/// Pure geometric layout model for iPhone Duo's 3 postures & camera occlusion avoidance.
/// UIKit-free so it can be deterministically unit-tested via `swift test`.
public struct DuoStageGeometry: Equatable, Sendable {
    public let posture: DuoPosture
    public let canvasSize: CGSize
    public let stageRect: CGRect
    public let inspectorRect: CGRect?
    public let hingeSeamRect: CGRect?
    public let topSafeInsetForCamera: CGFloat

    public var isSplit: Bool { inspectorRect != nil }
    public var isHalfFolded: Bool { posture == .tabletopHorizontal || posture == .bookVertical }

    /// Computes optimal rects for all postures while ensuring no content crosses the fold seam or camera hole.
    public static func compute(
        size: CGSize,
        divisionRect: CGRect?,
        cameraOcclusionRect: CGRect?,
        hingeDegrees: Double?,
        isClosed: Bool,
        forceFoldOverride: Bool = false,
        forceFlatOverride: Bool = false
    ) -> DuoStageGeometry {
        let bounds = CGRect(origin: .zero, size: size)
        let cameraInset: CGFloat = {
            guard let cam = cameraOcclusionRect else { return 0 }
            return max(0, cam.maxY + 8)
        }()

        // 1. Explicitly half-folded (< 160°) with an active division seam.
        let isFlatAngle = forceFlatOverride || (hingeDegrees ?? 180.0) >= 160.0
        if !isClosed, !isFlatAngle, let seam = divisionRect, seam.width > 0 || seam.height > 0 {
            if seam.width >= seam.height {
                // Horizontal hinge -> Tabletop posture (Top stage, Bottom Hi-Fi console)
                let topRect = CGRect(x: 0, y: 0, width: bounds.width, height: max(0, seam.minY))
                let bottomY = min(bounds.height, seam.maxY)
                let bottomRect = CGRect(x: 0, y: bottomY, width: bounds.width, height: max(0, bounds.height - bottomY))
                return DuoStageGeometry(
                    posture: .tabletopHorizontal,
                    canvasSize: size,
                    stageRect: topRect,
                    inspectorRect: bottomRect,
                    hingeSeamRect: seam,
                    topSafeInsetForCamera: cameraInset
                )
            } else {
                // Vertical hinge -> Book posture (Left stage, Right lyrics/library/AI panel)
                let leftRect = CGRect(x: 0, y: 0, width: max(0, seam.minX), height: bounds.height)
                let rightX = min(bounds.width, seam.maxX)
                let rightRect = CGRect(x: rightX, y: 0, width: max(0, bounds.width - rightX), height: bounds.height)
                return DuoStageGeometry(
                    posture: .bookVertical,
                    canvasSize: size,
                    stageRect: leftRect,
                    inspectorRect: rightRect,
                    hingeSeamRect: seam,
                    topSafeInsetForCamera: cameraInset
                )
            }
        }

        // 2. Debug override for testing tabletop layout in Simulator / non-foldable devices.
        if forceFoldOverride {
            let seamHeight: CGFloat = 12
            let midY = (bounds.height - seamHeight) * 0.5
            let seam = CGRect(x: 0, y: midY, width: bounds.width, height: seamHeight)
            return DuoStageGeometry(
                posture: .tabletopHorizontal,
                canvasSize: size,
                stageRect: CGRect(x: 0, y: 0, width: bounds.width, height: midY),
                inspectorRect: CGRect(x: 0, y: seam.maxY, width: bounds.width, height: bounds.height - seam.maxY),
                hingeSeamRect: seam,
                topSafeInsetForCamera: cameraInset
            )
        }

        // 3. Fully unfolded iPhone Duo inner screen (7.6" ~626pt wide) or iPad / landscape wide canvas.
        let isWideUnfolded = !isClosed && (size.width >= 560 || (divisionRect != nil && isFlatAngle))
        if isWideUnfolded {
            let seamPadding: CGFloat = 16
            if let seam = divisionRect, seam.height > seam.width {
                // Respect actual vertical center seam even when flat
                let leftWidth = max(240, seam.minX - seamPadding * 0.5)
                let rightX = min(bounds.width - 240, seam.maxX + seamPadding * 0.5)
                return DuoStageGeometry(
                    posture: .unfoldedFlat,
                    canvasSize: size,
                    stageRect: CGRect(x: 0, y: 0, width: leftWidth, height: bounds.height),
                    inspectorRect: CGRect(x: rightX, y: 0, width: max(0, bounds.width - rightX), height: bounds.height),
                    hingeSeamRect: seam,
                    topSafeInsetForCamera: cameraInset
                )
            } else {
                // Balanced editorial split (48% visual stage / 52% inspector with central fold clearance)
                let gap: CGFloat = 18
                let leftW = floor((bounds.width - gap) * 0.48)
                let rightX = leftW + gap
                return DuoStageGeometry(
                    posture: .unfoldedFlat,
                    canvasSize: size,
                    stageRect: CGRect(x: 0, y: 0, width: leftW, height: bounds.height),
                    inspectorRect: CGRect(x: rightX, y: 0, width: bounds.width - rightX, height: bounds.height),
                    hingeSeamRect: CGRect(x: leftW, y: 0, width: gap, height: bounds.height),
                    topSafeInsetForCamera: cameraInset
                )
            }
        }

        // 4. Compact Outer Display (5.4" closed) or standard iPhone.
        return DuoStageGeometry(
            posture: .compactOuter,
            canvasSize: size,
            stageRect: bounds,
            inspectorRect: nil,
            hingeSeamRect: nil,
            topSafeInsetForCamera: cameraInset
        )
    }
}
