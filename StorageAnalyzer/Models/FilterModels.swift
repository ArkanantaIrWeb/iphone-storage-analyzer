import Foundation

/// Controls how scanned media items are grouped chronologically.
enum TimeGroupingMode: String, CaseIterable, Identifiable, Equatable {
    case allDates
    case byMonth
    case byDay

    var id: String { rawValue }

    var title: String {
        switch self {
        case .allDates:
            return L10n.tr("time.all_dates")
        case .byMonth:
            return L10n.tr("time.by_month")
        case .byDay:
            return L10n.tr("time.by_day")
        }
    }
}

/// Inclusive calendar-day date range filter.
struct DateRangeFilter: Equatable, Hashable {
    var startDate: Date
    var endDate: Date

    func normalizedBounds(calendar: Calendar = .current) -> ClosedRange<Date> {
        let earlier = min(startDate, endDate)
        let later = max(startDate, endDate)
        let start = calendar.startOfDay(for: earlier)
        let endStart = calendar.startOfDay(for: later)
        let end = calendar.date(byAdding: DateComponents(day: 1, second: -1), to: endStart) ?? later
        return start...end
    }

    func contains(_ date: Date?, calendar: Calendar = .current) -> Bool {
        guard let date = date else { return false }
        return normalizedBounds(calendar: calendar).contains(date)
    }

    var compactTitle: String {
        let earlier = min(startDate, endDate)
        let later = max(startDate, endDate)
        let formatter = Self.makeShortFormatter()
        return "\(formatter.string(from: earlier)) – \(formatter.string(from: later))"
    }

    private static func makeShortFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = L10n.effectiveLocale
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        return formatter
    }
}

/// File-size filter presets plus a custom min/max megabyte range.
enum SizeFilter: Equatable, Hashable {
    case all
    case over10MB
    case over50MB
    case over100MB
    case over500MB
    case over1GB
    case custom(minMB: Double?, maxMB: Double?)

    static let bytesPerMB: Double = 1_000_000
    static let bytesPerGB: Double = 1_000_000_000

    static var presets: [SizeFilter] {
        [.all, .over10MB, .over50MB, .over100MB, .over500MB, .over1GB]
    }

    var isActive: Bool {
        switch self {
        case .all:
            return false
        case .custom(let minMB, let maxMB):
            return minMB != nil || maxMB != nil
        default:
            return true
        }
    }

    var chipTitle: String {
        switch self {
        case .all:
            return L10n.tr("size.all")
        case .over10MB:
            return L10n.tr("size.over_10mb")
        case .over50MB:
            return L10n.tr("size.over_50mb")
        case .over100MB:
            return L10n.tr("size.over_100mb")
        case .over500MB:
            return L10n.tr("size.over_500mb")
        case .over1GB:
            return L10n.tr("size.over_1gb")
        case .custom(let minMB, let maxMB):
            switch (minMB, maxMB) {
            case let (min?, max?):
                return L10n.format("size.range_mb", Self.formatMB(min), Self.formatMB(max))
            case let (min?, nil):
                return L10n.format("size.min_mb", Self.formatMB(min))
            case let (nil, max?):
                return L10n.format("size.max_mb", Self.formatMB(max))
            case (nil, nil):
                return L10n.tr("size.custom")
            }
        }
    }

    func matches(_ fileSize: Int64) -> Bool {
        switch self {
        case .all:
            return true
        case .over10MB:
            return fileSize > Int64(10 * Self.bytesPerMB)
        case .over50MB:
            return fileSize > Int64(50 * Self.bytesPerMB)
        case .over100MB:
            return fileSize > Int64(100 * Self.bytesPerMB)
        case .over500MB:
            return fileSize > Int64(500 * Self.bytesPerMB)
        case .over1GB:
            return fileSize > Int64(Self.bytesPerGB)
        case .custom(let minMB, let maxMB):
            let minBytes = minMB.map { Int64(($0 * Self.bytesPerMB).rounded()) }
            let maxBytes = maxMB.map { Int64(($0 * Self.bytesPerMB).rounded()) }
            if let minBytes = minBytes, fileSize < minBytes {
                return false
            }
            if let maxBytes = maxBytes, fileSize > maxBytes {
                return false
            }
            return true
        }
    }

    private static func formatMB(_ value: Double) -> String {
        if value.truncatingRemainder(dividingBy: 1) == 0 {
            return String(Int(value))
        }
        return String(format: "%.1f", value)
    }
}

/// Filters media items by their detected PhotoKit subtype.
enum MediaTypeFilter: String, CaseIterable, Identifiable, Equatable {
    case all
    case videos
    case photos
    case screenshots
    case screenRecordings
    case screenshotsAndRecordings
    case livePhotos

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all:
            return L10n.tr("media.all")
        case .videos:
            return L10n.tr("media.videos")
        case .photos:
            return L10n.tr("media.photos")
        case .screenshots:
            return L10n.tr("media.screenshots")
        case .screenRecordings:
            return L10n.tr("media.screen_recordings")
        case .screenshotsAndRecordings:
            return L10n.tr("media.screenshots_and_recordings")
        case .livePhotos:
            return L10n.tr("media.live_photos")
        }
    }

    var systemImageName: String {
        switch self {
        case .all:
            return "square.stack"
        case .videos:
            return "video"
        case .photos:
            return "photo"
        case .screenshots:
            return "camera.viewfinder"
        case .screenRecordings:
            return "record.circle"
        case .screenshotsAndRecordings:
            return "camera.viewfinder"
        case .livePhotos:
            return "livephoto"
        }
    }

    func matches(_ item: MediaItem) -> Bool {
        switch self {
        case .all:
            return true
        case .videos:
            return item.kind == .video
        case .photos:
            return item.kind == .photo
        case .screenshots:
            return item.kind == .screenshot
        case .screenRecordings:
            return item.kind == .screenRecording
        case .screenshotsAndRecordings:
            return item.kind == .screenshot || item.kind == .screenRecording
        case .livePhotos:
            return item.kind == .livePhoto
        }
    }
}

/// Controls whether iCloud-offloaded items are included alongside locally stored items.
enum StorageLocationFilter: String, CaseIterable, Identifiable, Equatable {
    case includeICloud
    case localOnly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .includeICloud:
            return L10n.tr("storage.include_icloud")
        case .localOnly:
            return L10n.tr("storage.local_only")
        }
    }

    var systemImageName: String {
        switch self {
        case .includeICloud:
            return "icloud"
        case .localOnly:
            return "internaldrive"
        }
    }

    func matches(_ item: MediaItem) -> Bool {
        switch self {
        case .includeICloud:
            return true
        case .localOnly:
            return item.isLocallyAvailable
        }
    }
}

/// Sorting modes for filtered media items.
enum MediaSortOrder: String, CaseIterable, Identifiable, Equatable {
    case largestFirst
    case smallestFirst
    case newestFirst
    case oldestFirst

    var id: String { rawValue }

    var title: String {
        switch self {
        case .largestFirst:
            return L10n.tr("sort.largest")
        case .smallestFirst:
            return L10n.tr("sort.smallest")
        case .newestFirst:
            return L10n.tr("sort.newest")
        case .oldestFirst:
            return L10n.tr("sort.oldest")
        }
    }
}

/// Switches between thumbnail grid and detailed metadata list.
enum GalleryDisplayMode: String, CaseIterable, Identifiable, Equatable {
    case grid
    case list

    var id: String { rawValue }

    var title: String {
        switch self {
        case .grid:
            return L10n.tr("display.grid")
        case .list:
            return L10n.tr("display.list")
        }
    }

    var systemImageName: String {
        switch self {
        case .grid:
            return "square.grid.3x3"
        case .list:
            return "list.bullet"
        }
    }
}

/// Represents a chronological section (Month or Day) with aggregated storage stats.
struct MediaSection: Identifiable, Equatable {
    let id: String
    let title: String
    let items: [MediaItem]
    let totalBytes: Int64
    private let indexByID: [String: Int]

    init(id: String, title: String, items: [MediaItem], totalBytes: Int64) {
        self.id = id
        self.title = title
        self.items = items
        self.totalBytes = totalBytes

        var map: [String: Int] = [:]
        map.reserveCapacity(items.count)
        for (idx, item) in items.enumerated() {
            map[item.id] = idx
        }
        self.indexByID = map
    }

    var formattedTotalSize: String {
        MediaSizeFormatter.string(fromByteCount: totalBytes)
    }

    var itemIDs: Set<String> {
        Set(items.map(\.id))
    }

    func index(of item: MediaItem) -> Int? {
        indexByID[item.id]
    }

    static func == (lhs: MediaSection, rhs: MediaSection) -> Bool {
        lhs.id == rhs.id &&
        lhs.title == rhs.title &&
        lhs.totalBytes == rhs.totalBytes &&
        lhs.items == rhs.items
    }
}

/// Represents one category slice inside the segmented iPhone Storage header bar.
struct StorageSegment: Identifiable, Equatable {
    let kind: MediaKind
    let bytes: Int64
    let count: Int
    let fraction: Double

    var id: MediaKind { kind }

    var formattedSize: String {
        MediaSizeFormatter.string(fromByteCount: bytes)
    }
}

/// Aggregated monthly storage entry for the Dashboard Cockpit "Berdasarkan Bulan" section.
struct MonthStorageSummary: Identifiable, Equatable, Hashable {
    let id: String
    let title: String
    let startDate: Date
    let endDate: Date
    let itemCount: Int
    let totalBytes: Int64

    var formattedSize: String {
        MediaSizeFormatter.string(fromByteCount: totalBytes)
    }
}

/// Live counts and sizes powering the Dashboard "Pembersihan Cepat" rows.
struct QuickCleanupStats: Equatable {
    static let compressibleVideoThresholdBytes = Int64(30 * SizeFilter.bytesPerMB)

    let bigVideoCount: Int
    let bigVideoBytes: Int64
    let screenshotAndRecordingCount: Int
    let screenshotAndRecordingBytes: Int64
    let compressibleVideoCount: Int
    let compressibleVideoBytes: Int64
    let totalReclaimableEstimateBytes: Int64

    static let empty = QuickCleanupStats(
        bigVideoCount: 0,
        bigVideoBytes: 0,
        screenshotAndRecordingCount: 0,
        screenshotAndRecordingBytes: 0,
        compressibleVideoCount: 0,
        compressibleVideoBytes: 0,
        totalReclaimableEstimateBytes: 0
    )

    var formattedBigVideoSize: String {
        MediaSizeFormatter.string(fromByteCount: bigVideoBytes)
    }

    var formattedScreenshotAndRecordingSize: String {
        MediaSizeFormatter.string(fromByteCount: screenshotAndRecordingBytes)
    }

    var formattedCompressibleVideoSize: String {
        MediaSizeFormatter.string(fromByteCount: compressibleVideoBytes)
    }

    var formattedReclaimableEstimate: String {
        MediaSizeFormatter.string(fromByteCount: totalReclaimableEstimateBytes)
    }
}

/// Pure, testable multi-dimensional filtering, sorting, and grouping engine.
struct FilterCriteria: Equatable {
    var timeGroupingMode: TimeGroupingMode = .allDates
    var dateRange: DateRangeFilter?
    var sizeFilter: SizeFilter = .all
    var mediaType: MediaTypeFilter = .all
    var storageLocation: StorageLocationFilter = .includeICloud
    var sortOrder: MediaSortOrder = .largestFirst

    var hasActiveFilters: Bool {
        dateRange != nil ||
        sizeFilter.isActive ||
        mediaType != .all ||
        storageLocation != .includeICloud
    }

    func apply(to sourceItems: [MediaItem], calendar: Calendar = .current) -> [MediaItem] {
        let filtered = sourceItems.filter { item in
            guard mediaType.matches(item) else { return false }
            guard storageLocation.matches(item) else { return false }
            guard sizeFilter.matches(item.fileSize) else { return false }
            if let dateRange = dateRange, !dateRange.contains(item.creationDate, calendar: calendar) {
                return false
            }
            return true
        }

        return sort(filtered)
    }

    func buildSections(from sortedItems: [MediaItem], calendar: Calendar = .current) -> [MediaSection] {
        guard timeGroupingMode != .allDates else {
            let total = sortedItems.reduce(into: Int64(0)) { $0 += $1.fileSize }
            return [
                MediaSection(
                    id: "all",
                    title: L10n.tr("media.all_media"),
                    items: sortedItems,
                    totalBytes: total
                )
            ]
        }

        var buckets: [Date: [MediaItem]] = [:]
        var unknownDateItems: [MediaItem] = []

        for item in sortedItems {
            guard let date = item.creationDate else {
                unknownDateItems.append(item)
                continue
            }
            let keyDate: Date
            switch timeGroupingMode {
            case .byMonth:
                let components = calendar.dateComponents([.year, .month], from: date)
                keyDate = calendar.date(from: components) ?? calendar.startOfDay(for: date)
            case .byDay:
                keyDate = calendar.startOfDay(for: date)
            case .allDates:
                keyDate = date
            }
            buckets[keyDate, default: []].append(item)
        }

        let ascendingSections = (sortOrder == .oldestFirst)
        let sortedKeys = buckets.keys.sorted { lhs, rhs in
            ascendingSections ? lhs < rhs : lhs > rhs
        }

        let monthFormatter = Self.makeMonthFormatter()
        let dayFormatter = Self.makeDayFormatter()
        var sections: [MediaSection] = sortedKeys.map { keyDate in
            let groupItems = buckets[keyDate] ?? []
            let totalBytes = groupItems.reduce(into: Int64(0)) { $0 += $1.fileSize }
            let title: String
            let idPrefix: String
            switch timeGroupingMode {
            case .byMonth:
                title = monthFormatter.string(from: keyDate)
                idPrefix = "month"
            case .byDay:
                title = dayFormatter.string(from: keyDate)
                idPrefix = "day"
            case .allDates:
                title = L10n.tr("media.all_media")
                idPrefix = "all"
            }
            return MediaSection(
                id: "\(idPrefix)-\(Int(keyDate.timeIntervalSince1970))",
                title: title,
                items: groupItems,
                totalBytes: totalBytes
            )
        }

        if !unknownDateItems.isEmpty {
            let totalBytes = unknownDateItems.reduce(into: Int64(0)) { $0 += $1.fileSize }
            sections.append(
                MediaSection(
                    id: "unknown-date",
                    title: L10n.tr("media.unknown_date"),
                    items: unknownDateItems,
                    totalBytes: totalBytes
                )
            )
        }

        return sections
    }

    static func storageSegments(from items: [MediaItem]) -> [StorageSegment] {
        var bytesByKind: [MediaKind: Int64] = [:]
        var countByKind: [MediaKind: Int] = [:]
        var grandTotal: Int64 = 0

        for item in items {
            bytesByKind[item.kind, default: 0] += item.fileSize
            countByKind[item.kind, default: 0] += 1
            grandTotal += item.fileSize
        }

        let displayOrder: [MediaKind] = [.video, .photo, .livePhoto, .screenshot, .screenRecording]
        return displayOrder.compactMap { kind in
            let count = countByKind[kind, default: 0]
            let bytes = bytesByKind[kind, default: 0]
            guard count > 0 else { return nil }
            let fraction = grandTotal > 0 ? Double(bytes) / Double(grandTotal) : 0
            return StorageSegment(kind: kind, bytes: bytes, count: count, fraction: fraction)
        }
    }

    static func quickCleanupStats(from items: [MediaItem]) -> QuickCleanupStats {
        let bigVideoThreshold = Int64(50 * SizeFilter.bytesPerMB)
        let compressibleThreshold = QuickCleanupStats.compressibleVideoThresholdBytes
        var bigVideoCount = 0
        var bigVideoBytes: Int64 = 0
        var srCount = 0
        var srBytes: Int64 = 0
        var compCount = 0
        var compBytes: Int64 = 0

        for item in items {
            if item.kind == .video && item.fileSize > bigVideoThreshold {
                bigVideoCount += 1
                bigVideoBytes += item.fileSize
            }
            if (item.kind == .video || item.kind == .screenRecording) && item.fileSize > compressibleThreshold {
                compCount += 1
                compBytes += item.fileSize
            }
            if item.kind == .screenshot || item.kind == .screenRecording {
                srCount += 1
                srBytes += item.fileSize
            }
        }

        return QuickCleanupStats(
            bigVideoCount: bigVideoCount,
            bigVideoBytes: bigVideoBytes,
            screenshotAndRecordingCount: srCount,
            screenshotAndRecordingBytes: srBytes,
            compressibleVideoCount: compCount,
            compressibleVideoBytes: compBytes,
            totalReclaimableEstimateBytes: bigVideoBytes + srBytes
        )
    }

    static func allMonthsBySize(
        from items: [MediaItem],
        calendar: Calendar = .current
    ) -> [MonthStorageSummary] {
        topHeaviestMonths(from: items, limit: Int.max, calendar: calendar)
    }

    static func topHeaviestMonths(
        from items: [MediaItem],
        limit: Int = 3,
        calendar: Calendar = .current
    ) -> [MonthStorageSummary] {
        var buckets: [Date: (count: Int, bytes: Int64)] = [:]

        for item in items {
            guard let date = item.creationDate else { continue }
            let components = calendar.dateComponents([.year, .month], from: date)
            guard let monthStart = calendar.date(from: components) else { continue }
            let existing = buckets[monthStart] ?? (0, 0)
            buckets[monthStart] = (existing.count + 1, existing.bytes + item.fileSize)
        }

        let sorted = buckets.sorted { lhs, rhs in
            if lhs.value.bytes != rhs.value.bytes {
                return lhs.value.bytes > rhs.value.bytes
            }
            return lhs.key > rhs.key
        }

        let monthFormatter = makeMonthFormatter()
        return sorted.prefix(limit).map { monthStart, stats in
            let monthEnd = calendar.date(byAdding: DateComponents(month: 1, second: -1), to: monthStart) ?? monthStart
            return MonthStorageSummary(
                id: "month-\(Int(monthStart.timeIntervalSince1970))",
                title: monthFormatter.string(from: monthStart),
                startDate: monthStart,
                endDate: monthEnd,
                itemCount: stats.count,
                totalBytes: stats.bytes
            )
        }
    }

    private func sort(_ items: [MediaItem]) -> [MediaItem] {
        items.sorted { lhs, rhs in
            switch sortOrder {
            case .largestFirst:
                if lhs.fileSize != rhs.fileSize {
                    return lhs.fileSize > rhs.fileSize
                }
                return (lhs.creationDate ?? .distantPast) > (rhs.creationDate ?? .distantPast)
            case .smallestFirst:
                if lhs.fileSize != rhs.fileSize {
                    return lhs.fileSize < rhs.fileSize
                }
                return (lhs.creationDate ?? .distantPast) > (rhs.creationDate ?? .distantPast)
            case .newestFirst:
                let lDate = lhs.creationDate ?? .distantPast
                let rDate = rhs.creationDate ?? .distantPast
                if lDate != rDate {
                    return lDate > rDate
                }
                return lhs.fileSize > rhs.fileSize
            case .oldestFirst:
                let lDate = lhs.creationDate ?? .distantFuture
                let rDate = rhs.creationDate ?? .distantFuture
                if lDate != rDate {
                    return lDate < rDate
                }
                return lhs.fileSize > rhs.fileSize
            }
        }
    }

    private static func makeMonthFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = L10n.effectiveLocale
        formatter.setLocalizedDateFormatFromTemplate("MMMM yyyy")
        return formatter
    }

    private static func makeDayFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = L10n.effectiveLocale
        formatter.dateStyle = .long
        formatter.timeStyle = .none
        return formatter
    }
}
