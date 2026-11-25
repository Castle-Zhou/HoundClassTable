import HoundCore
import SwiftUI

/// 置顶悬浮 Bar：显示正在上的课或下一节课。
struct BarView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(model.schedule?.meta.name ?? "HoundClassTable")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("第 \(model.now?.week ?? model.displayWeek) 周")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            if let current = model.now?.current {
                entryRow(prefix: "正在上", entry: current)
                if let next = model.now?.next {
                    Divider()
                    compactNext(next)
                }
            } else if let currentBreak = model.now?.currentBreak {
                breakRow(currentBreak)
                if let next = model.now?.next {
                    Divider()
                    compactNext(next)
                }
            } else if let next = model.now?.next {
                entryRow(prefix: "下一节", entry: next)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle")
                    Text("今天没有课了")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(width: 400, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(.white.opacity(0.14), lineWidth: 1)
        }
    }

    private func entryRow(prefix: String, entry: ClassEntry) -> some View {
        HStack(alignment: .center, spacing: 10) {
            RoundedRectangle(cornerRadius: 3)
                .fill(color(for: entry))
                .frame(width: 5, height: 42)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(prefix)
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    if let timeEntry = model.timeEntry(for: entry) {
                        Text("\(timeEntry.start)–\(timeEntry.end)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(model.subject(for: entry)?.name ?? entry.subject)
                        .font(.title3.bold())
                        .lineLimit(1)
                    if entry.span > 1 {
                        Text(model.blockTitle(for: entry))
                            .font(.callout.bold())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                if let location = entry.location, !location.isEmpty {
                    Text(location)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func breakRow(_ currentBreak: BreakEntry) -> some View {
        HStack(alignment: .center, spacing: 10) {
            RoundedRectangle(cornerRadius: 3)
                .fill(.secondary.opacity(0.45))
                .frame(width: 5, height: 42)

            VStack(alignment: .leading, spacing: 2) {
                Text(currentBreak.displayTitle)
                    .font(.title3.bold())
                Text("\(currentBreak.name) · 至 \(currentBreak.end)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    private func compactNext(_ entry: ClassEntry) -> some View {
        HStack(spacing: 6) {
            Text("下一节")
                .font(.caption.bold())
                .foregroundStyle(.secondary)
            Text(model.subject(for: entry)?.name ?? entry.subject)
                .font(.caption)
            if entry.span > 1 {
                Text(model.blockTitle(for: entry))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let timeEntry = model.timeEntry(for: entry) {
                Text(timeEntry.start)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private func color(for entry: ClassEntry) -> Color {
        Color(hex: model.subject(for: entry)?.color ?? "#8E8E93")
    }
}
