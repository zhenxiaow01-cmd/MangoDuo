import SwiftUI

public struct PosterCardView: View {
    public let show: MGTVShow

    public init(show: MGTVShow) {
        self.show = show
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Strictly lock the card's 0.72 aspect box BEFORE overlaying the scaledToFill image,
            // preventing landscape banners from ever overflowing neighboring grid columns.
            Color.clear
                .aspectRatio(0.72, contentMode: .fit)
                .overlay {
                    CachedMGTVImage(urlString: show.coverURL) {
                        placeholderGradient
                    }
                }
                .clipped()
                .overlay(alignment: .bottomLeading) {
                    if !show.updateInfo.isEmpty || !show.score.isEmpty {
                        HStack(spacing: 6) {
                            if !show.updateInfo.isEmpty {
                                Text(show.updateInfo)
                                    .font(.caption2.weight(.medium))
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            if !show.score.isEmpty {
                                Text(show.score)
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(Color.orange)
                            }
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            LinearGradient(
                                colors: [.clear, .black.opacity(0.82)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if !show.badgeText.isEmpty {
                        Text(show.badgeText)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.orange.gradient, in: Capsule())
                            .padding(7)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            Text(show.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            if !show.subtitle.isEmpty {
                Text(show.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private var placeholderGradient: some View {
        LinearGradient(
            colors: [
                Color(red: 1.0, green: 0.45, blue: 0.09).opacity(0.45),
                Color(red: 0.14, green: 0.10, blue: 0.08)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .overlay(
            VStack(spacing: 6) {
                Image(systemName: "play.tv.fill")
                    .font(.title2)
                    .foregroundStyle(.white.opacity(0.65))
                Text(show.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.88))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .padding(.horizontal, 8)
            }
        )
    }
}
