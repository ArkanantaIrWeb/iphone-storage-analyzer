import AVFoundation
import Photos
import UIKit
import XCTest
@testable import StorageAnalyzer

@MainActor
final class GalleryViewModelTests: XCTestCase {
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

        // Execute deletion and verify local state updates immediately with toast feedback
        let deleted = await viewModel.deleteSelectedItems()
        XCTAssertTrue(deleted)
        XCTAssertEqual(viewModel.selectedCount, 0)
        XCTAssertEqual(viewModel.items.map(\.id), ["p1"])
        XCTAssertEqual(viewModel.totalScannedBytes, 5_000_000)
        XCTAssertNotNil(viewModel.freedToastMessage)
        XCTAssertTrue(viewModel.freedToastMessage?.contains("Berhasil mengosongkan") == true)
    }

    func testSmartCleanupShortcuts() async {
        let mockService = MockPhotoLibraryService(initialState: .authorized)
        let bigVideo = MediaItem(id: "bv", kind: .video, fileSize: 120_000_000, isLocallyAvailable: true)
        let smallVideo = MediaItem(id: "sv", kind: .video, fileSize: 12_000_000, isLocallyAvailable: true)
        let screenshot = MediaItem(id: "sc", kind: .screenshot, fileSize: 2_000_000, isLocallyAvailable: true)

        mockService.snapshotsToEmit = [
            LibraryScanSnapshot(
                items: [bigVideo, smallVideo, screenshot],
                scannedCount: 3,
                totalCount: 3,
                totalBytes: 134_000_000,
                localBytes: 134_000_000,
                isCompleted: true
            )
        ]

        let viewModel = GalleryViewModel(
            photoService: mockService,
            thumbnailLoader: MockThumbnailCache()
        )

        viewModel.startScan()
        try? await Task.sleep(nanoseconds: 150_000_000)

        viewModel.applySmartShortcut(.bigVideos)
        XCTAssertEqual(viewModel.filteredItems.map(\.id), ["bv"])

        viewModel.applySmartShortcut(.screenshots)
        XCTAssertEqual(viewModel.filteredItems.map(\.id), ["sc"])

        viewModel.applySmartShortcut(.all)
        XCTAssertEqual(viewModel.filteredItems.count, 3)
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
}

// MARK: - Test Doubles

private final class MockPhotoLibraryService: PhotoLibraryServicing {
    var currentState: PhotoAuthorizationState
    var requestedState: PhotoAuthorizationState = .authorized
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
