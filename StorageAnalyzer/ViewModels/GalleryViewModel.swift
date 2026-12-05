import AVFoundation
import Foundation
import Photos
import UIKit

/// Represents the current lifecycle phase of the PhotoKit storage scan.
enum ScanPhase: Equatable {
    case idle
    case scanning
    case completed
    case failed(String)

    var isScanning: Bool {
        if case .scanning = self { return true }
        return false
    }
}

/// Isolated observable state for high-frequency scan progress ticks so `GalleryView`'s
/// 16,000+ item `LazyVGrid` does not redraw on every 0.2s progress update.
@MainActor
final class ScanProgressState: ObservableObject {
    @Published var phase: ScanPhase = .idle
    @Published var progress: Double = 0.0
    @Published var scannedCount: Int = 0
    @Published var totalCount: Int = 0
    @Published var scannedBytes: Int64 = 0
    @Published var localBytes: Int64 = 0
    @Published var statusMessage: String = "Memeriksa galeri…"

    var formattedScannedSize: String {
        MediaSizeFormatter.string(fromByteCount: scannedBytes)
    }

    func reset() {
        phase = .idle
        progress = 0.0
        scannedCount = 0
        totalCount = 0
        scannedBytes = 0
        localBytes = 0
        statusMessage = "Memeriksa galeri…"
    }
}

/// Main MVVM view model coordinating PhotoKit authorization, background scanning,
/// multi-dimensional filtering, grouping, selection, and thumbnail caching.
@MainActor
final class GalleryViewModel: ObservableObject {
    @Published private(set) var authorizationState: PhotoAuthorizationState

    let scanProgressState = ScanProgressState()

    var scanPhase: ScanPhase { scanProgressState.phase }
    var scanProgress: Double { scanProgressState.progress }
    var scannedItemCount: Int { scanProgressState.scannedCount }
    var totalAssetCount: Int { scanProgressState.totalCount }
    var totalScannedBytes: Int64 { scanProgressState.scannedBytes }
    var localScannedBytes: Int64 { scanProgressState.localBytes }

    @Published private(set) var items: [MediaItem] = []
    @Published private(set) var filteredItems: [MediaItem] = []
    @Published private(set) var sections: [MediaSection] = []
    @Published private(set) var storageSegments: [StorageSegment] = []
    @Published private(set) var filteredTotalBytes: Int64 = 0
    @Published private(set) var iCloudOnlyCount: Int = 0

    @Published var displayMode: GalleryDisplayMode = .grid {
        didSet {
            guard displayMode != oldValue else { return }
            thumbnailLoader.stopAllCaching()
        }
    }
    @Published var isSelectionMode: Bool = false
    @Published var selectedItemIDs: Set<String> = []
    @Published var isDeletingSelection: Bool = false
    @Published var deletionErrorMessage: String?
    @Published private(set) var freedToastMessage: String?

    @Published var criteria = FilterCriteria() {
        didSet {
            guard criteria != oldValue else { return }
            recomputeFilteredState()
        }
    }

    var formattedTotalSize: String {
        MediaSizeFormatter.string(fromByteCount: totalScannedBytes)
    }

    var formattedFilteredSize: String {
        MediaSizeFormatter.string(fromByteCount: filteredTotalBytes)
    }

    var formattedLocalSize: String {
        MediaSizeFormatter.string(fromByteCount: localScannedBytes)
    }

    var selectedCount: Int {
        selectedItemIDs.count
    }

    /// Computes combined bytes across all selected items regardless of active filters.
    var selectedTotalBytes: Int64 {
        guard !selectedItemIDs.isEmpty else { return 0 }
        return items.reduce(into: Int64(0)) { total, item in
            if selectedItemIDs.contains(item.id) {
                total += item.fileSize
            }
        }
    }

    var formattedSelectedSize: String {
        MediaSizeFormatter.string(fromByteCount: selectedTotalBytes)
    }

    /// All currently selected items across filters, sorted largest first for review.
    var selectedItemsSortedBySize: [MediaItem] {
        guard !selectedItemIDs.isEmpty else { return [] }
        return items
            .filter { selectedItemIDs.contains($0.id) }
            .sorted { lhs, rhs in
                if lhs.fileSize != rhs.fileSize {
                    return lhs.fileSize > rhs.fileSize
                }
                return (lhs.creationDate ?? .distantPast) > (rhs.creationDate ?? .distantPast)
            }
    }

    var defaultDateRangeBounds: DateRangeFilter {
        let dates = items.compactMap(\.creationDate)
        let minDate = dates.min() ?? Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
        let maxDate = dates.max() ?? Date()
        return DateRangeFilter(startDate: minDate, endDate: maxDate)
    }

    private let photoService: PhotoLibraryServicing
    private let thumbnailLoader: ThumbnailLoading
    private let taskStore = TaskStore()
    private var hasAppeared = false
    private var suppressNextObserverRescan = false
    private var hasPendingExternalChange = false
    private var filterGeneration: UInt64 = 0
    private var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid

    init(
        photoService: PhotoLibraryServicing,
        thumbnailLoader: ThumbnailLoading
    ) {
        self.photoService = photoService
        self.thumbnailLoader = thumbnailLoader
        self.authorizationState = photoService.currentAuthorizationState()
    }

    convenience init() {
        self.init(
            photoService: PhotoLibraryService(),
            thumbnailLoader: PhotoThumbnailCache()
        )
    }

    deinit {
        taskStore.cancelAll()
    }

    // MARK: - Lifecycle & Authorization

    func onAppear() {
        guard !hasAppeared else { return }
        hasAppeared = true
        startObservingLibraryChanges()
        refreshAuthorization(autoScanIfAuthorized: true)
    }

    func refreshAuthorization(autoScanIfAuthorized: Bool = true) {
        let updatedState = photoService.currentAuthorizationState()
        let previousState = authorizationState
        authorizationState = updatedState

        if !updatedState.canAccessLibrary {
            resetScanState()
            return
        }

        let newlyAuthorized = !previousState.canAccessLibrary && updatedState.canAccessLibrary
        if autoScanIfAuthorized && (newlyAuthorized || scanPhase == .idle) {
            startScan()
        }
    }

    func requestAuthorization() {
        Task {
            let newState = await photoService.requestAuthorization()
            authorizationState = newState
            if newState.canAccessLibrary {
                startScan(forceRestart: false)
            }
        }
    }

    func startScan(forceRestart: Bool = false, ignoreCache: Bool = false) {
        let currentState = photoService.currentAuthorizationState()
        authorizationState = currentState

        guard currentState.canAccessLibrary else {
            resetScanState()
            return
        }

        if !forceRestart && scanPhase.isScanning {
            return
        }

        hasPendingExternalChange = false
        taskStore.cancelDebouncedRescan()
        taskStore.cancelScan()
        thumbnailLoader.stopAllCaching()

        scanProgressState.phase = .scanning
        scanProgressState.progress = 0.0
        scanProgressState.scannedCount = 0
        scanProgressState.totalCount = 0
        scanProgressState.scannedBytes = 0
        scanProgressState.localBytes = 0

        beginScanLifecycleGuards()

        let task = Task { [weak self] in
            guard let self = self else { return }
            do {
                for try await snapshot in self.photoService.scanLibrary(ignoreCache: ignoreCache) {
                    if Task.isCancelled {
                        self.endScanLifecycleGuards()
                        return
                    }
                    self.applySnapshot(snapshot)
                }
                self.endScanLifecycleGuards()
            } catch is CancellationError {
                self.endScanLifecycleGuards()
                return
            } catch {
                self.endScanLifecycleGuards()
                if !Task.isCancelled {
                    self.scanProgressState.phase = .failed(error.localizedDescription)
                }
            }
        }
        taskStore.setScanTask(task)
    }

    func cancelScan() {
        taskStore.cancelScan()
        endScanLifecycleGuards()
        if scanProgressState.phase.isScanning {
            scanProgressState.phase = items.isEmpty ? .idle : .completed
        }
    }

    func openAppSettings() {
        guard let settingsURL = URL(string: UIApplication.openSettingsURLString),
              UIApplication.shared.canOpenURL(settingsURL) else {
            return
        }
        UIApplication.shared.open(settingsURL)
    }

    func presentLimitedLibraryPicker() {
        photoService.presentLimitedLibraryPicker()
    }

    // MARK: - Filter Mutations

    func setTimeGroupingMode(_ mode: TimeGroupingMode) {
        guard criteria.timeGroupingMode != mode else { return }
        Haptics.selectionChanged()
        criteria.timeGroupingMode = mode
    }

    func applyDateRange(_ range: DateRangeFilter?) {
        Haptics.selectionChanged()
        criteria.dateRange = range
    }

    func setSizeFilter(_ filter: SizeFilter) {
        Haptics.selectionChanged()
        criteria.sizeFilter = filter
    }

    func setMediaTypeFilter(_ type: MediaTypeFilter) {
        guard criteria.mediaType != type else { return }
        Haptics.selectionChanged()
        criteria.mediaType = type
    }

    func toggleStorageLocation() {
        Haptics.selectionChanged()
        criteria.storageLocation = (criteria.storageLocation == .includeICloud) ? .localOnly : .includeICloud
    }

    func setSortOrder(_ order: MediaSortOrder) {
        Haptics.selectionChanged()
        criteria.sortOrder = order
    }

    func applySmartShortcut(_ shortcut: SmartCleanupShortcut) {
        Haptics.selectionChanged()
        var next = criteria
        next.dateRange = nil
        switch shortcut {
        case .all:
            next.mediaType = .all
            next.sizeFilter = .all
        case .bigVideos:
            next.mediaType = .videos
            next.sizeFilter = .over50MB
            next.sortOrder = .largestFirst
        case .hugeFiles:
            next.mediaType = .all
            next.sizeFilter = .over100MB
            next.sortOrder = .largestFirst
        case .screenshots:
            next.mediaType = .screenshots
            next.sizeFilter = .all
        case .screenRecordings:
            next.mediaType = .screenRecordings
            next.sizeFilter = .all
        case .livePhotos:
            next.mediaType = .livePhotos
            next.sizeFilter = .all
        case .photos:
            next.mediaType = .photos
            next.sizeFilter = .all
        }
        criteria = next
    }

    func resetFilters() {
        Haptics.selectionChanged()
        let preservedGrouping = criteria.timeGroupingMode
        let preservedSort = criteria.sortOrder
        criteria = FilterCriteria(
            timeGroupingMode: preservedGrouping,
            dateRange: nil,
            sizeFilter: .all,
            mediaType: .all,
            storageLocation: .includeICloud,
            sortOrder: preservedSort
        )
    }

    // MARK: - Selection & Deletion

    func toggleSelectionMode() {
        Haptics.selectionChanged()
        isSelectionMode.toggle()
        if !isSelectionMode {
            selectedItemIDs.removeAll()
        }
    }

    func toggleSelection(for item: MediaItem) {
        Haptics.selectionChanged()
        if selectedItemIDs.contains(item.id) {
            selectedItemIDs.remove(item.id)
        } else {
            selectedItemIDs.insert(item.id)
        }
    }

    func isSelected(_ item: MediaItem) -> Bool {
        selectedItemIDs.contains(item.id)
    }

    func isAllSelected(in section: MediaSection) -> Bool {
        guard !section.items.isEmpty else { return false }
        return section.items.allSatisfy { selectedItemIDs.contains($0.id) }
    }

    func toggleSelectAll(in section: MediaSection) {
        guard !section.items.isEmpty else { return }
        Haptics.selectionChanged()

        let sectionIDs = section.itemIDs
        if isAllSelected(in: section) {
            selectedItemIDs.subtract(sectionIDs)
        } else {
            selectedItemIDs.formUnion(sectionIDs)
        }
    }

    func clearSelection() {
        Haptics.selectionChanged()
        selectedItemIDs.removeAll()
        isSelectionMode = false
    }

    /// Deletes all selected items across filters via PhotoKit and updates local state immediately.
    @discardableResult
    func deleteSelectedItems() async -> Bool {
        let targets = items.filter { selectedItemIDs.contains($0.id) }
        let assets = targets.compactMap(\.asset)
        guard !targets.isEmpty else { return false }

        let freedBytes = targets.reduce(into: Int64(0)) { $0 += $1.fileSize }

        isDeletingSelection = true
        deletionErrorMessage = nil
        defer { isDeletingSelection = false }

        do {
            if !assets.isEmpty {
                suppressNextObserverRescan = true
                try await photoService.deleteAssets(assets)
            }

            let deletedIDs = Set(targets.map(\.id))
            items.removeAll { deletedIDs.contains($0.id) }
            selectedItemIDs.subtract(deletedIDs)
            if selectedItemIDs.isEmpty {
                isSelectionMode = false
            }

            recomputeLibraryTotals()
            recomputeFilteredState()
            showFreedToast(bytes: freedBytes)
            Haptics.notifySuccess()
            return true
        } catch {
            suppressNextObserverRescan = false
            deletionErrorMessage = error.localizedDescription
            return false
        }
    }

    func dismissFreedToast() {
        taskStore.cancelToast()
        freedToastMessage = nil
    }

    // MARK: - Thumbnail Helpers

    @discardableResult
    func loadThumbnail(
        for item: MediaItem,
        targetSize: CGSize,
        completion: @escaping (_ image: UIImage?, _ isDegraded: Bool) -> Void
    ) -> PHImageRequestID {
        guard let asset = item.asset else {
            completion(nil, false)
            return PHInvalidImageRequestID
        }
        return thumbnailLoader.requestThumbnail(
            for: asset,
            targetSize: targetSize,
            completion: completion
        )
    }

    func cancelThumbnailRequest(_ requestID: PHImageRequestID) {
        thumbnailLoader.cancelRequest(requestID)
    }

    func updateThumbnailPreheatWindow(for items: [MediaItem], targetSize: CGSize) {
        let assets = items.compactMap(\.asset)
        thumbnailLoader.updatePreheatWindow(assets: assets, targetSize: targetSize)
    }

    func preheatThumbnails(for items: [MediaItem], targetSize: CGSize) {
        let assets = items.compactMap(\.asset)
        thumbnailLoader.startCaching(assets: assets, targetSize: targetSize)
    }

    func stopPreheatingThumbnails(for items: [MediaItem], targetSize: CGSize) {
        let assets = items.compactMap(\.asset)
        thumbnailLoader.stopCaching(assets: assets, targetSize: targetSize)
    }

    // MARK: - Full-Screen Preview Helpers

    @discardableResult
    func loadFullResolutionImage(
        for item: MediaItem,
        progressHandler: ((Double) -> Void)?,
        completion: @escaping (_ image: UIImage?, _ isDegraded: Bool) -> Void
    ) -> PHImageRequestID {
        guard let asset = item.asset else {
            completion(nil, false)
            return PHInvalidImageRequestID
        }
        return thumbnailLoader.requestFullResolutionImage(
            for: asset,
            progressHandler: progressHandler,
            completion: completion
        )
    }

    @discardableResult
    func loadPlayerItem(
        for item: MediaItem,
        progressHandler: ((Double) -> Void)?,
        completion: @escaping (_ playerItem: AVPlayerItem?) -> Void
    ) -> PHImageRequestID {
        guard let asset = item.asset else {
            completion(nil)
            return PHInvalidImageRequestID
        }
        return thumbnailLoader.requestPlayerItem(
            for: asset,
            progressHandler: progressHandler,
            completion: completion
        )
    }

    func inspectMetadata(for item: MediaItem) async -> MediaInspectionMetadata {
        guard let asset = item.asset else {
            return MediaInspectionMetadata(fileName: item.id, frameRate: nil)
        }
        return await thumbnailLoader.inspectMetadata(for: asset)
    }

    // MARK: - Private Helpers

    private func startObservingLibraryChanges() {
        let task = Task { [weak self] in
            guard let self = self else { return }
            for await _ in self.photoService.observeLibraryChanges() {
                if Task.isCancelled { return }
                if self.suppressNextObserverRescan {
                    self.suppressNextObserverRescan = false
                    continue
                }
                guard self.authorizationState.canAccessLibrary else { continue }

                // Never interrupt a scan in progress; queue one debounced refresh after it finishes.
                if self.scanPhase.isScanning {
                    self.hasPendingExternalChange = true
                } else {
                    self.scheduleDebouncedExternalRescan()
                }
            }
        }
        taskStore.setObserverTask(task)
    }

    private func scheduleDebouncedExternalRescan() {
        let rescanTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled, let self = self else { return }
            if !self.scanPhase.isScanning && self.authorizationState.canAccessLibrary {
                self.startScan(forceRestart: false)
            }
        }
        taskStore.setDebouncedRescanTask(rescanTask)
    }

    private func applySnapshot(_ snapshot: LibraryScanSnapshot) {
        scanProgressState.scannedCount = snapshot.scannedCount
        scanProgressState.totalCount = snapshot.totalCount
        scanProgressState.scannedBytes = snapshot.totalBytes
        scanProgressState.localBytes = snapshot.localBytes
        scanProgressState.progress = snapshot.progress
        if let msg = snapshot.statusMessage {
            scanProgressState.statusMessage = msg
        }

        if snapshot.includesItemList || snapshot.isCompleted {
            items = snapshot.items
            iCloudOnlyCount = snapshot.items.reduce(into: 0) { count, item in
                if !item.isLocallyAvailable { count += 1 }
            }
            recomputeFilteredState()
        }

        if snapshot.isCompleted {
            scanProgressState.phase = .completed
            endScanLifecycleGuards()
            if !selectedItemIDs.isEmpty {
                let allItemIDs = Set(snapshot.items.map(\.id))
                selectedItemIDs.formIntersection(allItemIDs)
            }
            Haptics.notifySuccess()
            if hasPendingExternalChange {
                hasPendingExternalChange = false
                scheduleDebouncedExternalRescan()
            }
        }
    }

    private func resetScanState() {
        hasPendingExternalChange = false
        taskStore.cancelDebouncedRescan()
        taskStore.cancelScan()
        endScanLifecycleGuards()
        thumbnailLoader.stopAllCaching()
        scanProgressState.reset()
        items = []
        filteredItems = []
        sections = []
        storageSegments = []
        filteredTotalBytes = 0
        iCloudOnlyCount = 0
        selectedItemIDs.removeAll()
        isSelectionMode = false
    }

    private func recomputeLibraryTotals() {
        scanProgressState.totalCount = items.count
        scanProgressState.scannedCount = items.count
        var total: Int64 = 0
        var local: Int64 = 0
        var remoteCount = 0

        for item in items {
            total += item.fileSize
            if item.isLocallyAvailable {
                local += item.fileSize
            } else {
                remoteCount += 1
            }
        }
        scanProgressState.scannedBytes = total
        scanProgressState.localBytes = local
        iCloudOnlyCount = remoteCount
    }

    private func beginScanLifecycleGuards() {
        UIApplication.shared.isIdleTimerDisabled = true
        if backgroundTaskID == .invalid {
            backgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "PhotoLibraryScan") { [weak self] in
                Task { @MainActor in
                    self?.endScanLifecycleGuards()
                }
            }
        }
    }

    private func endScanLifecycleGuards() {
        UIApplication.shared.isIdleTimerDisabled = false
        if backgroundTaskID != .invalid {
            let taskID = backgroundTaskID
            backgroundTaskID = .invalid
            UIApplication.shared.endBackgroundTask(taskID)
        }
    }

    private func recomputeFilteredState() {
        filterGeneration &+= 1
        let generation = filterGeneration
        let snapshotItems = items
        let snapshotCriteria = criteria

        if snapshotItems.count <= 1200 {
            let nextFiltered = snapshotCriteria.apply(to: snapshotItems)
            filteredItems = nextFiltered
            filteredTotalBytes = nextFiltered.reduce(into: Int64(0)) { $0 += $1.fileSize }
            storageSegments = FilterCriteria.storageSegments(from: nextFiltered)
            sections = snapshotCriteria.buildSections(from: nextFiltered)
            return
        }

        Task.detached(priority: .userInitiated) { [weak self] in
            let nextFiltered = snapshotCriteria.apply(to: snapshotItems)
            let totalBytes = nextFiltered.reduce(into: Int64(0)) { $0 += $1.fileSize }
            let segments = FilterCriteria.storageSegments(from: nextFiltered)
            let nextSections = snapshotCriteria.buildSections(from: nextFiltered)

            await MainActor.run {
                guard let self = self, self.filterGeneration == generation else { return }
                self.filteredItems = nextFiltered
                self.filteredTotalBytes = totalBytes
                self.storageSegments = segments
                self.sections = nextSections
            }
        }
    }

    private func showFreedToast(bytes: Int64) {
        let formatted = MediaSizeFormatter.string(fromByteCount: bytes)
        freedToastMessage = "Berhasil mengosongkan \(formatted)!"

        let toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_200_000_000)
            guard !Task.isCancelled else { return }
            self?.freedToastMessage = nil
        }
        taskStore.setToastTask(toastTask)
    }
}

private enum Haptics {
    @MainActor
    static func selectionChanged() {
        let generator = UISelectionFeedbackGenerator()
        generator.selectionChanged()
    }

    @MainActor
    static func notifySuccess() {
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(.success)
    }
}

private final class TaskStore: @unchecked Sendable {
    private let lock = NSLock()
    private var scanTask: Task<Void, Never>?
    private var observerTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var debouncedRescanTask: Task<Void, Never>?

    func setScanTask(_ task: Task<Void, Never>) {
        lock.lock()
        let oldTask = scanTask
        scanTask = task
        lock.unlock()
        oldTask?.cancel()
    }

    func setObserverTask(_ task: Task<Void, Never>) {
        lock.lock()
        let oldTask = observerTask
        observerTask = task
        lock.unlock()
        oldTask?.cancel()
    }

    func setToastTask(_ task: Task<Void, Never>) {
        lock.lock()
        let oldTask = toastTask
        toastTask = task
        lock.unlock()
        oldTask?.cancel()
    }

    func setDebouncedRescanTask(_ task: Task<Void, Never>) {
        lock.lock()
        let oldTask = debouncedRescanTask
        debouncedRescanTask = task
        lock.unlock()
        oldTask?.cancel()
    }

    func cancelScan() {
        lock.lock()
        let task = scanTask
        scanTask = nil
        lock.unlock()
        task?.cancel()
    }

    func cancelToast() {
        lock.lock()
        let task = toastTask
        toastTask = nil
        lock.unlock()
        task?.cancel()
    }

    func cancelDebouncedRescan() {
        lock.lock()
        let task = debouncedRescanTask
        debouncedRescanTask = nil
        lock.unlock()
        task?.cancel()
    }

    func cancelAll() {
        lock.lock()
        let sTask = scanTask
        let oTask = observerTask
        let tTask = toastTask
        let rTask = debouncedRescanTask
        scanTask = nil
        observerTask = nil
        toastTask = nil
        debouncedRescanTask = nil
        lock.unlock()
        sTask?.cancel()
        oTask?.cancel()
        tTask?.cancel()
        rTask?.cancel()
    }
}
