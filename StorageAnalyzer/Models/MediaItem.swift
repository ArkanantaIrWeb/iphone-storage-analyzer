import Foundation
import Photos

/// Categorizes PhotoKit assets into storage-relevant media subtypes.
enum MediaKind: String, CaseIterable, Identifiable, Hashable, Sendable {
    case photo
    case livePhoto
    case screenshot
    case video
    case screenRecording

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .photo:
            return L10n.tr("media.photo")
        case .livePhoto:
            return L10n.tr("media.live_photo")
        case .screenshot:
            return L10n.tr("media.screenshot")
        case .video:
            return L10n.tr("media.video")
        case .screenRecording:
            return L10n.tr("media.screen_recording")
        }
    }

    var pluralDisplayName: String {
        switch self {
        case .photo:
            return L10n.tr("media.photos")
        case .livePhoto:
            return L10n.tr("media.live_photos")
        case .screenshot:
            return L10n.tr("media.screenshots")
        case .video:
            return L10n.tr("media.videos")
        case .screenRecording:
            return L10n.tr("media.screen_recordings")
        }
    }

    var systemImageName: String {
        switch self {
        case .photo:
            return "photo"
        case .livePhoto:
            return "livephoto"
        case .screenshot:
            return "camera.viewfinder"
        case .video:
            return "video"
        case .screenRecording:
            return "record.circle"
        }
    }

    /// Classifies a `PHAsset` using PhotoKit media type, subtypes, and the system Screen Recordings smart album.
    static func classify(
        asset: PHAsset,
        screenRecordingIdentifiers: Set<String>
    ) -> MediaKind {
        switch asset.mediaType {
        case .video:
            if screenRecordingIdentifiers.contains(asset.localIdentifier) {
                return .screenRecording
            }
            return .video
        case .image:
            if asset.mediaSubtypes.contains(.photoScreenshot) {
                return .screenshot
            }
            if asset.mediaSubtypes.contains(.photoLive) {
                return .livePhoto
            }
            return .photo
        default:
            return .photo
        }
    }
}

/// Lightweight, UI-ready representation of a scanned PhotoKit asset and its combined resource size.
struct MediaItem: Identifiable, Hashable {
    let id: String
    let asset: PHAsset?
    let kind: MediaKind
    let fileSize: Int64
    let isLocallyAvailable: Bool
    let creationDate: Date?
    let modificationDate: Date?
    let pixelWidth: Int
    let pixelHeight: Int
    let duration: TimeInterval
    let isFavorite: Bool
    let resourceCount: Int

    init(
        id: String,
        asset: PHAsset? = nil,
        kind: MediaKind,
        fileSize: Int64,
        isLocallyAvailable: Bool,
        creationDate: Date? = nil,
        modificationDate: Date? = nil,
        pixelWidth: Int = 0,
        pixelHeight: Int = 0,
        duration: TimeInterval = 0,
        isFavorite: Bool = false,
        resourceCount: Int = 1
    ) {
        self.id = id
        self.asset = asset
        self.kind = kind
        self.fileSize = fileSize
        self.isLocallyAvailable = isLocallyAvailable
        self.creationDate = creationDate
        self.modificationDate = modificationDate
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.duration = duration
        self.isFavorite = isFavorite
        self.resourceCount = resourceCount
    }

    /// Human-readable file size formatted using decimal/file units matching iOS Storage.
    var formattedFileSize: String {
        MediaSizeFormatter.string(fromByteCount: fileSize)
    }

    /// Exact grouped byte count string (e.g., "428,412,928 bytes").
    var formattedExactBytes: String {
        MediaSizeFormatter.exactBytesString(fromByteCount: fileSize)
    }

    /// Formatted dimensions string (e.g., "4032 × 3024").
    var formattedDimensions: String {
        guard pixelWidth > 0, pixelHeight > 0 else { return "" }
        return "\(pixelWidth) × \(pixelHeight)"
    }

    /// Formatted duration for video and screen recording items.
    var formattedDuration: String? {
        guard duration > 0, (kind == .video || kind == .screenRecording) else { return nil }
        let totalSeconds = Int(duration.rounded())
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    static func == (lhs: MediaItem, rhs: MediaItem) -> Bool {
        lhs.id == rhs.id &&
        lhs.kind == rhs.kind &&
        lhs.fileSize == rhs.fileSize &&
        lhs.isLocallyAvailable == rhs.isLocallyAvailable &&
        lhs.modificationDate == rhs.modificationDate &&
        lhs.isFavorite == rhs.isFavorite
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(kind)
        hasher.combine(fileSize)
        hasher.combine(isLocallyAvailable)
        hasher.combine(modificationDate)
        hasher.combine(isFavorite)
    }
}

/// Detailed metadata inspected on demand for the full-screen quick preview modal.
struct MediaInspectionMetadata: Equatable {
    let fileName: String
    let frameRate: Float?

    var formattedFrameRate: String? {
        guard let frameRate = frameRate, frameRate > 0 else { return nil }
        let rounded = (frameRate * 10).rounded() / 10
        if rounded.truncatingRemainder(dividingBy: 1) == 0 {
            return L10n.format("format.frame_rate_int", Int(rounded))
        }
        return L10n.format("format.frame_rate_dec", rounded)
    }
}

/// Snapshot emitted during and upon completion of a library scan.
struct LibraryScanSnapshot {
    let items: [MediaItem]
    let scannedCount: Int
    let totalCount: Int
    let totalBytes: Int64
    let localBytes: Int64
    let isCompleted: Bool
    let includesItemList: Bool
    let statusMessage: String?

    init(
        items: [MediaItem],
        scannedCount: Int,
        totalCount: Int,
        totalBytes: Int64,
        localBytes: Int64,
        isCompleted: Bool,
        includesItemList: Bool = true,
        statusMessage: String? = nil
    ) {
        self.items = items
        self.scannedCount = scannedCount
        self.totalCount = totalCount
        self.totalBytes = totalBytes
        self.localBytes = localBytes
        self.isCompleted = isCompleted
        self.includesItemList = includesItemList
        self.statusMessage = statusMessage
    }

    var progress: Double {
        guard totalCount > 0 else {
            return isCompleted ? 1.0 : 0.0
        }
        return min(max(Double(scannedCount) / Double(totalCount), 0.0), 1.0)
    }
}

/// Shared thread-safe byte count formatter configured for iOS storage presentation.
enum MediaSizeFormatter {
    private static let lock = NSLock()
    private static let formatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useBytes, .useKB, .useMB, .useGB, .useTB]
        formatter.isAdaptive = true
        return formatter
    }()

    private static var decimalFormattersByLocale: [String: NumberFormatter] = [:]

    static func string(fromByteCount bytes: Int64) -> String {
        let clamped = max(0, bytes)
        lock.lock()
        let result = formatter.string(fromByteCount: clamped)
        lock.unlock()
        return result
    }

    static func exactBytesString(fromByteCount bytes: Int64) -> String {
        let clamped = max(0, bytes)
        let locale = L10n.effectiveLocale
        lock.lock()
        let activeFormatter: NumberFormatter
        if let cached = decimalFormattersByLocale[locale.identifier] {
            activeFormatter = cached
        } else {
            let created = NumberFormatter()
            created.numberStyle = .decimal
            created.locale = locale
            decimalFormattersByLocale[locale.identifier] = created
            activeFormatter = created
        }
        let formatted = activeFormatter.string(from: NSNumber(value: clamped)) ?? "\(clamped)"
        lock.unlock()
        return L10n.format("size.exact_bytes", formatted)
    }
}
