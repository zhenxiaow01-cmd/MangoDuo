import SwiftUI

/// Adaptive split container leveraging iOS 27.1 `ArrangementView` when appropriate,
/// and exact crease-aware frame positioning during half-folded iPhone Duo postures.
public struct DuoAdaptiveSplitContainer<Primary: View, Secondary: View>: View {
    public let layout: DuoResolvedLayout
    public let isFullScreen: Bool
    @ViewBuilder public let primary: () -> Primary
    @ViewBuilder public let secondary: () -> Secondary

    public init(
        layout: DuoResolvedLayout,
        isFullScreen: Bool = false,
        @ViewBuilder primary: @escaping () -> Primary,
        @ViewBuilder secondary: @escaping () -> Secondary
    ) {
        self.layout = layout
        self.isFullScreen = isFullScreen
        self.primary = primary
        self.secondary = secondary
    }

    public var body: some View {
        if isFullScreen {
            primary()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            switch layout.posture {
            case .halfFoldTabletop(let creaseY, let creaseHeight):
                // Strictly split across the horizontal physical hinge so no button crosses the fold.
                VStack(spacing: 0) {
                    primary()
                        .frame(width: layout.containerSize.width, height: max(creaseY, 120))
                        .clipped()

                    Color.black
                        .frame(height: creaseHeight)

                    secondary()
                        .frame(
                            width: layout.containerSize.width,
                            height: max(layout.containerSize.height - creaseY - creaseHeight, 120)
                        )
                        .clipped()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            case .halfFoldBook(let creaseX, let creaseWidth):
                // Strictly split across the vertical physical hinge.
                HStack(spacing: 0) {
                    primary()
                        .frame(width: max(creaseX, 160), height: layout.containerSize.height)
                        .clipped()

                    Color.black
                        .frame(width: creaseWidth)

                    secondary()
                        .frame(
                            width: max(layout.containerSize.width - creaseX - creaseWidth, 160),
                            height: layout.containerSize.height
                        )
                        .clipped()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

            case .innerLandscapeSplit:
                HStack(spacing: 0) {
                    primary()
                        .frame(width: layout.primaryFrame.width, height: layout.containerSize.height)
                        .clipped()

                    secondary()
                        .frame(width: layout.secondaryFrame.width, height: layout.containerSize.height)
                        .clipped()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

            case .innerPortrait, .outerCompact:
                if #available(iOS 27.1, *), layout.posture == .innerPortrait {
                    ArrangementView {
                        primary()
                            .frame(maxWidth: .infinity)
                            .frame(height: layout.primaryFrame.height)
                    } secondary: {
                        secondary()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .arrangementViewStyle(.split)
                } else {
                    VStack(spacing: 0) {
                        primary()
                            .frame(width: layout.containerSize.width, height: layout.primaryFrame.height)
                            .clipped()

                        secondary()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
        }
    }
}
