import SwiftUI

/// Tab 1: Native iOS Settings > iPhone Storage inspired Dashboard Cockpit.
struct SummaryCockpitView: View {
    @ObservedObject var viewModel: GalleryViewModel

    @State private var isShowingAboutSheet = false
    @State private var sharePayload: ShareAchievementPayload?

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
        .navigationTitle(L10n.tr("tab.summary"))
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button {
                    isShowingAboutSheet = true
                } label: {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel(L10n.tr("about.a11y.open"))
            }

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
        .sheet(isPresented: $isShowingAboutSheet) {
            AboutPrivacySheetView(viewModel: viewModel)
        }
        .sheet(item: $sharePayload) { payload in
            ActivityShareSheet(items: payload.activityItems)
        }
    }

    // MARK: - Sections

    private var limitedAccessSection: some View {
        Section {
            HStack(spacing: 12) {
                SettingsIconBadge(systemImage: "photo.on.rectangle.angled", color: .blue)

                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.tr("summary.limited_title"))
                        .font(.subheadline.bold())
                    Text(L10n.tr("summary.limited_subtitle"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button(L10n.tr("action.settings"), action: viewModel.presentLimitedLibraryPicker)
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
                canShareLastAchievement: viewModel.canShareLastAchievement,
                formattedLastFreedSize: viewModel.formattedLastFreedSize,
                segments: viewModel.librarySegments,
                onCancelScan: viewModel.cancelScan,
                onShareAchievement: {
                    sharePayload = ShareAchievementPayload(formattedSize: viewModel.formattedLastFreedSize)
                }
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
                        title: L10n.tr("summary.quick.big_videos"),
                        subtitle: L10n.tr("summary.quick.big_videos_sub"),
                        trailingPrimary: viewModel.quickCleanupStats.formattedBigVideoSize,
                        trailingSecondary: L10n.format("format.item_count", viewModel.quickCleanupStats.bigVideoCount),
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
                    Label(L10n.tr("summary.start_swipe"), systemImage: "rectangle.stack.fill")
                }
                Button(action: viewModel.openBigVideosInExplorer) {
                    Label(L10n.tr("summary.view_explorer"), systemImage: "photo.on.rectangle.angled")
                }
            }

            NavigationLink {
                SimilarPhotosView(viewModel: viewModel)
            } label: {
                QuickCleanupRowView(
                    iconName: "square.on.square",
                    iconColor: .purple,
                    title: L10n.tr("summary.quick.similar_blurry"),
                    subtitle: L10n.tr("summary.quick.similar_blurry_sub"),
                    trailingPrimary: viewModel.similarAnalysisResult != nil
                        ? viewModel.formattedSimilarAndBlurryReclaimableSize
                        : L10n.tr("summary.quick.similar_scan_badge"),
                    trailingSecondary: viewModel.similarAnalysisResult != nil
                        ? L10n.format("format.item_count", viewModel.similarAndBlurryTotalCandidateCount)
                        : L10n.tr("summary.quick.similar_engine_badge"),
                    isPlaceholder: false,
                    showsChevron: false
                )
            }

            HStack(spacing: 10) {
                Button(action: viewModel.openScreenshotsAndRecordingsInExplorer) {
                    QuickCleanupRowView(
                        iconName: "camera.viewfinder",
                        iconColor: .orange,
                        title: L10n.tr("summary.quick.screenshots"),
                        subtitle: L10n.tr("summary.quick.screenshots_sub"),
                        trailingPrimary: viewModel.quickCleanupStats.formattedScreenshotAndRecordingSize,
                        trailingSecondary: L10n.format("format.item_count", viewModel.quickCleanupStats.screenshotAndRecordingCount),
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
                    Label(L10n.tr("summary.start_swipe"), systemImage: "rectangle.stack.fill")
                }
                Button(action: viewModel.openScreenshotsAndRecordingsInExplorer) {
                    Label(L10n.tr("summary.view_explorer"), systemImage: "photo.on.rectangle.angled")
                }
            }

            NavigationLink {
                VideoCompressorView(viewModel: viewModel)
            } label: {
                QuickCleanupRowView(
                    iconName: "arrow.down.right.and.arrow.up.left",
                    iconColor: .teal,
                    title: L10n.tr("summary.quick.compress_videos"),
                    subtitle: L10n.tr("summary.quick.compress_videos_sub"),
                    trailingPrimary: viewModel.quickCleanupStats.formattedCompressibleVideoSize,
                    trailingSecondary: L10n.format("format.video_count", viewModel.quickCleanupStats.compressibleVideoCount),
                    isPlaceholder: false,
                    showsChevron: false
                )
            }
        } header: {
            Text(L10n.tr("summary.section.quick_cleanup"))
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
                        Text(L10n.tr("summary.all_months"))
                            .font(.subheadline.bold())
                            .foregroundStyle(.blue)
                        Spacer()
                        Text(L10n.format("format.month_count", viewModel.allMonthsBySize.count))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text(L10n.tr("summary.section.by_month"))
        } footer: {
            Text(L10n.tr("summary.months_footer"))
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
    let canShareLastAchievement: Bool
    let formattedLastFreedSize: String
    let segments: [StorageSegment]
    let onCancelScan: () -> Void
    let onShareAchievement: () -> Void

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
                        Text(L10n.tr("summary.hero_title"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        if isDeltaSyncRunning {
                            Button(action: onCancelScan) {
                                HStack(spacing: 4) {
                                    ProgressView()
                                        .scaleEffect(0.65)
                                    Text(L10n.tr("scan.syncing"))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L10n.tr("scan.stop"))
                        }
                    }

                    Text(isColdScanRunning ? scanProgress.formattedScannedSize : formattedTotalSize)
                        .font(.largeTitle.bold().monospacedDigit())
                        .foregroundStyle(.primary)

                    Text(
                        isColdScanRunning
                            ? L10n.format("scan.progress_count", scanProgress.scannedCount, scanProgress.totalCount)
                            : L10n.format("summary.hero_subtitle", itemCount, formattedLocalSize)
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

                        Button(L10n.tr("action.stop"), action: onCancelScan)
                            .font(.caption.bold())
                            .foregroundStyle(.red)
                    }
                }
            } else {
                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label(L10n.tr("summary.reclaimable_potential"), systemImage: "sparkles")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(reclaimableEstimate)
                            .font(.footnote.bold().monospacedDigit())
                            .foregroundStyle(.blue)
                    }

                    HStack {
                        Label(L10n.tr("summary.lifetime_freed_label"), systemImage: "checkmark.seal.fill")
                            .font(.footnote)
                            .foregroundStyle(.green)
                        Spacer()
                        Text(
                            lifetimeFreedBytes > 0
                                ? L10n.format("summary.lifetime_freed_value", formattedLifetimeFreed)
                                : L10n.tr("summary.lifetime_none")
                        )
                        .font(.footnote.bold().monospacedDigit())
                        .foregroundStyle(.primary)
                    }

                    if canShareLastAchievement {
                        Button(action: onShareAchievement) {
                            HStack(spacing: 6) {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.caption.bold())
                                Text("\(L10n.tr("action.share_achievement")) (\(formattedLastFreedSize))")
                                    .font(.caption.bold().monospacedDigit())
                            }
                            .foregroundStyle(.blue)
                            .padding(.top, 4)
                        }
                        .buttonStyle(.borderless)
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
                        Text(L10n.format("format.item_count", month.itemCount))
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
                Label(L10n.tr("summary.start_swipe"), systemImage: "rectangle.stack.fill")
            }
            Button(action: onOpenExplorer) {
                Label(L10n.tr("summary.view_explorer"), systemImage: "photo.on.rectangle.angled")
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
                Text(L10n.tr("summary.all_months_footer"))
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(L10n.tr("summary.all_months"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct SwipeLaunchPillButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(L10n.tr("tab.swipe"))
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
        .accessibilityLabel(L10n.tr("summary.start_swipe"))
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
                Label(L10n.tr("scan.stop"), systemImage: "xmark.circle")
                    .labelStyle(.iconOnly)
            }
        } else {
            Menu {
                Button(action: onQuickRefresh) {
                    Label(L10n.tr("scan.quick_refresh"), systemImage: "arrow.clockwise")
                }
                Button(action: onFullRescan) {
                    Label(L10n.tr("scan.full_rescan"), systemImage: "arrow.triangle.2.circlepath")
                }
            } label: {
                Label(L10n.tr("scan.options"), systemImage: "arrow.clockwise")
                    .labelStyle(.iconOnly)
            }
        }
    }
}
