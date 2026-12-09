import SwiftUI

public struct PosterCardView: View {
    public let show: MGTVShow

    public init(show: MGTVShow) {
        self.show = show
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear
                .aspectRatio(0.72, contentMode: .fit)
                .overlay {
                    CachedMGTVImage(urlString: show.coverURL) {
                        placeholderGradient
                    }
                    .transition(.opacity)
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
                                    .font(.caption2.weight(.heavy))
                                    .foregroundStyle(Color(red: 1.0, green: 0.72, blue: 0.25))
                            }
                        }
                        .foregroundStyle(.white.opacity(0.95))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            LinearGradient(
                                colors: [.clear, .black.opacity(0.86)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if !show.badgeText.isEmpty {
                        badgePill(text: show.badgeText)
                            .padding(7)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(.white.opacity(0.11), lineWidth: 0.8)
                )
                .shadow(color: .black.opacity(0.28), radius: 6, x: 0, y: 3)
                .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))

            Text(show.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            if !show.subtitle.isEmpty {
                Text(show.subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private func badgePill(text: String) -> some View {
        let isVIPBadge = text.uppercased().contains("VIP") || text.contains("会员") || text.contains("SVIP")
        if isVIPBadge {
            Text(text)
                .font(.system(size: 10, weight: .heavy))
                .foregroundStyle(.black)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    LinearGradient(
                        colors: [Color(red: 0.99, green: 0.84, blue: 0.40), Color(red: 0.84, green: 0.58, blue: 0.16)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: Capsule()
                )
        } else {
            Text(text)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    LinearGradient(
                        colors: [Color(red: 1.0, green: 0.50, blue: 0.12), Color(red: 0.95, green: 0.30, blue: 0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: Capsule()
                )
        }
    }

    private var placeholderGradient: some View {
        LinearGradient(
            colors: [
                Color(red: 0.92, green: 0.42, blue: 0.10).opacity(0.42),
                Color(red: 0.12, green: 0.09, blue: 0.08)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .overlay(
            VStack(spacing: 6) {
                Image(systemName: "play.tv.fill")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.55))
                Text(show.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .padding(.horizontal, 8)
            }
        )
    }
}
