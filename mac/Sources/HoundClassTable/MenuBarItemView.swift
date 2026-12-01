import AppKit
import HoundCore
import SwiftUI

/// 菜单栏项：左边科目色圆点 + 简称，右边上下两行（剩余时间 / 进度条）。
struct MenuBarItemView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Group {
            switch model.barPhase {
            case .current(let block):
                current(block)
            case .next(let block, let minutesUntil):
                next(block, minutesUntil: minutesUntil)
            case .finished:
                finished
            }
        }
        .padding(.horizontal, 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func current(_ block: TodayBlock) -> some View {
        let tint = Color(hex: block.subject?.color ?? "#8E8E93")
        let now = AppModel.currentMinuteOfDay()
        let remaining = max(0, block.endMinutes - now)
        let total = max(1, block.endMinutes - block.startMinutes)
        let progress = min(max(CGFloat(now - block.startMinutes) / CGFloat(total), 0), 1)

        return HStack(spacing: 4) {
            HStack(spacing: 3) {
                Circle()
                    .fill(tint)
                    .frame(width: 6, height: 6)
                Text(model.shortName(for: block.entry))
                    .font(Font(NSFont.menuBarFont(ofSize: 0)))
                    .fixedSize(horizontal: true, vertical: false)
            }
            .layoutPriority(1)

            Spacer(minLength: 2)

            VStack(alignment: .trailing, spacing: 1) {
                Text("\(remaining) 分钟")
                    .font(.system(size: 8))
                    .lineLimit(1)
                progressBar(progress)
                    .frame(width: 38, height: 3)
            }
            .frame(width: 44, alignment: .trailing)
        }
    }

    private func next(_ block: TodayBlock, minutesUntil: Int) -> some View {
        let tint = Color(hex: block.subject?.color ?? "#8E8E93")

        return HStack(spacing: 4) {
            HStack(spacing: 3) {
                Circle()
                    .fill(tint)
                    .frame(width: 6, height: 6)
                Text(model.shortName(for: block.entry))
                    .font(Font(NSFont.menuBarFont(ofSize: 0)))
                    .fixedSize(horizontal: true, vertical: false)
            }
            .layoutPriority(1)

            Spacer(minLength: 2)

            Text(Self.nextLabel(block, minutesUntil: minutesUntil))
                .font(.system(size: 8))
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    /// 30 分钟及以上显示具体开始时间，30 分钟内显示剩余时间。
    static func nextLabel(_ block: TodayBlock, minutesUntil: Int) -> String {
        if minutesUntil >= 30 {
            return "\(block.start) 开始"
        }
        if minutesUntil <= 0 {
            return "即将开始"
        }
        return "\(minutesUntil) 分钟后"
    }

    private var finished: some View {
        HStack(spacing: 5) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            Text(model.todayBlocks.isEmpty ? "今天没课" : "课程结束")
                .font(Font(NSFont.menuBarFont(ofSize: 0)))
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    private func progressBar(_ progress: CGFloat) -> some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.22))
                Capsule()
                    .fill(Color.primary.opacity(0.95))
                    .frame(width: geometry.size.width * progress)
            }
        }
    }

    private func countdown(_ minutes: Int) -> String {
        guard minutes > 0 else { return "即将开始" }
        if minutes < 60 { return "\(minutes) 分钟后" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "\(hours) 小时后" : "\(hours) 小时 \(rest) 分钟后"
    }
}

/// 让子视图不拦截鼠标事件，点击仍然交给状态栏按钮展开菜单。
final class PassthroughHostingView<Content: View>: NSHostingView<Content> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
