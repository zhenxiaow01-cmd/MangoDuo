import SwiftUI

/// Adaptive search view: single-column on outer display, side-by-side split on unfolded landscape iPhone Duo.
public struct SearchView: View {
    public let layout: DuoResolvedLayout
    @ObservedObject var dataService: MGTVDataService
    @ObservedObject var playbackSession: PlaybackSessionStore

    @State private var query: String = ""
    @State private var results: [MGTVShow] = []
    @State private var isSearching: Bool = false

    private let hotKeywords = ["大侦探", "乘风", "披荆斩棘", "歌手", "你好星期六", "密室大逃脱", "花儿与少年", "声生不息"]

    public var body: some View {
        NavigationStack {
            Group {
                if layout.posture == .innerLandscapeSplit {
                    HStack(spacing: 0) {
                        sidebarPanel
                            .frame(width: 260)
                        Divider()
                        resultsPanel
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            if results.isEmpty && !isSearching {
                                discoveryContent
                                    .padding(.horizontal)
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
                ProgressView("正在搜索...")
                    .padding(.top, 80)
            } else if results.isEmpty {
                ContentUnavailableView(
                    "输入关键词开始搜索",
                    systemImage: "magnifyingglass",
                    description: Text("展开内屏支持左侧热搜历史、右侧结果网格联动浏览")
                )
                .padding(.top, 60)
            } else {
                resultsGrid
                    .padding()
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
        let cols = max(2, layout.posture == .innerLandscapeSplit ? layout.recommendedGridColumns - 1 : layout.recommendedGridColumns)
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

        // Support directly pasting a Mango TV share URL like https://www.mgtv.com/b/338492/17884122.html
        if let directShow = parseDirectMangoURL(trimmed) {
            playbackSession.openShow(directShow)
            return
        }

        isSearching = true
        Task {
            results = await dataService.search(keyword: trimmed)
            isSearching = false
        }
    }

    private func parseDirectMangoURL(_ text: String) -> MGTVShow? {
        guard let regex = try? NSRegularExpression(pattern: #"mgtv\.com/(?:b|h)/(\d+)(?:/(\d+))?\.html"#),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else {
            return nil
        }
        let clipRange = Range(match.range(at: 1), in: text)
        let vidRange = match.range(at: 2).location != NSNotFound ? Range(match.range(at: 2), in: text) : nil
        let clipId = clipRange.map { String(text[$0]) } ?? ""
        let videoId = vidRange.map { String(text[$0]) } ?? ""
        guard !clipId.isEmpty else { return nil }
        return MGTVShow(
            clipId: clipId,
            videoId: videoId,
            title: "链接直达视频",
            subtitle: text,
            coverURL: "",
            badgeText: "直达",
            score: "",
            updateInfo: "",
            channelId: "1000"
        )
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
