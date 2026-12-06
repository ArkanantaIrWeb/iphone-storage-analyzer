import AVFoundation
import Photos
import UIKit

/// Protocol abstracting thumbnail caching and on-demand full-media preview loading for PhotoKit assets.
protocol ThumbnailLoading: AnyObject {
    @discardableResult
    func requestThumbnail(
        for asset: PHAsset,
        targetSize: CGSize,
        completion: @escaping (_ image: UIImage?, _ isDegraded: Bool) -> Void
    ) -> PHImageRequestID

    func cancelRequest(_ requestID: PHImageRequestID)
    func startCaching(assets: [PHAsset], targetSize: CGSize)
    func stopCaching(assets: [PHAsset], targetSize: CGSize)
    func updatePreheatWindow(assets: [PHAsset], targetSize: CGSize)
    func stopAllCaching()

    @discardableResult
    func requestFullResolutionImage(
        for asset: PHAsset,
        progressHandler: ((Double) -> Void)?,
        completion: @escaping (_ image: UIImage?, _ isDegraded: Bool) -> Void
    ) -> PHImageRequestID

    @discardableResult
    func requestPlayerItem(
        for asset: PHAsset,
        progressHandler: ((Double) -> Void)?,
        completion: @escaping (_ playerItem: AVPlayerItem?) -> Void
    ) -> PHImageRequestID

    @discardableResult
    func requestLivePhoto(
        for asset: PHAsset,
        targetSize: CGSize,
        progressHandler: ((Double) -> Void)?,
        completion: @escaping (_ livePhoto: PHLivePhoto?, _ isDegraded: Bool) -> Void
    ) -> PHImageRequestID

    func inspectMetadata(for asset: PHAsset) async -> MediaInspectionMetadata
}

/// High-performance thumbnail loader backed by `PHCachingImageManager` with sliding-window cache eviction
/// and on-demand full-resolution / `AVPlayerItem` retrieval for quick preview.
final class PhotoThumbnailCache: ThumbnailLoading {
    private let cachingManager: PHCachingImageManager
    private let thumbnailOptions: PHImageRequestOptions
    private let lock = NSLock()
    private var preheatedAssetsByID: [String: PHAsset] = [:]
    private var lastPreheatSize: CGSize = .zero
    private var memoryWarningObserver: NSObjectProtocol?

    init() {
        let manager = PHCachingImageManager()
        manager.allowsCachingHighQualityImages = false
        self.cachingManager = manager

        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        options.isSynchronous = false
        self.thumbnailOptions = options

        self.memoryWarningObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.stopAllCaching()
        }
    }

    deinit {
        if let memoryWarningObserver = memoryWarningObserver {
            NotificationCenter.default.removeObserver(memoryWarningObserver)
        }
        cachingManager.stopCachingImagesForAllAssets()
    }

    @discardableResult
    func requestThumbnail(
        for asset: PHAsset,
        targetSize: CGSize,
        completion: @escaping (_ image: UIImage?, _ isDegraded: Bool) -> Void
    ) -> PHImageRequestID {
        let pixelSize = scaledPixelSize(for: targetSize)

        return cachingManager.requestImage(
            for: asset,
            targetSize: pixelSize,
            contentMode: .aspectFill,
            options: thumbnailOptions
        ) { image, info in
            let isCancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
            guard !isCancelled else { return }

            let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
            DispatchQueue.main.async {
                completion(image, isDegraded)
            }
        }
    }

    func cancelRequest(_ requestID: PHImageRequestID) {
        guard requestID != PHInvalidImageRequestID else { return }
        cachingManager.cancelImageRequest(requestID)
    }

    func startCaching(assets: [PHAsset], targetSize: CGSize) {
        guard !assets.isEmpty else { return }
        let pixelSize = scaledPixelSize(for: targetSize)
        cachingManager.startCachingImages(
            for: assets,
            targetSize: pixelSize,
            contentMode: .aspectFill,
            options: thumbnailOptions
        )
    }

    func stopCaching(assets: [PHAsset], targetSize: CGSize) {
        guard !assets.isEmpty else { return }
        let pixelSize = scaledPixelSize(for: targetSize)
        cachingManager.stopCachingImages(
            for: assets,
            targetSize: pixelSize,
            contentMode: .aspectFill,
            options: thumbnailOptions
        )
    }

    /// Maintains a bounded preheat window by stopping caching for off-screen assets and starting newly visible ones.
    func updatePreheatWindow(assets: [PHAsset], targetSize: CGSize) {
        let pixelSize = scaledPixelSize(for: targetSize)

        lock.lock()
        if lastPreheatSize != pixelSize && !preheatedAssetsByID.isEmpty {
            let staleAssets = Array(preheatedAssetsByID.values)
            let staleSize = lastPreheatSize
            preheatedAssetsByID.removeAll()
            lastPreheatSize = pixelSize
            lock.unlock()

            cachingManager.stopCachingImages(
                for: staleAssets,
                targetSize: staleSize,
                contentMode: .aspectFill,
                options: thumbnailOptions
            )
            lock.lock()
        }

        lastPreheatSize = pixelSize
        var nextMap: [String: PHAsset] = [:]
        nextMap.reserveCapacity(assets.count)
        for asset in assets {
            nextMap[asset.localIdentifier] = asset
        }

        let toStop = preheatedAssetsByID
            .filter { nextMap[$0.key] == nil }
            .map(\.value)
        let toStart = nextMap
            .filter { preheatedAssetsByID[$0.key] == nil }
            .map(\.value)

        preheatedAssetsByID = nextMap
        lock.unlock()

        if !toStop.isEmpty {
            cachingManager.stopCachingImages(
                for: toStop,
                targetSize: pixelSize,
                contentMode: .aspectFill,
                options: thumbnailOptions
            )
        }
        if !toStart.isEmpty {
            cachingManager.startCachingImages(
                for: toStart,
                targetSize: pixelSize,
                contentMode: .aspectFill,
                options: thumbnailOptions
            )
        }
    }

    func stopAllCaching() {
        lock.lock()
        preheatedAssetsByID.removeAll()
        lastPreheatSize = .zero
        lock.unlock()
        cachingManager.stopCachingImagesForAllAssets()
    }

    // MARK: - Full-Screen Preview Requests

    @discardableResult
    func requestFullResolutionImage(
        for asset: PHAsset,
        progressHandler: ((Double) -> Void)?,
        completion: @escaping (_ image: UIImage?, _ isDegraded: Bool) -> Void
    ) -> PHImageRequestID {
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .none
        options.isNetworkAccessAllowed = true
        options.isSynchronous = false
        options.progressHandler = { progress, _, _, _ in
            DispatchQueue.main.async {
                progressHandler?(progress)
            }
        }

        return cachingManager.requestImage(
            for: asset,
            targetSize: PHImageManagerMaximumSize,
            contentMode: .aspectFit,
            options: options
        ) { image, info in
            let isCancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
            guard !isCancelled else { return }

            let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
            DispatchQueue.main.async {
                completion(image, isDegraded)
            }
        }
    }

    @discardableResult
    func requestPlayerItem(
        for asset: PHAsset,
        progressHandler: ((Double) -> Void)?,
        completion: @escaping (_ playerItem: AVPlayerItem?) -> Void
    ) -> PHImageRequestID {
        let options = PHVideoRequestOptions()
        options.deliveryMode = .automatic
        options.isNetworkAccessAllowed = true
        options.progressHandler = { progress, _, _, _ in
            DispatchQueue.main.async {
                progressHandler?(progress)
            }
        }

        return cachingManager.requestPlayerItem(forVideo: asset, options: options) { playerItem, info in
            let isCancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
            guard !isCancelled else { return }

            DispatchQueue.main.async {
                completion(playerItem)
            }
        }
    }

    @discardableResult
    func requestLivePhoto(
        for asset: PHAsset,
        targetSize: CGSize,
        progressHandler: ((Double) -> Void)?,
        completion: @escaping (_ livePhoto: PHLivePhoto?, _ isDegraded: Bool) -> Void
    ) -> PHImageRequestID {
        let options = PHLivePhotoRequestOptions()
        options.deliveryMode = .opportunistic
        options.isNetworkAccessAllowed = true
        options.progressHandler = { progress, _, _, _ in
            DispatchQueue.main.async {
                progressHandler?(progress)
            }
        }

        let pixelSize = scaledPixelSize(for: targetSize)
        return cachingManager.requestLivePhoto(
            for: asset,
            targetSize: pixelSize,
            contentMode: .aspectFit,
            options: options
        ) { livePhoto, info in
            let isCancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
            guard !isCancelled else { return }

            let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
            DispatchQueue.main.async {
                completion(livePhoto, isDegraded)
            }
        }
    }

    func inspectMetadata(for asset: PHAsset) async -> MediaInspectionMetadata {
        let resources = PHAssetResource.assetResources(for: asset)
        let preferredFileName = resources.first(where: {
            $0.type == .photo || $0.type == .video || $0.type == .fullSizePhoto || $0.type == .fullSizeVideo
        })?.originalFilename ?? resources.first?.originalFilename ?? "Unknown"

        var frameRate: Float?
        if asset.mediaType == .video {
            frameRate = await fetchVideoFrameRate(for: asset)
        }

        return MediaInspectionMetadata(fileName: preferredFileName, frameRate: frameRate)
    }

    private func fetchVideoFrameRate(for asset: PHAsset) async -> Float? {
        await withCheckedContinuation { continuation in
            let options = PHVideoRequestOptions()
            options.deliveryMode = .fastFormat
            options.isNetworkAccessAllowed = false

            cachingManager.requestAVAsset(forVideo: asset, options: options) { avAsset, _, _ in
                guard let avAsset = avAsset else {
                    continuation.resume(returning: nil)
                    return
                }
                avAsset.loadTracks(withMediaType: .video) { tracks, _ in
                    let fps = tracks?.first?.nominalFrameRate
                    continuation.resume(returning: (fps ?? 0) > 0 ? fps : nil)
                }
            }
        }
    }

    private func scaledPixelSize(for pointSize: CGSize) -> CGSize {
        let scale = UIScreen.main.scale
        return CGSize(
            width: max(1, pointSize.width * scale),
            height: max(1, pointSize.height * scale)
        )
    }
}
