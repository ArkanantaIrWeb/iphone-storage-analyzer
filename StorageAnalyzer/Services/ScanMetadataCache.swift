import Foundation

/// Full lightweight snapshot of a scanned `MediaItem` persisted on disk for instant (< 0.2s) cold-start hydration.
struct CachedMediaRecord: Codable, Equatable {
    let id: String
    let kindRawValue: String
    let fileSize: Int64
    let isLocallyAvailable: Bool
    let creationTimestamp: TimeInterval?
    let modificationTimestamp: TimeInterval?
    let pixelWidth: Int
    let pixelHeight: Int
    let duration: TimeInterval
    let isFavorite: Bool
    let resourceCount: Int
    let lastAvailabilityCheckTimestamp: TimeInterval

    init(
        id: String,
        kindRawValue: String,
        fileSize: Int64,
        isLocallyAvailable: Bool,
        creationTimestamp: TimeInterval?,
        modificationTimestamp: TimeInterval?,
        pixelWidth: Int,
        pixelHeight: Int,
        duration: TimeInterval,
        isFavorite: Bool,
        resourceCount: Int,
        lastAvailabilityCheckTimestamp: TimeInterval
    ) {
        self.id = id
        self.kindRawValue = kindRawValue
        self.fileSize = fileSize
        self.isLocallyAvailable = isLocallyAvailable
        self.creationTimestamp = creationTimestamp
        self.modificationTimestamp = modificationTimestamp
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.duration = duration
        self.isFavorite = isFavorite
        self.resourceCount = resourceCount
        self.lastAvailabilityCheckTimestamp = lastAvailabilityCheckTimestamp
    }

    init(from item: MediaItem, lastAvailabilityCheckTimestamp: TimeInterval) {
        self.id = item.id
        self.kindRawValue = item.kind.rawValue
        self.fileSize = item.fileSize
        self.isLocallyAvailable = item.isLocallyAvailable
        self.creationTimestamp = item.creationDate?.timeIntervalSince1970
        self.modificationTimestamp = item.modificationDate?.timeIntervalSince1970
        self.pixelWidth = item.pixelWidth
        self.pixelHeight = item.pixelHeight
        self.duration = item.duration
        self.isFavorite = item.isFavorite
        self.resourceCount = item.resourceCount
        self.lastAvailabilityCheckTimestamp = lastAvailabilityCheckTimestamp
    }

    func toMediaItem() -> MediaItem {
        MediaItem(
            id: id,
            asset: nil,
            kind: MediaKind(rawValue: kindRawValue) ?? .photo,
            fileSize: fileSize,
            isLocallyAvailable: isLocallyAvailable,
            creationDate: creationTimestamp.map { Date(timeIntervalSince1970: $0) },
            modificationDate: modificationTimestamp.map { Date(timeIntervalSince1970: $0) },
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            duration: duration,
            isFavorite: isFavorite,
            resourceCount: resourceCount
        )
    }
}

private struct CachedLibrarySnapshot: Codable {
    let version: Int
    let records: [CachedMediaRecord]
}

/// Binary property-list disk cache enabling instant cold-start hydration and incremental delta sync.
final class ScanMetadataCache: @unchecked Sendable {
    static let currentVersion = 2

    private let cacheURL: URL?
    private let ioQueue = DispatchQueue(label: "com.storageanalyzer.metadatacache.io", qos: .utility)

    init(cacheURL: URL?) {
        self.cacheURL = cacheURL
    }

    convenience init(fileManager: FileManager = .default, fileName: String = "scan_metadata_cache_v2.plist") {
        let url = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent(fileName)
        self.init(cacheURL: url)
    }

    func loadOrderedRecords() -> [CachedMediaRecord] {
        ioQueue.sync {
            guard let cacheURL = cacheURL,
                  let data = try? Data(contentsOf: cacheURL) else {
                return []
            }
            let decoder = PropertyListDecoder()
            guard let snapshot = try? decoder.decode(CachedLibrarySnapshot.self, from: data),
                  snapshot.version == Self.currentVersion else {
                return []
            }
            return snapshot.records
        }
    }

    func loadDictionary() -> [String: CachedMediaRecord] {
        let records = loadOrderedRecords()
        var map: [String: CachedMediaRecord] = [:]
        map.reserveCapacity(records.count)
        for record in records {
            map[record.id] = record
        }
        return map
    }

    func saveOrderedRecords(_ records: [CachedMediaRecord]) {
        guard let cacheURL = cacheURL else { return }
        let snapshot = CachedLibrarySnapshot(version: Self.currentVersion, records: records)
        ioQueue.async {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            guard let data = try? encoder.encode(snapshot) else { return }
            try? data.write(to: cacheURL, options: .atomic)
        }
    }

    func upsertRecord(_ record: CachedMediaRecord) {
        guard let cacheURL = cacheURL else { return }
        ioQueue.async {
            var records: [CachedMediaRecord] = []
            if let data = try? Data(contentsOf: cacheURL),
               let snapshot = try? PropertyListDecoder().decode(CachedLibrarySnapshot.self, from: data),
               snapshot.version == Self.currentVersion {
                records = snapshot.records
            }
            if let existingIndex = records.firstIndex(where: { $0.id == record.id }) {
                records[existingIndex] = record
            } else {
                records.insert(record, at: 0)
            }
            let updated = CachedLibrarySnapshot(version: Self.currentVersion, records: records)
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            if let updatedData = try? encoder.encode(updated) {
                try? updatedData.write(to: cacheURL, options: .atomic)
            }
        }
    }

    func removeRecords(for ids: Set<String>) {
        guard !ids.isEmpty, let cacheURL = cacheURL else { return }
        ioQueue.async {
            guard let data = try? Data(contentsOf: cacheURL),
                  let snapshot = try? PropertyListDecoder().decode(CachedLibrarySnapshot.self, from: data),
                  snapshot.version == Self.currentVersion else {
                return
            }
            let remaining = snapshot.records.filter { !ids.contains($0.id) }
            guard remaining.count != snapshot.records.count else { return }

            let updated = CachedLibrarySnapshot(version: Self.currentVersion, records: remaining)
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            if let updatedData = try? encoder.encode(updated) {
                try? updatedData.write(to: cacheURL, options: .atomic)
            }
        }
    }

    func clear() {
        guard let cacheURL = cacheURL else { return }
        ioQueue.sync {
            try? FileManager.default.removeItem(at: cacheURL)
        }
    }
}
