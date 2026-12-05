import Foundation

/// Compact on-device cache of `PHAssetResource` inspection results keyed by `PHAsset.localIdentifier`.
/// Enables near-instant warm scans and seamless resume if a large-library scan is interrupted.
struct CachedAssetInspection: Codable {
    let modificationTimestamp: TimeInterval?
    let fileSize: Int64
    let isLocallyAvailable: Bool
    let resourceCount: Int
}

final class ScanMetadataCache {
    private let cacheURL: URL?
    private let ioQueue = DispatchQueue(label: "com.storageanalyzer.metadatacache.io", qos: .utility)

    init(fileManager: FileManager = .default) {
        if let cachesDir = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first {
            self.cacheURL = cachesDir.appendingPathComponent("scan_metadata_cache_v1.plist")
        } else {
            self.cacheURL = nil
        }
    }

    func load() -> [String: CachedAssetInspection] {
        guard let cacheURL = cacheURL,
              let data = try? Data(contentsOf: cacheURL) else {
            return [:]
        }
        let decoder = PropertyListDecoder()
        return (try? decoder.decode([String: CachedAssetInspection].self, from: data)) ?? [:]
    }

    func save(_ entries: [String: CachedAssetInspection]) {
        guard let cacheURL = cacheURL else { return }
        let snapshot = entries
        ioQueue.async {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            guard let data = try? encoder.encode(snapshot) else { return }
            try? data.write(to: cacheURL, options: .atomic)
        }
    }

    func removeEntries(for ids: Set<String>) {
        guard !ids.isEmpty, let cacheURL = cacheURL else { return }
        ioQueue.async {
            guard let data = try? Data(contentsOf: cacheURL),
                  var entries = try? PropertyListDecoder().decode([String: CachedAssetInspection].self, from: data) else {
                return
            }
            var changed = false
            for id in ids {
                if entries.removeValue(forKey: id) != nil {
                    changed = true
                }
            }
            guard changed else { return }
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            if let updatedData = try? encoder.encode(entries) {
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
