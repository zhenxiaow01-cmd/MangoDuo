import SwiftUI

public enum EpisodeGridStyle {
    case outerOneHanded    // 3-column thumb-friendly pills on outer folded screen (fits "第12期" + VIP)
    case innerSidePanel    // Adaptive tiles in unfolded landscape right pane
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
                VStack(spacing: 12) {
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

                    if session.hasMoreEpisodes {
                        Button {
                            Task { await session.loadMoreEpisodes() }
                        } label: {
                            HStack(spacing: 6) {
                                Spacer()
                                if session.isLoadingMoreEpisodes {
                                    ProgressView().scaleEffect(0.8)
                                } else {
                                    Image(systemName: "arrow.down.circle")
                                    Text("加载更多分集（当前 \(session.episodes.count) 集）")
                                        .font(.caption.weight(.semibold))
                                }
                                Spacer()
                            }
                            .padding(.vertical, 10)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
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
            return Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)
        case .innerSidePanel:
            return [GridItem(.adaptive(minimum: 104), spacing: 8)]
        case .tabletopCompact:
            return [GridItem(.adaptive(minimum: 112), spacing: 8)]
        case .standard:
            return [GridItem(.adaptive(minimum: 132), spacing: 10)]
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
                    .minimumScaleFactor(0.8)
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
                    Text("看点")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color.secondary, in: Capsule())
                }
            }

            if !episode.subTitle.isEmpty && episode.subTitle != episode.indexLabel && layoutStyle != .outerOneHanded {
                Text(episode.subTitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else if !episode.durationText.isEmpty {
                Text(episode.durationText)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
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
