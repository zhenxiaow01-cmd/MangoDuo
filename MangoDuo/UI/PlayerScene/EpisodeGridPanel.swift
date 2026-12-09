import SwiftUI

public enum EpisodeGridStyle {
    case outerOneHanded    // 4-column thumb-friendly pills on outer folded screen
    case innerSidePanel    // 3-column compact tiles in unfolded landscape right pane
    case tabletopCompact   // Wide dense grid in half-fold tabletop lower deck
    case standard          // Default adaptive grid for portrait unfolded / iPad
}

public struct EpisodeGridPanel: View {
    @ObservedObject var session: PlaybackSessionStore
    public let layoutStyle: EpisodeGridStyle

    public init(session: PlaybackSessionStore, layoutStyle: EpisodeGridStyle = .standard) {
        self.session = session
        self.layoutStyle = layoutStyle
    }

    public init(session: PlaybackSessionStore, compactGrid: Bool) {
        self.session = session
        self.layoutStyle = compactGrid ? .innerSidePanel : .standard
    }

    public var body: some View {
        ScrollView {
            if session.episodes.isEmpty {
                ContentUnavailableView(
                    "暂无分集列表",
                    systemImage: "list.bullet.rectangle",
                    description: Text("正在同步剧集分集信息")
                )
                .padding(.top, 28)
            } else {
                LazyVGrid(columns: gridColumns, spacing: 10) {
                    ForEach(session.episodes) { episode in
                        let isCurrent = session.currentEpisode?.videoId == episode.videoId
                        Button {
                            Task { await session.playEpisode(episode, startAt: 0) }
                        } label: {
                            episodeCell(episode: episode, isCurrent: isCurrent)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(12)
            }
        }
    }

    private var gridColumns: [GridItem] {
        switch layoutStyle {
        case .outerOneHanded:
            return Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)
        case .innerSidePanel:
            return [GridItem(.adaptive(minimum: 74), spacing: 8)]
        case .tabletopCompact:
            return [GridItem(.adaptive(minimum: 84), spacing: 8)]
        case .standard:
            return [GridItem(.adaptive(minimum: 112), spacing: 10)]
        }
    }

    @ViewBuilder
    private func episodeCell(episode: MGTVEpisode, isCurrent: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                if isCurrent {
                    Image(systemName: "waveform")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.orange)
                }
                Text(episode.indexLabel)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(isCurrent ? .orange : .primary)
                    .lineLimit(1)
                Spacer(minLength: 2)
                if episode.isVIP {
                    Text("VIP")
                        .font(.system(size: 8.5, weight: .heavy))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 1.5)
                        .background(
                            LinearGradient(
                                colors: [Color(red: 0.98, green: 0.80, blue: 0.34), Color(red: 0.84, green: 0.58, blue: 0.16)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            in: Capsule()
                        )
                } else if episode.isTrailer {
                    Text("预")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color.secondary, in: Capsule())
                }
            }

            if layoutStyle == .standard && !episode.subTitle.isEmpty {
                Text(episode.subTitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            } else if !episode.durationText.isEmpty {
                Text(episode.durationText)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, layoutStyle == .outerOneHanded ? 8 : 10)
        .padding(.vertical, layoutStyle == .outerOneHanded ? 10 : 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            isCurrent
                ? AnyShapeStyle(Color.orange.opacity(0.2))
                : AnyShapeStyle(.ultraThinMaterial),
            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(isCurrent ? Color.orange : Color.white.opacity(0.08), lineWidth: isCurrent ? 1.5 : 0.7)
        )
    }
}
