import Foundation
import Photos
import PhotosUI
import UIKit

/// Errors thrown by `PhotoLibraryService`.
enum PhotoLibraryError: LocalizedError {
    case unauthorized

    var errorDescription: String? {
        switch self {
        case .unauthorized:
            return "Photo library access is required to analyze storage."
        }
    }
}

/// Protocol defining on-device PhotoKit authorization, scanning, deletion, and observation operations.
protocol PhotoLibraryServicing: AnyObject {
    func currentAuthorizationState() -> PhotoAuthorizationState
    func requestAuthorization() async -> PhotoAuthorizationState
    func scanLibrary() -> AsyncThrowingStream<LibraryScanSnapshot, Error>
    func observeLibraryChanges() -> AsyncStream<Void>
    func deleteAssets(_ assets: [PHAsset]) async throws
    @MainActor func presentLimitedLibraryPicker()
}

/// 100% on-device PhotoKit engine for asset enumeration, resource byte-size calculation, and subtype classification.
final class PhotoLibraryService: NSObject, PhotoLibraryServicing, PHPhotoLibraryChangeObserver {
    private let photoLibrary: PHPhotoLibrary
    private let scanQueue = DispatchQueue(
        label: "com.storageanalyzer.photokit.scan",
        qos: .userInitiated
    )

    private var changeContinuations: [UUID: AsyncStream<Void>.Continuation] = [:]
    private let lock = NSLock()
    private var isObserverRegistered = false
    private var lastFetchResult: PHFetchResult<PHAsset>?

    init(photoLibrary: PHPhotoLibrary = .shared()) {
        self.photoLibrary = photoLibrary
        super.init()
    }

    deinit {
        if isObserverRegistered {
            photoLibrary.unregisterChangeObserver(self)
        }
    }

    func currentAuthorizationState() -> PhotoAuthorizationState {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        return PhotoAuthorizationState(status: status)
    }

    func requestAuthorization() async -> PhotoAuthorizationState {
        let current = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if current != .notDetermined {
            return PhotoAuthorizationState(status: current)
        }

        let newStatus: PHAuthorizationStatus = await withCheckedContinuation { continuation in
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
                continuation.resume(returning: status)
            }
        }
        return PhotoAuthorizationState(status: newStatus)
    }

    func observeLibraryChanges() -> AsyncStream<Void> {
        AsyncStream { continuation in
            let id = UUID()
            lock.lock()
            if !isObserverRegistered {
                photoLibrary.register(self)
                isObserverRegistered = true
            }
            changeContinuations[id] = continuation
            lock.unlock()

            continuation.onTermination = { [weak self] _ in
                guard let self = self else { return }
                self.lock.lock()
                self.changeContinuations.removeValue(forKey: id)
                self.lock.unlock()
            }
        }
    }

    @MainActor
    func presentLimitedLibraryPicker() {
        guard currentAuthorizationState() == .limited,
              let rootViewController = Self.activeRootViewController() else {
            return
        }
        photoLibrary.presentLimitedLibraryPicker(from: rootViewController)
    }

    func deleteAssets(_ assets: [PHAsset]) async throws {
        guard !assets.isEmpty else { return }
        guard currentAuthorizationState().canAccessLibrary else {
            throw PhotoLibraryError.unauthorized
        }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            photoLibrary.performChanges {
                PHAssetChangeRequest.deleteAssets(assets as NSFastEnumeration)
            } completionHandler: { success, error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else if success {
                    continuation.resume(returning: ())
                } else {
                    continuation.resume(throwing: PhotoLibraryError.unauthorized)
                }
            }
        }
    }

    func scanLibrary() -> AsyncThrowingStream<LibraryScanSnapshot, Error> {
        AsyncThrowingStream { continuation in
            let state = currentAuthorizationState()
            guard state.canAccessLibrary else {
                continuation.finish(throwing: PhotoLibraryError.unauthorized)
                return
            }

            let cancellationToken = ScanCancellationToken()
            continuation.onTermination = { _ in
                cancellationToken.cancel()
            }

            scanQueue.async { [weak self] in
                Self.performScan(
                    cancellationToken: cancellationToken,
                    onFetchResult: { fetchResult in
                        self?.updateLastFetchResult(fetchResult)
                    },
                    continuation: continuation
                )
            }
        }
    }

    // MARK: - PHPhotoLibraryChangeObserver

    func photoLibraryDidChange(_ changeInstance: PHChange) {
        lock.lock()
        let currentFetchResult = lastFetchResult
        let continuations = Array(changeContinuations.values)
        lock.unlock()

        // Only notify when assets are actually added or removed; ignore iCloud metadata/thumbnail noise.
        guard let fetchResult = currentFetchResult,
              let details = changeInstance.changeDetails(for: fetchResult) else {
            return
        }

        let hasStructuralChanges = !details.insertedObjects.isEmpty || !details.removedObjects.isEmpty
        guard hasStructuralChanges else { return }

        lock.lock()
        lastFetchResult = details.fetchResultAfterChanges
        lock.unlock()

        for continuation in continuations {
            continuation.yield(())
        }
    }

    private func updateLastFetchResult(_ fetchResult: PHFetchResult<PHAsset>) {
        lock.lock()
        lastFetchResult = fetchResult
        lock.unlock()
    }

    // MARK: - Private Scanning Engine

    private static func performScan(
        cancellationToken: ScanCancellationToken,
        onFetchResult: (PHFetchResult<PHAsset>) -> Void,
        continuation: AsyncThrowingStream<LibraryScanSnapshot, Error>.Continuation
    ) {
        let screenRecordingIDs = fetchScreenRecordingIdentifiers(cancellationToken: cancellationToken)
        if cancellationToken.isCancelled {
            continuation.finish()
            return
        }

        let fetchOptions = PHFetchOptions()
        fetchOptions.predicate = NSPredicate(
            format: "mediaType == %d || mediaType == %d",
            PHAssetMediaType.image.rawValue,
            PHAssetMediaType.video.rawValue
        )
        fetchOptions.sortDescriptors = [
            NSSortDescriptor(key: "creationDate", ascending: false)
        ]

        let fetchResult = PHAsset.fetchAssets(with: fetchOptions)
        onFetchResult(fetchResult)
        let totalCount = fetchResult.count

        if totalCount == 0 {
            let emptySnapshot = LibraryScanSnapshot(
                items: [],
                scannedCount: 0,
                totalCount: 0,
                totalBytes: 0,
                localBytes: 0,
                isCompleted: true,
                includesItemList: true
            )
            continuation.yield(emptySnapshot)
            continuation.finish()
            return
        }

        var scannedItems: [MediaItem] = []
        scannedItems.reserveCapacity(totalCount)

        var totalBytes: Int64 = 0
        var localBytes: Int64 = 0

        let initialFlushThreshold = 40
        let listFlushInterval = 1500
        let progressFlushInterval = 150
        var lastProgressYieldTime = CFAbsoluteTimeGetCurrent()

        for index in 0..<totalCount {
            if cancellationToken.isCancelled {
                continuation.finish()
                return
            }

            autoreleasepool {
                let asset = fetchResult.object(at: index)
                let inspection = inspectResources(for: asset)
                let kind = MediaKind.classify(
                    asset: asset,
                    screenRecordingIdentifiers: screenRecordingIDs
                )

                let item = MediaItem(
                    id: asset.localIdentifier,
                    asset: asset,
                    kind: kind,
                    fileSize: inspection.totalBytes,
                    isLocallyAvailable: inspection.isLocallyAvailable,
                    creationDate: asset.creationDate,
                    modificationDate: asset.modificationDate,
                    pixelWidth: asset.pixelWidth,
                    pixelHeight: asset.pixelHeight,
                    duration: asset.duration,
                    isFavorite: asset.isFavorite,
                    resourceCount: inspection.resourceCount
                )

                scannedItems.append(item)
                totalBytes += inspection.totalBytes
                if inspection.isLocallyAvailable {
                    localBytes += inspection.totalBytes
                }
            }

            let scannedCount = index + 1
            let now = CFAbsoluteTimeGetCurrent()
            let shouldFlushList = scannedCount == initialFlushThreshold || (scannedCount % listFlushInterval == 0)
            let shouldFlushProgress = (scannedCount % progressFlushInterval == 0) || ((now - lastProgressYieldTime) >= 0.2 && scannedCount > initialFlushThreshold)

            if scannedCount < totalCount && (shouldFlushList || shouldFlushProgress) {
                lastProgressYieldTime = now
                let snapshot = LibraryScanSnapshot(
                    items: shouldFlushList ? scannedItems : [],
                    scannedCount: scannedCount,
                    totalCount: totalCount,
                    totalBytes: totalBytes,
                    localBytes: localBytes,
                    isCompleted: false,
                    includesItemList: shouldFlushList
                )
                continuation.yield(snapshot)
            }
        }

        if cancellationToken.isCancelled {
            continuation.finish()
            return
        }

        let finalSnapshot = LibraryScanSnapshot(
            items: scannedItems,
            scannedCount: totalCount,
            totalCount: totalCount,
            totalBytes: totalBytes,
            localBytes: localBytes,
            isCompleted: true,
            includesItemList: true
        )
        continuation.yield(finalSnapshot)
        continuation.finish()
    }

    private static func fetchScreenRecordingIdentifiers(
        cancellationToken: ScanCancellationToken
    ) -> Set<String> {
        var identifiers = Set<String>()
        let collections = PHAssetCollection.fetchAssetCollections(
            with: .smartAlbum,
            subtype: .smartAlbumScreenRecordings,
            options: nil
        )

        guard let screenRecordingsAlbum = collections.firstObject else {
            return identifiers
        }

        let assets = PHAsset.fetchAssets(in: screenRecordingsAlbum, options: nil)
        identifiers.reserveCapacity(assets.count)

        for index in 0..<assets.count {
            if cancellationToken.isCancelled { break }
            autoreleasepool {
                _ = identifiers.insert(assets.object(at: index).localIdentifier)
            }
        }
        return identifiers
    }

    /// Sums the exact byte sizes across all `PHAssetResource` objects (including Live Photo photo + paired video)
    /// and determines whether the asset's primary media resources are stored locally on-device.
    private static func inspectResources(for asset: PHAsset) -> ResourceInspectionResult {
        let resources = PHAssetResource.assetResources(for: asset)
        guard !resources.isEmpty else {
            return ResourceInspectionResult(totalBytes: 0, isLocallyAvailable: false, resourceCount: 0)
        }

        var totalBytes: Int64 = 0
        var hasPrimaryMediaResource = false
        var primaryMediaLocal = true
        var anyResourceReportsRemote = false

        for resource in resources {
            totalBytes += resourceFileSize(resource)

            if let isLocal = resourceIsLocallyAvailable(resource) {
                if isPrimaryMediaResourceType(resource.type) {
                    hasPrimaryMediaResource = true
                    if !isLocal {
                        primaryMediaLocal = false
                    }
                } else if !isLocal {
                    anyResourceReportsRemote = true
                }
            }
        }

        let isLocallyAvailable: Bool
        if hasPrimaryMediaResource {
            isLocallyAvailable = primaryMediaLocal
        } else {
            isLocallyAvailable = !anyResourceReportsRemote
        }

        return ResourceInspectionResult(
            totalBytes: totalBytes,
            isLocallyAvailable: isLocallyAvailable,
            resourceCount: resources.count
        )
    }

    private static func isPrimaryMediaResourceType(_ type: PHAssetResourceType) -> Bool {
        switch type {
        case .audio, .adjustmentData:
            return false
        default:
            return true
        }
    }

    private static func resourceFileSize(_ resource: PHAssetResource) -> Int64 {
        let selector = NSSelectorFromString("fileSize")
        guard resource.responds(to: selector),
              let number = resource.value(forKey: "fileSize") as? NSNumber else {
            return 0
        }
        return max(0, number.int64Value)
    }

    private static func resourceIsLocallyAvailable(_ resource: PHAssetResource) -> Bool? {
        let getterSelector = NSSelectorFromString("isLocallyAvailable")
        let keySelector = NSSelectorFromString("locallyAvailable")

        guard resource.responds(to: getterSelector) || resource.responds(to: keySelector) else {
            return nil
        }

        if let number = resource.value(forKey: "locallyAvailable") as? NSNumber {
            return number.boolValue
        }
        return nil
    }

    @MainActor
    private static func activeRootViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive }

        for scene in scenes {
            if let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController ?? scene.windows.first?.rootViewController {
                return topMostViewController(from: root)
            }
        }
        return nil
    }

    @MainActor
    private static func topMostViewController(from root: UIViewController) -> UIViewController {
        var current = root
        while let presented = current.presentedViewController {
            current = presented
        }
        return current
    }
}

private struct ResourceInspectionResult {
    let totalBytes: Int64
    let isLocallyAvailable: Bool
    let resourceCount: Int
}

private final class ScanCancellationToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }
}
