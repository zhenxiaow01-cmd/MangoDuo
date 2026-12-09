import SwiftUI

public struct PosterCardView: View {
    public let show: MGTVShow

    public init(show: MGTVShow) {
        self.show = show
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topTrailing) {
                posterBackground
                    .aspectRatio(0.72, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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
                                    colors: [.clear, .black.opacity(0.78)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }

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

    @ViewBuilder
    private var posterBackground: some View {
        if let url = URL(string: show.coverURL), !show.coverURL.isEmpty {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill()
                default:
                    placeholderGradient
                }
            }
        } else {
            placeholderGradient
        }
    }

    private var placeholderGradient: some View {
        LinearGradient(
            colors: [
                Color(red: 1.0, green: 0.45, blue: 0.09).opacity(0.55),
                Color(red: 0.16, green: 0.10, blue: 0.08)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .overlay(
            VStack(spacing: 6) {
                Image(systemName: "play.tv.fill")
                    .font(.title2)
                    .foregroundStyle(.white.opacity(0.7))
                Text(show.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)
            }
        )
    }
}
