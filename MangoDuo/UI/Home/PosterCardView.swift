import SwiftUI

public struct PosterCardView: View {
    public let show: MGTVShow
    public let showPlatformBadge: Bool

    public init(show: MGTVShow, showPlatformBadge: Bool = false) {
        self.show = show
        self.showPlatformBadge = showPlatformBadge
    }

    private var platformAccent: Color {
        show.platform == .tencent
            ? Color(red: 0.08, green: 0.78, blue: 0.96)
            : Color(red: 1.0, green: 0.52, blue: 0.14)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Color.clear
                .aspectRatio(0.72, contentMode: .fit)
                .overlay {
                    CachedMGTVImage(urlString: show.coverURL) {
                        placeholderGradient
                    }
                    .transition(.opacity)
                }
                .clipped()
                .overlay(alignment: .topLeading) {
                    if showPlatformBadge {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(platformAccent)
                                .frame(width: 6, height: 6)
                            Text(show.platform.shortBadge)
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.68), in: Capsule())
                        .overlay(Capsule().strokeBorder(platformAccent.opacity(0.45), lineWidth: 0.6))
                        .padding(7)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if !show.updateInfo.isEmpty || !show.score.isEmpty {
                        HStack(spacing: 6) {
                            if !show.updateInfo.isEmpty {
                                Text(show.updateInfo)
                                    .font(.caption2.weight(.medium))
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            if !show.score.isEmpty && show.score != "0" && show.score != "0.0" {
                                Text(show.score)
                                    .font(.caption2.weight(.heavy))
                                    .foregroundStyle(Color(red: 1.0, green: 0.72, blue: 0.25))
                            }
                        }
                        .foregroundStyle(.white.opacity(0.96))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 7)
                        .background(
                            LinearGradient(
                                stops: [
                                    .init(color: .clear, location: 0.0),
                                    .init(color: .black.opacity(0.55), location: 0.45),
                                    .init(color: .black.opacity(0.90), location: 1.0)
                                ],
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
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(.white.opacity(0.13), lineWidth: 0.8)
                )
                .shadow(color: .black.opacity(0.32), radius: 8, x: 0, y: 4)
                .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))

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
