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

/// Collapsible iPhone-Storage-inspired summary card displaying filtered byte total and horizontal segmented bar.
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

    @State private var isExpanded = true

    var body: some View {
        VStack(alignment: .leading, spacing: isExpanded ? 10 : 6) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(hasActiveFilters ? "Filtered Storage" : "Photo Library")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.secondary)

                        if !isExpanded {
                            Text("· \(filteredCount) items")
                                .font(.system(size: 12, weight: .medium).monospacedDigit())
                                .foregroundColor(.secondary)
                        }
                    }

                    if isExpanded {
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
                }

                Spacer()

                HStack(spacing: 8) {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(formattedFilteredSize)
                            .font(.system(size: isExpanded ? 21 : 16, weight: .bold).monospacedDigit())
                            .foregroundColor(.primary)

                        if isExpanded && hasActiveFilters {
                            Text("Total \(formattedTotalSize)")
                                .font(.system(size: 11, weight: .medium).monospacedDigit())
                                .foregroundColor(.secondary)
                        }
                    }

                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                            isExpanded.toggle()
                        }
                    } label: {
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.secondary)
                            .frame(width: 24, height: 24)
                            .background(Color(UIColor.tertiarySystemFill))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isExpanded ? "Collapse Storage Summary" : "Expand Storage Summary")
                }
            }

            segmentedBar
                .frame(height: isExpanded ? 10 : 6)

            if isExpanded && !segments.isEmpty {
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
        .padding(.vertical, isExpanded ? 11 : 8)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(UIColor.secondarySystemGroupedBackground))
        )
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 6)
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
    }

    private func segmentWidth(for segment: StorageSegment, totalUsableWidth: CGFloat) -> CGFloat {
        let minVisibleWidth: CGFloat = 4
        let raw = CGFloat(segment.fraction) * totalUsableWidth
        return max(minVisibleWidth, raw)
    }
}
