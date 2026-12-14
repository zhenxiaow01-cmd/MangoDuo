import Foundation
import UIKit

/// Reference-counted screen awake guard inspired by MarcoMovie's `MarcoScreenAwakeGuard`.
/// Multiple independent playback states (main player, half-fold tabletop, clean screen)
/// acquire and release named reasons so state transitions never accidentally re-enable auto-lock
/// or leave the screen permanently awake after pausing/backgrounding.
@MainActor
public final class ScreenAwakeGuard {
    public static let shared = ScreenAwakeGuard()

    private var activeReasons: Set<String> = []
    private let applyIdleTimer: (Bool) -> Void
    private var lastAppliedState: Bool? = nil

    public init(applyIdleTimer: @escaping (Bool) -> Void = { UIApplication.shared.isIdleTimerDisabled = $0 }) {
        self.applyIdleTimer = applyIdleTimer
    }

    public var isKeepingAwake: Bool {
        !activeReasons.isEmpty
    }

    public var activeReasonCount: Int {
        activeReasons.count
    }

    public func acquire(reason: String) {
        guard !reason.isEmpty else { return }
        let inserted = activeReasons.insert(reason).inserted
        if inserted {
            syncSystemState()
        }
    }

    public func release(reason: String) {
        if activeReasons.remove(reason) != nil {
            syncSystemState()
        }
    }

    public func setActive(_ active: Bool, reason: String) {
        if active {
            acquire(reason: reason)
        } else {
            release(reason: reason)
        }
    }

    public func releaseAll() {
        guard !activeReasons.isEmpty || lastAppliedState == true else { return }
        activeReasons.removeAll()
        syncSystemState(force: true)
    }

    private func syncSystemState(force: Bool = false) {
        let shouldKeepAwake = !activeReasons.isEmpty
        if force || lastAppliedState != shouldKeepAwake {
            lastAppliedState = shouldKeepAwake
            applyIdleTimer(shouldKeepAwake)
        }
    }
}
