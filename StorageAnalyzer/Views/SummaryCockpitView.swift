import SwiftUI

/// Tab 1: Native iOS Settings > iPhone Storage inspired Dashboard Cockpit.
struct SummaryCockpitView: View {
    @ObservedObject var viewModel: GalleryViewModel

    @State private var comingSoonTitle: String?
    @State private var comingSoonMessage: String?

    var body: some View {
        List {
            if viewModel.authorizationState == .limited {
                limitedAccessSection
            }

            heroStorageSection

            quickCleanupSection

            if !viewModel.topHeaviestMonths.isEmpty {
                heaviestMonthsSection
            }
        }
        .listStyle(.insetGrouped)
        .selectionFloatingChrome(viewModel: viewModel)
        .navigationTitle("Ringkasan")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                SummaryScanControlButton(
                    scanProgress: viewModel.scanProgressState,
                    onCancel: viewModel.cancelScan,
                    onQuickRefresh: {
                        viewModel.startScan(forceRestart: true, ignoreCache: false, isBackgroundSync: !viewModel.items.isEmpty)
                    },
                    onFullRescan: {
                        viewModel.startScan(forceRestart: true, ignoreCache: true, isBackgroundSync: false)
                    }
                )
            }
        }
        .alert(
            comingSoonTitle ?? "Segera Hadir",
            isPresented: Binding(
                get: { comingSoonTitle != nil },
                set: { if !$0 { comingSoonTitle = nil; comingSoonMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {
                comingSoonTitle = nil
                comingSoonMessage = nil
            }
        } message: {
            Text(comingSoonMessage ?? "")
        }
    }

    // MARK: - Sections

    private var limitedAccessSection: some View {
        Section {
            HStack(spacing: 12) {
                SettingsIconBadge(systemImage: "photo.on.rectangle.angled", color: .blue)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Akses Galeri Terbatas")
                        .font(.subheadline.bold())
                    Text("Hanya foto terpilih yang diperiksa.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button("Atur", action: viewModel.presentLimitedLibraryPicker)
                    .font(.subheadline.bold())
            }
            .padding(.vertical, 2)
        }
    }

    private var heroStorageSection: some View {
        Section {
            SummaryHeroContentView(
                scanProgress: viewModel.scanProgressState,
                itemCount: viewModel.items.count,
                formattedTotalSize: viewModel.formattedTotalSize,
                formattedLocalSize: viewModel.formattedLocalSize,
                reclaimableEstimate: viewModel.quickCleanupStats.formattedReclaimableEstimate,
                lifetimeFreedBytes: viewModel.lifetimeFreedBytes,
                formattedLifetimeFreed: viewModel.formattedLifetimeFreedSize,
                segments: viewModel.librarySegments,
                onCancelScan: viewModel.cancelScan
            )
        }
    }

    private var quickCleanupSection: some View {
        Section {
            HStack(spacing: 10) {
                Button(action: viewModel.openBigVideosInExplorer) {
                    QuickCleanupRowView(
                        iconName: "video.fill",
                        iconColor: .blue,
                        title: "Video Terbesar",
                        subtitle: "Video di atas 50 MB",
                        trailingPrimary: viewModel.quickCleanupStats.formattedBigVideoSize,
                        trailingSecondary: "\(viewModel.quickCleanupStats.bigVideoCount) item",
                        isPlaceholder: false
                    )
                }
                .buttonStyle(.plain)

                if viewModel.quickCleanupStats.bigVideoCount > 0 {
                    SwipeLaunchPillButton(action: viewModel.openSwipeForBigVideos)
                }
            }
            .contextMenu {
                Button(action: viewModel.openSwipeForBigVideos) {
                    Label("Mulai Swipe", systemImage: "rectangle.stack.fill")
                }
                Button(action: viewModel.openBigVideosInExplorer) {
                    Label("Lihat di Jelajah", systemImage: "photo.on.rectangle.angled")
                }
            }

            NavigationLink {
                SimilarPhotosView(viewModel: viewModel)
            } label: {
                QuickCleanupRowView(
                    iconName: "square.on.square",
                    iconColor: .purple,
                    title: "Foto Mirip & Buram",
                    subtitle: "Deteksi kemiripan on-device",
                    trailingPrimary: viewModel.similarAnalysisResult != nil
                        ? viewModel.formattedSimilarAndBlurryReclaimableSize
                        : "Pindai",
                    trailingSecondary: viewModel.similarAnalysisResult != nil
                        ? "\(viewModel.similarAndBlurryTotalCandidateCount) item"
                        : "Apple Vision",
                    isPlaceholder: false,
                    showsChevron: false
                )
            }

            HStack(spacing: 10) {
                Button(action: viewModel.openScreenshotsAndRecordingsInExplorer) {
                    QuickCleanupRowView(
                        iconName: "camera.viewfinder",
                        iconColor: .orange,
                        title: "Screenshot & Rekam Layar",
                        subtitle: "Tangkapan & rekaman layar",
                        trailingPrimary: viewModel.quickCleanupStats.formattedScreenshotAndRecordingSize,
                        trailingSecondary: "\(viewModel.quickCleanupStats.screenshotAndRecordingCount) item",
                        isPlaceholder: false
                    )
                }
                .buttonStyle(.plain)

                if viewModel.quickCleanupStats.screenshotAndRecordingCount > 0 {
                    SwipeLaunchPillButton(action: viewModel.openSwipeForScreenshots)
                }
            }
            .contextMenu {
                Button(action: viewModel.openSwipeForScreenshots) {
                    Label("Mulai Swipe", systemImage: "rectangle.stack.fill")
                }
                Button(action: viewModel.openScreenshotsAndRecordingsInExplorer) {
                    Label("Lihat di Jelajah", systemImage: "photo.on.rectangle.angled")
                }
            }

            Button {
                comingSoonTitle = "Kompres Video Hemat Ruang"
                comingSoonMessage = "Fitur kompresi video ukuran besar ke format HEVC hemat memori akan hadir pada pembaruan berikutnya."
            } label: {
                QuickCleanupRowView(
                    iconName: "arrow.down.right.and.arrow.up.left",
                    iconColor: .teal,
                    title: "Kompres Video Hemat Ruang",
                    subtitle: "Perkecil ukuran tanpa hapus",
                    trailingPrimary: "Segera Hadir",
                    trailingSecondary: nil,
                    isPlaceholder: true
                )
            }
            .buttonStyle(.plain)
        } header: {
            Text("Pembersihan Cepat")
        }
    }

    private var heaviestMonthsSection: some View {
        Section {
            ForEach(viewModel.topHeaviestMonths) { month in
                SummaryMonthRowView(
                    month: month,
                    onOpenExplorer: {
                        viewModel.openMonthInExplorer(month)
                    },
                    onLaunchSwipe: {
                        viewModel.openSwipeForMonth(month)
                    }
                )
            }

            if viewModel.allMonthsBySize.count > viewModel.topHeaviestMonths.count {
                NavigationLink {
                    AllMonthsListView(viewModel: viewModel)
                } label: {
                    HStack {
                        Text("Semua Bulan")
                            .font(.subheadline.bold())
                            .foregroundStyle(.blue)
                        Spacer()
                        Text("\(viewModel.allMonthsBySize.count) bulan")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("Berdasarkan Bulan")
        } footer: {
            Text("Ketuk bulan untuk melihat di Jelajah, atau ketuk Swipe untuk memilah satu per satu.")
        }
    }
}

// MARK: - Subviews

private struct SummaryHeroContentView: View {
    @ObservedObject var scanProgress: ScanProgressState
    let itemCount: Int
    let formattedTotalSize: String
    let formattedLocalSize: String
    let reclaimableEstimate: String
    let lifetimeFreedBytes: Int64
    let formattedLifetimeFreed: String
    let segments: [StorageSegment]
    let onCancelScan: () -> Void

    private var isColdScanRunning: Bool {
        scanProgress.phase.isScanning && !scanProgress.isBackgroundDeltaSync
    }

    private var isDeltaSyncRunning: Bool {
        scanProgress.phase.isScanning && scanProgress.isBackgroundDeltaSync
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text("Galeri Foto")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        if isDeltaSyncRunning {
                            HStack(spacing: 4) {
                                ProgressView()
                                    .scaleEffect(0.65)
                                Text("Menyinkronkan...")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    Text(isColdScanRunning ? scanProgress.formattedScannedSize : formattedTotalSize)
                        .font(.largeTitle.bold().monospacedDigit())
                        .foregroundStyle(.primary)

                    Text(
                        isColdScanRunning
                            ? "\(scanProgress.scannedCount) dari \(scanProgress.totalCount) item"
                            : "\(itemCount) item · \(formattedLocalSize) di iPhone"
                    )
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
                }

                Spacer()
            }

            StorageSegmentedBarView(segments: segments, barHeight: 14)

            if isColdScanRunning {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: scanProgress.progress, total: 1.0)
                        .tint(.blue)

                    HStack {
                        Text("\(scanProgress.statusMessage) \(Int((scanProgress.progress * 100).rounded()))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)

                        Spacer()

                        Button("Berhenti", action: onCancelScan)
                            .font(.caption.bold())
                            .foregroundStyle(.red)
                    }
                }
            } else {
                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label("Potensi Ruang Bisa Dihemat", systemImage: "sparkles")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(reclaimableEstimate)
                            .font(.footnote.bold().monospacedDigit())
                            .foregroundStyle(.blue)
                    }

                    HStack {
                        Label("Dihemat Sepanjang Waktu", systemImage: "checkmark.seal.fill")
                            .font(.footnote)
                            .foregroundStyle(.green)
                        Spacer()
                        Text(lifetimeFreedBytes > 0 ? "\(formattedLifetimeFreed) dihemat" : "Belum ada")
                            .font(.footnote.bold().monospacedDigit())
                            .foregroundStyle(.primary)
                    }
                }
            }
        }
        .padding(.vertical, 6)
    }
}

private struct SettingsIconBadge: View {
    let systemImage: String
    let color: Color

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7)
                .fill(color)
                .frame(width: 29, height: 29)

            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
        }
        .accessibilityHidden(true)
    }
}

private struct QuickCleanupRowView: View {
    let iconName: String
    let iconColor: Color
    let title: String
    let subtitle: String
    let trailingPrimary: String
    let trailingSecondary: String?
    let isPlaceholder: Bool
    var showsChevron: Bool = true

    var body: some View {
        HStack(spacing: 12) {
            SettingsIconBadge(systemImage: iconName, color: iconColor)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Text(trailingPrimary)
                    .font(isPlaceholder ? .caption : .subheadline.bold().monospacedDigit())
                    .foregroundStyle(isPlaceholder ? .secondary : .primary)

                if let secondary = trailingSecondary {
                    Text(secondary)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(Color(UIColor.tertiaryLabel))
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

private struct SummaryMonthRowView: View {
    let month: MonthStorageSummary
    let onOpenExplorer: () -> Void
    let onLaunchSwipe: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onOpenExplorer) {
                HStack(spacing: 12) {
                    SettingsIconBadge(systemImage: "calendar", color: .red)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(month.title)
                            .font(.body)
                            .foregroundStyle(.primary)
                        Text("\(month.itemCount) item")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Text(month.formattedSize)
                        .font(.subheadline.bold().monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            SwipeLaunchPillButton(action: onLaunchSwipe)
        }
        .contextMenu {
            Button(action: onLaunchSwipe) {
                Label("Mulai Swipe", systemImage: "rectangle.stack.fill")
            }
            Button(action: onOpenExplorer) {
                Label("Lihat di Jelajah", systemImage: "photo.on.rectangle.angled")
            }
        }
    }
}

private struct AllMonthsListView: View {
    @ObservedObject var viewModel: GalleryViewModel

    var body: some View {
        List {
            Section {
                ForEach(viewModel.allMonthsBySize) { month in
                    SummaryMonthRowView(
                        month: month,
                        onOpenExplorer: {
                            viewModel.openMonthInExplorer(month)
                        },
                        onLaunchSwipe: {
                            viewModel.openSwipeForMonth(month)
                        }
                    )
                }
            } footer: {
                Text("Diurutkan dari bulan dengan penggunaan penyimpanan terbesar.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Semua Bulan")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct SwipeLaunchPillButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("Swipe")
                .font(.caption.bold())
                .foregroundStyle(.blue)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(Color.blue.opacity(0.12))
                )
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Mulai Swipe")
    }
}

private struct SummaryScanControlButton: View {
    @ObservedObject var scanProgress: ScanProgressState
    let onCancel: () -> Void
    let onQuickRefresh: () -> Void
    let onFullRescan: () -> Void

    var body: some View {
        if scanProgress.phase.isScanning && !scanProgress.isBackgroundDeltaSync {
            Button(action: onCancel) {
                Label("Hentikan Scan", systemImage: "xmark.circle")
                    .labelStyle(.iconOnly)
            }
        } else {
            Menu {
                Button(action: onQuickRefresh) {
                    Label("Segarkan Cepat", systemImage: "arrow.clockwise")
                }
                Button(action: onFullRescan) {
                    Label("Scan Ulang Total (Hapus Cache)", systemImage: "arrow.triangle.2.circlepath")
                }
            } label: {
                Label("Opsi Scan", systemImage: "arrow.clockwise")
                    .labelStyle(.iconOnly)
            }
        }
    }
}
