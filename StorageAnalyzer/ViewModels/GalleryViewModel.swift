import AVFoundation
import Foundation
import Photos
import SwiftUI
import UIKit

/// Root 3-tab navigation destinations.
enum AppTab: String, CaseIterable, Identifiable, Hashable {
    case summary
    case explore
    case swipe

    var id: String { rawValue }
}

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

/// Grid column density options with corresponding PhotoKit target thumbnail sizes.
enum GridDensity: Int, CaseIterable, Identifiable, Equatable {
    case three = 3
    case four = 4
    case five = 5

    var id: Int { rawValue }

    var title: String {
        L10n.format("density.columns", rawValue)
    }

    /// Adapts grid column count cleanly for iPhone compact width vs iPad regular width.
    func columnCount(for sizeClass: UserInterfaceSizeClass?) -> Int {
        guard sizeClass == .regular else { return rawValue }
        switch self {
        case .three: return 5
        case .four: return 6
        case .five: return 8
        }
    }

    var thumbnailSize: CGSize {
        switch self {
        case .three:
            return CGSize(width: 140, height: 140)
        case .four:
            return CGSize(width: 110, height: 110)
        case .five:
            return CGSize(width: 90, height: 90)
        }
    }

    func zoomedIn() -> GridDensity {
        switch self {
        case .five: return .four
        case .four: return .three
        case .three: return .three
        }
    }

    func zoomedOut() -> GridDensity {
        switch self {
        case .three: return .four
        case .four: return .five
        case .five: return .five
        }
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
    @Published var statusMessage: String = L10n.tr("scan.checking")
    @Published var isBackgroundDeltaSync: Bool = false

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
        statusMessage = L10n.tr("scan.checking")
        isBackgroundDeltaSync = false
    }
}

/// Isolated observable progress ticks for on-device Vision similar/blurry scanning.
@MainActor
final class SimilarScanProgressState: ObservableObject {
    @Published var isAnalyzing = false
    @Published var processedCount = 0
    @Published var totalCount = 0
    @Published var statusMessage = L10n.tr("scan.ready")
    @Published var errorMessage: String?

    var fraction: Double {
        guard totalCount > 0 else { return 0 }
        return min(1.0, max(0.0, Double(processedCount) / Double(totalCount)))
    }

    func reset() {
        isAnalyzing = false
        processedCount = 0
        totalCount = 0
        statusMessage = L10n.tr("scan.ready")
        errorMessage = nil
    }
}

/// Isolated observable progress state for background `AVAssetExportSession` HEVC video compression.
@MainActor
final class VideoCompressionState: ObservableObject {
    @Published var isCompressing = false
    @Published var progress: Double = 0
    @Published var statusMessage = L10n.tr("compress.ready_status")
    @Published var result: VideoCompressionResult?
    @Published var errorMessage: String?
    @Published var isDeletingOriginal = false

    func reset() {
        isCompressing = false
        progress = 0
        statusMessage = L10n.tr("compress.ready_status")
        result = nil
        errorMessage = nil
        isDeletingOriginal = false
    }
}

/// Main MVVM view model coordinating PhotoKit authorization, background scanning,
/// multi-dimensional filtering, grouping, selection, and thumbnail caching.
@MainActor
final class GalleryViewModel: ObservableObject {
    @Published private(set) var authorizationState: PhotoAuthorizationState

    let scanProgressState = ScanProgressState()
    let similarProgressState = SimilarScanProgressState()
    let compressionState = VideoCompressionState()

    var scanPhase: ScanPhase { scanProgressState.phase }
    var scanProgress: Double { scanProgressState.progress }
    var scannedItemCount: Int { scanProgressState.scannedCount }
    var totalAssetCount: Int { scanProgressState.totalCount }
    var totalScannedBytes: Int64 { scanProgressState.scannedBytes }
    var localScannedBytes: Int64 { scanProgressState.localBytes }

    @Published private(set) var items: [MediaItem] = [] {
        didSet {
            rebuildItemIndex()
            recomputeSelectedTotalBytes()
        }
    }
    @Published private(set) var filteredItems: [MediaItem] = []
    @Published private(set) var sections: [MediaSection] = []
    @Published private(set) var storageSegments: [StorageSegment] = []
    @Published private(set) var librarySegments: [StorageSegment] = []
    @Published private(set) var topHeaviestMonths: [MonthStorageSummary] = []
    @Published private(set) var allMonthsBySize: [MonthStorageSummary] = []
    @Published private(set) var quickCleanupStats: QuickCleanupStats = .empty
    @Published private(set) var compressibleVideos: [MediaItem] = []
    @Published private(set) var nextHeaviestUnfinishedMonth: MonthStorageSummary?
    @Published private(set) var selectedTotalBytes: Int64 = 0
    @Published private(set) var filteredTotalBytes: Int64 = 0
    @Published private(set) var iCloudOnlyCount: Int = 0
    @Published private(set) var lifetimeFreedBytes: Int64
    @Published private(set) var lastFreedBytes: Int64 = 0

    var canShareLastAchievement: Bool {
        lastFreedBytes > 50_000_000
    }

    var formattedLastFreedSize: String {
        MediaSizeFormatter.string(fromByteCount: lastFreedBytes)
    }

    // MARK: - Swipe Triage State
    @Published var activeSwipeSession: SwipeSessionFilter = .biggestVideos {
        didSet {
            guard activeSwipeSession != oldValue else { return }
            if activeSwipeSession.sessionStorageKey != oldValue.sessionStorageKey {
                swipeSessionFreedBytes = 0
            }
            recomputeSwipeDeck()
        }
    }
    @Published private(set) var swipeSessionItems: [MediaItem] = []
    @Published private(set) var swipeRemainingItems: [MediaItem] = []
    @Published private(set) var swipeReviewedIDsBySession: [String: Set<String>] = [:]
    @Published private(set) var swipeHistory: [SwipeDecision] = []
    @Published private(set) var swipeSessionFreedBytes: Int64 = 0

    // MARK: - Similar & Blurry Photo Analysis State
    @Published private(set) var similarAnalysisResult: SimilarAnalysisResult?
    @Published var similaritySensitivity: SimilaritySensitivity = .strict {
        didSet {
            guard similaritySensitivity != oldValue else { return }
            Haptics.selectionChanged()
            reclusterSimilarGroupsFromExistingEdges()
        }
    }
    @Published private(set) var customBestShotByGroupID: [String: String] = [:]

    @Published var selectedTab: AppTab = .summary
    @Published var appLanguage: AppLanguage {
        didSet {
            guard appLanguage != oldValue else { return }
            L10n.setLanguage(appLanguage, userDefaults: userDefaults)
            Haptics.selectionChanged()
            recomputeSummaryAnalytics()
            recomputeFilteredState()
        }
    }
    @Published var displayMode: GalleryDisplayMode = .grid {
        didSet {
            guard displayMode != oldValue else { return }
            thumbnailLoader.stopAllCaching()
        }
    }
    @Published var gridDensity: GridDensity = GridDensity(
        rawValue: UserDefaults.standard.integer(forKey: "preferredGridDensity")
    ) ?? .three {
        didSet {
            guard gridDensity != oldValue else { return }
            UserDefaults.standard.set(gridDensity.rawValue, forKey: "preferredGridDensity")
            thumbnailLoader.stopAllCaching()
        }
    }
    @Published var isSelectionMode: Bool = false
    @Published var selectedItemIDs: Set<String> = [] {
        didSet {
            guard selectedItemIDs != oldValue else { return }
            recomputeSelectedTotalBytes()
        }
    }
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

    var formattedLifetimeFreedSize: String {
        MediaSizeFormatter.string(fromByteCount: lifetimeFreedBytes)
    }

    var selectedCount: Int {
        selectedItemIDs.count
    }

    var formattedSelectedSize: String {
        MediaSizeFormatter.string(fromByteCount: selectedTotalBytes)
    }

    var swipeTotalCountInSession: Int {
        swipeSessionItems.count
    }

    var swipeReviewedCountInSession: Int {
        max(0, swipeSessionItems.count - swipeRemainingItems.count)
    }

    var swipeCanUndo: Bool {
        !swipeHistory.isEmpty
    }

    var swipeSessionQueuedStats: (count: Int, bytes: Int64) {
        guard !selectedItemIDs.isEmpty else { return (0, 0) }
        var count = 0
        var bytes: Int64 = 0
        for item in swipeSessionItems where selectedItemIDs.contains(item.id) {
            count += 1
            bytes += item.fileSize
        }
        return (count, bytes)
    }

    var formattedSwipeSessionFreedSize: String {
        MediaSizeFormatter.string(fromByteCount: swipeSessionFreedBytes)
    }

    var similarAndBlurryReclaimableBytes: Int64 {
        guard let result = similarAnalysisResult else { return 0 }
        let groupBytes = result.similarGroups.reduce(into: Int64(0)) { total, group in
            total += group.reclaimableBytes(keeping: effectiveBestShotID(for: group))
        }
        return groupBytes + result.totalBlurryBytes
    }

    var formattedSimilarAndBlurryReclaimableSize: String {
        MediaSizeFormatter.string(fromByteCount: similarAndBlurryReclaimableBytes)
    }

    var similarAndBlurryTotalCandidateCount: Int {
        guard let result = similarAnalysisResult else { return 0 }
        return result.duplicateItemCount + result.blurryItems.count
    }

    var duplicateSelectionPreviewStats: (count: Int, bytes: Int64) {
        guard let result = similarAnalysisResult else { return (0, 0) }
        var count = 0
        var bytes: Int64 = 0
        for group in result.similarGroups {
            let keptID = effectiveBestShotID(for: group)
            for item in group.items where item.id != keptID {
                count += 1
                bytes += item.fileSize
            }
        }
        return (count, bytes)
    }

    /// All currently selected items across filters, sorted largest first for review.
    var selectedItemsSortedBySize: [MediaItem] {
        guard !selectedItemIDs.isEmpty else { return [] }
        return selectedItemIDs
            .compactMap { itemByID[$0] }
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

    private static let lifetimeFreedStorageKey = "lifetimeSpaceFreedBytes"

    private let photoService: PhotoLibraryServicing
    private let thumbnailLoader: ThumbnailLoading
    private let similarAnalyzer: SimilarMediaAnalyzing
    private let videoCompressor: VideoCompressionServicing
    private let userDefaults: UserDefaults
    private let swipeProgressStore: SwipeProgressStore
    private let taskStore = TaskStore()
    private var hasAppeared = false
    private var suppressObserverUntil: CFAbsoluteTime = 0
    private var hasPendingExternalChange = false
    private var filterGeneration: UInt64 = 0
    private var swipeGeneration: UInt64 = 0
    private var summaryGeneration: UInt64 = 0
    private var scanRunGeneration: UInt64 = 0
    private var scanGuardGeneration: UInt64 = 0
    private var compressionGuardGeneration: UInt64 = 0
    private var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid
    private var compressionBackgroundTaskID: UIBackgroundTaskIdentifier = .invalid
    private var isHydratingCache = false
    private var itemByID: [String: MediaItem] = [:]

    private var shouldSuppressObserverRescan: Bool {
        compressionState.isCompressing ||
        isDeletingSelection ||
        compressionState.isDeletingOriginal ||
        CFAbsoluteTimeGetCurrent() < suppressObserverUntil
    }

    init(
        photoService: PhotoLibraryServicing,
        thumbnailLoader: ThumbnailLoading,
        similarAnalyzer: SimilarMediaAnalyzing = SimilarMediaService(),
        videoCompressor: VideoCompressionServicing = VideoCompressionService(),
        userDefaults: UserDefaults = .standard
    ) {
        self.photoService = photoService
        self.thumbnailLoader = thumbnailLoader
        self.similarAnalyzer = similarAnalyzer
        self.videoCompressor = videoCompressor
        self.userDefaults = userDefaults
        self.swipeProgressStore = SwipeProgressStore(userDefaults: userDefaults)
        let savedLangRaw = userDefaults.string(forKey: L10n.storageKey) ?? AppLanguage.system.rawValue
        let initialLanguage = AppLanguage(rawValue: savedLangRaw) ?? .system
        L10n.setLanguage(initialLanguage, userDefaults: userDefaults)
        self.appLanguage = initialLanguage
        self.authorizationState = photoService.currentAuthorizationState()
        self.lifetimeFreedBytes = Int64(max(0, userDefaults.double(forKey: Self.lifetimeFreedStorageKey)))
        self.swipeReviewedIDsBySession = swipeProgressStore.allReviewedSets()
    }

    convenience init() {
        self.init(
            photoService: PhotoLibraryService(),
            thumbnailLoader: PhotoThumbnailCache(),
            similarAnalyzer: SimilarMediaService(),
            videoCompressor: VideoCompressionService()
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
            hydrateFromCacheAndSync()
        }
    }

    func requestAuthorization() {
        Task {
            let newState = await photoService.requestAuthorization()
            authorizationState = newState
            if newState.canAccessLibrary {
                hydrateFromCacheAndSync()
            }
        }
    }

    /// Hydrates cached records off the main thread in < 0.2s, then runs quiet delta sync in background.
    func hydrateFromCacheAndSync() {
        guard authorizationState.canAccessLibrary else {
            resetScanState()
            return
        }
        guard !isHydratingCache, !scanPhase.isScanning else { return }

        if !items.isEmpty {
            startScan(forceRestart: false, ignoreCache: false, isBackgroundSync: true)
            return
        }

        isHydratingCache = true
        let activeCriteria = criteria
        Task { [weak self] in
            guard let self = self else { return }
            let cachedItems = await self.photoService.loadCachedItems()

            if cachedItems.isEmpty {
                self.isHydratingCache = false
                guard !Task.isCancelled, self.authorizationState.canAccessLibrary, !self.scanPhase.isScanning else { return }
                self.startScan(forceRestart: false, ignoreCache: false, isBackgroundSync: false)
                return
            }

            let activeSwipe = activeSwipeSession
            let reviewedMap = swipeReviewedIDsBySession
            let prepared = await Task.detached(priority: .userInitiated) {
                let filtered = activeCriteria.apply(to: cachedItems)
                let filteredBytes = filtered.reduce(into: Int64(0)) { $0 += $1.fileSize }
                let segments = FilterCriteria.storageSegments(from: filtered)
                let nextSections = activeCriteria.buildSections(from: filtered)
                let allSegments = FilterCriteria.storageSegments(from: cachedItems)
                let allMonths = FilterCriteria.allMonthsBySize(from: cachedItems)
                let cleanup = FilterCriteria.quickCleanupStats(from: cachedItems)
                let compVideos = Self.computeCompressibleVideos(from: cachedItems)
                let swipeItems = activeSwipe.matchingItems(from: cachedItems)
                let reviewed = reviewedMap[activeSwipe.sessionStorageKey] ?? []
                let swipeRemaining = swipeItems.filter { !reviewed.contains($0.id) }
                let nextMonth = Self.computeNextHeaviestUnfinishedMonth(
                    activeSession: activeSwipe,
                    allMonths: allMonths,
                    reviewedBySession: reviewedMap,
                    items: cachedItems
                )
                return (
                    filtered,
                    filteredBytes,
                    segments,
                    nextSections,
                    allSegments,
                    allMonths,
                    cleanup,
                    compVideos,
                    swipeItems,
                    swipeRemaining,
                    nextMonth
                )
            }.value

            self.isHydratingCache = false
            guard !Task.isCancelled, self.authorizationState.canAccessLibrary else { return }

            if self.items.isEmpty {
                self.items = cachedItems
                self.recomputeLibraryTotals()
                self.librarySegments = prepared.4
                self.allMonthsBySize = prepared.5
                self.topHeaviestMonths = Array(prepared.5.prefix(3))
                self.quickCleanupStats = prepared.6
                self.compressibleVideos = prepared.7
                if self.activeSwipeSession == activeSwipe {
                    self.swipeSessionItems = prepared.8
                    self.swipeRemainingItems = prepared.9
                    self.nextHeaviestUnfinishedMonth = prepared.10
                } else {
                    self.recomputeSwipeDeck()
                }
                if self.criteria == activeCriteria {
                    self.filteredItems = prepared.0
                    self.filteredTotalBytes = prepared.1
                    self.storageSegments = prepared.2
                    self.sections = prepared.3
                } else {
                    self.recomputeFilteredState()
                }
                self.startScan(forceRestart: false, ignoreCache: false, isBackgroundSync: true)
                self.loadCachedSimilarAnalysisIfAvailable()
            }
        }
    }

    func startScan(
        forceRestart: Bool = false,
        ignoreCache: Bool = false,
        isBackgroundSync: Bool? = nil
    ) {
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

        let runAsBackgroundDelta = isBackgroundSync ?? (!ignoreCache && !items.isEmpty)
        scanProgressState.isBackgroundDeltaSync = runAsBackgroundDelta
        scanProgressState.phase = .scanning

        if runAsBackgroundDelta {
            scanProgressState.statusMessage = L10n.tr("scan.syncing")
        } else {
            scanProgressState.progress = 0.0
            scanProgressState.scannedCount = 0
            scanProgressState.totalCount = 0
            scanProgressState.scannedBytes = 0
            scanProgressState.localBytes = 0
            scanProgressState.statusMessage = L10n.tr("scan.checking")
        }

        scanRunGeneration &+= 1
        let runID = scanRunGeneration
        let scanGen: UInt64? = runAsBackgroundDelta ? nil : beginScanLifecycleGuards()

        let task = Task { [weak self] in
            guard let self = self else { return }
            do {
                for try await snapshot in self.photoService.scanLibrary(ignoreCache: ignoreCache) {
                    if Task.isCancelled || self.scanRunGeneration != runID {
                        self.endScanLifecycleGuards(forGeneration: scanGen)
                        return
                    }
                    self.applySnapshot(snapshot)
                }
                self.endScanLifecycleGuards(forGeneration: scanGen)
                if self.scanRunGeneration == runID && self.scanProgressState.phase.isScanning {
                    self.scanProgressState.isBackgroundDeltaSync = false
                    self.scanProgressState.phase = self.items.isEmpty ? .idle : .completed
                }
            } catch is CancellationError {
                self.endScanLifecycleGuards(forGeneration: scanGen)
                if self.scanRunGeneration == runID && self.scanProgressState.phase.isScanning {
                    self.scanProgressState.isBackgroundDeltaSync = false
                    self.scanProgressState.phase = self.items.isEmpty ? .idle : .completed
                }
                return
            } catch {
                self.endScanLifecycleGuards(forGeneration: scanGen)
                if !Task.isCancelled && self.scanRunGeneration == runID {
                    self.scanProgressState.isBackgroundDeltaSync = false
                    self.scanProgressState.phase = .failed(error.localizedDescription)
                }
            }
        }
        taskStore.setScanTask(task)
    }

    func cancelScan() {
        scanRunGeneration &+= 1
        taskStore.cancelScan()
        endScanLifecycleGuards(forGeneration: nil)
        scanProgressState.isBackgroundDeltaSync = false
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

    func openBigVideosInExplorer() {
        Haptics.selectionChanged()
        var next = criteria
        next.dateRange = nil
        next.mediaType = .videos
        next.sizeFilter = .over50MB
        next.sortOrder = .largestFirst
        criteria = next
        selectedTab = .explore
    }

    func openScreenshotsAndRecordingsInExplorer() {
        Haptics.selectionChanged()
        var next = criteria
        next.dateRange = nil
        next.mediaType = .screenshotsAndRecordings
        next.sizeFilter = .all
        next.sortOrder = .largestFirst
        criteria = next
        selectedTab = .explore
    }

    func openMonthInExplorer(_ month: MonthStorageSummary) {
        Haptics.selectionChanged()
        var next = criteria
        next.mediaType = .all
        next.sizeFilter = .all
        next.dateRange = DateRangeFilter(startDate: month.startDate, endDate: month.endDate)
        next.sortOrder = .largestFirst
        criteria = next
        selectedTab = .explore
    }

    // MARK: - Swipe Triage Actions

    func selectSwipeSession(_ session: SwipeSessionFilter) {
        Haptics.selectionChanged()
        if activeSwipeSession != session {
            activeSwipeSession = session
        }
    }

    func openSwipeForBigVideos() {
        Haptics.selectionChanged()
        activeSwipeSession = .biggestVideos
        selectedTab = .swipe
    }

    func openSwipeForScreenshots() {
        Haptics.selectionChanged()
        activeSwipeSession = .screenshots
        selectedTab = .swipe
    }

    func openSwipeForMonth(_ month: MonthStorageSummary) {
        Haptics.selectionChanged()
        activeSwipeSession = .month(month)
        selectedTab = .swipe
    }

    func openSwipeForOnThisDay() {
        Haptics.selectionChanged()
        activeSwipeSession = .onThisDay()
        selectedTab = .swipe
    }

    func openSwipeForAllMedia() {
        Haptics.selectionChanged()
        activeSwipeSession = .allMedia
        selectedTab = .swipe
    }

    func commitSwipeDecision(for item: MediaItem, markForDeletion: Bool) {
        let sessionKey = activeSwipeSession.sessionStorageKey
        Haptics.impact(markForDeletion ? .medium : .light)

        _ = setSelection(markForDeletion, for: item, emitHaptic: false)
        swipeProgressStore.markReviewed(item.id, for: sessionKey)

        var reviewed = swipeReviewedIDsBySession[sessionKey] ?? []
        reviewed.insert(item.id)
        swipeReviewedIDsBySession[sessionKey] = reviewed

        swipeRemainingItems.removeAll { $0.id == item.id }
        if swipeRemainingItems.isEmpty {
            recomputeNextHeaviestUnfinishedMonth()
        }
        swipeHistory.append(
            SwipeDecision(
                sessionKey: sessionKey,
                itemID: item.id,
                markedForDeletion: markForDeletion
            )
        )
    }

    func undoLastSwipeDecision() {
        guard let last = swipeHistory.popLast() else { return }
        Haptics.selectionChanged()

        swipeProgressStore.unmarkReviewed(last.itemID, for: last.sessionKey)
        if var reviewed = swipeReviewedIDsBySession[last.sessionKey] {
            reviewed.remove(last.itemID)
            if reviewed.isEmpty {
                swipeReviewedIDsBySession.removeValue(forKey: last.sessionKey)
            } else {
                swipeReviewedIDsBySession[last.sessionKey] = reviewed
            }
        }

        if last.markedForDeletion, let item = itemByID[last.itemID] {
            _ = setSelection(false, for: item, emitHaptic: false)
        }

        // If the undone card belongs to another month/session, jump back to it cleanly.
        if last.sessionKey != activeSwipeSession.sessionStorageKey {
            if let matchedMonth = allMonthsBySize.first(where: { $0.id == last.sessionKey }) {
                activeSwipeSession = .month(matchedMonth)
                return
            } else if last.sessionKey == SwipeSessionFilter.biggestVideos.sessionStorageKey {
                activeSwipeSession = .biggestVideos
                return
            } else if last.sessionKey == SwipeSessionFilter.screenshots.sessionStorageKey {
                activeSwipeSession = .screenshots
                return
            } else if last.sessionKey == SwipeSessionFilter.allMedia.sessionStorageKey {
                activeSwipeSession = .allMedia
                return
            }
        }

        rebuildSwipeRemainingItems()
        recomputeNextHeaviestUnfinishedMonth()
    }

    func resetActiveSwipeSession() {
        let sessionKey = activeSwipeSession.sessionStorageKey
        Haptics.selectionChanged()
        swipeProgressStore.resetSession(for: sessionKey)
        swipeReviewedIDsBySession.removeValue(forKey: sessionKey)
        swipeHistory.removeAll { $0.sessionKey == sessionKey }
        swipeSessionFreedBytes = 0
        rebuildSwipeRemainingItems()
        recomputeNextHeaviestUnfinishedMonth()
    }

    // MARK: - Similar & Blurry Photo Detector Actions

    func loadCachedSimilarAnalysisIfAvailable() {
        guard !items.isEmpty, similarAnalysisResult == nil, !similarProgressState.isAnalyzing else { return }
        let snapshotItems = items
        let sensitivity = similaritySensitivity

        Task { [weak self] in
            guard let self = self else { return }
            guard let cached = await self.similarAnalyzer.loadCachedAnalysis(
                for: snapshotItems,
                sensitivity: sensitivity
            ) else {
                return
            }
            guard !Task.isCancelled else { return }
            self.similarAnalysisResult = cached
        }
    }

    func startSimilarAnalysis(ignoreCache: Bool = false) {
        guard authorizationState.canAccessLibrary, !items.isEmpty else { return }
        if !ignoreCache && similarProgressState.isAnalyzing { return }

        taskStore.cancelSimilarTask()
        similarProgressState.isAnalyzing = true
        similarProgressState.processedCount = 0
        similarProgressState.totalCount = SimilarClusteringEngine.eligibleSimilarityItems(from: items).count
        similarProgressState.statusMessage = ignoreCache
            ? L10n.tr("similar.status.rescanning")
            : L10n.tr("similar.status.checking_cache")
        similarProgressState.errorMessage = nil

        let snapshotItems = items
        let sensitivity = similaritySensitivity

        let task = Task { [weak self] in
            guard let self = self else { return }
            do {
                for try await update in self.similarAnalyzer.analyzeLibrary(
                    items: snapshotItems,
                    sensitivity: sensitivity,
                    ignoreCache: ignoreCache
                ) {
                    if Task.isCancelled { return }
                    self.similarProgressState.processedCount = update.processedCount
                    self.similarProgressState.totalCount = update.totalCount
                    self.similarProgressState.statusMessage = update.statusMessage

                    if let result = update.result {
                        self.similarAnalysisResult = result
                    }
                    if update.isCompleted {
                        self.similarProgressState.isAnalyzing = false
                        Haptics.notifySuccess()
                    }
                }
                self.similarProgressState.isAnalyzing = false
            } catch is CancellationError {
                self.similarProgressState.isAnalyzing = false
            } catch {
                self.similarProgressState.isAnalyzing = false
                self.similarProgressState.errorMessage = error.localizedDescription
            }
        }
        taskStore.setSimilarTask(task)
    }

    func cancelSimilarAnalysis() {
        taskStore.cancelSimilarTask()
        similarProgressState.isAnalyzing = false
    }

    func effectiveBestShotID(for group: SimilarPhotoGroup) -> String {
        if let customID = customBestShotByGroupID[group.id],
           group.items.contains(where: { $0.id == customID }) {
            return customID
        }
        return group.bestItemID
    }

    func swapBestShot(_ chosenItem: MediaItem, in group: SimilarPhotoGroup) {
        guard group.items.contains(where: { $0.id == chosenItem.id }) else { return }
        let previousBestID = effectiveBestShotID(for: group)
        guard previousBestID != chosenItem.id else { return }

        Haptics.selectionChanged()
        customBestShotByGroupID[group.id] = chosenItem.id

        // If any duplicate in this group was already queued for deletion, swap safely so the new Best Shot stays safe.
        let groupHasQueuedItems = group.items.contains { selectedItemIDs.contains($0.id) }
        if groupHasQueuedItems {
            _ = setSelection(false, for: chosenItem, emitHaptic: false)
            if let oldBestItem = group.items.first(where: { $0.id == previousBestID }) {
                _ = setSelection(true, for: oldBestItem, emitHaptic: false)
            }
        }
    }

    func selectAllNonBestDuplicates() {
        guard let result = similarAnalysisResult, !result.similarGroups.isEmpty else { return }
        Haptics.impact(.medium)

        var nextSelection = selectedItemIDs
        for group in result.similarGroups {
            let keptID = effectiveBestShotID(for: group)
            nextSelection.remove(keptID)
            for item in group.items where item.id != keptID {
                nextSelection.insert(item.id)
            }
        }
        selectedItemIDs = nextSelection
    }

    func selectAllBlurryPhotos() {
        guard let result = similarAnalysisResult, !result.blurryItems.isEmpty else { return }
        Haptics.impact(.medium)
        var nextSelection = selectedItemIDs
        for item in result.blurryItems {
            nextSelection.insert(item.id)
        }
        selectedItemIDs = nextSelection
    }

    // MARK: - Smart HEVC Video Compression Actions

    func startVideoCompression(for item: MediaItem, preset: VideoCompressionPreset) {
        guard authorizationState.canAccessLibrary else { return }

        taskStore.cancelCompressionTask()
        compressionState.reset()
        compressionState.isCompressing = true
        compressionState.progress = 0.01
        compressionState.statusMessage = L10n.tr("compress.preparing")

        let asset = resolveAsset(for: item)
        let guardGen = beginCompressionLifecycleGuards()

        let task = Task { [weak self] in
            guard let self = self else { return }
            defer {
                Task { @MainActor in
                    self.endCompressionLifecycleGuards(forGeneration: guardGen)
                }
            }
            do {
                self.suppressObserverUntil = CFAbsoluteTimeGetCurrent() + 5.0
                for try await update in self.videoCompressor.compressVideo(
                    item: item,
                    asset: asset,
                    preset: preset
                ) {
                    if Task.isCancelled { return }
                    self.compressionState.progress = update.progress
                    self.compressionState.statusMessage = update.statusMessage

                    if let finalResult = update.result {
                        self.suppressObserverUntil = CFAbsoluteTimeGetCurrent() + 5.0
                        self.photoService.upsertCachedItem(finalResult.compressedItem)
                        self.compressionState.result = finalResult
                        if !self.items.contains(where: { $0.id == finalResult.compressedItem.id }) {
                            self.items.insert(finalResult.compressedItem, at: 0)
                            self.recomputeLibraryTotals()
                            self.recomputeSummaryAnalytics()
                            self.recomputeFilteredState()
                            self.recomputeSwipeDeck()
                        }
                    }

                    if update.isCompleted {
                        self.suppressObserverUntil = CFAbsoluteTimeGetCurrent() + 5.0
                        self.compressionState.isCompressing = false
                        Haptics.notifySuccess()
                    }
                }
                self.compressionState.isCompressing = false
            } catch is CancellationError {
                self.compressionState.isCompressing = false
            } catch {
                self.compressionState.isCompressing = false
                self.compressionState.errorMessage = error.localizedDescription
            }
        }
        taskStore.setCompressionTask(task)
    }

    func cancelVideoCompression() {
        taskStore.cancelCompressionTask()
        endCompressionLifecycleGuards(forGeneration: nil)
        compressionState.isCompressing = false
    }

    func resetVideoCompressionState() {
        taskStore.cancelCompressionTask()
        endCompressionLifecycleGuards(forGeneration: nil)
        compressionState.reset()
    }

    /// Safely deletes the original oversized video after the compressed copy was verified saved,
    /// crediting net freed bytes to the Lifetime Space Freed counter.
    @discardableResult
    func deleteOriginalVideoAfterCompression(_ result: VideoCompressionResult) async -> Bool {
        let originalID = result.originalItem.id
        let originalAsset = itemByID[originalID].flatMap { resolveAsset(for: $0) }
            ?? resolveAsset(for: result.originalItem)

        if scanPhase.isScanning {
            cancelScan()
        }
        hasPendingExternalChange = false
        taskStore.cancelDebouncedRescan()

        compressionState.isDeletingOriginal = true
        compressionState.errorMessage = nil
        defer { compressionState.isDeletingOriginal = false }

        do {
            if let asset = originalAsset {
                suppressObserverUntil = CFAbsoluteTimeGetCurrent() + 5.0
                try await photoService.deleteAssets([asset])
                suppressObserverUntil = CFAbsoluteTimeGetCurrent() + 5.0
            }

            let deletedIDs: Set<String> = [originalID]
            suppressObserverUntil = CFAbsoluteTimeGetCurrent() + 5.0
            items.removeAll { $0.id == originalID }
            selectedItemIDs.remove(originalID)
            swipeHistory.removeAll { $0.itemID == originalID }
            swipeProgressStore.pruneIDs(deletedIDs)
            swipeReviewedIDsBySession = swipeProgressStore.allReviewedSets()

            recomputeLibraryTotals()
            recomputeSummaryAnalytics()
            recomputeFilteredState()
            recomputeSwipeDeck()

            let netSaved = result.savedBytes
            recordLifetimeFreedBytes(netSaved)
            showFreedToast(bytes: netSaved)
            Haptics.notifySuccess()
            return true
        } catch {
            compressionState.errorMessage = error.localizedDescription
            return false
        }
    }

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

    func applyExplorerQuickPill(_ pill: ExplorerQuickPill) {
        Haptics.selectionChanged()
        var next = criteria
        next.dateRange = nil
        switch pill {
        case .all:
            next.mediaType = .all
            next.sizeFilter = .all
        case .videos:
            next.mediaType = .videos
            next.sizeFilter = .all
            next.sortOrder = .largestFirst
        case .photos:
            next.mediaType = .photos
            next.sizeFilter = .all
        case .screenshots:
            next.mediaType = .screenshots
            next.sizeFilter = .all
        case .over100MB:
            next.mediaType = .all
            next.sizeFilter = .over100MB
            next.sortOrder = .largestFirst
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

    func setGridDensity(_ density: GridDensity) {
        guard gridDensity != density else { return }
        Haptics.selectionChanged()
        gridDensity = density
    }

    func enterSelectionMode(selecting item: MediaItem) {
        Haptics.impact(.medium)
        if !isSelectionMode {
            isSelectionMode = true
        }
        selectedItemIDs.insert(item.id)
    }

    func toggleSelection(for item: MediaItem) {
        Haptics.selectionChanged()
        if selectedItemIDs.contains(item.id) {
            selectedItemIDs.remove(item.id)
        } else {
            selectedItemIDs.insert(item.id)
        }
    }

    /// Sets selection state directly for drag-to-select and Swipe triage; returns `true` if state changed.
    @discardableResult
    func setSelection(_ selected: Bool, for item: MediaItem, emitHaptic: Bool = true) -> Bool {
        if selected {
            guard !selectedItemIDs.contains(item.id) else { return false }
            selectedItemIDs.insert(item.id)
            if emitHaptic {
                Haptics.selectionChanged()
            }
            return true
        } else {
            guard selectedItemIDs.contains(item.id) else { return false }
            selectedItemIDs.remove(item.id)
            if emitHaptic {
                Haptics.selectionChanged()
            }
            return true
        }
    }

    /// Updates a batch of items with a single `@Published` emission during drag-to-select.
    @discardableResult
    func setSelection(_ selected: Bool, for batch: [MediaItem], emitHaptic: Bool = false) -> Bool {
        guard !batch.isEmpty else { return false }
        var next = selectedItemIDs
        if selected {
            for item in batch {
                next.insert(item.id)
            }
        } else {
            for item in batch {
                next.remove(item.id)
            }
        }
        guard next != selectedItemIDs else { return false }
        selectedItemIDs = next
        if emitHaptic {
            Haptics.selectionChanged()
        }
        return true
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
        let assets = targets.compactMap { resolveAsset(for: $0) }
        guard !targets.isEmpty else { return false }

        let freedBytes = targets.reduce(into: Int64(0)) { $0 += $1.fileSize }

        if scanPhase.isScanning {
            cancelScan()
        }
        hasPendingExternalChange = false
        taskStore.cancelDebouncedRescan()

        isDeletingSelection = true
        deletionErrorMessage = nil
        defer { isDeletingSelection = false }

        do {
            if !assets.isEmpty {
                suppressObserverUntil = CFAbsoluteTimeGetCurrent() + 5.0
                try await photoService.deleteAssets(assets)
                suppressObserverUntil = CFAbsoluteTimeGetCurrent() + 5.0
            }

            let deletedIDs = Set(targets.map(\.id))
            suppressObserverUntil = CFAbsoluteTimeGetCurrent() + 5.0
            let sessionDeletedBytes = swipeSessionItems.reduce(into: Int64(0)) { total, item in
                if deletedIDs.contains(item.id) {
                    total += item.fileSize
                }
            }
            swipeSessionFreedBytes += sessionDeletedBytes

            items.removeAll { deletedIDs.contains($0.id) }
            selectedItemIDs.subtract(deletedIDs)
            swipeHistory.removeAll { deletedIDs.contains($0.itemID) }
            swipeProgressStore.pruneIDs(deletedIDs)
            swipeReviewedIDsBySession = swipeProgressStore.allReviewedSets()

            if selectedItemIDs.isEmpty {
                isSelectionMode = false
            }

            recomputeLibraryTotals()
            recomputeSummaryAnalytics()
            recomputeFilteredState()
            recomputeSwipeDeck()
            reconcileSimilarAnalysis(removing: deletedIDs)
            recordLifetimeFreedBytes(freedBytes)
            showFreedToast(bytes: freedBytes)
            Haptics.notifySuccess()
            return true
        } catch {
            deletionErrorMessage = error.localizedDescription
            return false
        }
    }

    func dismissFreedToast() {
        taskStore.cancelToast()
        freedToastMessage = nil
    }

    // MARK: - Thumbnail Helpers

    private func resolveAsset(for item: MediaItem) -> PHAsset? {
        item.asset ?? itemByID[item.id]?.asset ?? photoService.resolveAsset(for: item.id)
    }

    private func resolveAssets(for items: [MediaItem]) -> [PHAsset] {
        guard !items.isEmpty else { return [] }
        var byID: [String: PHAsset] = [:]
        byID.reserveCapacity(items.count)
        var missingIDs: [String] = []

        for item in items {
            if let direct = item.asset ?? itemByID[item.id]?.asset {
                byID[item.id] = direct
            } else {
                missingIDs.append(item.id)
            }
        }

        if !missingIDs.isEmpty {
            let fetched = photoService.resolveAssets(for: missingIDs)
            for (id, asset) in fetched {
                byID[id] = asset
            }
        }

        return items.compactMap { byID[$0.id] }
    }

    @discardableResult
    func loadThumbnail(
        for item: MediaItem,
        targetSize: CGSize,
        completion: @escaping (_ image: UIImage?, _ isDegraded: Bool) -> Void
    ) -> PHImageRequestID {
        guard let asset = resolveAsset(for: item) else {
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
        let assets = resolveAssets(for: items)
        thumbnailLoader.updatePreheatWindow(assets: assets, targetSize: targetSize)
    }

    func preheatThumbnails(for items: [MediaItem], targetSize: CGSize) {
        let assets = resolveAssets(for: items)
        thumbnailLoader.startCaching(assets: assets, targetSize: targetSize)
    }

    func stopPreheatingThumbnails(for items: [MediaItem], targetSize: CGSize) {
        let assets = resolveAssets(for: items)
        thumbnailLoader.stopCaching(assets: assets, targetSize: targetSize)
    }

    // MARK: - Full-Screen Preview Helpers

    @discardableResult
    func loadFullResolutionImage(
        for item: MediaItem,
        progressHandler: ((Double) -> Void)?,
        completion: @escaping (_ image: UIImage?, _ isDegraded: Bool) -> Void
    ) -> PHImageRequestID {
        guard let asset = resolveAsset(for: item) else {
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
        guard let asset = resolveAsset(for: item) else {
            completion(nil)
            return PHInvalidImageRequestID
        }
        return thumbnailLoader.requestPlayerItem(
            for: asset,
            progressHandler: progressHandler,
            completion: completion
        )
    }

    @discardableResult
    func loadLivePhoto(
        for item: MediaItem,
        targetSize: CGSize,
        progressHandler: ((Double) -> Void)?,
        completion: @escaping (_ livePhoto: PHLivePhoto?, _ isDegraded: Bool) -> Void
    ) -> PHImageRequestID {
        guard let asset = resolveAsset(for: item) else {
            completion(nil, false)
            return PHInvalidImageRequestID
        }
        return thumbnailLoader.requestLivePhoto(
            for: asset,
            targetSize: targetSize,
            progressHandler: progressHandler,
            completion: completion
        )
    }

    func inspectMetadata(for item: MediaItem) async -> MediaInspectionMetadata {
        guard let asset = resolveAsset(for: item) else {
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
                if self.shouldSuppressObserverRescan {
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
            if !self.scanPhase.isScanning &&
                !self.shouldSuppressObserverRescan &&
                self.authorizationState.canAccessLibrary {
                self.startScan(forceRestart: false)
            }
        }
        taskStore.setDebouncedRescanTask(rescanTask)
    }

    private func applySnapshot(_ snapshot: LibraryScanSnapshot) {
        let wasBackgroundSync = scanProgressState.isBackgroundDeltaSync
        scanProgressState.scannedCount = snapshot.scannedCount
        scanProgressState.totalCount = snapshot.totalCount
        scanProgressState.scannedBytes = snapshot.totalBytes
        scanProgressState.localBytes = snapshot.localBytes
        scanProgressState.progress = snapshot.progress
        if let msg = snapshot.statusMessage {
            scanProgressState.statusMessage = msg
        }

        if snapshot.includesItemList || snapshot.isCompleted {
            let listValuesChanged = (items != snapshot.items) || (filteredItems.isEmpty && !snapshot.items.isEmpty)
            items = snapshot.items
            iCloudOnlyCount = snapshot.items.reduce(into: 0) { count, item in
                if !item.isLocallyAvailable { count += 1 }
            }
            if listValuesChanged {
                recomputeSummaryAnalytics()
                recomputeFilteredState()
                recomputeSwipeDeck()
            }
        }

        if snapshot.isCompleted {
            scanProgressState.phase = .completed
            scanProgressState.isBackgroundDeltaSync = false
            endScanLifecycleGuards(forGeneration: nil)
            if !selectedItemIDs.isEmpty {
                let allItemIDs = Set(snapshot.items.map(\.id))
                selectedItemIDs.formIntersection(allItemIDs)
            }
            if !wasBackgroundSync {
                Haptics.notifySuccess()
            }
            loadCachedSimilarAnalysisIfAvailable()
            if hasPendingExternalChange {
                hasPendingExternalChange = false
                scheduleDebouncedExternalRescan()
            }
        }
    }

    func clearAllCachesAndRescan() {
        Haptics.selectionChanged()
        photoService.clearCache()
        similarAnalyzer.clearCache()
        resetScanState()
        startScan(forceRestart: true, ignoreCache: true, isBackgroundSync: false)
    }

    private func resetScanState() {
        scanRunGeneration &+= 1
        hasPendingExternalChange = false
        suppressObserverUntil = 0
        taskStore.cancelDebouncedRescan()
        taskStore.cancelScan()
        endScanLifecycleGuards(forGeneration: nil)
        thumbnailLoader.stopAllCaching()
        scanProgressState.reset()
        items = []
        filteredItems = []
        sections = []
        storageSegments = []
        librarySegments = []
        topHeaviestMonths = []
        allMonthsBySize = []
        quickCleanupStats = .empty
        compressibleVideos = []
        nextHeaviestUnfinishedMonth = nil
        swipeSessionItems = []
        swipeRemainingItems = []
        swipeSessionFreedBytes = 0
        taskStore.cancelSimilarTask()
        taskStore.cancelCompressionTask()
        similarProgressState.reset()
        compressionState.reset()
        similarAnalysisResult = nil
        customBestShotByGroupID.removeAll()
        lastFreedBytes = 0
        filteredTotalBytes = 0
        iCloudOnlyCount = 0
        selectedItemIDs.removeAll()
        isSelectionMode = false
    }

    private func recomputeSummaryAnalytics() {
        summaryGeneration &+= 1
        let generation = summaryGeneration
        let snapshotItems = items
        let activeSwipe = activeSwipeSession
        let reviewedMap = swipeReviewedIDsBySession

        if snapshotItems.count <= 1200 {
            librarySegments = FilterCriteria.storageSegments(from: snapshotItems)
            let months = FilterCriteria.allMonthsBySize(from: snapshotItems)
            allMonthsBySize = months
            topHeaviestMonths = Array(months.prefix(3))
            quickCleanupStats = FilterCriteria.quickCleanupStats(from: snapshotItems)
            compressibleVideos = Self.computeCompressibleVideos(from: snapshotItems)
            nextHeaviestUnfinishedMonth = Self.computeNextHeaviestUnfinishedMonth(
                activeSession: activeSwipe,
                allMonths: months,
                reviewedBySession: reviewedMap,
                items: snapshotItems
            )
            return
        }

        Task.detached(priority: .userInitiated) { [weak self] in
            let segments = FilterCriteria.storageSegments(from: snapshotItems)
            let months = FilterCriteria.allMonthsBySize(from: snapshotItems)
            let stats = FilterCriteria.quickCleanupStats(from: snapshotItems)
            let compVideos = Self.computeCompressibleVideos(from: snapshotItems)
            let nextMonth = Self.computeNextHeaviestUnfinishedMonth(
                activeSession: activeSwipe,
                allMonths: months,
                reviewedBySession: reviewedMap,
                items: snapshotItems
            )
            await MainActor.run {
                guard let self = self, self.summaryGeneration == generation else { return }
                self.librarySegments = segments
                self.allMonthsBySize = months
                self.topHeaviestMonths = Array(months.prefix(3))
                self.quickCleanupStats = stats
                self.compressibleVideos = compVideos
                self.nextHeaviestUnfinishedMonth = nextMonth
            }
        }
    }

    private func recomputeSwipeDeck() {
        swipeGeneration &+= 1
        let generation = swipeGeneration
        let snapshotItems = items
        let session = activeSwipeSession
        let reviewedMap = swipeReviewedIDsBySession
        let reviewed = reviewedMap[session.sessionStorageKey] ?? []
        let months = allMonthsBySize

        if snapshotItems.count <= 1200 {
            let matching = session.matchingItems(from: snapshotItems)
            swipeSessionItems = matching
            swipeRemainingItems = matching.filter { !reviewed.contains($0.id) }
            nextHeaviestUnfinishedMonth = Self.computeNextHeaviestUnfinishedMonth(
                activeSession: session,
                allMonths: months,
                reviewedBySession: reviewedMap,
                items: snapshotItems
            )
            return
        }

        Task.detached(priority: .userInitiated) { [weak self] in
            let matching = session.matchingItems(from: snapshotItems)
            let remaining = matching.filter { !reviewed.contains($0.id) }
            let nextMonth = Self.computeNextHeaviestUnfinishedMonth(
                activeSession: session,
                allMonths: months,
                reviewedBySession: reviewedMap,
                items: snapshotItems
            )
            await MainActor.run {
                guard let self = self, self.swipeGeneration == generation else { return }
                self.swipeSessionItems = matching
                self.swipeRemainingItems = remaining
                self.nextHeaviestUnfinishedMonth = nextMonth
            }
        }
    }

    private func rebuildSwipeRemainingItems() {
        let reviewed = swipeReviewedIDsBySession[activeSwipeSession.sessionStorageKey] ?? []
        swipeRemainingItems = swipeSessionItems.filter { !reviewed.contains($0.id) }
    }

    private func rebuildItemIndex() {
        var map: [String: MediaItem] = [:]
        map.reserveCapacity(items.count)
        for item in items {
            map[item.id] = item
        }
        itemByID = map
    }

    private func recomputeSelectedTotalBytes() {
        guard !selectedItemIDs.isEmpty else {
            if selectedTotalBytes != 0 {
                selectedTotalBytes = 0
            }
            return
        }
        var total: Int64 = 0
        for id in selectedItemIDs {
            if let item = itemByID[id] {
                total += item.fileSize
            }
        }
        if selectedTotalBytes != total {
            selectedTotalBytes = total
        }
    }

    private func recomputeNextHeaviestUnfinishedMonth() {
        nextHeaviestUnfinishedMonth = Self.computeNextHeaviestUnfinishedMonth(
            activeSession: activeSwipeSession,
            allMonths: allMonthsBySize,
            reviewedBySession: swipeReviewedIDsBySession,
            items: items
        )
    }

    private nonisolated static func computeCompressibleVideos(from items: [MediaItem]) -> [MediaItem] {
        let threshold = QuickCleanupStats.compressibleVideoThresholdBytes
        return items
            .filter { ($0.kind == .video || $0.kind == .screenRecording) && $0.fileSize > threshold }
            .sorted { lhs, rhs in
                if lhs.fileSize != rhs.fileSize {
                    return lhs.fileSize > rhs.fileSize
                }
                return (lhs.creationDate ?? .distantPast) > (rhs.creationDate ?? .distantPast)
            }
    }

    private nonisolated static func computeNextHeaviestUnfinishedMonth(
        activeSession: SwipeSessionFilter,
        allMonths: [MonthStorageSummary],
        reviewedBySession: [String: Set<String>],
        items: [MediaItem]
    ) -> MonthStorageSummary? {
        let activeKey = activeSession.sessionStorageKey
        return allMonths.first { month in
            guard month.id != activeKey else { return false }
            let reviewed = reviewedBySession[month.id] ?? []
            return items.contains { item in
                guard !reviewed.contains(item.id),
                      let date = item.creationDate else {
                    return false
                }
                return date >= month.startDate && date <= month.endDate
            }
        }
    }

    private func reclusterSimilarGroupsFromExistingEdges() {
        guard let current = similarAnalysisResult else { return }
        let eligible = SimilarClusteringEngine.eligibleSimilarityItems(from: items)
        let blurryIDs = Set(current.blurryItems.map(\.id))
        let rebuilt = SimilarClusteringEngine.buildAnalysisResult(
            eligibleItems: eligible,
            edges: current.edges,
            sharpnessScoresByID: current.sharpnessScoresByID,
            blurryIDs: blurryIDs,
            analyzedPhotoIDs: current.analyzedPhotoIDs,
            sensitivity: similaritySensitivity
        )
        similarAnalysisResult = rebuilt
    }

    private func reconcileSimilarAnalysis(removing deletedIDs: Set<String>) {
        guard let current = similarAnalysisResult else { return }
        let remainingItems = items
        let remainingEligible = SimilarClusteringEngine.eligibleSimilarityItems(from: remainingItems)
        let filteredEdges = current.edges.filter {
            !deletedIDs.contains($0.lhsID) && !deletedIDs.contains($0.rhsID)
        }
        let filteredSharpness = current.sharpnessScoresByID.filter { !deletedIDs.contains($0.key) }
        let filteredBlurryIDs = Set(current.blurryItems.map(\.id)).subtracting(deletedIDs)

        for groupID in customBestShotByGroupID.keys {
            if let chosenID = customBestShotByGroupID[groupID], deletedIDs.contains(chosenID) {
                customBestShotByGroupID.removeValue(forKey: groupID)
            }
        }

        similarAnalysisResult = SimilarClusteringEngine.buildAnalysisResult(
            eligibleItems: remainingEligible,
            edges: filteredEdges,
            sharpnessScoresByID: filteredSharpness,
            blurryIDs: filteredBlurryIDs,
            analyzedPhotoIDs: current.analyzedPhotoIDs.subtracting(deletedIDs),
            sensitivity: similaritySensitivity
        )
    }

    private func recordLifetimeFreedBytes(_ addedBytes: Int64) {
        guard addedBytes > 0 else { return }
        lifetimeFreedBytes += addedBytes
        userDefaults.set(Double(lifetimeFreedBytes), forKey: Self.lifetimeFreedStorageKey)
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

    @discardableResult
    private func beginScanLifecycleGuards() -> UInt64 {
        scanGuardGeneration &+= 1
        let generation = scanGuardGeneration
        UIApplication.shared.isIdleTimerDisabled = true
        if backgroundTaskID == .invalid {
            backgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "PhotoLibraryScan") { [weak self] in
                Task { @MainActor in
                    self?.endScanLifecycleGuards(forGeneration: generation)
                }
            }
        }
        return generation
    }

    private func endScanLifecycleGuards(forGeneration generation: UInt64?) {
        if let generation = generation, generation != scanGuardGeneration {
            return
        }
        UIApplication.shared.isIdleTimerDisabled = (compressionBackgroundTaskID != .invalid)
        if backgroundTaskID != .invalid {
            let taskID = backgroundTaskID
            backgroundTaskID = .invalid
            UIApplication.shared.endBackgroundTask(taskID)
        }
    }

    @discardableResult
    private func beginCompressionLifecycleGuards() -> UInt64 {
        compressionGuardGeneration &+= 1
        let generation = compressionGuardGeneration
        UIApplication.shared.isIdleTimerDisabled = true
        if compressionBackgroundTaskID == .invalid {
            compressionBackgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "VideoCompression") { [weak self] in
                Task { @MainActor in
                    self?.endCompressionLifecycleGuards(forGeneration: generation)
                }
            }
        }
        return generation
    }

    private func endCompressionLifecycleGuards(forGeneration generation: UInt64?) {
        if let generation = generation, generation != compressionGuardGeneration {
            return
        }
        UIApplication.shared.isIdleTimerDisabled = (backgroundTaskID != .invalid)
        if compressionBackgroundTaskID != .invalid {
            let taskID = compressionBackgroundTaskID
            compressionBackgroundTaskID = .invalid
            UIApplication.shared.endBackgroundTask(taskID)
        }
    }

    private func recomputeFilteredState() {
        filterGeneration &+= 1
        let generation = filterGeneration
        let snapshotItems = items
        let snapshotCriteria = criteria

        if snapshotItems.count <= 1200 {
            recomputeFilteredStateSync()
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

    private func recomputeFilteredStateSync() {
        let nextFiltered = criteria.apply(to: items)
        filteredItems = nextFiltered
        filteredTotalBytes = nextFiltered.reduce(into: Int64(0)) { $0 += $1.fileSize }
        storageSegments = FilterCriteria.storageSegments(from: nextFiltered)
        sections = criteria.buildSections(from: nextFiltered)
    }

    private func showFreedToast(bytes: Int64) {
        lastFreedBytes = bytes
        let formatted = MediaSizeFormatter.string(fromByteCount: bytes)
        freedToastMessage = L10n.format("toast.freed_space", formatted)

        let durationNs: UInt64 = bytes > 50_000_000 ? 5_200_000_000 : 3_200_000_000
        let toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: durationNs)
            guard !Task.isCancelled else { return }
            self?.freedToastMessage = nil
        }
        taskStore.setToastTask(toastTask)
    }
}

enum Haptics {
    @MainActor private static let selectionGenerator = UISelectionFeedbackGenerator()
    @MainActor private static let lightImpactGenerator = UIImpactFeedbackGenerator(style: .light)
    @MainActor private static let mediumImpactGenerator = UIImpactFeedbackGenerator(style: .medium)
    @MainActor private static let notificationGenerator = UINotificationFeedbackGenerator()

    @MainActor
    static func selectionChanged() {
        selectionGenerator.selectionChanged()
    }

    @MainActor
    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        switch style {
        case .light:
            lightImpactGenerator.impactOccurred()
        default:
            mediumImpactGenerator.impactOccurred()
        }
    }

    @MainActor
    static func notifySuccess() {
        notificationGenerator.notificationOccurred(.success)
    }
}

private final class TaskStore: @unchecked Sendable {
    private let lock = NSLock()
    private var scanTask: Task<Void, Never>?
    private var observerTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var debouncedRescanTask: Task<Void, Never>?
    private var similarTask: Task<Void, Never>?
    private var compressionTask: Task<Void, Never>?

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

    func setSimilarTask(_ task: Task<Void, Never>) {
        lock.lock()
        let oldTask = similarTask
        similarTask = task
        lock.unlock()
        oldTask?.cancel()
    }

    func setCompressionTask(_ task: Task<Void, Never>) {
        lock.lock()
        let oldTask = compressionTask
        compressionTask = task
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

    func cancelSimilarTask() {
        lock.lock()
        let task = similarTask
        similarTask = nil
        lock.unlock()
        task?.cancel()
    }

    func cancelCompressionTask() {
        lock.lock()
        let task = compressionTask
        compressionTask = nil
        lock.unlock()
        task?.cancel()
    }

    func cancelAll() {
        lock.lock()
        let sTask = scanTask
        let oTask = observerTask
        let tTask = toastTask
        let rTask = debouncedRescanTask
        let simTask = similarTask
        let compTask = compressionTask
        scanTask = nil
        observerTask = nil
        toastTask = nil
        debouncedRescanTask = nil
        similarTask = nil
        compressionTask = nil
        lock.unlock()
        sTask?.cancel()
        oTask?.cancel()
        tTask?.cancel()
        rTask?.cancel()
        simTask?.cancel()
        compTask?.cancel()
    }
}
