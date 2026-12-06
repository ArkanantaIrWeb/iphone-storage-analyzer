import Foundation

/// Controls how tightly Vision feature-print distances group visually similar photos.
enum SimilaritySensitivity: String, CaseIterable, Identifiable, Equatable, Codable {
    case strict
    case similar

    var id: String { rawValue }

    var title: String {
        switch self {
        case .strict:
            return L10n.tr("similar.sensitivity.strict")
        case .similar:
            return L10n.tr("similar.sensitivity.similar")
        }
    }

    var description: String {
        switch self {
        case .strict:
            return L10n.tr("similar.sensitivity.strict_desc")
        case .similar:
            return L10n.tr("similar.sensitivity.similar_desc")
        }
    }

    /// Maximum `VNFeaturePrintObservation` distance threshold (`Revision 1`).
    var maxDistanceThreshold: Float {
        switch self {
        case .strict:
            return 0.50
        case .similar:
            return 0.82
        }
    }
}

/// Pairwise similarity measurement stored so sensitivity toggles re-cluster instantaneously without re-scanning.
struct SimilarityEdge: Codable, Equatable, Hashable {
    let lhsID: String
    let rhsID: String
    let distance: Float
}

/// One cluster of similar/duplicate photos with an automatically chosen "Pilihan Terbaik".
struct SimilarPhotoGroup: Identifiable, Equatable {
    let id: String
    let items: [MediaItem]
    let bestItemID: String
    let averageDate: Date?

    var bestItem: MediaItem? {
        items.first { $0.id == bestItemID }
    }

    func reclaimableBytes(keeping keptID: String) -> Int64 {
        items.reduce(into: Int64(0)) { total, item in
            if item.id != keptID {
                total += item.fileSize
            }
        }
    }

    var defaultReclaimableBytes: Int64 {
        reclaimableBytes(keeping: bestItemID)
    }

    var formattedDefaultReclaimableSize: String {
        MediaSizeFormatter.string(fromByteCount: defaultReclaimableBytes)
    }
}

/// Result returned by cache hydration or on-device Vision/sharpness scan.
struct SimilarAnalysisResult: Equatable {
    let similarGroups: [SimilarPhotoGroup]
    let blurryItems: [MediaItem]
    let edges: [SimilarityEdge]
    let sharpnessScoresByID: [String: Double]
    let analyzedPhotoIDs: Set<String>

    var totalGroupReclaimableBytes: Int64 {
        similarGroups.reduce(into: Int64(0)) { $0 += $1.defaultReclaimableBytes }
    }

    var totalBlurryBytes: Int64 {
        blurryItems.reduce(into: Int64(0)) { $0 += $1.fileSize }
    }

    var duplicateItemCount: Int {
        similarGroups.reduce(into: 0) { $0 += max(0, $1.items.count - 1) }
    }

    var totalReclaimableBytes: Int64 {
        totalGroupReclaimableBytes + totalBlurryBytes
    }

    var formattedTotalReclaimableSize: String {
        MediaSizeFormatter.string(fromByteCount: totalReclaimableBytes)
    }
}

/// Incremental progress & completion snapshot emitted during on-device Vision analysis.
struct SimilarAnalysisUpdate: Equatable {
    let processedCount: Int
    let totalCount: Int
    let statusMessage: String
    let result: SimilarAnalysisResult?
    let isCompleted: Bool
}

// MARK: - Windowed Clustering & Auto Best-Shot Selection

enum SimilarClusteringEngine {
    static let defaultTemporalWindowSeconds: TimeInterval = 120
    static let blurrySharpnessThreshold: Double = 55.0

    /// Eligible items for visual similarity clustering (photos, Live Photos, and screenshots).
    static func eligibleSimilarityItems(from items: [MediaItem]) -> [MediaItem] {
        items.filter {
            $0.kind == .photo || $0.kind == .livePhoto || $0.kind == .screenshot
        }
    }

    /// Eligible items for blurry photo detection (camera/Live Photos, excluding UI screenshots).
    static func eligibleBlurryItems(from items: [MediaItem]) -> [MediaItem] {
        items.filter {
            $0.kind == .photo || $0.kind == .livePhoto
        }
    }

    /// Builds bounded candidate pairs in O(N) average time using:
    /// 1) Chronological temporal sliding window (default 120s)
    /// 2) Exact matching `(pixelWidth, pixelHeight)` buckets (bounded by file-size neighbors to avoid O(N²)).
    static func buildCandidatePairs(
        from items: [MediaItem],
        temporalWindowSeconds: TimeInterval = defaultTemporalWindowSeconds
    ) -> [(lhsID: String, rhsID: String)] {
        guard items.count >= 2 else { return [] }

        var pairKeys = Set<String>()
        var pairs: [(lhsID: String, rhsID: String)] = []

        func appendPair(_ a: String, _ b: String) {
            guard a != b else { return }
            let lo = a < b ? a : b
            let hi = a < b ? b : a
            let key = "\(lo)|\(hi)"
            guard pairKeys.insert(key).inserted else { return }
            pairs.append((lo, hi))
        }

        // Pass 1: Temporal sliding window for burst/sequential shots.
        let dated = items
            .filter { $0.creationDate != nil }
            .sorted { ($0.creationDate ?? .distantPast) < ($1.creationDate ?? .distantPast) }

        let maxTemporalLookahead = 28
        for i in 0..<dated.count {
            guard let dateI = dated[i].creationDate else { continue }
            var j = i + 1
            var steps = 0
            while j < dated.count && steps < maxTemporalLookahead {
                guard let dateJ = dated[j].creationDate else { break }
                if dateJ.timeIntervalSince(dateI) > temporalWindowSeconds {
                    break
                }
                appendPair(dated[i].id, dated[j].id)
                j += 1
                steps += 1
            }
        }

        // Pass 2: Exact matching pixel dimensions (especially duplicate downloads & screenshots).
        struct PixelSizeKey: Hashable {
            let width: Int
            let height: Int
        }

        var sizeBuckets: [PixelSizeKey: [MediaItem]] = [:]
        for item in items where item.pixelWidth > 0 && item.pixelHeight > 0 {
            sizeBuckets[PixelSizeKey(width: item.pixelWidth, height: item.pixelHeight), default: []].append(item)
        }

        for (_, bucket) in sizeBuckets where bucket.count >= 2 {
            if bucket.count <= 24 {
                for i in 0..<bucket.count {
                    for j in (i + 1)..<bucket.count {
                        appendPair(bucket[i].id, bucket[j].id)
                    }
                }
            } else {
                // Sort large exact-dimension buckets by fileSize so duplicate/similar-encoded files sit next to each other.
                let sortedBySize = bucket.sorted {
                    if $0.fileSize != $1.fileSize {
                        return $0.fileSize < $1.fileSize
                    }
                    return $0.id < $1.id
                }
                let maxSizeNeighbors = 16
                for i in 0..<sortedBySize.count {
                    let upper = min(sortedBySize.count, i + 1 + maxSizeNeighbors)
                    for j in (i + 1)..<upper {
                        appendPair(sortedBySize[i].id, sortedBySize[j].id)
                    }
                }
            }
        }

        return pairs
    }

    /// Groups items into connected components using Union-Find on filtered similarity edges
    /// and selects one "Pilihan Terbaik" per cluster.
    static func buildAnalysisResult(
        eligibleItems: [MediaItem],
        edges: [SimilarityEdge],
        sharpnessScoresByID: [String: Double],
        blurryIDs: Set<String>,
        analyzedPhotoIDs: Set<String>,
        sensitivity: SimilaritySensitivity
    ) -> SimilarAnalysisResult {
        let itemByID = Dictionary(uniqueKeysWithValues: eligibleItems.map { ($0.id, $0) })
        let threshold = sensitivity.maxDistanceThreshold

        // Disjoint-set union over items that have qualifying edges.
        var parent: [String: String] = [:]

        func find(_ id: String) -> String {
            var current = id
            while let next = parent[current], next != current {
                current = next
            }
            var walk = id
            while let next = parent[walk], next != current {
                parent[walk] = current
                walk = next
            }
            return current
        }

        func union(_ a: String, _ b: String) {
            if parent[a] == nil { parent[a] = a }
            if parent[b] == nil { parent[b] = b }
            let rootA = find(a)
            let rootB = find(b)
            if rootA != rootB {
                parent[rootB] = rootA
            }
        }

        for edge in edges where edge.distance <= threshold {
            guard itemByID[edge.lhsID] != nil, itemByID[edge.rhsID] != nil else { continue }
            union(edge.lhsID, edge.rhsID)
        }

        var clustersByRoot: [String: [MediaItem]] = [:]
        for id in parent.keys {
            guard let item = itemByID[id] else { continue }
            clustersByRoot[find(id), default: []].append(item)
        }

        let groups: [SimilarPhotoGroup] = clustersByRoot.values.compactMap { members in
            guard members.count >= 2 else { return nil }
            let best = selectBestShot(in: members, sharpnessByID: sharpnessScoresByID)

            // Order strip with "Terbaik" first, followed by remaining candidates newest/largest first.
            let orderedMembers = members.sorted { lhs, rhs in
                if lhs.id == best.id { return true }
                if rhs.id == best.id { return false }
                let lDate = lhs.creationDate ?? .distantPast
                let rDate = rhs.creationDate ?? .distantPast
                if lDate != rDate { return lDate > rDate }
                return lhs.fileSize > rhs.fileSize
            }

            let anchorID = members.map(\.id).min() ?? best.id
            let firstDate = orderedMembers.compactMap(\.creationDate).max()
            return SimilarPhotoGroup(
                id: "group-\(anchorID)-\(sensitivity.rawValue)",
                items: orderedMembers,
                bestItemID: best.id,
                averageDate: firstDate
            )
        }
        .sorted { lhs, rhs in
            if lhs.defaultReclaimableBytes != rhs.defaultReclaimableBytes {
                return lhs.defaultReclaimableBytes > rhs.defaultReclaimableBytes
            }
            return (lhs.averageDate ?? .distantPast) > (rhs.averageDate ?? .distantPast)
        }

        let blurryEligible = eligibleBlurryItems(from: eligibleItems)
        let blurry = blurryEligible
            .filter { blurryIDs.contains($0.id) }
            .sorted { lhs, rhs in
                let lSharp = sharpnessScoresByID[lhs.id] ?? .greatestFiniteMagnitude
                let rSharp = sharpnessScoresByID[rhs.id] ?? .greatestFiniteMagnitude
                if abs(lSharp - rSharp) > 1.0 {
                    return lSharp < rSharp
                }
                return lhs.fileSize > rhs.fileSize
            }

        return SimilarAnalysisResult(
            similarGroups: groups,
            blurryItems: blurry,
            edges: edges,
            sharpnessScoresByID: sharpnessScoresByID,
            analyzedPhotoIDs: analyzedPhotoIDs
        )
    }

    /// Selects the single best shot prioritizing:
    /// 1) `isFavorite`
    /// 2) Sharpest focus score (when meaningfully sharper > 12%)
    /// 3) Highest pixel resolution (`pixelWidth * pixelHeight`)
    /// 4) Live Photo presence (`.livePhoto`)
    /// 5) Largest file size / newest creation date tie-breaker.
    static func selectBestShot(
        in items: [MediaItem],
        sharpnessByID: [String: Double]
    ) -> MediaItem {
        precondition(!items.isEmpty, "Cluster must contain at least one item.")
        return items.max { lhs, rhs in
            isBetterShot(rhs, than: lhs, sharpnessByID: sharpnessByID)
        } ?? items[0]
    }

    private static func isBetterShot(
        _ candidate: MediaItem,
        than baseline: MediaItem,
        sharpnessByID: [String: Double]
    ) -> Bool {
        if candidate.isFavorite != baseline.isFavorite {
            return candidate.isFavorite
        }

        let candidateTier = Int((sharpnessByID[candidate.id] ?? 0) / 25.0)
        let baselineTier = Int((sharpnessByID[baseline.id] ?? 0) / 25.0)
        if candidateTier != baselineTier {
            return candidateTier > baselineTier
        }

        let candidatePixels = Int64(candidate.pixelWidth) * Int64(candidate.pixelHeight)
        let baselinePixels = Int64(baseline.pixelWidth) * Int64(baseline.pixelHeight)
        if candidatePixels != baselinePixels {
            return candidatePixels > baselinePixels
        }

        let candidateIsLive = (candidate.kind == .livePhoto)
        let baselineIsLive = (baseline.kind == .livePhoto)
        if candidateIsLive != baselineIsLive {
            return candidateIsLive
        }

        if candidate.fileSize != baseline.fileSize {
            return candidate.fileSize > baseline.fileSize
        }

        return (candidate.creationDate ?? .distantPast) > (baseline.creationDate ?? .distantPast)
    }
}

// MARK: - Persistent Binary Plist Cache

struct CachedSimilarSnapshot: Codable, Equatable {
    let version: Int
    let analyzedPhotoIDs: [String]
    let edges: [SimilarityEdge]
    let sharpnessScoresByID: [String: Double]
    let blurryIDs: [String]
}

final class SimilarAnalysisCache: @unchecked Sendable {
    static let currentVersion = 1

    private let cacheURL: URL?
    private let ioQueue = DispatchQueue(label: "com.storageanalyzer.similarcache.io", qos: .utility)

    init(cacheURL: URL?) {
        self.cacheURL = cacheURL
    }

    convenience init(fileManager: FileManager = .default, fileName: String = "similar_media_cache_v1.plist") {
        let url = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent(fileName)
        self.init(cacheURL: url)
    }

    func loadSnapshot() -> CachedSimilarSnapshot? {
        ioQueue.sync {
            guard let cacheURL = cacheURL,
                  let data = try? Data(contentsOf: cacheURL) else {
                return nil
            }
            let decoder = PropertyListDecoder()
            guard let snapshot = try? decoder.decode(CachedSimilarSnapshot.self, from: data),
                  snapshot.version == Self.currentVersion else {
                return nil
            }
            return snapshot
        }
    }

    func saveSnapshot(_ snapshot: CachedSimilarSnapshot) {
        guard let cacheURL = cacheURL else { return }
        ioQueue.async {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            guard let data = try? encoder.encode(snapshot) else { return }
            try? data.write(to: cacheURL, options: .atomic)
        }
    }

    func clearCache() {
        guard let cacheURL = cacheURL else { return }
        ioQueue.async {
            try? FileManager.default.removeItem(at: cacheURL)
        }
    }
}
