import SwiftUI

public enum EpisodeGridStyle {
    case outerOneHanded    // 3-column thumb-friendly pills on outer folded screen
    case innerSidePanel    // Adaptive tiles in unfolded landscape right pane
    case tabletopCompact   // Wide dense grid in half-fold tabletop lower deck
    case standard          // Default adaptive grid for portrait unfolded / iPad
}

public enum EpisodeFilterMode: String, CaseIterable, Identifiable {
    case all = "全部"
    case mainOnly = "只看正片"
    case extras = "加更抢鲜"

    public var id: String { rawValue }
}

public struct EpisodeGridPanel: View {
    @ObservedObject var session: PlaybackSessionStore
    @ObservedObject private var dataService = MGTVDataService.shared
    public let layoutStyle: EpisodeGridStyle

    @State private var filterMode: EpisodeFilterMode = .all
    @AppStorage("md.episodeReverseOrder") private var reverseOrder: Bool = false

    public init(session: PlaybackSessionStore, layoutStyle: EpisodeGridStyle = .standard) {
        self.session = session
        self.layoutStyle = layoutStyle
    }

    public init(session: PlaybackSessionStore, compactGrid: Bool) {
        self.session = session
        self.layoutStyle = compactGrid ? .innerSidePanel : .standard
    }

    private var displayedEpisodes: [MGTVEpisode] {
        let filtered: [MGTVEpisode]
        switch filterMode {
        case .all:
            filtered = session.episodes
        case .mainOnly:
            filtered = session.episodes.filter(\.isMainFeature)
        case .extras:
            filtered = session.episodes.filter { $0.isBonusOrExtra || $0.isTrailer }
        }
        return reverseOrder ? Array(filtered.reversed()) : filtered
    }

    public var body: some View {
        ScrollViewReader { proxy in
            VStack(spacing: 0) {
                if !session.episodes.isEmpty {
                    filterAndSortBar(onLocateCurrent: {
                        if let curId = session.currentEpisode?.id {
                            withAnimation(.snappy(duration: 0.25)) {
                                proxy.scrollTo(curId, anchor: .center)
                            }
                        }
                    })
                    Divider()
                }

                ScrollView {
                    if session.episodes.isEmpty {
                        ContentUnavailableView(
                            "暂无分集列表",
                            systemImage: "list.bullet.rectangle",
                            description: Text("正在同步剧集分集信息")
                        )
                        .padding(.top, 28)
                    } else if displayedEpisodes.isEmpty {
                        ContentUnavailableView(
                            "当前筛选下暂无分集",
                            systemImage: "line.3.horizontal.decrease.circle",
                            description: Text("切换为「全部」查看所有分集与花絮")
                        )
                        .padding(.top, 28)
                    } else {
                        VStack(spacing: 12) {
                            LazyVGrid(columns: gridColumns, spacing: 10) {
                                ForEach(displayedEpisodes) { episode in
                                    let isCurrent = session.currentEpisode?.videoId == episode.videoId
                                    Button {
                                        let savedStart = isCurrent ? 0 : dataService.resumePosition(forVideoId: episode.videoId)
                                        Task { await session.playEpisode(episode, startAt: savedStart) }
                                    } label: {
                                        episodeCell(episode: episode, isCurrent: isCurrent)
                                    }
                                    .buttonStyle(.plain)
                                    .id(episode.id)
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
                                            Text("加载更多分集（当前 \(session.episodes.count) 期/集）")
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
            .onAppear {
                if let curId = session.currentEpisode?.id {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        proxy.scrollTo(curId, anchor: .center)
                    }
                }
            }
        }
    }

    private func filterAndSortBar(onLocateCurrent: @escaping () -> Void) -> some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(EpisodeFilterMode.allCases) { mode in
                        let selected = filterMode == mode
                        Button {
                            withAnimation(.snappy(duration: 0.18)) {
                                filterMode = mode
                            }
                        } label: {
                            Text(filterTitle(for: mode))
                                .font(.caption2.weight(selected ? .bold : .medium))
                                .foregroundStyle(selected ? Color.white : Color.secondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    selected ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.ultraThinMaterial),
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if session.currentEpisode != nil {
                Button {
                    onLocateCurrent()
                } label: {
                    Image(systemName: "scope")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                        .padding(6)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(.plain)
            }

            Button {
                withAnimation(.snappy(duration: 0.18)) {
                    reverseOrder.toggle()
                }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: reverseOrder ? "arrow.down.to.line" : "arrow.up.to.line")
                    Text(reverseOrder ? "最新" : "正序")
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(reverseOrder ? Color.orange : Color.primary)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(reverseOrder ? Color.orange.opacity(0.5) : Color.white.opacity(0.1), lineWidth: 0.7)
                )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
    }

    private func filterTitle(for mode: EpisodeFilterMode) -> String {
        switch mode {
        case .all:
            return "全部(\(session.episodes.count))"
        case .mainOnly:
            let count = session.episodes.filter(\.isMainFeature).count
            return "正片(\(count))"
        case .extras:
            let count = session.episodes.filter { $0.isBonusOrExtra || $0.isTrailer }.count
            return "加更(\(count))"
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
                    Text("预告")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color.secondary, in: Capsule())
                }
            }

            if !episode.subTitle.isEmpty && episode.subTitle != episode.indexLabel {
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

            // Netflix-style per-episode watched progress bar along the bottom edge
            let watched = dataService.progressFraction(forVideoId: episode.videoId)
            if watched > 0.02 {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.14))
                        Capsule()
                            .fill(Color.orange)
                            .frame(width: max(4, geo.size.width * watched))
                    }
                }
                .frame(height: 3)
                .padding(.top, 2)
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
