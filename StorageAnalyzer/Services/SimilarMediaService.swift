import CoreGraphics
import Foundation
import Photos
import UIKit
import Vision

/// Protocol abstracting on-device duplicate/similar and blurry photo detection for clean MVVM testing.
protocol SimilarMediaAnalyzing: AnyObject {
    func loadCachedAnalysis(for items: [MediaItem], sensitivity: SimilaritySensitivity) async -> SimilarAnalysisResult?
    func analyzeLibrary(
        items: [MediaItem],
        sensitivity: SimilaritySensitivity,
        ignoreCache: Bool
    ) -> AsyncThrowingStream<SimilarAnalysisUpdate, Error>
    func clearCache()
}

/// Pure image-sharpness evaluator using grayscale 2D Laplacian energy + strong-edge fraction.
/// Works 100% on-device on small downscaled buffers so genuine bokeh portraits aren't falsely flagged.
enum ImageSharpnessEvaluator {
    static func computeSharpnessScore(for cgImage: CGImage) -> Double {
        let size = 84
        var pixels = [UInt8](repeating: 0, count: size * size)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue)

        let rendered: Bool = pixels.withUnsafeMutableBytes { rawBuffer in
            guard let baseAddress = rawBuffer.baseAddress,
                  let context = CGContext(
                    data: baseAddress,
                    width: size,
                    height: size,
                    bitsPerComponent: 8,
                    bytesPerRow: size,
                    space: colorSpace,
                    bitmapInfo: bitmapInfo.rawValue
                  ) else {
                return false
            }
            context.interpolationQuality = .medium
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))
            return true
        }

        guard rendered else { return 0 }

        var sumL: Int64 = 0
        var sumL2: Int64 = 0
        var strongEdgeCount = 0
        let interiorWidth = size - 2
        let totalInterior = interiorWidth * interiorWidth

        pixels.withUnsafeBufferPointer { buf in
            for y in 1..<(size - 1) {
                let row = y * size
                let prevRow = (y - 1) * size
                let nextRow = (y + 1) * size
                for x in 1..<(size - 1) {
                    let center = Int(buf[row + x])
                    let lap = 4 * center
                        - Int(buf[prevRow + x])
                        - Int(buf[nextRow + x])
                        - Int(buf[row + x - 1])
                        - Int(buf[row + x + 1])
                    sumL += Int64(lap)
                    sumL2 += Int64(lap * lap)
                    if abs(lap) >= 48 {
                        strongEdgeCount += 1
                    }
                }
            }
        }

        let countDouble = Double(totalInterior)
        let mean = Double(sumL) / countDouble
        let variance = max(0, (Double(sumL2) / countDouble) - (mean * mean))
        let strongEdgeFraction = Double(strongEdgeCount) / countDouble

        // Combine global Laplacian variance with local crisp-edge bonus so sharp subjects with bokeh pass cleanly.
        return variance + (strongEdgeFraction * 1200.0)
    }
}

/// 100% on-device `Vision` (`VNGenerateImageFeaturePrintRequest` Revision 1) + sharpness analyzer
/// with windowed clustering and persistent disk caching.
final class SimilarMediaService: SimilarMediaAnalyzing {
    private let cache: SimilarAnalysisCache
    private let analysisQueue = DispatchQueue(
        label: "com.storageanalyzer.similar.analysis",
        qos: .userInitiated
    )

    init(cache: SimilarAnalysisCache = SimilarAnalysisCache()) {
        self.cache = cache
    }

    func clearCache() {
        cache.clearCache()
    }

    func loadCachedAnalysis(
        for items: [MediaItem],
        sensitivity: SimilaritySensitivity
    ) async -> SimilarAnalysisResult? {
        let eligible = SimilarClusteringEngine.eligibleSimilarityItems(from: items)
        let eligibleIDs = Set(eligible.map(\.id))
        let diskCache = cache

        return await withCheckedContinuation { continuation in
            analysisQueue.async {
                guard let snapshot = diskCache.loadSnapshot(),
                      !eligibleIDs.isEmpty,
                      eligibleIDs.isSubset(of: Set(snapshot.analyzedPhotoIDs)) else {
                    continuation.resume(returning: nil)
                    return
                }

                let result = SimilarClusteringEngine.buildAnalysisResult(
                    eligibleItems: eligible,
                    edges: snapshot.edges,
                    sharpnessScoresByID: snapshot.sharpnessScoresByID,
                    blurryIDs: Set(snapshot.blurryIDs),
                    analyzedPhotoIDs: Set(snapshot.analyzedPhotoIDs),
                    sensitivity: sensitivity
                )
                continuation.resume(returning: result)
            }
        }
    }

    func analyzeLibrary(
        items: [MediaItem],
        sensitivity: SimilaritySensitivity,
        ignoreCache: Bool = false
    ) -> AsyncThrowingStream<SimilarAnalysisUpdate, Error> {
        let diskCache = cache
        let queue = analysisQueue

        return AsyncThrowingStream { continuation in
            let flag = CancellationFlag()
            continuation.onTermination = { @Sendable _ in
                flag.cancel()
            }

            queue.async {
                let eligible = SimilarClusteringEngine.eligibleSimilarityItems(from: items)
                let eligibleIDs = Set(eligible.map(\.id))

                if !ignoreCache,
                   let snapshot = diskCache.loadSnapshot(),
                   !eligibleIDs.isEmpty,
                   eligibleIDs.isSubset(of: Set(snapshot.analyzedPhotoIDs)) {
                    let cachedResult = SimilarClusteringEngine.buildAnalysisResult(
                        eligibleItems: eligible,
                        edges: snapshot.edges,
                        sharpnessScoresByID: snapshot.sharpnessScoresByID,
                        blurryIDs: Set(snapshot.blurryIDs),
                        analyzedPhotoIDs: Set(snapshot.analyzedPhotoIDs),
                        sensitivity: sensitivity
                    )
                    continuation.yield(
                        SimilarAnalysisUpdate(
                            processedCount: eligible.count,
                            totalCount: eligible.count,
                            statusMessage: L10n.tr("similar.status.cached"),
                            result: cachedResult,
                            isCompleted: true
                        )
                    )
                    continuation.finish()
                    return
                }

                if eligible.isEmpty {
                    let emptyResult = SimilarAnalysisResult(
                        similarGroups: [],
                        blurryItems: [],
                        edges: [],
                        sharpnessScoresByID: [:],
                        analyzedPhotoIDs: []
                    )
                    continuation.yield(
                        SimilarAnalysisUpdate(
                            processedCount: 0,
                            totalCount: 0,
                            statusMessage: L10n.tr("action.done"),
                            result: emptyResult,
                            isCompleted: true
                        )
                    )
                    continuation.finish()
                    return
                }

                let existingSnapshot = ignoreCache ? nil : diskCache.loadSnapshot()
                var sharpnessScoresByID: [String: Double] = existingSnapshot?.sharpnessScoresByID ?? [:]
                var blurryIDs: Set<String> = Set(existingSnapshot?.blurryIDs ?? [])

                // Preserve valid cached edges for photos that remain, though new photos still evaluate pairs.
                var discoveredEdgesByKey: [String: SimilarityEdge] = [:]
                if let existingEdges = existingSnapshot?.edges {
                    for edge in existingEdges {
                        if eligibleIDs.contains(edge.lhsID) && eligibleIDs.contains(edge.rhsID) {
                            let key = "\(edge.lhsID)|\(edge.rhsID)"
                            discoveredEdgesByKey[key] = edge
                        }
                    }
                }

                let candidatePairs = SimilarClusteringEngine.buildCandidatePairs(from: eligible)
                var adjacency: [String: [String]] = [:]
                var remainingDegree: [String: Int] = [:]

                for (lhs, rhs) in candidatePairs {
                    let edgeKey = "\(lhs)|\(rhs)"
                    if discoveredEdgesByKey[edgeKey] != nil {
                        continue
                    }
                    adjacency[lhs, default: []].append(rhs)
                    adjacency[rhs, default: []].append(lhs)
                    remainingDegree[lhs, default: 0] += 1
                    remainingDegree[rhs, default: 0] += 1
                }

                let blurryEligibleIDs = Set(SimilarClusteringEngine.eligibleBlurryItems(from: eligible).map(\.id))

                // Chronological order keeps temporal neighbors close so feature prints evict from RAM quickly.
                let orderedItems = eligible.sorted {
                    ($0.creationDate ?? .distantPast) < ($1.creationDate ?? .distantPast)
                }

                let itemsNeedingWork = orderedItems.filter { item in
                    let needsVision = (remainingDegree[item.id] ?? 0) > 0
                    let needsSharpness = blurryEligibleIDs.contains(item.id) && sharpnessScoresByID[item.id] == nil
                    return needsVision || needsSharpness
                }

                let assetLookup = Self.resolveAssetsInBatches(for: itemsNeedingWork)

                let totalToProcess = itemsNeedingWork.count
                continuation.yield(
                    SimilarAnalysisUpdate(
                        processedCount: 0,
                        totalCount: totalToProcess,
                        statusMessage: L10n.tr("similar.status.analyzing"),
                        result: nil,
                        isCompleted: false
                    )
                )

                let imageManager = PHImageManager.default()
                let requestOptions = PHImageRequestOptions()
                requestOptions.deliveryMode = .highQualityFormat
                requestOptions.resizeMode = .fast
                requestOptions.isSynchronous = true
                requestOptions.isNetworkAccessAllowed = false

                let targetSize = CGSize(width: 288, height: 288)
                let maxStoredDistanceThreshold = SimilaritySensitivity.similar.maxDistanceThreshold

                var featurePrintsByID: [String: VNFeaturePrintObservation] = [:]
                var processed = 0
                var lastEmitTime = CFAbsoluteTimeGetCurrent()

                for item in itemsNeedingWork {
                    if flag.isCancelled {
                        continuation.finish()
                        return
                    }

                    autoreleasepool {
                        func releaseUnprocessedNeighbors(for itemID: String) {
                            if let neighbors = adjacency[itemID] {
                                for neighborID in neighbors {
                                    if featurePrintsByID[neighborID] != nil,
                                       let rem = remainingDegree[neighborID] {
                                        let updated = rem - 1
                                        remainingDegree[neighborID] = updated
                                        if updated <= 0 {
                                            featurePrintsByID.removeValue(forKey: neighborID)
                                        }
                                    }
                                }
                            }
                            remainingDegree[itemID] = 0
                        }

                        guard let asset = assetLookup[item.id] else {
                            // Clear remaining references cleanly so partner observations don't leak.
                            releaseUnprocessedNeighbors(for: item.id)
                            return
                        }

                        var decodedCGImage: CGImage?
                        imageManager.requestImage(
                            for: asset,
                            targetSize: targetSize,
                            contentMode: .aspectFill,
                            options: requestOptions
                        ) { image, _ in
                            decodedCGImage = image?.cgImage
                        }

                        guard let cgImage = decodedCGImage else {
                            releaseUnprocessedNeighbors(for: item.id)
                            return
                        }

                        if blurryEligibleIDs.contains(item.id) && sharpnessScoresByID[item.id] == nil {
                            let score = ImageSharpnessEvaluator.computeSharpnessScore(for: cgImage)
                            sharpnessScoresByID[item.id] = score
                            if score < SimilarClusteringEngine.blurrySharpnessThreshold {
                                blurryIDs.insert(item.id)
                            }
                        }

                        let degree = remainingDegree[item.id] ?? 0
                        if degree > 0 {
                            let request = VNGenerateImageFeaturePrintRequest()
                            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                            do {
                                try handler.perform([request])
                                if let observation = request.results?.first as? VNFeaturePrintObservation {
                                    featurePrintsByID[item.id] = observation

                                    if let neighbors = adjacency[item.id] {
                                        for neighborID in neighbors {
                                            guard let neighborObs = featurePrintsByID[neighborID] else { continue }
                                            var distance: Float = .greatestFiniteMagnitude
                                            do {
                                                try observation.computeDistance(&distance, to: neighborObs)
                                                if distance <= maxStoredDistanceThreshold {
                                                    let lo = item.id < neighborID ? item.id : neighborID
                                                    let hi = item.id < neighborID ? neighborID : item.id
                                                    let edgeKey = "\(lo)|\(hi)"
                                                    discoveredEdgesByKey[edgeKey] = SimilarityEdge(
                                                        lhsID: lo,
                                                        rhsID: hi,
                                                        distance: distance
                                                    )
                                                }
                                            } catch {
                                                // Skip incompatible observation pair safely.
                                            }

                                            let nextSelfRem = (remainingDegree[item.id] ?? 1) - 1
                                            remainingDegree[item.id] = nextSelfRem

                                            let nextNeighborRem = (remainingDegree[neighborID] ?? 1) - 1
                                            remainingDegree[neighborID] = nextNeighborRem
                                            if nextNeighborRem <= 0 {
                                                featurePrintsByID.removeValue(forKey: neighborID)
                                            }
                                        }
                                    }

                                    if (remainingDegree[item.id] ?? 0) <= 0 {
                                        featurePrintsByID.removeValue(forKey: item.id)
                                    }
                                } else {
                                    releaseUnprocessedNeighbors(for: item.id)
                                }
                            } catch {
                                releaseUnprocessedNeighbors(for: item.id)
                            }
                        }
                    }

                    processed += 1
                    let now = CFAbsoluteTimeGetCurrent()
                    if now - lastEmitTime >= 0.18 || processed == totalToProcess {
                        lastEmitTime = now
                        continuation.yield(
                            SimilarAnalysisUpdate(
                                processedCount: processed,
                                totalCount: totalToProcess,
                                statusMessage: L10n.format("similar.status.analyzing_count", processed, totalToProcess),
                                result: nil,
                                isCompleted: false
                            )
                        )
                    }
                }

                if flag.isCancelled {
                    continuation.finish()
                    return
                }

                let finalEdges = Array(discoveredEdgesByKey.values)
                let cleanSharpness = sharpnessScoresByID.filter { eligibleIDs.contains($0.key) }
                let cleanBlurry = blurryIDs.intersection(eligibleIDs)

                let snapshot = CachedSimilarSnapshot(
                    version: SimilarAnalysisCache.currentVersion,
                    analyzedPhotoIDs: Array(eligibleIDs),
                    edges: finalEdges,
                    sharpnessScoresByID: cleanSharpness,
                    blurryIDs: Array(cleanBlurry)
                )
                diskCache.saveSnapshot(snapshot)

                let result = SimilarClusteringEngine.buildAnalysisResult(
                    eligibleItems: eligible,
                    edges: finalEdges,
                    sharpnessScoresByID: cleanSharpness,
                    blurryIDs: cleanBlurry,
                    analyzedPhotoIDs: eligibleIDs,
                    sensitivity: sensitivity
                )

                continuation.yield(
                    SimilarAnalysisUpdate(
                        processedCount: totalToProcess,
                        totalCount: totalToProcess,
                        statusMessage: L10n.tr("action.done"),
                        result: result,
                        isCompleted: true
                    )
                )
                continuation.finish()
            }
        }
    }

    private static func resolveAssetsInBatches(for items: [MediaItem]) -> [String: PHAsset] {
        var lookup: [String: PHAsset] = [:]
        lookup.reserveCapacity(items.count)

        var missingIDs: [String] = []
        missingIDs.reserveCapacity(items.count)

        for item in items {
            if let asset = item.asset {
                lookup[item.id] = asset
            } else {
                missingIDs.append(item.id)
            }
        }

        let batchSize = 250
        var start = 0
        while start < missingIDs.count {
            let end = min(missingIDs.count, start + batchSize)
            let batch = Array(missingIDs[start..<end])
            let fetched = PHAsset.fetchAssets(withLocalIdentifiers: batch, options: nil)
            fetched.enumerateObjects { asset, _, _ in
                lookup[asset.localIdentifier] = asset
            }
            start = end
        }

        return lookup
    }
}

private final class CancellationFlag: @unchecked Sendable {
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
