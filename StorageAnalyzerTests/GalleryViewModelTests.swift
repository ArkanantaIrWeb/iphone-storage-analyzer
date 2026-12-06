import AVFoundation
import Photos
import UIKit
import XCTest
@testable import StorageAnalyzer

@MainActor
final class GalleryViewModelTests: XCTestCase {
    private let lifetimeFreedDefaultsKey = "lifetimeSpaceFreedBytes"
    private let swipeReviewedDefaultsKey = "swipeReviewedItemIDsBySession_v1"

    override func setUp() async throws {
        try await super.setUp()
        UserDefaults.standard.removeObject(forKey: lifetimeFreedDefaultsKey)
        UserDefaults.standard.removeObject(forKey: swipeReviewedDefaultsKey)
    }

    override func tearDown() async throws {
        UserDefaults.standard.removeObject(forKey: lifetimeFreedDefaultsKey)
        UserDefaults.standard.removeObject(forKey: swipeReviewedDefaultsKey)
        try await super.tearDown()
    }

    func testAuthorizationStateMapping() {
        XCTAssertEqual(PhotoAuthorizationState(status: .notDetermined), .notDetermined)
        XCTAssertEqual(PhotoAuthorizationState(status: .restricted), .restricted)
        XCTAssertEqual(PhotoAuthorizationState(status: .denied), .denied)
        XCTAssertEqual(PhotoAuthorizationState(status: .authorized), .authorized)
        XCTAssertEqual(PhotoAuthorizationState(status: .limited), .limited)

        XCTAssertTrue(PhotoAuthorizationState.authorized.canAccessLibrary)
        XCTAssertTrue(PhotoAuthorizationState.limited.canAccessLibrary)
        XCTAssertFalse(PhotoAuthorizationState.notDetermined.canAccessLibrary)
        XCTAssertFalse(PhotoAuthorizationState.denied.canAccessLibrary)
        XCTAssertFalse(PhotoAuthorizationState.restricted.canAccessLibrary)
    }

    func testMultiDimensionalFilteringAndSorting() async {
        let calendar = Calendar(identifier: .gregorian)
        let dec5 = calendar.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 12))!
        let dec1 = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 12))!
        let nov15 = calendar.date(from: DateComponents(year: 2026, month: 11, day: 15, hour: 12))!

        let mockService = MockPhotoLibraryService(initialState: .authorized)
        mockService.snapshotsToEmit = [
            LibraryScanSnapshot(
                items: [
                    MediaItem(id: "p1", kind: .photo, fileSize: 3_000_000, isLocallyAvailable: true, creationDate: dec5),
                    MediaItem(id: "v1", kind: .video, fileSize: 150_000_000, isLocallyAvailable: true, creationDate: dec1, duration: 30),
                    MediaItem(id: "sr1", kind: .screenRecording, fileSize: 600_000_000, isLocallyAvailable: false, creationDate: nov15, duration: 90),
                    MediaItem(id: "lp1", kind: .livePhoto, fileSize: 12_000_000, isLocallyAvailable: true, creationDate: dec5, resourceCount: 2)
                ],
                scannedCount: 4,
                totalCount: 4,
                totalBytes: 765_000_000,
                localBytes: 165_000_000,
                isCompleted: true
            )
        ]

        let viewModel = GalleryViewModel(
            photoService: mockService,
            thumbnailLoader: MockThumbnailCache()
        )

        viewModel.startScan()
        try? await Task.sleep(nanoseconds: 150_000_000)

        // Default sort is largestFirst
        XCTAssertEqual(viewModel.filteredItems.map(\.id), ["sr1", "v1", "lp1", "p1"])
        XCTAssertEqual(viewModel.filteredTotalBytes, 765_000_000)

        // Size filter > 100 MB
        viewModel.setSizeFilter(.over100MB)
        XCTAssertEqual(viewModel.filteredItems.map(\.id), ["sr1", "v1"])

        // Toggle Local Only
        viewModel.toggleStorageLocation()
        XCTAssertEqual(viewModel.filteredItems.map(\.id), ["v1"])

        // Custom MB range + All storage locations
        viewModel.toggleStorageLocation()
        viewModel.setSizeFilter(.custom(minMB: 10, maxMB: 200))
        viewModel.setSortOrder(.smallestFirst)
        XCTAssertEqual(viewModel.filteredItems.map(\.id), ["lp1", "v1"])

        // Date range filtering
        viewModel.setSizeFilter(.all)
        viewModel.applyDateRange(DateRangeFilter(startDate: dec1, endDate: dec5))
        viewModel.setSortOrder(.newestFirst)
        XCTAssertEqual(viewModel.filteredItems.map(\.id), ["p1", "lp1", "v1"])
    }

    func testTimeGroupingAndSectionSelectAll() async {
        let calendar = Calendar(identifier: .gregorian)
        let dec5Morning = calendar.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 9))!
        let dec5Evening = calendar.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 20))!
        let nov20 = calendar.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 15))!

        let mockService = MockPhotoLibraryService(initialState: .authorized)
        mockService.snapshotsToEmit = [
            LibraryScanSnapshot(
                items: [
                    MediaItem(id: "a", kind: .photo, fileSize: 5_000_000, isLocallyAvailable: true, creationDate: dec5Morning),
                    MediaItem(id: "b", kind: .screenshot, fileSize: 2_000_000, isLocallyAvailable: true, creationDate: dec5Evening),
                    MediaItem(id: "c", kind: .video, fileSize: 200_000_000, isLocallyAvailable: true, creationDate: nov20)
                ],
                scannedCount: 3,
                totalCount: 3,
                totalBytes: 207_000_000,
                localBytes: 207_000_000,
                isCompleted: true
            )
        ]

        let viewModel = GalleryViewModel(
            photoService: mockService,
            thumbnailLoader: MockThumbnailCache()
        )

        viewModel.startScan()
        try? await Task.sleep(nanoseconds: 150_000_000)

        viewModel.setTimeGroupingMode(.byMonth)
        XCTAssertEqual(viewModel.sections.count, 2)
        XCTAssertEqual(viewModel.sections[0].items.count, 2)
        XCTAssertEqual(viewModel.sections[0].totalBytes, 7_000_000)

        viewModel.toggleSelectAll(in: viewModel.sections[0])
        XCTAssertTrue(viewModel.isAllSelected(in: viewModel.sections[0]))
        XCTAssertEqual(viewModel.selectedCount, 2)
        XCTAssertEqual(viewModel.selectedTotalBytes, 7_000_000)

        viewModel.toggleSelectAll(in: viewModel.sections[0])
        XCTAssertFalse(viewModel.isAllSelected(in: viewModel.sections[0]))
        XCTAssertEqual(viewModel.selectedCount, 0)

        viewModel.setTimeGroupingMode(.byDay)
        XCTAssertEqual(viewModel.sections.count, 2)
        XCTAssertEqual(viewModel.storageSegments.count, 3)
    }

    func testPersistentSelectionAcrossFiltersAndDeletionFeedback() async {
        let mockService = MockPhotoLibraryService(initialState: .authorized)
        let video1 = MediaItem(id: "v1", kind: .video, fileSize: 800_000_000, isLocallyAvailable: true)
        let video2 = MediaItem(id: "v2", kind: .video, fileSize: 600_000_000, isLocallyAvailable: true)
        let screenshot1 = MediaItem(id: "s1", kind: .screenshot, fileSize: 4_000_000, isLocallyAvailable: true)
        let photo1 = MediaItem(id: "p1", kind: .photo, fileSize: 5_000_000, isLocallyAvailable: true)

        mockService.snapshotsToEmit = [
            LibraryScanSnapshot(
                items: [video1, video2, screenshot1, photo1],
                scannedCount: 4,
                totalCount: 4,
                totalBytes: 1_409_000_000,
                localBytes: 1_409_000_000,
                isCompleted: true
            )
        ]

        let viewModel = GalleryViewModel(
            photoService: mockService,
            thumbnailLoader: MockThumbnailCache()
        )

        viewModel.startScan()
        try? await Task.sleep(nanoseconds: 150_000_000)

        // Select two large videos under > 500 MB filter
        viewModel.setSizeFilter(.over500MB)
        viewModel.toggleSelection(for: video1)
        viewModel.toggleSelection(for: video2)

        // Switch to Screenshots and select one more item — prior selections must persist
        viewModel.setSizeFilter(.all)
        viewModel.setMediaTypeFilter(.screenshots)
        viewModel.toggleSelection(for: screenshot1)

        XCTAssertEqual(viewModel.selectedCount, 3)
        XCTAssertEqual(viewModel.selectedTotalBytes, 1_404_000_000)
        XCTAssertEqual(viewModel.selectedItemsSortedBySize.map(\.id), ["v1", "v2", "s1"])

        // Execute deletion and verify local state updates immediately with toast feedback & lifetime freed total
        let deleted = await viewModel.deleteSelectedItems()
        XCTAssertTrue(deleted)
        XCTAssertEqual(viewModel.selectedCount, 0)
        XCTAssertEqual(viewModel.items.map(\.id), ["p1"])
        XCTAssertEqual(viewModel.totalScannedBytes, 5_000_000)
        XCTAssertEqual(viewModel.lifetimeFreedBytes, 1_404_000_000)
        XCTAssertNotNil(viewModel.freedToastMessage)
        XCTAssertTrue(viewModel.freedToastMessage?.contains("Berhasil mengosongkan") == true)
    }

    func testExplorerQuickPillsAndDashboardNavigation() async {
        let calendar = Calendar(identifier: .gregorian)
        let dec5 = calendar.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 12))!
        let nov10 = calendar.date(from: DateComponents(year: 2026, month: 11, day: 10, hour: 12))!

        let mockService = MockPhotoLibraryService(initialState: .authorized)
        let bigVideo = MediaItem(id: "bv", kind: .video, fileSize: 120_000_000, isLocallyAvailable: true, creationDate: nov10)
        let smallVideo = MediaItem(id: "sv", kind: .video, fileSize: 12_000_000, isLocallyAvailable: true, creationDate: dec5)
        let screenshot = MediaItem(id: "sc", kind: .screenshot, fileSize: 2_000_000, isLocallyAvailable: true, creationDate: dec5)
        let recording = MediaItem(id: "sr", kind: .screenRecording, fileSize: 30_000_000, isLocallyAvailable: true, creationDate: dec5)

        mockService.snapshotsToEmit = [
            LibraryScanSnapshot(
                items: [bigVideo, smallVideo, screenshot, recording],
                scannedCount: 4,
                totalCount: 4,
                totalBytes: 164_000_000,
                localBytes: 164_000_000,
                isCompleted: true
            )
        ]

        let viewModel = GalleryViewModel(
            photoService: mockService,
            thumbnailLoader: MockThumbnailCache()
        )

        viewModel.startScan()
        try? await Task.sleep(nanoseconds: 150_000_000)

        // Dashboard analytics: quick cleanup counts and heaviest months
        XCTAssertEqual(viewModel.quickCleanupStats.bigVideoCount, 1)
        XCTAssertEqual(viewModel.quickCleanupStats.bigVideoBytes, 120_000_000)
        XCTAssertEqual(viewModel.quickCleanupStats.screenshotAndRecordingCount, 2)
        XCTAssertEqual(viewModel.quickCleanupStats.screenshotAndRecordingBytes, 32_000_000)
        XCTAssertEqual(viewModel.topHeaviestMonths.count, 2)
        XCTAssertEqual(viewModel.topHeaviestMonths.first?.totalBytes, 120_000_000)

        // Adaptive iPhone vs iPad column counts
        XCTAssertEqual(GridDensity.three.columnCount(for: .compact), 3)
        XCTAssertEqual(GridDensity.four.columnCount(for: .compact), 4)
        XCTAssertEqual(GridDensity.five.columnCount(for: .compact), 5)
        XCTAssertEqual(GridDensity.three.columnCount(for: .regular), 5)
        XCTAssertEqual(GridDensity.four.columnCount(for: .regular), 6)
        XCTAssertEqual(GridDensity.five.columnCount(for: .regular), 8)

        // Quick pills
        viewModel.applyExplorerQuickPill(.videos)
        XCTAssertEqual(viewModel.filteredItems.map(\.id), ["bv", "sv"])

        viewModel.applyExplorerQuickPill(.screenshots)
        XCTAssertEqual(viewModel.filteredItems.map(\.id), ["sc"])

        viewModel.applyExplorerQuickPill(.over100MB)
        XCTAssertEqual(viewModel.filteredItems.map(\.id), ["bv"])

        viewModel.applyExplorerQuickPill(.all)
        XCTAssertEqual(viewModel.filteredItems.count, 4)

        // Dashboard navigation jumps to Explorer with appropriate filter
        viewModel.selectedTab = .summary
        viewModel.openBigVideosInExplorer()
        XCTAssertEqual(viewModel.selectedTab, .explore)
        XCTAssertEqual(viewModel.filteredItems.map(\.id), ["bv"])

        viewModel.selectedTab = .summary
        viewModel.openScreenshotsAndRecordingsInExplorer()
        XCTAssertEqual(viewModel.selectedTab, .explore)
        XCTAssertEqual(Set(viewModel.filteredItems.map(\.id)), Set(["sc", "sr"]))

        if let heaviestMonth = viewModel.topHeaviestMonths.first {
            viewModel.selectedTab = .summary
            viewModel.openMonthInExplorer(heaviestMonth)
            XCTAssertEqual(viewModel.selectedTab, .explore)
            XCTAssertEqual(viewModel.filteredItems.map(\.id), ["bv"])
        }
    }

    func testMetadataFormattingAndDisplayModeCacheEviction() {
        let meta60 = MediaInspectionMetadata(fileName: "IMG_001.MOV", frameRate: 60.0)
        XCTAssertEqual(meta60.formattedFrameRate, "60 fps")

        let meta29 = MediaInspectionMetadata(fileName: "IMG_002.MOV", frameRate: 29.97)
        XCTAssertEqual(meta29.formattedFrameRate, "30 fps")

        let meta239 = MediaInspectionMetadata(fileName: "IMG_003.MOV", frameRate: 23.976)
        XCTAssertEqual(meta239.formattedFrameRate, "24 fps")

        let meta245 = MediaInspectionMetadata(fileName: "IMG_004.MOV", frameRate: 24.5)
        XCTAssertEqual(meta245.formattedFrameRate, "24.5 fps")

        XCTAssertEqual(MediaSizeFormatter.exactBytesString(fromByteCount: 428_412_928), "428,412,928 bytes")

        let mockCache = MockThumbnailCache()
        let viewModel = GalleryViewModel(
            photoService: MockPhotoLibraryService(initialState: .authorized),
            thumbnailLoader: mockCache
        )
        viewModel.displayMode = .list
        XCTAssertEqual(mockCache.stopAllCachingCallCount, 1)
    }

    func testScanDoesNotRestartMidScanWhenNotForced() async {
        let mockService = MockPhotoLibraryService(initialState: .authorized)
        mockService.scanDelayNanoseconds = 200_000_000
        mockService.snapshotsToEmit = [
            LibraryScanSnapshot(
                items: [MediaItem(id: "1", kind: .photo, fileSize: 1_000_000, isLocallyAvailable: true)],
                scannedCount: 1,
                totalCount: 2,
                totalBytes: 1_000_000,
                localBytes: 1_000_000,
                isCompleted: false,
                includesItemList: true
            ),
            LibraryScanSnapshot(
                items: [],
                scannedCount: 2,
                totalCount: 2,
                totalBytes: 2_000_000,
                localBytes: 2_000_000,
                isCompleted: false,
                includesItemList: false
            )
        ]

        let viewModel = GalleryViewModel(
            photoService: mockService,
            thumbnailLoader: MockThumbnailCache()
        )

        viewModel.startScan()
        try? await Task.sleep(nanoseconds: 50_000_000)
        // Duplicate non-forced call during active scan must be ignored
        viewModel.startScan(forceRestart: false)
        try? await Task.sleep(nanoseconds: 250_000_000)

        XCTAssertEqual(mockService.scanCallCount, 1)
        XCTAssertEqual(viewModel.scannedItemCount, 2)
        XCTAssertEqual(viewModel.items.count, 1)
    }

    func testInstantCacheHydrationAndDeltaSync() async {
        let mockService = MockPhotoLibraryService(initialState: .authorized)
        let cachedPhoto = MediaItem(id: "cached-1", kind: .photo, fileSize: 3_000_000, isLocallyAvailable: true)
        let deletedPhoto = MediaItem(id: "deleted-2", kind: .screenshot, fileSize: 2_000_000, isLocallyAvailable: true)
        let addedVideo = MediaItem(id: "new-3", kind: .video, fileSize: 150_000_000, isLocallyAvailable: true, duration: 40)

        mockService.cachedItemsToReturn = [cachedPhoto, deletedPhoto]
        mockService.scanDelayNanoseconds = 180_000_000
        mockService.snapshotsToEmit = [
            LibraryScanSnapshot(
                items: [],
                scannedCount: 1,
                totalCount: 2,
                totalBytes: 3_000_000,
                localBytes: 3_000_000,
                isCompleted: false,
                includesItemList: false,
                statusMessage: "Menyinkronkan..."
            ),
            LibraryScanSnapshot(
                items: [cachedPhoto, addedVideo],
                scannedCount: 2,
                totalCount: 2,
                totalBytes: 153_000_000,
                localBytes: 153_000_000,
                isCompleted: true,
                includesItemList: true
            )
        ]

        let viewModel = GalleryViewModel(
            photoService: mockService,
            thumbnailLoader: MockThumbnailCache()
        )

        viewModel.hydrateFromCacheAndSync()
        try? await Task.sleep(nanoseconds: 60_000_000)

        // Hydrated immediately from cache while quiet delta sync runs in background
        XCTAssertEqual(viewModel.items.map(\.id), ["cached-1", "deleted-2"])
        XCTAssertEqual(viewModel.totalScannedBytes, 5_000_000)
        XCTAssertTrue(viewModel.scanProgressState.isBackgroundDeltaSync)

        try? await Task.sleep(nanoseconds: 220_000_000)

        // Reconciled delta: deleted-2 removed, new-3 added, background sync cleared
        XCTAssertEqual(viewModel.items.map(\.id), ["cached-1", "new-3"])
        XCTAssertEqual(viewModel.totalScannedBytes, 153_000_000)
        XCTAssertFalse(viewModel.scanProgressState.isBackgroundDeltaSync)
        XCTAssertEqual(viewModel.scanPhase, .completed)
    }

    func testScanMetadataCacheRoundTrip() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("test_scan_cache_\(UUID().uuidString).plist")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let cache = ScanMetadataCache(cacheURL: tempURL)
        let record1 = CachedMediaRecord(
            id: "asset-1",
            kindRawValue: MediaKind.livePhoto.rawValue,
            fileSize: 6_400_000,
            isLocallyAvailable: true,
            creationTimestamp: 1_700_000_000,
            modificationTimestamp: 1_700_000_100,
            pixelWidth: 4032,
            pixelHeight: 3024,
            duration: 0,
            isFavorite: true,
            resourceCount: 2,
            lastAvailabilityCheckTimestamp: 1_700_001_000
        )
        let record2 = CachedMediaRecord(
            id: "asset-2",
            kindRawValue: MediaKind.screenRecording.rawValue,
            fileSize: 80_000_000,
            isLocallyAvailable: false,
            creationTimestamp: 1_700_002_000,
            modificationTimestamp: 1_700_002_100,
            pixelWidth: 1080,
            pixelHeight: 1920,
            duration: 35.5,
            isFavorite: false,
            resourceCount: 1,
            lastAvailabilityCheckTimestamp: 1_700_002_500
        )

        cache.saveOrderedRecords([record1, record2])
        Thread.sleep(forTimeInterval: 0.15)

        let loaded = cache.loadOrderedRecords()
        XCTAssertEqual(loaded, [record1, record2])

        let hydratedItem = loaded[0].toMediaItem()
        XCTAssertEqual(hydratedItem.id, "asset-1")
        XCTAssertEqual(hydratedItem.kind, .livePhoto)
        XCTAssertEqual(hydratedItem.fileSize, 6_400_000)
        XCTAssertEqual(hydratedItem.resourceCount, 2)
        XCTAssertTrue(hydratedItem.isFavorite)

        cache.removeRecords(for: ["asset-1"])
        Thread.sleep(forTimeInterval: 0.15)

        let remaining = cache.loadOrderedRecords()
        XCTAssertEqual(remaining.map(\.id), ["asset-2"])
    }

    func testGridDensityAndDragSelectionHelpers() {
        XCTAssertEqual(GridDensity.three.zoomedOut(), .four)
        XCTAssertEqual(GridDensity.four.zoomedOut(), .five)
        XCTAssertEqual(GridDensity.five.zoomedOut(), .five)
        XCTAssertEqual(GridDensity.five.zoomedIn(), .four)
        XCTAssertEqual(GridDensity.four.zoomedIn(), .three)

        let viewModel = GalleryViewModel(
            photoService: MockPhotoLibraryService(initialState: .authorized),
            thumbnailLoader: MockThumbnailCache()
        )

        let item1 = MediaItem(id: "d1", kind: .photo, fileSize: 1_000_000, isLocallyAvailable: true)
        let item2 = MediaItem(id: "d2", kind: .photo, fileSize: 2_000_000, isLocallyAvailable: true)

        viewModel.enterSelectionMode(selecting: item1)
        XCTAssertTrue(viewModel.isSelectionMode)
        XCTAssertTrue(viewModel.isSelected(item1))

        XCTAssertTrue(viewModel.setSelection(true, for: item2))
        XCTAssertFalse(viewModel.setSelection(true, for: item2))
        XCTAssertTrue(viewModel.isSelected(item2))

        XCTAssertTrue(viewModel.setSelection(false, for: item1))
        XCTAssertFalse(viewModel.isSelected(item1))
    }

    func testSwipeSessionFilteringAndOnThisDay() {
        let calendar = Calendar(identifier: .gregorian)
        let ref2026 = calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 12))!
        let past2024 = calendar.date(from: DateComponents(year: 2024, month: 6, day: 15, hour: 9))!
        let nov2026 = calendar.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 14))!

        let bigVid = MediaItem(id: "bv", kind: .video, fileSize: 120_000_000, isLocallyAvailable: true, creationDate: nov2026)
        let smallVid = MediaItem(id: "sv", kind: .video, fileSize: 10_000_000, isLocallyAvailable: true, creationDate: ref2026)
        let shot = MediaItem(id: "sc", kind: .screenshot, fileSize: 3_000_000, isLocallyAvailable: true, creationDate: past2024)
        let rec = MediaItem(id: "sr", kind: .screenRecording, fileSize: 25_000_000, isLocallyAvailable: true, creationDate: ref2026)
        let photoTodayCurrentYear = MediaItem(id: "pnow", kind: .photo, fileSize: 4_000_000, isLocallyAvailable: true, creationDate: ref2026)
        let all = [bigVid, smallVid, shot, rec, photoTodayCurrentYear]

        XCTAssertEqual(SwipeSessionFilter.biggestVideos.matchingItems(from: all).map(\.id), ["bv"])
        XCTAssertEqual(SwipeSessionFilter.screenshots.matchingItems(from: all).map(\.id), ["sr", "sc"])
        XCTAssertEqual(SwipeSessionFilter.allMedia.matchingItems(from: all).map(\.id), ["bv", "sr", "sv", "pnow", "sc"])

        let onThisDayFilter = SwipeSessionFilter.onThisDay(referenceDate: ref2026, calendar: calendar)
        // Must match same month+day from prior years only (excludes 2026 items)
        XCTAssertEqual(
            onThisDayFilter.matchingItems(from: all, referenceYear: 2026, calendar: calendar).map(\.id),
            ["sc"]
        )
    }

    func testSwipeTriageSyncsBasketUndoPersistenceAndNextMonth() async {
        let calendar = Calendar(identifier: .gregorian)
        let nov10 = calendar.date(from: DateComponents(year: 2026, month: 11, day: 10, hour: 12))!
        let dec5 = calendar.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 12))!

        let novVid = MediaItem(id: "nv", kind: .video, fileSize: 200_000_000, isLocallyAvailable: true, creationDate: nov10)
        let novPhoto = MediaItem(id: "np", kind: .photo, fileSize: 5_000_000, isLocallyAvailable: true, creationDate: nov10)
        let decShot = MediaItem(id: "ds", kind: .screenshot, fileSize: 80_000_000, isLocallyAvailable: true, creationDate: dec5)

        let mockService = MockPhotoLibraryService(initialState: .authorized)
        mockService.snapshotsToEmit = [
            LibraryScanSnapshot(
                items: [novVid, novPhoto, decShot],
                scannedCount: 3,
                totalCount: 3,
                totalBytes: 285_000_000,
                localBytes: 285_000_000,
                isCompleted: true
            )
        ]

        let viewModel = GalleryViewModel(
            photoService: mockService,
            thumbnailLoader: MockThumbnailCache()
        )
        viewModel.startScan()
        try? await Task.sleep(nanoseconds: 150_000_000)

        XCTAssertEqual(viewModel.allMonthsBySize.count, 2)
        let heaviestMonth = viewModel.allMonthsBySize[0]
        let secondMonth = viewModel.allMonthsBySize[1]

        // Launch heaviest month directly from Tab 1 helper
        viewModel.openSwipeForMonth(heaviestMonth)
        XCTAssertEqual(viewModel.selectedTab, .swipe)
        XCTAssertEqual(viewModel.swipeRemainingItems.map(\.id), ["nv", "np"])
        XCTAssertEqual(viewModel.nextHeaviestUnfinishedMonth?.id, secondMonth.id)

        // Swipe left (mark for deletion) & right (keep)
        viewModel.commitSwipeDecision(for: novVid, markForDeletion: true)
        XCTAssertTrue(viewModel.isSelected(novVid))
        XCTAssertEqual(viewModel.swipeReviewedCountInSession, 1)
        XCTAssertEqual(viewModel.swipeRemainingItems.map(\.id), ["np"])

        // Multi-step Undo restores card & removes from Review Basket
        viewModel.undoLastSwipeDecision()
        XCTAssertFalse(viewModel.isSelected(novVid))
        XCTAssertEqual(viewModel.swipeRemainingItems.map(\.id), ["nv", "np"])

        // Swipe both to finish session, check completion queued stats & persistence across instances
        viewModel.commitSwipeDecision(for: novVid, markForDeletion: true)
        viewModel.commitSwipeDecision(for: novPhoto, markForDeletion: false)
        XCTAssertTrue(viewModel.swipeRemainingItems.isEmpty)
        XCTAssertEqual(viewModel.swipeSessionQueuedStats.count, 1)
        XCTAssertEqual(viewModel.swipeSessionQueuedStats.bytes, 200_000_000)

        // Reloading into a fresh ViewModel should resume progress from UserDefaults
        let resumedVM = GalleryViewModel(
            photoService: mockService,
            thumbnailLoader: MockThumbnailCache()
        )
        resumedVM.startScan()
        try? await Task.sleep(nanoseconds: 150_000_000)
        resumedVM.openSwipeForMonth(heaviestMonth)
        XCTAssertTrue(resumedVM.swipeRemainingItems.isEmpty)
        XCTAssertEqual(resumedVM.nextHeaviestUnfinishedMonth?.id, secondMonth.id)

        // Deleting basket updates session freed bytes
        let deleted = await viewModel.deleteSelectedItems()
        XCTAssertTrue(deleted)
        XCTAssertEqual(viewModel.swipeSessionFreedBytes, 200_000_000)
    }
}

// MARK: - Test Doubles

private final class MockPhotoLibraryService: PhotoLibraryServicing {
    var currentState: PhotoAuthorizationState
    var requestedState: PhotoAuthorizationState = .authorized
    var cachedItemsToReturn: [MediaItem] = []
    var snapshotsToEmit: [LibraryScanSnapshot] = []
    var scanCallCount = 0
    var scanDelayNanoseconds: UInt64 = 0

    init(initialState: PhotoAuthorizationState) {
        self.currentState = initialState
    }

    func currentAuthorizationState() -> PhotoAuthorizationState {
        currentState
    }

    func requestAuthorization() async -> PhotoAuthorizationState {
        currentState = requestedState
        return requestedState
    }

    func loadCachedItems() async -> [MediaItem] {
        cachedItemsToReturn
    }

    func resolveAsset(for localIdentifier: String) -> PHAsset? {
        nil
    }

    func scanLibrary(ignoreCache: Bool) -> AsyncThrowingStream<LibraryScanSnapshot, Error> {
        scanCallCount += 1
        let snapshots = snapshotsToEmit
        let delay = scanDelayNanoseconds
        return AsyncThrowingStream { continuation in
            Task {
                for snapshot in snapshots {
                    if delay > 0 {
                        try? await Task.sleep(nanoseconds: delay / UInt64(max(1, snapshots.count)))
                    }
                    continuation.yield(snapshot)
                }
                continuation.finish()
            }
        }
    }

    func observeLibraryChanges() -> AsyncStream<Void> {
        AsyncStream { _ in }
    }

    func deleteAssets(_ assets: [PHAsset]) async throws {}

    @MainActor
    func presentLimitedLibraryPicker() {}
}

private final class MockThumbnailCache: ThumbnailLoading {
    var stopAllCachingCallCount = 0

    func requestThumbnail(
        for asset: PHAsset,
        targetSize: CGSize,
        completion: @escaping (UIImage?, Bool) -> Void
    ) -> PHImageRequestID {
        PHInvalidImageRequestID
    }

    func cancelRequest(_ requestID: PHImageRequestID) {}
    func startCaching(assets: [PHAsset], targetSize: CGSize) {}
    func stopCaching(assets: [PHAsset], targetSize: CGSize) {}
    func updatePreheatWindow(assets: [PHAsset], targetSize: CGSize) {}

    func stopAllCaching() {
        stopAllCachingCallCount += 1
    }

    func requestFullResolutionImage(
        for asset: PHAsset,
        progressHandler: ((Double) -> Void)?,
        completion: @escaping (UIImage?, Bool) -> Void
    ) -> PHImageRequestID {
        PHInvalidImageRequestID
    }

    func requestPlayerItem(
        for asset: PHAsset,
        progressHandler: ((Double) -> Void)?,
        completion: @escaping (AVPlayerItem?) -> Void
    ) -> PHImageRequestID {
        PHInvalidImageRequestID
    }

    func inspectMetadata(for asset: PHAsset) async -> MediaInspectionMetadata {
        MediaInspectionMetadata(fileName: asset.localIdentifier, frameRate: nil)
    }
}
