import SwiftUI

/// Tab 2 (Jelajah): Apple Photos-inspired full-bleed media explorer with a compact single-row filter bar,
/// drag-to-select, pinch-to-zoom density (adaptive iPhone/iPad columns), and instant quick preview.
struct GalleryView: View {
    @ObservedObject var viewModel: GalleryViewModel

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isShowingFilterSheet = false
    @State private var previewingItem: MediaItem?

    @State private var hitTestStore = GridHitTestStore()
    @State private var edgeScrollDirection: Int = 0
    @State private var edgeScrollTask: Task<Void, Never>?
    @State private var hasTriggeredPinchStep = false

    private let listThumbnailSize = CGSize(width: 60, height: 60)
    private let preheatLookahead = 15

    private var gridColumnCount: Int {
        viewModel.gridDensity.columnCount(for: horizontalSizeClass)
    }

    private var gridColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 2), count: gridColumnCount)
    }

    private var isActiveSelectionInteraction: Bool {
        viewModel.isSelectionMode || viewModel.selectedCount > 0
    }

    var body: some View {
        VStack(spacing: 0) {
            StickyFilterBarView(
                criteria: viewModel.criteria,
                onSelectQuickPill: viewModel.applyExplorerQuickPill,
                onSelectTimeGrouping: viewModel.setTimeGroupingMode,
                onSelectSortOrder: viewModel.setSortOrder,
                onOpenFilterSheet: { isShowingFilterSheet = true }
            )

            ExplorerScanStatusStrip(
                scanProgress: viewModel.scanProgressState,
                onCancel: viewModel.cancelScan
            )

            contentScrollView
        }
        .selectionFloatingChrome(viewModel: viewModel)
        .background(Color(UIColor.systemBackground).ignoresSafeArea())
        .navigationTitle("Jelajah")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                if viewModel.selectedCount > 0 {
                    Button("Batal Pilih") {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.82)) {
                            viewModel.clearSelection()
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.blue)
                } else {
                    Button(viewModel.isSelectionMode ? "Selesai" : "Pilih") {
                        viewModel.toggleSelectionMode()
                    }
                    .font(.body)
                    .foregroundStyle(.blue)
                    .disabled(viewModel.filteredItems.isEmpty)
                }
            }

            ToolbarItem(placement: .navigationBarTrailing) {
                HStack(spacing: 14) {
                    displayDensityMenu
                    ScanControlToolbarButton(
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
        }
        .sheet(isPresented: $isShowingFilterSheet) {
            ExplorerFilterSheetView(
                criteria: viewModel.criteria,
                defaultDateBounds: viewModel.defaultDateRangeBounds,
                onApply: { updated in
                    Haptics.selectionChanged()
                    viewModel.criteria = updated
                }
            )
        }
        .fullScreenCover(item: $previewingItem) { item in
            MediaPreviewSheetView(viewModel: viewModel, item: item)
        }
    }

    // MARK: - Subviews

    private var contentScrollView: some View {
        GeometryReader { scrollGeo in
            ScrollViewReader { scrollProxy in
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
                            onRescan: {
                                viewModel.startScan(forceRestart: true, ignoreCache: false, isBackgroundSync: false)
                            }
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
                .coordinateSpace(name: "GalleryScroll")
                .onPreferenceChange(VisibleCellFramesKey.self) { frames in
                    hitTestStore.visibleFrames = frames
                }
                .simultaneousGesture(
                    dragToSelectGesture(viewportHeight: scrollGeo.size.height)
                )
                .simultaneousGesture(gridPinchZoomGesture)
                .onChange(of: edgeScrollDirection) { direction in
                    updateEdgeAutoScrollTask(direction: direction, proxy: scrollProxy)
                }
                .onDisappear {
                    edgeScrollTask?.cancel()
                    edgeScrollTask = nil
                }
            }
        }
    }

    @ViewBuilder
    private func sectionContent(for section: MediaSection) -> some View {
        switch viewModel.displayMode {
        case .grid:
            let targetSize = viewModel.gridDensity.thumbnailSize
            LazyVGrid(columns: gridColumns, spacing: 2) {
                ForEach(section.items) { item in
                    MediaGridCellView(
                        item: item,
                        isSelected: viewModel.isSelected(item),
                        isSelectionMode: isActiveSelectionInteraction,
                        gridDensity: viewModel.gridDensity,
                        targetSize: targetSize,
                        loadThumbnail: viewModel.loadThumbnail,
                        cancelRequest: viewModel.cancelThumbnailRequest,
                        onTap: {
                            handleItemTap(item)
                        },
                        onLongPress: {
                            handleItemLongPress(item)
                        }
                    )
                    .id(item.id)
                    .onAppear {
                        preheatItems(in: section, around: item, targetSize: targetSize)
                    }
                }
            }
            .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.84), value: viewModel.gridDensity)

        case .list:
            LazyVStack(spacing: 1) {
                ForEach(section.items) { item in
                    MediaDetailedRowView(
                        item: item,
                        isSelected: viewModel.isSelected(item),
                        isSelectionMode: isActiveSelectionInteraction,
                        thumbnailSize: listThumbnailSize,
                        loadThumbnail: viewModel.loadThumbnail,
                        cancelRequest: viewModel.cancelThumbnailRequest,
                        onTap: {
                            handleItemTap(item)
                        },
                        onLongPress: {
                            handleItemLongPress(item)
                        }
                    )
                    .id(item.id)
                    .onAppear {
                        preheatItems(in: section, around: item, targetSize: listThumbnailSize)
                    }
                }
            }
            .background(Color(UIColor.secondarySystemGroupedBackground))
        }
    }

    // MARK: - Toolbar Controls

    private var displayDensityMenu: some View {
        Menu {
            ForEach(GridDensity.allCases) { density in
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                        viewModel.displayMode = .grid
                        viewModel.setGridDensity(density)
                    }
                } label: {
                    if viewModel.displayMode == .grid && viewModel.gridDensity == density {
                        Label(density.title, systemImage: "checkmark")
                    } else {
                        Label(density.title, systemImage: "square.grid.3x3")
                    }
                }
            }

            Divider()

            Button {
                UISelectionFeedbackGenerator().selectionChanged()
                viewModel.displayMode = .list
            } label: {
                if viewModel.displayMode == .list {
                    Label("Daftar Detail", systemImage: "checkmark")
                } else {
                    Label("Daftar Detail", systemImage: "list.bullet")
                }
            }
        } label: {
            Image(systemName: viewModel.displayMode == .grid ? "square.grid.3x3" : "list.bullet")
                .foregroundColor(Color(UIColor.systemBlue))
        }
        .accessibilityLabel("Tata Letak Galeri")
    }

    // MARK: - Interaction Handlers

    private func handleItemTap(_ item: MediaItem) {
        if isActiveSelectionInteraction {
            viewModel.toggleSelection(for: item)
        } else {
            previewingItem = item
        }
    }

    private func handleItemLongPress(_ item: MediaItem) {
        if isActiveSelectionInteraction {
            previewingItem = item
        } else {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                viewModel.enterSelectionMode(selecting: item)
            }
        }
    }

    private var visuallyOrderedItems: [MediaItem] {
        if viewModel.sections.count <= 1 {
            return viewModel.sections.first?.items ?? viewModel.filteredItems
        }
        return viewModel.sections.flatMap(\.items)
    }

    private func dragToSelectGesture(viewportHeight: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .named("GalleryScroll"))
            .onChanged { value in
                guard viewModel.displayMode == .grid && isActiveSelectionInteraction else { return }

                let ordered = visuallyOrderedItems
                if !hitTestStore.isDraggingSelection {
                    let dx = abs(value.translation.width)
                    let dy = abs(value.translation.height)
                    // Require horizontal/diagonal intent so vertical scrolling remains undisturbed.
                    guard dx > dy * 1.1 else { return }
                    guard let startID = hitTestStore.itemID(at: value.startLocation),
                          let startIndex = ordered.firstIndex(where: { $0.id == startID }) else {
                        return
                    }

                    let startItem = ordered[startIndex]
                    hitTestStore.isDraggingSelection = true
                    hitTestStore.targetSelectionValue = !viewModel.isSelected(startItem)
                    hitTestStore.lastHitIndex = startIndex
                    viewModel.setSelection(hitTestStore.targetSelectionValue, for: startItem)
                }

                guard hitTestStore.isDraggingSelection else { return }
                hitTestStore.lastDragPoint = value.location
                applyDragHit(at: value.location, in: ordered)

                let edgeZone: CGFloat = 68
                if value.location.y < edgeZone {
                    edgeScrollDirection = -1
                } else if value.location.y > max(edgeZone, viewportHeight - edgeZone) {
                    edgeScrollDirection = 1
                } else {
                    edgeScrollDirection = 0
                }
            }
            .onEnded { _ in
                hitTestStore.resetDrag()
                edgeScrollDirection = 0
            }
    }

    private func applyDragHit(at point: CGPoint, in ordered: [MediaItem]) {
        guard let hitID = hitTestStore.itemID(at: point),
              let hitIndex = ordered.firstIndex(where: { $0.id == hitID }) else {
            return
        }

        let previousIndex = hitTestStore.lastHitIndex ?? hitIndex
        let lower = min(previousIndex, hitIndex)
        let upper = max(previousIndex, hitIndex)

        for idx in lower...upper {
            let item = ordered[idx]
            viewModel.setSelection(hitTestStore.targetSelectionValue, for: item)
        }
        hitTestStore.lastHitIndex = hitIndex
    }

    private func updateEdgeAutoScrollTask(direction: Int, proxy: ScrollViewProxy) {
        edgeScrollTask?.cancel()
        edgeScrollTask = nil
        guard direction != 0 else { return }

        edgeScrollTask = Task { @MainActor in
            while !Task.isCancelled && hitTestStore.isDraggingSelection && edgeScrollDirection != 0 {
                handleEdgeAutoScroll(proxy: proxy)
                try? await Task.sleep(nanoseconds: 160_000_000)
            }
        }
    }

    private func handleEdgeAutoScroll(proxy: ScrollViewProxy) {
        let ordered = visuallyOrderedItems
        guard hitTestStore.isDraggingSelection,
              edgeScrollDirection != 0,
              !ordered.isEmpty,
              let lastIdx = hitTestStore.lastHitIndex else {
            return
        }

        let step = gridColumnCount
        let targetIndex: Int
        if edgeScrollDirection < 0 {
            targetIndex = max(0, lastIdx - step)
        } else {
            targetIndex = min(ordered.count - 1, lastIdx + step)
        }

        guard targetIndex != lastIdx else { return }

        let targetItem = ordered[targetIndex]
        withAnimation(.linear(duration: 0.14)) {
            proxy.scrollTo(targetItem.id, anchor: edgeScrollDirection < 0 ? .top : .bottom)
        }

        let lower = min(lastIdx, targetIndex)
        let upper = max(lastIdx, targetIndex)
        for idx in lower...upper {
            viewModel.setSelection(hitTestStore.targetSelectionValue, for: ordered[idx])
        }
        hitTestStore.lastHitIndex = targetIndex
    }

    private var gridPinchZoomGesture: some Gesture {
        MagnificationGesture()
            .onChanged { scale in
                guard viewModel.displayMode == .grid, !hasTriggeredPinchStep else { return }
                if scale > 1.22 {
                    let zoomed = viewModel.gridDensity.zoomedIn()
                    if zoomed != viewModel.gridDensity {
                        hasTriggeredPinchStep = true
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                            viewModel.setGridDensity(zoomed)
                        }
                    }
                } else if scale < 0.80 {
                    let zoomed = viewModel.gridDensity.zoomedOut()
                    if zoomed != viewModel.gridDensity {
                        hasTriggeredPinchStep = true
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                            viewModel.setGridDensity(zoomed)
                        }
                    }
                }
            }
            .onEnded { _ in
                hasTriggeredPinchStep = false
            }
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

private struct ExplorerScanStatusStrip: View {
    @ObservedObject var scanProgress: ScanProgressState
    let onCancel: () -> Void

    var body: some View {
        if scanProgress.phase.isScanning {
            if scanProgress.isBackgroundDeltaSync {
                HStack(spacing: 6) {
                    ProgressView()
                        .scaleEffect(0.75)
                    Text("Menyinkronkan...")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .background(Color(UIColor.secondarySystemGroupedBackground))
            } else {
                HStack(spacing: 10) {
                    ProgressView(
                        value: Double(scanProgress.scannedCount),
                        total: Double(max(scanProgress.totalAssetCount, 1))
                    )
                    .tint(.blue)

                    Text("\(scanProgress.scannedCount)/\(scanProgress.totalAssetCount)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)

                    Button("Stop", action: onCancel)
                        .font(.caption.bold())
                        .foregroundStyle(.red)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 7)
                .background(Color(UIColor.secondarySystemGroupedBackground))
            }
        }
    }
}

private struct ScanControlToolbarButton: View {
    @ObservedObject var scanProgress: ScanProgressState
    let onCancel: () -> Void
    let onQuickRefresh: () -> Void
    let onFullRescan: () -> Void

    var body: some View {
        if scanProgress.phase.isScanning && !scanProgress.isBackgroundDeltaSync {
            Button(action: onCancel) {
                Image(systemName: "xmark.circle")
                    .foregroundColor(Color(UIColor.systemBlue))
            }
            .accessibilityLabel("Hentikan Scan")
        } else {
            Menu {
                Button(action: onQuickRefresh) {
                    Label("Segarkan Cepat", systemImage: "arrow.clockwise")
                }
                Button(action: onFullRescan) {
                    Label("Scan Ulang Total (Hapus Cache)", systemImage: "arrow.triangle.2.circlepath")
                }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .foregroundColor(Color(UIColor.systemBlue))
            }
            .accessibilityLabel("Opsi Scan Ulang")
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
                        Text("Reset Filter")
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
                        Text("Pilih Foto")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .background(Capsule().fill(Color(UIColor.systemBlue)))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 4)
                } else {
                    Button("Scan Ulang Galeri", action: onRescan)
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
            return "Sedang Memeriksa Galeri…"
        }
        if !hasAnyItems {
            return authorizationState == .limited ? "Belum Ada Foto Dipilih" : "Galeri Kosong"
        }
        return "Tidak Ada File yang Cocok"
    }

    private var subtitle: String {
        if scanProgress.phase.isScanning {
            return "Video berukuran besar akan ditampilkan terlebih dahulu…"
        }
        if !hasAnyItems {
            return authorizationState == .limited
                ? "Pilih beberapa foto agar bisa memeriksa penggunaan ruang penyimpanannya."
                : "Tidak ditemukan foto atau video di galeri Anda."
        }
        return "Coba ubah atau reset filter ukuran, tanggal, atau tipe media."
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
