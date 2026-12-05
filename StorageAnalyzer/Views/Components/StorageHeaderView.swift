import SwiftUI

/// Color mapping for segmented storage breakdown bars matching Apple iPhone Storage conventions.
extension MediaKind {
    var storageBarColor: Color {
        switch self {
        case .video:
            return Color(UIColor.systemBlue)
        case .photo:
            return Color(UIColor.systemTeal)
        case .livePhoto:
            return Color(UIColor.systemIndigo)
        case .screenshot:
            return Color(UIColor.systemOrange)
        case .screenRecording:
            return Color(UIColor.systemPink)
        }
    }
}

/// Top iPhone-Storage-inspired summary card displaying filtered byte total and horizontal segmented bar.
struct StorageHeaderView: View {
    let filteredCount: Int
    let totalCount: Int
    let formattedFilteredSize: String
    let formattedTotalSize: String
    let hasActiveFilters: Bool
    let segments: [StorageSegment]
    let scanPhase: ScanPhase
    let scanProgress: Double
    let scannedItemCount: Int
    let totalAssetCount: Int
    let onCancelScan: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(hasActiveFilters ? "Filtered Storage" : "Photo Library")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.secondary)

                    HStack(spacing: 6) {
                        Text("\(filteredCount) items")
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                            .foregroundColor(.secondary)

                        if hasActiveFilters && totalCount > 0 {
                            Text("of \(totalCount)")
                                .font(.system(size: 12, weight: .regular).monospacedDigit())
                                .foregroundColor(Color(UIColor.tertiaryLabel))
                        }
                    }
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    Text(formattedFilteredSize)
                        .font(.system(size: 22, weight: .bold).monospacedDigit())
                        .foregroundColor(.primary)

                    if hasActiveFilters {
                        Text("Total \(formattedTotalSize)")
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundColor(.secondary)
                    }
                }
            }

            segmentedBar

            if !segments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(segments) { segment in
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(segment.kind.storageBarColor)
                                    .frame(width: 7, height: 7)

                                Text(segment.kind.pluralDisplayName)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(.secondary)

                                Text(segment.formattedSize)
                                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                    .foregroundColor(.primary)
                            }
                        }
                    }
                }
            }

            if scanPhase.isScanning {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: scanProgress, total: 1.0)
                        .tint(Color(UIColor.systemBlue))

                    HStack {
                        Text("Scanning \(scannedItemCount) / \(totalAssetCount) (\(Int((scanProgress * 100).rounded()))%)")
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundColor(.secondary)

                        Spacer()

                        Button("Stop", action: onCancelScan)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(Color(UIColor.systemBlue))
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(UIColor.secondarySystemGroupedBackground))
        )
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
    }

    private var segmentedBar: some View {
        GeometryReader { geometry in
            let totalWidth = max(0, geometry.size.width)
            let gapCount = max(0, segments.count - 1)
            let gapWidth: CGFloat = 1.5
            let usableWidth = max(0, totalWidth - CGFloat(gapCount) * gapWidth)

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color(UIColor.tertiarySystemFill))

                if !segments.isEmpty && usableWidth > 0 {
                    HStack(spacing: gapWidth) {
                        ForEach(segments) { segment in
                            Rectangle()
                                .fill(segment.kind.storageBarColor)
                                .frame(width: segmentWidth(for: segment, totalUsableWidth: usableWidth))
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
            }
        }
        .frame(height: 10)
    }

    private func segmentWidth(for segment: StorageSegment, totalUsableWidth: CGFloat) -> CGFloat {
        let minVisibleWidth: CGFloat = 4
        let raw = CGFloat(segment.fraction) * totalUsableWidth
        return max(minVisibleWidth, raw)
    }
}
