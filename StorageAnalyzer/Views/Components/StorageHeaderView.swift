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

    var indonesianShortName: String {
        switch self {
        case .photo:
            return "Foto"
        case .livePhoto:
            return "Live Photo"
        case .screenshot:
            return "Screenshot"
        case .video:
            return "Video"
        case .screenRecording:
            return "Rekam Layar"
        }
    }
}

/// Collapsible iPhone-Storage-inspired summary card observing `ScanProgressState` directly.
/// Displays a subtle non-blocking sync pill during background delta syncs instead of a full progress bar.
struct StorageHeaderView: View {
    @ObservedObject var scanProgress: ScanProgressState

    let filteredCount: Int
    let totalCount: Int
    let formattedFilteredSize: String
    let formattedTotalSize: String
    let hasActiveFilters: Bool
    let segments: [StorageSegment]
    let onCancelScan: () -> Void

    @State private var isExpanded = true

    private var isForegroundColdScan: Bool {
        scanProgress.phase.isScanning && !scanProgress.isBackgroundDeltaSync
    }

    private var isQuietDeltaSync: Bool {
        scanProgress.phase.isScanning && scanProgress.isBackgroundDeltaSync
    }

    private var headerTitle: String {
        if isForegroundColdScan {
            return hasActiveFilters ? "Memindai (Terfilter)…" : "Memindai Galeri…"
        }
        return hasActiveFilters ? "Hasil Filter" : "Penyimpanan Galeri"
    }

    private var displayedSizeText: String {
        if isForegroundColdScan && !hasActiveFilters {
            return scanProgress.formattedScannedSize
        }
        return formattedFilteredSize
    }

    var body: some View {
        VStack(alignment: .leading, spacing: isExpanded ? 10 : 6) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(headerTitle)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.secondary)

                        if isQuietDeltaSync {
                            syncingPill
                        } else if !isExpanded {
                            Text("· \(isForegroundColdScan ? scanProgress.scannedCount : filteredCount) item")
                                .font(.system(size: 12, weight: .medium).monospacedDigit())
                                .foregroundColor(.secondary)
                        }
                    }

                    if isExpanded {
                        HStack(spacing: 6) {
                            if isForegroundColdScan {
                                Text("\(scanProgress.scannedCount) dari \(scanProgress.totalCount) item")
                                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                                    .foregroundColor(.secondary)
                            } else {
                                Text("\(filteredCount) item")
                                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                                    .foregroundColor(.secondary)

                                if hasActiveFilters && totalCount > 0 {
                                    Text("dari \(totalCount)")
                                        .font(.system(size: 12, weight: .regular).monospacedDigit())
                                        .foregroundColor(Color(UIColor.tertiaryLabel))
                                }
                            }
                        }
                    }
                }

                Spacer()

                HStack(spacing: 8) {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(displayedSizeText)
                            .font(.system(size: isExpanded ? 21 : 16, weight: .bold).monospacedDigit())
                            .foregroundColor(.primary)

                        if isExpanded && hasActiveFilters && !isForegroundColdScan {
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
                    .accessibilityLabel(isExpanded ? "Lipat Ringkasan" : "Buka Ringkasan")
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

                                Text(segment.kind.indonesianShortName)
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

            if isForegroundColdScan {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: scanProgress.progress, total: 1.0)
                        .tint(Color(UIColor.systemBlue))

                    HStack {
                        Text("\(scanProgress.statusMessage) \(Int((scanProgress.progress * 100).rounded()))%")
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundColor(.secondary)

                        Spacer()

                        Button("Berhenti", action: onCancelScan)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(Color(UIColor.systemRed))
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

    private var syncingPill: some View {
        HStack(spacing: 4) {
            ProgressView()
                .scaleEffect(0.65)
                .frame(width: 12, height: 12)
            Text("Menyinkronkan...")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(
            Capsule()
                .fill(Color(UIColor.tertiarySystemFill))
        )
        .transition(.opacity)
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
