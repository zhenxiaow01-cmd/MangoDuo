import CoreGraphics
import SwiftUI

/// Represents the active physical/layout posture of iPhone Duo, iPad, or standard iPhone.
public enum DuoPosture: Equatable, Sendable {
    /// Folded outer screen or standard compact iPhone.
    case outerCompact
    /// Unfolded inner screen in landscape (e.g. 890x626 pt) or iPad landscape.
    case innerLandscapeSplit
    /// Unfolded inner screen in portrait (e.g. 626x890 pt) or iPad portrait.
    case innerPortrait
    /// Half-folded tabletop posture with a horizontal physical crease splitting top & bottom.
    case halfFoldTabletop(creaseY: CGFloat, creaseHeight: CGFloat)
    /// Half-folded book posture with a vertical physical crease splitting left & right.
    case halfFoldBook(creaseX: CGFloat, creaseWidth: CGFloat)

    public var displayName: String {
        switch self {
        case .outerCompact: return "外屏折叠态"
        case .innerLandscapeSplit: return "内屏展开横屏"
        case .innerPortrait: return "内屏展开竖屏"
        case .halfFoldTabletop: return "半折悬停态"
        case .halfFoldBook: return "半折书本态"
        }
    }

    public var isHalfFolded: Bool {
        switch self {
        case .halfFoldTabletop, .halfFoldBook: return true
        default: return false
        }
    }

    public var isUnfoldedOrLarge: Bool {
        switch self {
        case .outerCompact: return false
        default: return true
        }
    }
}

/// Resolved geometry for the primary (video/content) and secondary (controls/episodes/comments) panes.
public struct DuoResolvedLayout: Equatable, Sendable {
    public let posture: DuoPosture
    public let containerSize: CGSize
    public let primaryFrame: CGRect
    public let secondaryFrame: CGRect
    public let creaseRect: CGRect?
    public let topOcclusionInset: CGFloat
    public let recommendedGridColumns: Int

    public init(
        posture: DuoPosture,
        containerSize: CGSize,
        primaryFrame: CGRect,
        secondaryFrame: CGRect,
        creaseRect: CGRect?,
        topOcclusionInset: CGFloat,
        recommendedGridColumns: Int
    ) {
        self.posture = posture
        self.containerSize = containerSize
        self.primaryFrame = primaryFrame
        self.secondaryFrame = secondaryFrame
        self.creaseRect = creaseRect
        self.topOcclusionInset = topOcclusionInset
        self.recommendedGridColumns = recommendedGridColumns
    }
}

/// Pure, unit-testable layout solver for iPhone Duo fold postures and crease avoidance.
public enum DuoLayoutMetrics {
    /// Minimum point width considered an unfolded iPhone Duo inner screen or tablet canvas.
    public static let unfoldedWidthThreshold: CGFloat = 560
    /// Minimum safety buffer around a physical fold crease so controls never clip across the hinge.
    public static let minimumCreaseBuffer: CGFloat = 8

    public static func resolve(
        containerSize: CGSize,
        divisionRects: [CGRect],
        occlusionRects: [CGRect],
        isPartiallyOpen: Bool,
        isCompactWidth: Bool
    ) -> DuoResolvedLayout {
        let width = max(containerSize.width, 1)
        let height = max(containerSize.height, 1)

        // Calculate top inset required to avoid inner camera or system occlusions near the top edge.
        let topOcclusionInset = occlusionRects
            .filter { $0.minY < height * 0.25 && $0.height > 0 }
            .map { $0.maxY }
            .max() ?? 0

        // Detect an active fold division region from iOS 27.1 reservedRegions(kind: .division).
        let activeDivision = divisionRects.first(where: { rect in
            let validHorizontal = rect.width >= width * 0.5 && rect.midY > height * 0.2 && rect.midY < height * 0.8
            let validVertical = rect.height >= height * 0.5 && rect.midX > width * 0.2 && rect.midX < width * 0.8
            return validHorizontal || validVertical
        })

        // 1. Half-folded posture driven by active division rect (preferred per Apple iOS 27.1 guidelines).
        if let division = activeDivision {
            let isHorizontalCrease = division.width >= division.height
            if isHorizontalCrease {
                let creaseH = max(division.height, minimumCreaseBuffer)
                let creaseY = max(0, min(division.midY - creaseH / 2, height - creaseH))
                let normalizedCrease = CGRect(x: 0, y: creaseY, width: width, height: creaseH)
                let topRect = CGRect(x: 0, y: 0, width: width, height: max(creaseY, 0))
                let bottomY = min(creaseY + creaseH, height)
                let bottomRect = CGRect(x: 0, y: bottomY, width: width, height: max(height - bottomY, 0))
                return DuoResolvedLayout(
                    posture: .halfFoldTabletop(creaseY: creaseY, creaseHeight: creaseH),
                    containerSize: containerSize,
                    primaryFrame: topRect,
                    secondaryFrame: bottomRect,
                    creaseRect: normalizedCrease,
                    topOcclusionInset: topOcclusionInset,
                    recommendedGridColumns: max(2, Int(width / 180))
                )
            } else {
                let creaseW = max(division.width, minimumCreaseBuffer)
                let creaseX = max(0, min(division.midX - creaseW / 2, width - creaseW))
                let normalizedCrease = CGRect(x: creaseX, y: 0, width: creaseW, height: height)
                let leftRect = CGRect(x: 0, y: 0, width: max(creaseX, 0), height: height)
                let rightX = min(creaseX + creaseW, width)
                let rightRect = CGRect(x: rightX, y: 0, width: max(width - rightX, 0), height: height)
                return DuoResolvedLayout(
                    posture: .halfFoldBook(creaseX: creaseX, creaseWidth: creaseW),
                    containerSize: containerSize,
                    primaryFrame: leftRect,
                    secondaryFrame: rightRect,
                    creaseRect: normalizedCrease,
                    topOcclusionInset: topOcclusionInset,
                    recommendedGridColumns: max(2, Int(rightRect.width / 150))
                )
            }
        }

        // 2. Fallback tabletop detection when hinge reports .partiallyOpen on landscape unfolded screen
        // even if a simulator omits an explicit non-zero division rect.
        if isPartiallyOpen && width >= unfoldedWidthThreshold {
            let isLandscape = width > height
            if isLandscape {
                let creaseH = minimumCreaseBuffer
                let creaseY = (height - creaseH) / 2
                let normalizedCrease = CGRect(x: 0, y: creaseY, width: width, height: creaseH)
                return DuoResolvedLayout(
                    posture: .halfFoldTabletop(creaseY: creaseY, creaseHeight: creaseH),
                    containerSize: containerSize,
                    primaryFrame: CGRect(x: 0, y: 0, width: width, height: creaseY),
                    secondaryFrame: CGRect(x: 0, y: creaseY + creaseH, width: width, height: height - (creaseY + creaseH)),
                    creaseRect: normalizedCrease,
                    topOcclusionInset: topOcclusionInset,
                    recommendedGridColumns: 4
                )
            } else {
                let creaseW = minimumCreaseBuffer
                let creaseX = (width - creaseW) / 2
                let normalizedCrease = CGRect(x: creaseX, y: 0, width: creaseW, height: height)
                return DuoResolvedLayout(
                    posture: .halfFoldBook(creaseX: creaseX, creaseWidth: creaseW),
                    containerSize: containerSize,
                    primaryFrame: CGRect(x: 0, y: 0, width: creaseX, height: height),
                    secondaryFrame: CGRect(x: creaseX + creaseW, y: 0, width: width - (creaseX + creaseW), height: height),
                    creaseRect: normalizedCrease,
                    topOcclusionInset: topOcclusionInset,
                    recommendedGridColumns: 2
                )
            }
        }

        // 3. Unfolded inner display or iPad (fully flat).
        let isLargeCanvas = !isCompactWidth || width >= unfoldedWidthThreshold
        if isLargeCanvas && width > height {
            // Inner landscape (e.g. iPhone Duo 890x626 pt): 62% cinema player on left, 38% panel on right (with room for trailing Duo gutter).
            let primaryW = floor(width * 0.62)
            let secondaryW = max(width - primaryW, 280)
            let adjustedPrimaryW = max(width - secondaryW, 320)
            let cols = width >= 820 ? 5 : 4
            return DuoResolvedLayout(
                posture: .innerLandscapeSplit,
                containerSize: containerSize,
                primaryFrame: CGRect(x: 0, y: 0, width: adjustedPrimaryW, height: height),
                secondaryFrame: CGRect(x: adjustedPrimaryW, y: 0, width: width - adjustedPrimaryW, height: height),
                creaseRect: nil,
                topOcclusionInset: topOcclusionInset,
                recommendedGridColumns: cols
            )
        } else if isLargeCanvas {
            // Inner portrait (e.g. iPhone Duo 626x890 pt): 16:9 cinema header + spacious bottom dual-column panel.
            let videoH = min(floor(width * 9.0 / 16.0), floor(height * 0.48))
            return DuoResolvedLayout(
                posture: .innerPortrait,
                containerSize: containerSize,
                primaryFrame: CGRect(x: 0, y: 0, width: width, height: videoH),
                secondaryFrame: CGRect(x: 0, y: videoH, width: width, height: max(height - videoH, 0)),
                creaseRect: nil,
                topOcclusionInset: topOcclusionInset,
                recommendedGridColumns: 3
            )
        }

        // 4. Folded outer display or standard compact iPhone.
        let compactVideoH = min(floor(width * 9.0 / 16.0), floor(height * 0.36))
        return DuoResolvedLayout(
            posture: .outerCompact,
            containerSize: containerSize,
            primaryFrame: CGRect(x: 0, y: 0, width: width, height: compactVideoH),
            secondaryFrame: CGRect(x: 0, y: compactVideoH, width: width, height: max(height - compactVideoH, 0)),
            creaseRect: nil,
            topOcclusionInset: topOcclusionInset,
            recommendedGridColumns: 2
        )
    }
}
