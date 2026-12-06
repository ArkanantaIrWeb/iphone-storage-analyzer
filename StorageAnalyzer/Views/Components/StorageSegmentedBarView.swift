import SwiftUI

extension MediaKind {
    var storageBarColor: Color {
        switch self {
        case .video:
            return .blue
        case .photo:
            return .teal
        case .livePhoto:
            return .indigo
        case .screenshot:
            return .orange
        case .screenRecording:
            return .pink
        }
    }

    var shortLabel: String {
        displayName
    }
}

/// Native iPhone-Storage-style horizontal segmented bar and multi-row legend showing every category cleanly.
struct StorageSegmentedBarView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    let segments: [StorageSegment]
    let barHeight: CGFloat

    init(segments: [StorageSegment], barHeight: CGFloat = 14) {
        self.segments = segments
        self.barHeight = barHeight
    }

    private var legendColumns: [GridItem] {
        let count = (horizontalSizeClass == .regular) ? 3 : 2
        return Array(repeating: GridItem(.flexible(), spacing: 14), count: count)
    }

    private var barAccessibilityValue: String {
        segments.map { segment in
            let pct = Int((segment.fraction * 100).rounded())
            return "\(segment.kind.displayName) \(segment.formattedSize) (\(pct)%)"
        }
        .joined(separator: ", ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            GeometryReader { geometry in
                let totalWidth = max(0, geometry.size.width)
                let gapCount = max(0, segments.count - 1)
                let gapWidth: CGFloat = 1.5
                let usableWidth = max(0, totalWidth - CGFloat(gapCount) * gapWidth)

                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: barHeight / 2)
                        .fill(Color(UIColor.tertiarySystemFill))

                    if !segments.isEmpty && usableWidth > 0 {
                        HStack(spacing: gapWidth) {
                            ForEach(segments) { segment in
                                Rectangle()
                                    .fill(segment.kind.storageBarColor)
                                    .frame(width: segmentWidth(for: segment, usableWidth: usableWidth))
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: barHeight / 2))
                    }
                }
            }
            .frame(height: barHeight)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L10n.tr("a11y.storage_bar_label"))
            .accessibilityValue(barAccessibilityValue)

            if !segments.isEmpty {
                LazyVGrid(columns: legendColumns, alignment: .leading, spacing: 8) {
                    ForEach(segments) { segment in
                        HStack(spacing: 6) {
                            Circle()
                                .fill(segment.kind.storageBarColor)
                                .frame(width: 8, height: 8)
                                .accessibilityHidden(true)

                            Text(segment.kind.displayName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)

                            Spacer(minLength: 4)

                            Text(segment.formattedSize)
                                .font(.caption.bold().monospacedDigit())
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private func segmentWidth(for segment: StorageSegment, usableWidth: CGFloat) -> CGFloat {
        let minVisibleWidth: CGFloat = 4
        let raw = CGFloat(segment.fraction) * usableWidth
        return max(minVisibleWidth, raw)
    }
}
