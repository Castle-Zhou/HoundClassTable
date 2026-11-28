import AppKit
import SwiftUI

/// 三页周次轮播：中间是当前周，左右是相邻周。
/// 触控板横向手势直接驱动 offset，松手后根据距离/速度吸附到相邻页。
@MainActor
final class WeekPager: ObservableObject {
    /// 当前页相对居中的水平偏移；负值表示正在看下一周。
    @Published private(set) var offset: CGFloat = 0
    @Published private(set) var isDragging = false
    @Published private(set) var isAnimating = false

    private weak var model: AppModel?
    private var pageWidth: CGFloat = 0

    private var gestureStartWeek = 1
    private var dragDistance: CGFloat = 0
    private var lastDelta: CGFloat = 0
    private var crossedThreshold = false
    private var settleTask: Task<Void, Never>?

    private static let commitRatio: CGFloat = 0.22
    private static let flickDelta: CGFloat = 10
    private static let commitDuration: TimeInterval = 0.30
    private static let snapBackDuration: TimeInterval = 0.22
    private static let rubberBand: CGFloat = 0.35

    init(model: AppModel) {
        self.model = model
    }

    func updatePageWidth(_ width: CGFloat) {
        let newWidth = max(1, width)
        guard abs(newWidth - pageWidth) > 0.5 else { return }
        pageWidth = newWidth
        if isDragging {
            offset = max(-pageWidth, min(pageWidth, offset))
        }
    }

    /// 开始一次横向手势；动画中或页面尚未布局时返回 false。
    @discardableResult
    func beginDrag() -> Bool {
        guard !isAnimating, pageWidth > 0, let model else { return false }
        settleTask?.cancel()
        isDragging = true
        dragDistance = 0
        lastDelta = 0
        crossedThreshold = false
        offset = 0
        gestureStartWeek = model.displayWeek
        return true
    }

    func drag(deltaX: CGFloat) {
        guard isDragging, let model else { return }
        lastDelta = deltaX
        dragDistance += deltaX

        let direction = dragDistance < 0 ? 1 : -1
        let canGo = direction > 0
            ? gestureStartWeek < model.maxWeek
            : gestureStartWeek > 1

        if canGo {
            offset = max(-pageWidth, min(pageWidth, dragDistance))
        } else {
            // 边界周：允许轻微橡皮筋，松手后回弹。
            offset = dragDistance * Self.rubberBand
        }

        if !crossedThreshold, canGo,
           abs(dragDistance) >= pageWidth * Self.commitRatio {
            crossedThreshold = true
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }

    func endDrag() {
        guard isDragging, let model else { return }
        isDragging = false

        let direction = dragDistance < 0 ? 1 : -1
        let canGo = direction > 0
            ? gestureStartWeek < model.maxWeek
            : gestureStartWeek > 1
        let passedThreshold = abs(dragDistance) >= pageWidth * Self.commitRatio
        let flicked = abs(lastDelta) >= Self.flickDelta
            && (lastDelta < 0) == (dragDistance < 0)

        guard canGo, passedThreshold || flicked else {
            settle(to: 0, duration: Self.snapBackDuration, commitDirection: nil)
            return
        }
        settle(to: -CGFloat(direction) * pageWidth,
               duration: Self.commitDuration,
               commitDirection: direction)
    }

    func goToNextWeek() {
        go(direction: 1)
    }

    func goToPreviousWeek() {
        go(direction: -1)
    }

    private func go(direction: Int) {
        guard !isDragging, !isAnimating, pageWidth > 0, let model else { return }
        let target = model.displayWeek + direction
        guard target >= 1, target <= model.maxWeek else { return }
        settle(to: -CGFloat(direction) * pageWidth,
               duration: Self.commitDuration,
               commitDirection: direction)
    }

    private func settle(to value: CGFloat,
                        duration: TimeInterval,
                        commitDirection: Int?) {
        isAnimating = true
        withAnimation(.timingCurve(0.2, 0.8, 0.2, 1.0, duration: duration)) {
            offset = value
        }

        settleTask?.cancel()
        settleTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64((duration + 0.02) * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            if let commitDirection {
                self.commit(direction: commitDirection)
            } else {
                self.finishSettling()
            }
        }
    }

    private func commit(direction: Int) {
        guard let model else { return }
        if direction > 0 {
            model.goToNextWeek()
        } else {
            model.goToPreviousWeek()
        }
        finishSettling()
    }

    /// 页面已提交/回弹完成，无动画地把偏移归零，让新的中间页正好落在视口。
    private func finishSettling() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            offset = 0
        }
        isAnimating = false
        gestureStartWeek = model?.displayWeek ?? gestureStartWeek
    }
}
