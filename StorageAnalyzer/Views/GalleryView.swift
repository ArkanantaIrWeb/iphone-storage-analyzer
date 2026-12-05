import SwiftUI

/// Main Apple Minimalist gallery view combining the collapsible iPhone-Storage header,
/// sticky 2-row filter bar, chronological section grouping, 3-column grid / detailed list switching,
/// floating selection bar, and full-screen inspection preview.
struct GalleryView: View {
    @ObservedObject var viewModel: GalleryViewModel

    @State private var isShowingDateRangeSheet = false
    @State private var isShowingCustomSizeSheet = false
    @State private var isShowingReviewSheet = false
    @State private var previewingItem: MediaItem?

    private let gridColumns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)
    private let gridTargetSize = CGSize(width: 140, height: 140)
    private let listThumbnailSize = CGSize(width: 60, height: 60)
    private let preheatLookahead = 15

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                if viewModel.authorizationState == .limited {
                    limitedAccessBanner
                }

                StorageHeaderView(
                    scanProgress: viewModel.scanProgressState,
                    filteredCount: viewModel.filteredItems.count,
                    totalCount: viewModel.items.count,
                    formattedFilteredSize: viewModel.formattedFilteredSize,
                    formattedTotalSize: viewModel.formattedTotalSize,
                    hasActiveFilters: viewModel.criteria.hasActiveFilters,
                    segments: viewModel.storageSegments,
                    onCancelScan: viewModel.cancelScan
                )

                StickyFilterBarView(
                    criteria: viewModel.criteria,
                    onSelectTimeGrouping: viewModel.setTimeGroupingMode,
                    onTapDateRange: { isShowingDateRangeSheet = true },
                    onSelectSortOrder: viewModel.setSortOrder,
                    onSelectSizeFilter: viewModel.setSizeFilter,
                    onTapCustomSizeRange: { isShowingCustomSizeSheet = true },
                    onToggleStorageLocation: viewModel.toggleStorageLocation,
                    onSelectMediaType: viewModel.setMediaTypeFilter,
                    onResetFilters: viewModel.resetFilters
                )

                contentScrollView
            }

            if let toastMessage = viewModel.freedToastMessage {
                VStack {
                    DeletionToastView(message: toastMessage) {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            viewModel.dismissFreedToast()
                        }
                    }
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(2)
            }

            if viewModel.selectedCount > 0 {
                VStack {
                    Spacer()
                    FloatingSelectionBarView(
                        selectedCount: viewModel.selectedCount,
                        formattedTotalSize: viewModel.formattedSelectedSize,
                        onReviewAndDelete: {
                            isShowingReviewSheet = true
                        }
                    )
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(1)
            }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.84), value: viewModel.selectedCount > 0)
        .animation(.spring(response: 0.32, dampingFraction: 0.86), value: viewModel.freedToastMessage)
        .background(Color(UIColor.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle("Storage Analyzer")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                if viewModel.selectedCount > 0 {
                    Button("Clear Selection") {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                            viewModel.clearSelection()
                        }
                    }
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(Color(UIColor.systemBlue))
                } else {
                    Button(viewModel.isSelectionMode ? "Done" : "Select") {
                        viewModel.toggleSelectionMode()
                    }
                    .font(.system(size: 16, weight: viewModel.isSelectionMode ? .semibold : .regular))
                    .foregroundColor(Color(UIColor.systemBlue))
                    .disabled(viewModel.filteredItems.isEmpty)
                }
            }

            ToolbarItem(placement: .navigationBarTrailing) {
                HStack(spacing: 14) {
                    displayModeToggleButton
                    ScanControlToolbarButton(
                        scanProgress: viewModel.scanProgressState,
                        onCancel: viewModel.cancelScan,
                        onQuickRefresh: { viewModel.startScan(forceRestart: true, ignoreCache: false) },
                        onFullRescan: { viewModel.startScan(forceRestart: true, ignoreCache: true) }
                    )
                }
            }
        }
        .sheet(isPresented: $isShowingDateRangeSheet) {
            DateRangeSheetView(
                initialRange: viewModel.criteria.dateRange ?? viewModel.defaultDateRangeBounds,
                hasExistingRange: viewModel.criteria.dateRange != nil,
                onApply: viewModel.applyDateRange
            )
        }
        .sheet(isPresented: $isShowingCustomSizeSheet) {
            CustomSizeRangeSheetView(
                currentFilter: viewModel.criteria.sizeFilter,
                onApply: viewModel.setSizeFilter
            )
        }
        .sheet(isPresented: $isShowingReviewSheet) {
            ReviewBasketSheetView(viewModel: viewModel)
        }
        .fullScreenCover(item: $previewingItem) { item in
            MediaPreviewSheetView(viewModel: viewModel, item: item)
        }
        .alert(
            "Unable to Delete",
            isPresented: Binding(
                get: { viewModel.deletionErrorMessage != nil },
                set: { if !$0 { viewModel.deletionErrorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {
                viewModel.deletionErrorMessage = nil
            }
        } message: {
            Text(viewModel.deletionErrorMessage ?? "")
        }
    }

    // MARK: - Subviews

    private var limitedAccessBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "photo.on.rectangle.angled")
                .foregroundColor(Color(UIColor.systemBlue))

            Text("Limited Access · Only selected photos are visible")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.secondary)
                .lineLimit(1)

            Spacer()

            Button("Manage") {
                viewModel.presentLimitedLibraryPicker()
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(Color(UIColor.systemBlue))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(UIColor.secondarySystemGroupedBackground))
    }

    private var contentScrollView: some View {
        ScrollView {
            ScanErrorBannerView(scanProgress: viewModel.scanProgressState)

            if viewModel.filteredItems.isEmpty {
                GalleryEmptyStateView(
                    scanProgress: viewModel.scanProgressState,
                    hasAnyItems: !viewModel.items.isEmpty,
                    hasActiveFilters: viewModel.criteria.hasActiveFilters,
                    authorizationState: viewModel.authorizationState,
                    onResetFilters: viewModel.resetFilters,
                    onSelectPhotos: viewModel.presentLimitedLibraryPicker,
                    onRescan: { viewModel.startScan(forceRestart: true, ignoreCache: false) }
                )
            } else {
                LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                    ForEach(viewModel.sections) { section in
                        if viewModel.criteria.timeGroupingMode == .allDates {
                            sectionContent(for: section)
                        } else {
                            Section {
                                sectionContent(for: section)
                            } header: {
                                MediaSectionHeaderView(
                                    section: section,
                                    showSelectAll: true,
                                    isAllSelected: viewModel.isAllSelected(in: section),
                                    onToggleSelectAll: {
                                        viewModel.toggleSelectAll(in: section)
                                    }
                                )
                            }
                        }
                    }
                }
                .padding(.bottom, viewModel.selectedCount > 0 ? 86 : 16)
            }
        }
    }

    @ViewBuilder
    private func sectionContent(for section: MediaSection) -> some View {
        switch viewModel.displayMode {
        case .grid:
            LazyVGrid(columns: gridColumns, spacing: 2) {
                ForEach(section.items) { item in
                    MediaGridCellView(
                        item: item,
                        isSelected: viewModel.isSelected(item),
                        isSelectionMode: viewModel.isSelectionMode,
                        targetSize: gridTargetSize,
                        loadThumbnail: viewModel.loadThumbnail,
                        cancelRequest: viewModel.cancelThumbnailRequest,
                        onTap: {
                            viewModel.toggleSelection(for: item)
                        },
                        onPreview: {
                            previewingItem = item
                        }
                    )
                    .onAppear {
                        preheatItems(in: section, around: item, targetSize: gridTargetSize)
                    }
                }
            }
            .padding(.bottom, 10)

        case .list:
            LazyVStack(spacing: 8) {
                ForEach(section.items) { item in
                    MediaDetailedRowView(
                        item: item,
                        isSelected: viewModel.isSelected(item),
                        isSelectionMode: viewModel.isSelectionMode,
                        thumbnailSize: listThumbnailSize,
                        loadThumbnail: viewModel.loadThumbnail,
                        cancelRequest: viewModel.cancelThumbnailRequest,
                        onTap: {
                            viewModel.toggleSelection(for: item)
                        },
                        onPreview: {
                            previewingItem = item
                        }
                    )
                    .onAppear {
                        preheatItems(in: section, around: item, targetSize: listThumbnailSize)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    private var displayModeToggleButton: some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            viewModel.displayMode = (viewModel.displayMode == .grid) ? .list : .grid
        } label: {
            Image(systemName: viewModel.displayMode == .grid ? "list.bullet" : "square.grid.3x3")
                .foregroundColor(Color(UIColor.systemBlue))
        }
        .accessibilityLabel(
            viewModel.displayMode == .grid ? "Switch to Detailed List" : "Switch to 3-Column Grid"
        )
    }

    private func preheatItems(in section: MediaSection, around item: MediaItem, targetSize: CGSize) {
        guard !section.items.isEmpty, let index = section.index(of: item) else { return }
        let start = max(0, index - 6)
        let end = min(section.items.count, index + 1 + preheatLookahead)
        guard start < end else { return }
        viewModel.updateThumbnailPreheatWindow(
            for: Array(section.items[start..<end]),
            targetSize: targetSize
        )
    }
}

// MARK: - Isolated Scan-Progress Subviews

private struct ScanControlToolbarButton: View {
    @ObservedObject var scanProgress: ScanProgressState
    let onCancel: () -> Void
    let onQuickRefresh: () -> Void
    let onFullRescan: () -> Void

    var body: some View {
        if scanProgress.phase.isScanning {
            Button(action: onCancel) {
                Image(systemName: "xmark.circle")
                    .foregroundColor(Color(UIColor.systemBlue))
            }
            .accessibilityLabel("Cancel Scan")
        } else {
            Menu {
                Button(action: onQuickRefresh) {
                    Label("Quick Refresh", systemImage: "arrow.clockwise")
                }
                Button(action: onFullRescan) {
                    Label("Full Rescan (Clear Cache)", systemImage: "arrow.triangle.2.circlepath")
                }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .foregroundColor(Color(UIColor.systemBlue))
            }
            .accessibilityLabel("Rescan Options")
        }
    }
}

private struct ScanErrorBannerView: View {
    @ObservedObject var scanProgress: ScanProgressState

    var body: some View {
        if case .failed(let message) = scanProgress.phase {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(.orange)
                Text(message)
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                Spacer()
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(UIColor.secondarySystemGroupedBackground))
            )
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
    }
}

private struct GalleryEmptyStateView: View {
    @ObservedObject var scanProgress: ScanProgressState
    let hasAnyItems: Bool
    let hasActiveFilters: Bool
    let authorizationState: PhotoAuthorizationState
    let onResetFilters: () -> Void
    let onSelectPhotos: () -> Void
    let onRescan: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Color(UIColor.secondarySystemGroupedBackground))
                    .frame(width: 68, height: 68)

                if scanProgress.phase.isScanning {
                    ProgressView()
                        .scaleEffect(1.2)
                } else {
                    Image(systemName: iconName)
                        .font(.system(size: 28, weight: .light))
                        .foregroundColor(.secondary)
                }
            }

            Text(title)
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(.primary)

            Text(subtitle)
                .font(.system(size: 14))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            if hasActiveFilters {
                Button(action: onResetFilters) {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 13, weight: .semibold))
                        Text("Reset Filters")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(Color(UIColor.systemBlue)))
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            } else if !scanProgress.phase.isScanning && !hasAnyItems {
                if authorizationState == .limited {
                    Button(action: onSelectPhotos) {
                        Text("Select Photos")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .background(Capsule().fill(Color(UIColor.systemBlue)))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 4)
                } else {
                    Button("Rescan Library", action: onRescan)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Color(UIColor.systemBlue))
                        .padding(.top, 4)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 64)
    }

    private var iconName: String {
        hasActiveFilters ? "line.3.horizontal.decrease.circle" : "photo.on.rectangle.angled"
    }

    private var title: String {
        if scanProgress.phase.isScanning {
            return "Scanning Photo Library…"
        }
        if !hasAnyItems {
            return authorizationState == .limited ? "No Photos Selected" : "No Photos or Videos"
        }
        return "No Matching Media"
    }

    private var subtitle: String {
        if scanProgress.phase.isScanning {
            return "Calculating exact resource sizes on-device…"
        }
        if !hasAnyItems {
            return authorizationState == .limited
                ? "Grant access to more photos to inspect your library storage."
                : "No photos or videos were found in your library."
        }
        return "No media items match your active date, size, or media type filters."
    }
}

struct GalleryView_Previews: PreviewProvider {
    static var previews: some View {
        NavigationView {
            GalleryView(viewModel: GalleryViewModel())
        }
        .navigationViewStyle(.stack)
    }
}
