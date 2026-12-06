import AVFoundation
import CoreGraphics
import Foundation
import Photos

enum VideoCompressionError: LocalizedError {
    case assetNotFound
    case avAssetUnavailable
    case exportSessionUnavailable
    case exportFailed(String)
    case saveVerificationFailed

    var errorDescription: String? {
        switch self {
        case .assetNotFound:
            return L10n.tr("compress.error.asset_not_found")
        case .avAssetUnavailable:
            return L10n.tr("compress.error.avasset")
        case .exportSessionUnavailable:
            return L10n.tr("compress.error.session")
        case .exportFailed(let reason):
            return reason.isEmpty ? L10n.tr("compress.error.export") : reason
        case .saveVerificationFailed:
            return L10n.tr("compress.error.verify")
        }
    }
}

/// Protocol abstracting on-device HEVC video compression for clean MVVM injection and unit testing.
protocol VideoCompressionServicing: AnyObject {
    func compressVideo(
        item: MediaItem,
        asset: PHAsset?,
        preset: VideoCompressionPreset
    ) -> AsyncThrowingStream<VideoCompressionUpdate, Error>
}

/// 100% on-device `AVAssetExportSession` HEVC compressor that saves the result into `PHPhotoLibrary`
/// preserving original `creationDate`, `location`, and `isFavorite` before offering safe original removal.
final class VideoCompressionService: VideoCompressionServicing {
    private let workQueue = DispatchQueue(
        label: "com.storageanalyzer.videocompression",
        qos: .userInitiated
    )

    private struct ExportAttempt {
        let presetName: String
        let videoComposition: AVMutableVideoComposition?
    }

    func compressVideo(
        item: MediaItem,
        asset: PHAsset?,
        preset: VideoCompressionPreset
    ) -> AsyncThrowingStream<VideoCompressionUpdate, Error> {
        let queue = workQueue

        return AsyncThrowingStream { continuation in
            guard let asset = asset else {
                continuation.finish(throwing: VideoCompressionError.assetNotFound)
                return
            }

            let control = CompressionControlBox()
            continuation.onTermination = { @Sendable _ in
                control.cancel()
            }

            continuation.yield(
                VideoCompressionUpdate(
                    progress: 0.02,
                    statusMessage: asset.isLocallyAvailableCompat ? L10n.tr("compress.preparing") : L10n.tr("compress.downloading_icloud"),
                    result: nil,
                    isCompleted: false
                )
            )

            let videoOptions = PHVideoRequestOptions()
            // `.automatic` delivers compatible playable/exportable AVAssets reliably, including iCloud & edited videos.
            videoOptions.deliveryMode = .automatic
            videoOptions.isNetworkAccessAllowed = true
            videoOptions.progressHandler = { progress, _, _, _ in
                guard !control.isCancelled else { return }
                continuation.yield(
                    VideoCompressionUpdate(
                        progress: min(0.20, progress * 0.20),
                        statusMessage: L10n.format("compress.downloading_icloud_pct", Int((progress * 100).rounded())),
                        result: nil,
                        isCompleted: false
                    )
                )
            }

            let reqID = PHImageManager.default().requestAVAsset(forVideo: asset, options: videoOptions) { avAsset, _, _ in
                control.clearRequestID()

                if control.isCancelled {
                    continuation.finish(throwing: CancellationError())
                    return
                }

                guard let avAsset = avAsset else {
                    continuation.finish(throwing: VideoCompressionError.avAssetUnavailable)
                    return
                }

                avAsset.loadTracks(withMediaType: .video) { tracks, _ in
                    queue.async {
                        if control.isCancelled {
                            continuation.finish(throwing: CancellationError())
                            return
                        }

                        let attempts = Self.buildExportAttempts(
                            for: avAsset,
                            videoTrack: tracks?.first,
                            preset: preset
                        )

                        guard !attempts.isEmpty else {
                            continuation.finish(throwing: VideoCompressionError.exportSessionUnavailable)
                            return
                        }

                        Self.runExportAttempt(
                            index: 0,
                            attempts: attempts,
                            avAsset: avAsset,
                            originalItem: item,
                            originalAsset: asset,
                            preset: preset,
                            control: control,
                            queue: queue,
                            continuation: continuation
                        )
                    }
                }
            }

            control.setRequestID(reqID)
        }
    }

    // MARK: - Sequential Fallback Export Runner

    private static func runExportAttempt(
        index: Int,
        attempts: [ExportAttempt],
        avAsset: AVAsset,
        originalItem: MediaItem,
        originalAsset: PHAsset,
        preset: VideoCompressionPreset,
        control: CompressionControlBox,
        queue: DispatchQueue,
        continuation: AsyncThrowingStream<VideoCompressionUpdate, Error>.Continuation
    ) {
        if control.isCancelled {
            continuation.finish(throwing: CancellationError())
            return
        }

        let attempt = attempts[index]
        guard let exportSession = AVAssetExportSession(
            asset: avAsset,
            presetName: attempt.presetName
        ) else {
            if index + 1 < attempts.count {
                runExportAttempt(
                    index: index + 1,
                    attempts: attempts,
                    avAsset: avAsset,
                    originalItem: originalItem,
                    originalAsset: originalAsset,
                    preset: preset,
                    control: control,
                    queue: queue,
                    continuation: continuation
                )
            } else {
                continuation.finish(throwing: VideoCompressionError.exportSessionUnavailable)
            }
            return
        }

        // Prefer QuickTime `.mov` first so HDR/Dolby Vision, LPCM/AAC, & multi-track iPhone videos export cleanly without -11838.
        let fileType: AVFileType = exportSession.supportedFileTypes.contains(.mov)
            ? .mov
            : (exportSession.supportedFileTypes.first ?? .mp4)
        let fileExtension = (fileType == .mp4) ? "mp4" : "mov"
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("compressed_\(UUID().uuidString).\(fileExtension)")

        try? FileManager.default.removeItem(at: outputURL)

        exportSession.outputURL = outputURL
        exportSession.outputFileType = fileType
        exportSession.shouldOptimizeForNetworkUse = false
        if let composition = attempt.videoComposition {
            exportSession.videoComposition = composition
        }

        control.setExport(session: exportSession, tempURL: outputURL)

        if control.isCancelled {
            try? FileManager.default.removeItem(at: outputURL)
            continuation.finish(throwing: CancellationError())
            return
        }

        let progressTimer = DispatchSource.makeTimerSource(queue: queue)
        progressTimer.schedule(deadline: .now() + 0.1, repeating: 0.12)
        progressTimer.setEventHandler {
            if control.isCancelled {
                progressTimer.cancel()
                return
            }
            let rawProgress = Double(exportSession.progress)
            let mapped = 0.20 + (rawProgress * 0.72)
            continuation.yield(
                VideoCompressionUpdate(
                    progress: min(0.92, max(0.20, mapped)),
                    statusMessage: L10n.format("compress.progress_pct", Int((rawProgress * 100).rounded())),
                    result: nil,
                    isCompleted: false
                )
            )
        }
        progressTimer.resume()

        exportSession.exportAsynchronously {
            progressTimer.cancel()

            queue.async {
                if control.isCancelled || exportSession.status == .cancelled {
                    try? FileManager.default.removeItem(at: outputURL)
                    continuation.finish(throwing: CancellationError())
                    return
                }

                if exportSession.status != .completed {
                    try? FileManager.default.removeItem(at: outputURL)

                    // Automatically fall back to a hardware preset without custom videoComposition if the asset rejects it.
                    if index + 1 < attempts.count {
                        runExportAttempt(
                            index: index + 1,
                            attempts: attempts,
                            avAsset: avAsset,
                            originalItem: originalItem,
                            originalAsset: originalAsset,
                            preset: preset,
                            control: control,
                            queue: queue,
                            continuation: continuation
                        )
                        return
                    }

                    let message = exportSession.error?.localizedDescription ?? L10n.tr("compress.error.export")
                    continuation.finish(throwing: VideoCompressionError.exportFailed(message))
                    return
                }

                defer {
                    try? FileManager.default.removeItem(at: outputURL)
                }

                continuation.yield(
                    VideoCompressionUpdate(
                        progress: 0.95,
                        statusMessage: L10n.tr("compress.saving_metadata"),
                        result: nil,
                        isCompleted: false
                    )
                )

                let compressedFileBytes = Self.measureFileSize(at: outputURL)

                do {
                    let savedAsset = try Self.saveCompressedVideoPreservingMetadata(
                        at: outputURL,
                        matching: originalAsset
                    )

                    let resourceBytes = Self.measureAssetResourcesBytes(for: savedAsset)
                    let verifiedBytes = resourceBytes > 0 ? resourceBytes : compressedFileBytes

                    let compressedItem = MediaItem(
                        id: savedAsset.localIdentifier,
                        asset: savedAsset,
                        kind: originalItem.kind,
                        fileSize: verifiedBytes,
                        isLocallyAvailable: true,
                        creationDate: savedAsset.creationDate ?? originalAsset.creationDate,
                        modificationDate: savedAsset.modificationDate,
                        pixelWidth: savedAsset.pixelWidth > 0 ? savedAsset.pixelWidth : originalItem.pixelWidth,
                        pixelHeight: savedAsset.pixelHeight > 0 ? savedAsset.pixelHeight : originalItem.pixelHeight,
                        duration: savedAsset.duration > 0 ? savedAsset.duration : originalItem.duration,
                        isFavorite: savedAsset.isFavorite,
                        resourceCount: 1
                    )

                    let result = VideoCompressionResult(
                        originalItem: originalItem,
                        compressedItem: compressedItem,
                        preset: preset,
                        originalBytes: originalItem.fileSize,
                        compressedBytes: verifiedBytes
                    )

                    continuation.yield(
                        VideoCompressionUpdate(
                            progress: 1.0,
                            statusMessage: L10n.tr("compress.completed_status"),
                            result: result,
                            isCompleted: true
                        )
                    )
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }

    // MARK: - Helpers

    private static func buildExportAttempts(
        for avAsset: AVAsset,
        videoTrack: AVAssetTrack?,
        preset: VideoCompressionPreset
    ) -> [ExportAttempt] {
        let compatible = Set(AVAssetExportSession.exportPresets(compatibleWith: avAsset))
        let isCompositeAsset = avAsset is AVComposition
        var attempts: [ExportAttempt] = []

        func appendIfCompatible(_ presetName: String, composition: AVMutableVideoComposition? = nil) {
            guard compatible.contains(presetName) else { return }
            attempts.append(ExportAttempt(presetName: presetName, videoComposition: composition))
        }

        switch preset {
        case .maxSavings720p:
            if !isCompositeAsset,
               compatible.contains(AVAssetExportPresetHEVCHighestQuality),
               let comp = makeScaledVideoComposition(for: avAsset, videoTrack: videoTrack, maxShortEdge: 720) {
                attempts.append(ExportAttempt(presetName: AVAssetExportPresetHEVCHighestQuality, videoComposition: comp))
            }
            appendIfCompatible(AVAssetExportPreset1280x720)
            appendIfCompatible(AVAssetExportPresetHEVC1920x1080)
            appendIfCompatible(AVAssetExportPresetMediumQuality)

        case .balanced1080p:
            appendIfCompatible(AVAssetExportPresetHEVC1920x1080)
            appendIfCompatible(AVAssetExportPreset1920x1080)
            appendIfCompatible(AVAssetExportPresetHEVCHighestQuality)
            appendIfCompatible(AVAssetExportPresetMediumQuality)

        case .highQualityHEVC:
            appendIfCompatible(AVAssetExportPresetHEVCHighestQuality)
            appendIfCompatible(AVAssetExportPresetHighestQuality)
        }

        if attempts.isEmpty, let first = compatible.first {
            attempts.append(ExportAttempt(presetName: first, videoComposition: nil))
        }
        return attempts
    }

    /// Creates an orientation-aware, aspect-preserving `AVMutableVideoComposition` capped at `maxShortEdge`
    /// with even pixel dimensions required by hardware H.265 encoders.
    private static func makeScaledVideoComposition(
        for avAsset: AVAsset,
        videoTrack: AVAssetTrack?,
        maxShortEdge: CGFloat
    ) -> AVMutableVideoComposition? {
        guard let track = videoTrack else { return nil }

        let naturalSize = track.naturalSize
        let preferredTransform = track.preferredTransform
        let transformedRect = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform)
        let orientedWidth = abs(transformedRect.width)
        let orientedHeight = abs(transformedRect.height)

        guard orientedWidth > 0, orientedHeight > 0 else { return nil }

        let shortEdge = min(orientedWidth, orientedHeight)
        let scale: CGFloat = shortEdge > maxShortEdge ? (maxShortEdge / shortEdge) : 1.0

        // Hardware HEVC encoders require even dimensions.
        let targetWidth = max(2, floor((orientedWidth * scale) / 2.0) * 2.0)
        let targetHeight = max(2, floor((orientedHeight * scale) / 2.0) * 2.0)

        let composition = AVMutableVideoComposition()
        composition.renderSize = CGSize(width: targetWidth, height: targetHeight)
        let nominalFPS = track.nominalFrameRate
        let clampedFPS = (nominalFPS > 0 && nominalFPS <= 60) ? Int32(nominalFPS.rounded()) : 30
        composition.frameDuration = CMTime(value: 1, timescale: max(1, clampedFPS))

        let instruction = AVMutableVideoCompositionInstruction()
        let trackDuration = track.timeRange.duration
        let effectiveDuration = (trackDuration.isValid && trackDuration.seconds > 0)
            ? trackDuration
            : avAsset.duration
        instruction.timeRange = CMTimeRange(start: .zero, duration: effectiveDuration)

        let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
        let normalizeOrigin = CGAffineTransform(
            translationX: -transformedRect.origin.x,
            y: -transformedRect.origin.y
        )
        let finalTransform = preferredTransform
            .concatenating(normalizeOrigin)
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
        layerInstruction.setTransform(finalTransform, at: .zero)

        instruction.layerInstructions = [layerInstruction]
        composition.instructions = [instruction]
        return composition
    }

    private static func saveCompressedVideoPreservingMetadata(
        at outputURL: URL,
        matching originalAsset: PHAsset
    ) throws -> PHAsset {
        var placeholderID: String?

        try PHPhotoLibrary.shared().performChangesAndWait {
            if let request = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: outputURL) {
                request.creationDate = originalAsset.creationDate
                request.location = originalAsset.location
                request.isFavorite = originalAsset.isFavorite
                placeholderID = request.placeholderForCreatedAsset?.localIdentifier
            }
        }

        guard let createdID = placeholderID,
              let savedAsset = PHAsset.fetchAssets(withLocalIdentifiers: [createdID], options: nil).firstObject else {
            throw VideoCompressionError.saveVerificationFailed
        }

        return savedAsset
    }

    private static func measureFileSize(at url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values?.fileSize ?? 0)
    }

    private static func measureAssetResourcesBytes(for asset: PHAsset) -> Int64 {
        let resources = PHAssetResource.assetResources(for: asset)
        var total: Int64 = 0
        let selector = NSSelectorFromString("fileSize")
        for resource in resources {
            if resource.responds(to: selector),
               let number = resource.value(forKey: "fileSize") as? NSNumber {
                total += max(0, number.int64Value)
            }
        }
        return total
    }
}

private final class CompressionControlBox: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var requestID: PHImageRequestID = PHInvalidImageRequestID
    private var exportSession: AVAssetExportSession?
    private var tempURL: URL?

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func setRequestID(_ id: PHImageRequestID) {
        lock.lock()
        requestID = id
        lock.unlock()
    }

    func clearRequestID() {
        lock.lock()
        requestID = PHInvalidImageRequestID
        lock.unlock()
    }

    func setExport(session: AVAssetExportSession, tempURL: URL) {
        lock.lock()
        exportSession = session
        self.tempURL = tempURL
        lock.unlock()
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let reqID = requestID
        let session = exportSession
        let url = tempURL
        lock.unlock()

        if reqID != PHInvalidImageRequestID {
            PHImageManager.default().cancelImageRequest(reqID)
        }
        session?.cancelExport()
        if let url = url {
            try? FileManager.default.removeItem(at: url)
        }
    }
}

private extension PHAsset {
    var isLocallyAvailableCompat: Bool {
        let resources = PHAssetResource.assetResources(for: self)
        let selector = NSSelectorFromString("locallyAvailable")
        for resource in resources where resource.type == .video || resource.type == .fullSizeVideo {
            if resource.responds(to: selector),
               let local = resource.value(forKey: "locallyAvailable") as? Bool {
                return local
            }
        }
        return true
    }
}
