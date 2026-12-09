import Combine
import SwiftUI

/// Live observable hardware hinge telemetry (effects & diagnostics) paired with layout geometry.
@MainActor
public final class DuoPostureStore: ObservableObject {
    @Published public var hingeAngleDegrees: Double? = nil
    @Published public var isPartiallyOpen: Bool = false
    @Published public var hingeStatusLabel: String = "未检测到折叠铰链"
    @Published public var lastResolvedLayout: DuoResolvedLayout? = nil
    /// Optional debug overlay toggled in Settings to visualize crease & hinge telemetry on device.
    @Published public var showDebugOverlay: Bool = false

    public init() {}

    public func updateHinge(angleDegrees: Double, isPartiallyOpen: Bool, statusLabel: String) {
        self.hingeAngleDegrees = angleDegrees
        if self.isPartiallyOpen != isPartiallyOpen {
            self.isPartiallyOpen = isPartiallyOpen
        }
        if self.hingeStatusLabel != statusLabel {
            self.hingeStatusLabel = statusLabel
        }
    }
}

/// ViewModifier that attaches iOS 27.1 `onHingeChange` when running on iPhone Duo / iOS 27.1+,
/// while remaining safely compilable and functional on iOS 26.0 devices.
public struct DuoHingeObserverModifier: ViewModifier {
    @ObservedObject var store: DuoPostureStore
    let isEnabled: Bool

    public func body(content: Content) -> some View {
        if #available(iOS 27.1, *) {
            content.onHingeChange(isEnabled: isEnabled) { _, newContext in
                guard let hinge = newContext.hinge else {
                    Task { @MainActor in
                        store.isPartiallyOpen = false
                        store.hingeAngleDegrees = nil
                        store.hingeStatusLabel = "未检测到折叠铰链"
                    }
                    return
                }
                let degrees = hinge.angle.degrees
                let partial: Bool
                let label: String
                switch hinge.status {
                case .closed:
                    partial = false
                    label = "已合拢 (外屏)"
                case .partiallyOpen:
                    partial = true
                    label = "半折叠悬停 (\(Int(degrees.rounded()))°)"
                case .fullyOpen:
                    partial = false
                    label = "完全展开 (\(Int(degrees.rounded()))°)"
                @unknown default:
                    partial = degrees > 30 && degrees < 155
                    label = "展开中 (\(Int(degrees.rounded()))°)"
                }
                Task { @MainActor in
                    store.updateHinge(angleDegrees: degrees, isPartiallyOpen: partial, statusLabel: label)
                }
            }
        } else {
            content
        }
    }
}

public extension View {
    func observeDuoHinge(store: DuoPostureStore, isEnabled: Bool = true) -> some View {
        modifier(DuoHingeObserverModifier(store: store, isEnabled: isEnabled))
    }
}

/// Reads `GeometryProxy.reservedRegions(kind:)` on iOS 27.1+ and resolves `DuoResolvedLayout`.
public struct DuoGeometryReader<Content: View>: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @ObservedObject var postureStore: DuoPostureStore
    let content: (DuoResolvedLayout) -> Content

    public init(
        postureStore: DuoPostureStore,
        @ViewBuilder content: @escaping (DuoResolvedLayout) -> Content
    ) {
        self.postureStore = postureStore
        self.content = content
    }

    public var body: some View {
        GeometryReader { proxy in
            let layout = computeLayout(proxy: proxy)
            ZStack {
                content(layout)
                    .onAppear { postureStore.lastResolvedLayout = layout }
                    .onChange(of: layout) { _, newValue in
                        postureStore.lastResolvedLayout = newValue
                    }

                if postureStore.showDebugOverlay {
                    DuoDebugOverlayView(layout: layout, postureStore: postureStore)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    private func computeLayout(proxy: GeometryProxy) -> DuoResolvedLayout {
        let divisionRects: [CGRect]
        let occlusionRects: [CGRect]

        if #available(iOS 27.1, *) {
            divisionRects = proxy.reservedRegions(kind: .division).map(\.frame)
            occlusionRects = proxy.reservedRegions(kind: .occlusion).map(\.frame)
        } else {
            divisionRects = []
            occlusionRects = []
        }

        return DuoLayoutMetrics.resolve(
            containerSize: proxy.size,
            divisionRects: divisionRects,
            occlusionRects: occlusionRects,
            isPartiallyOpen: postureStore.isPartiallyOpen,
            isCompactWidth: horizontalSizeClass == .compact
        )
    }
}

/// Visual diagnostic overlay showing active crease region and hinge status on real hardware.
private struct DuoDebugOverlayView: View {
    let layout: DuoResolvedLayout
    @ObservedObject var postureStore: DuoPostureStore

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let crease = layout.creaseRect {
                Rectangle()
                    .fill(Color.orange.opacity(0.35))
                    .overlay(
                        Text("折痕避让区 \(Int(crease.width))×\(Int(crease.height))")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.white)
                    )
                    .frame(width: crease.width, height: crease.height)
                    .position(x: crease.midX, y: crease.midY)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("Duo 姿态: \(layout.posture.displayName)")
                Text("尺寸: \(Int(layout.containerSize.width))×\(Int(layout.containerSize.height)) pt · 列数 \(layout.recommendedGridColumns)")
                Text("铰链: \(postureStore.hingeStatusLabel)")
            }
            .font(.caption2.monospaced())
            .foregroundStyle(.white)
            .padding(8)
            .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 8))
            .padding(.top, max(layout.topOcclusionInset + 8, 44))
            .padding(.leading, 12)
        }
    }
}
