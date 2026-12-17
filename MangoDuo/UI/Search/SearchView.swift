import SwiftUI

/// Adaptive dual-platform search view (Mango TV + Tencent Video concurrent search)
/// with platform filter pills and direct mgtv.com / v.qq.com link launcher.
public struct SearchView: View {
    public let layout: DuoResolvedLayout
    @ObservedObject var dataService: MGTVDataService
    @ObservedObject var playbackSession: PlaybackSessionStore

    @State private var query: String = ""
    @State private var results: [MGTVShow] = []
    @State private var platformFilter: MediaPlatform? = nil
    @State private var isSearching: Bool = false
    @State private var hasSearched: Bool = false

    private let hotKeywords = ["后会友期", "现在就出发", "庆余年", "大侦探", "雪中悍刀行", "花儿与少年", "你好星期六", "大奉打更人"]

    private var trailingInset: CGFloat {
        layout.posture == .innerLandscapeSplit ? 74 : 16
    }

    private var filteredResults: [MGTVShow] {
        guard let filter = platformFilter else { return results }
        return results.filter { $0.platform == filter }
    }

    public var body: some View {
        NavigationStack {
            Group {
                if layout.posture == .innerLandscapeSplit {
                    HStack(spacing: 0) {
                        sidebarPanel
                            .frame(width: 248)
                        Divider()
                        resultsPanel
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            if !hasSearched && !isSearching {
                                discoveryContent
                                    .padding(.horizontal)
                            } else if isSearching {
                                ProgressView("正在同时搜索芒果TV与腾讯视频...")
                                    .frame(maxWidth: .infinity)
                                    .padding(.top, 60)
                            } else if filteredResults.isEmpty {
                                VStack(spacing: 14) {
                                    if !results.isEmpty {
                                        platformFilterStrip
                                            .padding(.horizontal)
                                    }
                                    ContentUnavailableView(
                                        "未找到「\(query)」相关内容",
                                        systemImage: "magnifyingglass",
                                        description: Text("请切换平台筛选，或直接粘贴芒果TV / 腾讯视频链接")
                                    )
                                    .padding(.top, 24)
                                }
                            } else {
                                platformFilterStrip
                                    .padding(.horizontal)
                                resultsGrid
                                    .padding(.horizontal)
                            }
                        }
                        .padding(.vertical, 12)
                    }
                }
            }
            .navigationTitle("全网搜索")
            .searchable(text: $query, prompt: "搜芒果/腾讯剧集综艺，或粘贴链接直达")
            .onChange(of: query) { _, newValue in
                if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    hasSearched = false
                    results = []
                    platformFilter = nil
                }
            }
            .onSubmit(of: .search) {
                runSearch(query)
            }
        }
    }

    private var platformFilterStrip: some View {
        let mgtvCount = results.filter { $0.platform == .mgtv }.count
        let qqCount = results.filter { $0.platform == .tencent }.count
        return HStack(spacing: 8) {
            filterChip(title: "全部(\(results.count))", active: platformFilter == nil, accent: .orange) {
                platformFilter = nil
            }
            filterChip(title: "芒果TV(\(mgtvCount))", active: platformFilter == .mgtv, accent: .orange) {
                platformFilter = .mgtv
            }
            filterChip(title: "腾讯视频(\(qqCount))", active: platformFilter == .tencent, accent: Color(red: 0.08, green: 0.78, blue: 0.96)) {
                platformFilter = .tencent
            }
            Spacer()
        }
    }

    private func filterChip(title: String, active: Bool, accent: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(active ? .bold : .medium))
                .foregroundStyle(active ? Color.white : Color.secondary)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(active ? accent : Color.secondary.opacity(0.14), in: Capsule())
        }
        .buttonStyle(.plain)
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
                ProgressView("正在同时搜索「\(query)」...")
                    .padding(.top, 80)
            } else if !hasSearched {
                ContentUnavailableView(
                    "芒果TV + 腾讯视频双平台联搜",
                    systemImage: "magnifyingglass",
                    description: Text("展开内屏支持左侧热搜历史、右侧双平台结果网格联动浏览")
                )
                .padding(.top, 60)
            } else if filteredResults.isEmpty {
                VStack(spacing: 14) {
                    if !results.isEmpty {
                        platformFilterStrip
                            .padding(.leading, 16)
                            .padding(.trailing, trailingInset)
                            .padding(.top, 14)
                    }
                    ContentUnavailableView(
                        "未找到「\(query)」相关内容",
                        systemImage: "film.stack",
                        description: Text("换个关键词或切换平台筛选，也可粘贴视频链接直达")
                    )
                    .padding(.top, 36)
                }
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    platformFilterStrip
                    resultsGrid
                }
                .padding(.leading, 16)
                .padding(.trailing, trailingInset)
                .padding(.vertical, 16)
            }
        }
    }

    private var discoveryContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                Text("双平台热搜榜")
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
            ForEach(filteredResults) { show in
                Button {
                    playbackSession.openShow(show)
                } label: {
                    PosterCardView(show: show, showPlatformBadge: true)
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
                title: "芒果TV 链接直达",
                subtitle: trimmed,
                coverURL: "",
                badgeText: "直达",
                score: "",
                updateInfo: "",
                channelId: "1000",
                platform: .mgtv
            )
            playbackSession.openShow(direct)
            return
        }

        if let qqIds = MGTVResponseParser.extractTencentIDs(from: trimmed) {
            let direct = MGTVShow(
                clipId: qqIds.clipId,
                videoId: qqIds.videoId,
                title: "腾讯视频 链接直达",
                subtitle: trimmed,
                coverURL: "",
                badgeText: "直达",
                score: "",
                updateInfo: "",
                channelId: "100113",
                platform: .tencent
            )
            playbackSession.openShow(direct)
            return
        }

        isSearching = true
        hasSearched = true
        platformFilter = nil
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
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                        .background(.ultraThinMaterial, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }
}
