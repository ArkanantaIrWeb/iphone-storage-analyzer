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
            return L10n.tr("error.unauthorized")
        }
    }
}

/// Protocol defining on-device PhotoKit authorization, cache hydration, delta sync, deletion, and observation operations.
protocol PhotoLibraryServicing: AnyObject {
    func currentAuthorizationState() -> PhotoAuthorizationState
    func requestAuthorization() async -> PhotoAuthorizationState
    func loadCachedItems() async -> [MediaItem]
    func resolveAsset(for localIdentifier: String) -> PHAsset?
    func resolveAssets(for localIdentifiers: [String]) -> [String: PHAsset]
    func scanLibrary(ignoreCache: Bool) -> AsyncThrowingStream<LibraryScanSnapshot, Error>
    func observeLibraryChanges() -> AsyncStream<Void>
    func deleteAssets(_ assets: [PHAsset]) async throws
    func upsertCachedItem(_ item: MediaItem)
    func clearCache()
    @MainActor func presentLimitedLibraryPicker()
}

extension PhotoLibraryServicing {
    func scanLibrary() -> AsyncThrowingStream<LibraryScanSnapshot, Error> {
        scanLibrary(ignoreCache: false)
    }

    func upsertCachedItem(_ item: MediaItem) {}

    func resolveAssets(for localIdentifiers: [String]) -> [String: PHAsset] {
        var resolved: [String: PHAsset] = [:]
        resolved.reserveCapacity(localIdentifiers.count)
        for id in localIdentifiers {
            if let asset = resolveAsset(for: id) {
                resolved[id] = asset
            }
        }
        return resolved
    }
}

/// 100% on-device PhotoKit engine for asset enumeration, resource byte-size calculation, and subtype classification.
final class PhotoLibraryService: NSObject, PhotoLibraryServicing, PHPhotoLibraryChangeObserver {
    private let photoLibrary: PHPhotoLibrary
    private let metadataCache = ScanMetadataCache()
    private let scanQueue = DispatchQueue(
        label: "com.storageanalyzer.photokit.scan",
        qos: .userInitiated
    )

    private var changeContinuations: [UUID: AsyncStream<Void>.Continuation] = [:]
    private let lock = NSLock()
    private var isObserverRegistered = false
    private var lastFetchResult: PHFetchResult<PHAsset>?
    private var resolvedAssetCache: [String: PHAsset] = [:]
    private var selfAuthoredAssetExpirations: [String: CFAbsoluteTime] = [:]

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

        let deletedIDs = Set(assets.map(\.localIdentifier))
        markSelfAuthoredAssetIDs(deletedIDs, ttl: 20)

        do {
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
        } catch {
            clearSelfAuthoredAssetIDs(deletedIDs)
            throw error
        }

        metadataCache.removeRecords(for: deletedIDs)
        removeResolvedAssets(for: deletedIDs)
    }

    func upsertCachedItem(_ item: MediaItem) {
        let nowWall = Date().timeIntervalSince1970
        let record = CachedMediaRecord(from: item, lastAvailabilityCheckTimestamp: nowWall)
        metadataCache.upsertRecord(record)
        markSelfAuthoredAssetIDs([item.id], ttl: 20)
        if let asset = item.asset {
            cacheResolvedAsset(asset, for: item.id)
        }
    }

    private func markSelfAuthoredAssetIDs(_ ids: Set<String>, ttl: TimeInterval) {
        guard !ids.isEmpty else { return }
        let expiry = CFAbsoluteTimeGetCurrent() + ttl
        lock.lock()
        for id in ids {
            selfAuthoredAssetExpirations[id] = expiry
        }
        lock.unlock()
    }

    private func clearSelfAuthoredAssetIDs(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        lock.lock()
        for id in ids {
            selfAuthoredAssetExpirations.removeValue(forKey: id)
        }
        lock.unlock()
    }

    private func removeResolvedAssets(for ids: Set<String>) {
        lock.lock()
        for id in ids {
            resolvedAssetCache.removeValue(forKey: id)
        }
        lock.unlock()
    }

    private func cacheResolvedAsset(_ asset: PHAsset, for id: String) {
        lock.lock()
        if resolvedAssetCache.count > 12_000 {
            resolvedAssetCache.removeAll(keepingCapacity: true)
        }
        resolvedAssetCache[id] = asset
        lock.unlock()
    }

    func clearCache() {
        metadataCache.clear()
        lock.lock()
        resolvedAssetCache.removeAll()
        lock.unlock()
    }

    func loadCachedItems() async -> [MediaItem] {
        guard currentAuthorizationState().canAccessLibrary else { return [] }
        let cache = self.metadataCache
        return await withCheckedContinuation { continuation in
            scanQueue.async {
                let records = cache.loadOrderedRecords()
                let hydrated = records.map { $0.toMediaItem() }
                continuation.resume(returning: hydrated)
            }
        }
    }

    func resolveAsset(for localIdentifier: String) -> PHAsset? {
        guard currentAuthorizationState().canAccessLibrary else { return nil }
        lock.lock()
        if let cached = resolvedAssetCache[localIdentifier] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        guard let fetched = PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil).firstObject else {
            return nil
        }
        lock.lock()
        if resolvedAssetCache.count > 12_000 {
            resolvedAssetCache.removeAll(keepingCapacity: true)
        }
        resolvedAssetCache[localIdentifier] = fetched
        lock.unlock()
        return fetched
    }

    func resolveAssets(for localIdentifiers: [String]) -> [String: PHAsset] {
        guard !localIdentifiers.isEmpty, currentAuthorizationState().canAccessLibrary else { return [:] }
        var result: [String: PHAsset] = [:]
        result.reserveCapacity(localIdentifiers.count)
        var missingIDs: [String] = []

        lock.lock()
        for id in localIdentifiers {
            if let cached = resolvedAssetCache[id] {
                result[id] = cached
            } else {
                missingIDs.append(id)
            }
        }
        lock.unlock()

        if !missingIDs.isEmpty {
            let fetched = PHAsset.fetchAssets(withLocalIdentifiers: missingIDs, options: nil)
            var newlyFetched: [String: PHAsset] = [:]
            newlyFetched.reserveCapacity(fetched.count)
            fetched.enumerateObjects { asset, _, _ in
                result[asset.localIdentifier] = asset
                newlyFetched[asset.localIdentifier] = asset
            }
            if !newlyFetched.isEmpty {
                lock.lock()
                if resolvedAssetCache.count > 12_000 {
                    resolvedAssetCache.removeAll(keepingCapacity: true)
                }
                for (id, asset) in newlyFetched {
                    resolvedAssetCache[id] = asset
                }
                lock.unlock()
            }
        }

        return result
    }

    func scanLibrary(ignoreCache: Bool = false) -> AsyncThrowingStream<LibraryScanSnapshot, Error> {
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

            let cache = self.metadataCache
            scanQueue.async { [weak self] in
                if ignoreCache {
                    cache.clear()
                }
                Self.performScan(
                    cancellationToken: cancellationToken,
                    metadataCache: cache,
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

        let insertedIDs = details.insertedObjects.map(\.localIdentifier)
        let removedIDs = details.removedObjects.map(\.localIdentifier)
        let now = CFAbsoluteTimeGetCurrent()

        lock.lock()
        selfAuthoredAssetExpirations = selfAuthoredAssetExpirations.filter { $0.value > now }
        let allInsertedSelf = insertedIDs.allSatisfy { selfAuthoredAssetExpirations[$0] != nil }
        let allRemovedSelf = removedIDs.allSatisfy { selfAuthoredAssetExpirations[$0] != nil }
        lastFetchResult = details.fetchResultAfterChanges
        lock.unlock()

        if allInsertedSelf && allRemovedSelf {
            return
        }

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
        metadataCache: ScanMetadataCache,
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
            metadataCache.saveOrderedRecords([])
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

        var cachedEntries = metadataCache.loadDictionary()
        let hasCachedBaseline = !cachedEntries.isEmpty
        var nextRecords: [CachedMediaRecord] = []
        nextRecords.reserveCapacity(totalCount)

        // Prioritize Videos & Screen Recordings first so the biggest space hogs appear in ~1–2 seconds.
        var videoIndices: [Int] = []
        var imageIndices: [Int] = []
        videoIndices.reserveCapacity(min(totalCount, 1024))
        imageIndices.reserveCapacity(totalCount)

        autoreleasepool {
            for index in 0..<totalCount {
                if cancellationToken.isCancelled { break }
                let asset = fetchResult.object(at: index)
                if asset.mediaType == .video {
                    videoIndices.append(index)
                } else {
                    imageIndices.append(index)
                }
            }
        }

        if cancellationToken.isCancelled {
            continuation.finish()
            return
        }

        let videoCount = videoIndices.count
        let orderedIndices = videoIndices + imageIndices

        var scannedItems: [MediaItem] = []
        scannedItems.reserveCapacity(totalCount)

        var totalBytes: Int64 = 0
        var localBytes: Int64 = 0
        var newlyInspectedSinceLastSave = 0
        var hasYieldedInitialList = false
        var hasFlushedVideoMilestone = (videoCount == 0)

        let nowWallTimestamp = Date().timeIntervalSince1970
        let availabilityRefreshInterval: TimeInterval = 43_200 // 12 hours
        var remainingAvailabilityRefreshBudget = hasCachedBaseline ? 40 : 0

        let batchSize = 240
        let initialFlushThreshold = 30
        let listFlushInterval = 2500
        var lastListFlushCount = 0
        var lastProgressYieldTime = CFAbsoluteTimeGetCurrent()

        var batchStart = 0
        while batchStart < totalCount {
            if cancellationToken.isCancelled {
                if newlyInspectedSinceLastSave > 0 {
                    var mergedMap = cachedEntries
                    for record in nextRecords {
                        mergedMap[record.id] = record
                    }
                    metadataCache.saveOrderedRecords(Array(mergedMap.values))
                }
                continuation.finish()
                return
            }

            let batchEnd = min(totalCount, batchStart + batchSize)
            let countInBatch = batchEnd - batchStart

            var batchAssets: [PHAsset] = []
            batchAssets.reserveCapacity(countInBatch)
            var batchSlots = [MediaItem?](repeating: nil, count: countInBatch)
            var batchRecordSlots = [CachedMediaRecord?](repeating: nil, count: countInBatch)
            var cacheMissSlots: [Int] = []

            autoreleasepool {
                for offset in 0..<countInBatch {
                    let assetIndex = orderedIndices[batchStart + offset]
                    let asset = fetchResult.object(at: assetIndex)
                    batchAssets.append(asset)

                    let modTimestamp = asset.modificationDate?.timeIntervalSince1970
                    if let cached = cachedEntries[asset.localIdentifier],
                       cached.modificationTimestamp == modTimestamp {
                        let needsAvailabilityRefresh = remainingAvailabilityRefreshBudget > 0 &&
                            (nowWallTimestamp - cached.lastAvailabilityCheckTimestamp) >= availabilityRefreshInterval

                        if needsAvailabilityRefresh {
                            remainingAvailabilityRefreshBudget -= 1
                            cacheMissSlots.append(offset)
                        } else {
                            let kind = MediaKind.classify(
                                asset: asset,
                                screenRecordingIdentifiers: screenRecordingIDs
                            )
                            let item = MediaItem(
                                id: asset.localIdentifier,
                                asset: asset,
                                kind: kind,
                                fileSize: cached.fileSize,
                                isLocallyAvailable: cached.isLocallyAvailable,
                                creationDate: asset.creationDate,
                                modificationDate: asset.modificationDate,
                                pixelWidth: asset.pixelWidth,
                                pixelHeight: asset.pixelHeight,
                                duration: asset.duration,
                                isFavorite: asset.isFavorite,
                                resourceCount: cached.resourceCount
                            )
                            let updatedRecord = CachedMediaRecord(
                                from: item,
                                lastAvailabilityCheckTimestamp: cached.lastAvailabilityCheckTimestamp
                            )
                            batchSlots[offset] = item
                            batchRecordSlots[offset] = updatedRecord
                        }
                    } else {
                        cacheMissSlots.append(offset)
                    }
                }
            }

            if !cacheMissSlots.isEmpty {
                let assetsSnapshot = batchAssets
                let missesSnapshot = cacheMissSlots
                let missCount = missesSnapshot.count
                let workerCount = min(6, missCount)
                let slotBuffer = ConcurrentSlotBuffer<(item: MediaItem, cacheRecord: CachedMediaRecord)>(count: missCount)

                DispatchQueue.concurrentPerform(iterations: workerCount) { workerIndex in
                    let startIdx = (missCount * workerIndex) / workerCount
                    let endIdx = (missCount * (workerIndex + 1)) / workerCount
                    guard startIdx < endIdx else { return }

                    for i in startIdx..<endIdx {
                        if cancellationToken.isCancelled { return }
                        autoreleasepool {
                            let offset = missesSnapshot[i]
                            let asset = assetsSnapshot[offset]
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
                            let record = CachedMediaRecord(
                                from: item,
                                lastAvailabilityCheckTimestamp: nowWallTimestamp
                            )
                            slotBuffer.set(item: (item, record), at: i)
                        }
                    }
                }

                for i in 0..<missCount {
                    if let resolved = slotBuffer.get(at: i) {
                        let offset = cacheMissSlots[i]
                        batchSlots[offset] = resolved.item
                        batchRecordSlots[offset] = resolved.cacheRecord
                        cachedEntries[resolved.item.id] = resolved.cacheRecord
                        newlyInspectedSinceLastSave += 1
                    }
                }
            }

            for offset in 0..<countInBatch {
                if let item = batchSlots[offset], let record = batchRecordSlots[offset] {
                    scannedItems.append(item)
                    nextRecords.append(record)
                    totalBytes += item.fileSize
                    if item.isLocallyAvailable {
                        localBytes += item.fileSize
                    }
                }
            }

            let scannedCount = batchEnd
            let justFinishedVideos = !hasFlushedVideoMilestone && scannedCount >= videoCount
            if justFinishedVideos || newlyInspectedSinceLastSave >= 1500 {
                newlyInspectedSinceLastSave = 0
                var mergedMap = cachedEntries
                for record in nextRecords {
                    mergedMap[record.id] = record
                }
                metadataCache.saveOrderedRecords(Array(mergedMap.values))
            }

            let now = CFAbsoluteTimeGetCurrent()
            let shouldFlushEarlyList = !hasCachedBaseline && !hasYieldedInitialList && scannedCount >= initialFlushThreshold
            let shouldFlushBatchList = !hasCachedBaseline && (scannedCount - lastListFlushCount) >= listFlushInterval
            let shouldFlushList = shouldFlushEarlyList || (!hasCachedBaseline && justFinishedVideos) || shouldFlushBatchList

            if scannedCount < totalCount && (shouldFlushList || (now - lastProgressYieldTime) >= 0.25) {
                lastProgressYieldTime = now
                if shouldFlushList {
                    hasYieldedInitialList = true
                    if justFinishedVideos {
                        hasFlushedVideoMilestone = true
                    }
                    lastListFlushCount = scannedCount
                }
                let statusMsg: String
                if hasCachedBaseline {
                    statusMsg = L10n.tr("scan.syncing")
                } else {
                    statusMsg = scannedCount <= videoCount
                        ? L10n.tr("scan.checking_videos")
                        : L10n.tr("scan.checking_photos")
                }

                let snapshot = LibraryScanSnapshot(
                    items: shouldFlushList ? scannedItems : [],
                    scannedCount: scannedCount,
                    totalCount: totalCount,
                    totalBytes: totalBytes,
                    localBytes: localBytes,
                    isCompleted: false,
                    includesItemList: shouldFlushList,
                    statusMessage: statusMsg
                )
                continuation.yield(snapshot)
            }

            batchStart = batchEnd
        }

        if cancellationToken.isCancelled {
            continuation.finish()
            return
        }

        metadataCache.saveOrderedRecords(nextRecords)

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

private final class ConcurrentSlotBuffer<Element>: @unchecked Sendable {
    private var storage: [Element?]
    private let lock = NSLock()

    init(count: Int) {
        self.storage = Array(repeating: nil, count: count)
    }

    func set(item: Element, at index: Int) {
        lock.lock()
        storage[index] = item
        lock.unlock()
    }

    func get(at index: Int) -> Element? {
        lock.lock()
        defer { lock.unlock() }
        return storage[index]
    }
}
