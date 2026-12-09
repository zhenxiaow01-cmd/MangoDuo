import SwiftUI

/// Adaptive search view: single-column on outer display, side-by-side split on unfolded landscape iPhone Duo.
public struct SearchView: View {
    public let layout: DuoResolvedLayout
    @ObservedObject var dataService: MGTVDataService
    @ObservedObject var playbackSession: PlaybackSessionStore

    @State private var query: String = ""
    @State private var results: [MGTVShow] = []
    @State private var isSearching: Bool = false
    @State private var hasSearched: Bool = false

    private let hotKeywords = ["后会友期", "大侦探", "乘风", "披荆斩棘", "歌手", "你好星期六", "密室大逃脱", "花儿与少年"]

    private var trailingInset: CGFloat {
        layout.posture == .innerLandscapeSplit ? 74 : 16
    }

    public var body: some View {
        NavigationStack {
            Group {
                if layout.posture == .innerLandscapeSplit {
                    HStack(spacing: 0) {
                        sidebarPanel
                            .frame(width: 240)
                        Divider()
                        resultsPanel
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            if !hasSearched && !isSearching {
                                discoveryContent
                                    .padding(.horizontal)
                            } else if isSearching {
                                ProgressView("正在搜索...")
                                    .frame(maxWidth: .infinity)
                                    .padding(.top, 60)
                            } else if results.isEmpty {
                                ContentUnavailableView(
                                    "未找到「\(query)」相关内容",
                                    systemImage: "magnifyingglass",
                                    description: Text("请尝试更简短的关键词，或直接粘贴芒果TV分享链接")
                                )
                                .padding(.top, 40)
                            } else {
                                resultsGrid
                                    .padding(.horizontal)
                            }
                        }
                        .padding(.vertical, 12)
                    }
                }
            }
            .navigationTitle("搜索芒果TV")
            .searchable(text: $query, prompt: "搜综艺、剧集、明星或粘贴芒果链接")
            .onChange(of: query) { _, newValue in
                if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    hasSearched = false
                    results = []
                }
            }
            .onSubmit(of: .search) {
                runSearch(query)
            }
        }
    }

    private var sidebarPanel: some View {
        ScrollView {
            discoveryContent
                .padding()
        }
    }

    private var resultsPanel: some View {
        ScrollView {
            if isSearching {
                ProgressView("正在搜索「\(query)」...")
                    .padding(.top, 80)
            } else if !hasSearched {
                ContentUnavailableView(
                    "输入关键词或点击左侧热搜",
                    systemImage: "magnifyingglass",
                    description: Text("展开内屏支持左侧热搜历史、右侧结果网格联动浏览")
                )
                .padding(.top, 60)
            } else if results.isEmpty {
                ContentUnavailableView(
                    "未找到「\(query)」相关内容",
                    systemImage: "film.stack",
                    description: Text("换个关键词试试，或直接粘贴芒果TV视频链接直达")
                )
                .padding(.top, 60)
            } else {
                resultsGrid
                    .padding(.leading, 16)
                    .padding(.trailing, trailingInset)
                    .padding(.vertical, 16)
            }
        }
    }

    private var discoveryContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                Text("热门综艺与剧集")
                    .font(.headline)
                FlowChipsView(items: hotKeywords) { kw in
                    query = kw
                    runSearch(kw)
                }
            }

            if !dataService.searchHistory.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("最近搜索")
                            .font(.headline)
                        Spacer()
                        Button("清空") {
                            dataService.clearSearchHistory()
                        }
                        .font(.caption)
                    }
                    FlowChipsView(items: dataService.searchHistory) { kw in
                        query = kw
                        runSearch(kw)
                    }
                }
            }
        }
    }

    private var resultsGrid: some View {
        let cols = layout.posture == .innerLandscapeSplit ? 3 : max(2, layout.recommendedGridColumns)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 14), count: cols)
        return LazyVGrid(columns: columns, spacing: 16) {
            ForEach(results) { show in
                Button {
                    playbackSession.openShow(show)
                } label: {
                    PosterCardView(show: show)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func runSearch(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if let ids = MGTVResponseParser.extractMangoIDs(from: trimmed) {
            let direct = MGTVShow(
                clipId: ids.clipId,
                videoId: ids.videoId,
                title: "链接直达视频",
                subtitle: trimmed,
                coverURL: "",
                badgeText: "直达",
                score: "",
                updateInfo: "",
                channelId: "1000"
            )
            playbackSession.openShow(direct)
            return
        }

        isSearching = true
        hasSearched = true
        Task {
            results = await dataService.search(keyword: trimmed)
            isSearching = false
        }
    }
}

private struct FlowChipsView: View {
    let items: [String]
    let onTap: (String) -> Void

    var body: some View {
        let cols = [GridItem(.adaptive(minimum: 84), spacing: 8)]
        LazyVGrid(columns: cols, alignment: .leading, spacing: 8) {
            ForEach(items, id: \.self) { kw in
                Button {
                    onTap(kw)
                } label: {
                    Text(kw)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity)
                        .background(.ultraThinMaterial, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }
}
