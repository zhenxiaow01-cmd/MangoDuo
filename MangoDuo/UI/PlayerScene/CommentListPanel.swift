import SwiftUI

public struct CommentListPanel: View {
    @ObservedObject var session: PlaybackSessionStore
    @State private var danmakuInput: String = ""

    public init(session: PlaybackSessionStore) {
        self.session = session
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Quick danmaku sender pinned at top of comments panel
            HStack(spacing: 8) {
                TextField("发一条弹幕吐槽...", text: $danmakuInput)
                    .textFieldStyle(.roundedBorder)
                    .submitLabel(.send)
                    .onSubmit(submitDanmaku)

                Button("发送") {
                    submitDanmaku()
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .disabled(danmakuInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(10)

            Divider()

            ScrollView {
                if session.comments.isEmpty {
                    ContentUnavailableView(
                        "暂无热门评论",
                        systemImage: "text.bubble",
                        description: Text("登录芒果账号或切换剧集后自动加载观众热评")
                    )
                    .padding(.top, 28)
                } else {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(session.comments) { comment in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(comment.authorName)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    if comment.likeCount > 0 {
                                        Label("\(comment.likeCount)", systemImage: "hand.thumbsup")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Text(comment.content)
                                    .font(.subheadline)
                                    .foregroundStyle(.primary)
                                if !comment.createTimeText.isEmpty {
                                    Text(comment.createTimeText)
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    .padding(12)
                }
            }
        }
    }

    private func submitDanmaku() {
        session.sendLocalDanmaku(danmakuInput)
        danmakuInput = ""
    }
}
