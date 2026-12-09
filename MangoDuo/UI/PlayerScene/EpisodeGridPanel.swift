import SwiftUI

public struct EpisodeGridPanel: View {
    @ObservedObject var session: PlaybackSessionStore
    public let compactGrid: Bool

    public init(session: PlaybackSessionStore, compactGrid: Bool = false) {
        self.session = session
        self.compactGrid = compactGrid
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
                let columns = [GridItem(.adaptive(minimum: compactGrid ? 78 : 110), spacing: 10)]
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(session.episodes) { episode in
                        let isCurrent = session.currentEpisode?.videoId == episode.videoId
                        Button {
                            Task { await session.playEpisode(episode, startAt: 0) }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 4) {
                                    if isCurrent {
                                        Image(systemName: "waveform")
                                            .font(.caption2)
                                            .foregroundStyle(.orange)
                                    }
                                    Text(episode.indexLabel)
                                        .font(.caption.weight(.bold))
                                        .lineLimit(1)
                                    Spacer(minLength: 2)
                                    if episode.isVIP {
                                        Text("VIP")
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundStyle(.black)
                                            .padding(.horizontal, 4)
                                            .padding(.vertical, 1)
                                            .background(Color.yellow, in: Capsule())
                                    } else if episode.isTrailer {
                                        Text("预")
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 4)
                                            .padding(.vertical, 1)
                                            .background(Color.secondary, in: Capsule())
                                    }
                                }

                                if !compactGrid && !episode.subTitle.isEmpty {
                                    Text(episode.subTitle)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                } else if !episode.durationText.isEmpty {
                                    Text(episode.durationText)
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                isCurrent
                                    ? AnyShapeStyle(Color.orange.opacity(0.22))
                                    : AnyShapeStyle(.ultraThinMaterial),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(isCurrent ? Color.orange : Color.clear, lineWidth: 1.5)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(12)
            }
        }
    }
}
