import Foundation

/// Identifies what subset of scanned media the Swipe Triage session is reviewing.
enum SwipeSessionFilter: Equatable, Hashable {
    case biggestVideos
    case month(MonthStorageSummary)
    case screenshots
    case onThisDay(month: Int, day: Int)
    case allMedia

    static func onThisDay(referenceDate: Date = Date(), calendar: Calendar = .current) -> SwipeSessionFilter {
        let components = calendar.dateComponents([.month, .day], from: referenceDate)
        return .onThisDay(month: components.month ?? 1, day: components.day ?? 1)
    }

    /// Stable key used to persist reviewed item IDs per session across app launches.
    var sessionStorageKey: String {
        switch self {
        case .biggestVideos:
            return "biggest_videos"
        case .month(let summary):
            return summary.id
        case .screenshots:
            return "screenshots"
        case .onThisDay(let month, let day):
            return "on_this_day_\(month)_\(day)"
        case .allMedia:
            return "all_media"
        }
    }

    var title: String {
        switch self {
        case .biggestVideos:
            return L10n.tr("swipe.session.biggest_videos")
        case .month(let summary):
            return summary.title
        case .screenshots:
            return L10n.tr("swipe.session.screenshots")
        case .onThisDay:
            return L10n.tr("swipe.session.on_this_day")
        case .allMedia:
            return L10n.tr("swipe.session.all_media")
        }
    }

    var headerSummaryTitle: String {
        switch self {
        case .month(let summary):
            return "\(summary.title) • \(summary.formattedSize)"
        default:
            return title
        }
    }

    var systemImageName: String {
        switch self {
        case .biggestVideos:
            return "video.fill"
        case .month:
            return "calendar"
        case .screenshots:
            return "camera.viewfinder"
        case .onThisDay:
            return "clock.arrow.circlepath"
        case .allMedia:
            return "rectangle.stack.fill"
        }
    }

    /// Filters and orders candidate items largest-first for high-impact cleanup.
    func matchingItems(
        from items: [MediaItem],
        referenceYear: Int? = nil,
        calendar: Calendar = .current
    ) -> [MediaItem] {
        let bigVideoThreshold = Int64(50 * SizeFilter.bytesPerMB)
        let currentYear = referenceYear ?? calendar.component(.year, from: Date())

        let filtered: [MediaItem] = items.filter { item in
            switch self {
            case .biggestVideos:
                return item.kind == .video && item.fileSize > bigVideoThreshold
            case .month(let summary):
                guard let date = item.creationDate else { return false }
                return date >= summary.startDate && date <= summary.endDate
            case .screenshots:
                return item.kind == .screenshot || item.kind == .screenRecording
            case .onThisDay(let targetMonth, let targetDay):
                guard let date = item.creationDate else { return false }
                let components = calendar.dateComponents([.year, .month, .day], from: date)
                guard let year = components.year else { return false }
                return year < currentYear && components.month == targetMonth && components.day == targetDay
            case .allMedia:
                return true
            }
        }

        return filtered.sorted { lhs, rhs in
            if lhs.fileSize != rhs.fileSize {
                return lhs.fileSize > rhs.fileSize
            }
            return (lhs.creationDate ?? .distantPast) > (rhs.creationDate ?? .distantPast)
        }
    }
}

/// Records one reversible triage decision so multi-step Undo restores both progress and Review Basket state.
struct SwipeDecision: Equatable {
    let sessionKey: String
    let itemID: String
    let markedForDeletion: Bool
}

/// Persists already-reviewed item IDs per Swipe session in `UserDefaults` so users can resume weeks or months later.
final class SwipeProgressStore {
    private static let defaultsKey = "swipeReviewedItemIDsBySession_v1"

    private let userDefaults: UserDefaults
    private var cache: [String: Set<String>]

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        if let stored = userDefaults.dictionary(forKey: Self.defaultsKey) as? [String: [String]] {
            self.cache = stored.mapValues { Set($0) }
        } else {
            self.cache = [:]
        }
    }

    func allReviewedSets() -> [String: Set<String>] {
        cache
    }

    func reviewedIDs(for sessionKey: String) -> Set<String> {
        cache[sessionKey] ?? []
    }

    func markReviewed(_ itemID: String, for sessionKey: String) {
        var set = cache[sessionKey] ?? []
        let inserted = set.insert(itemID).inserted
        guard inserted else { return }
        cache[sessionKey] = set
        persist()
    }

    func unmarkReviewed(_ itemID: String, for sessionKey: String) {
        guard var set = cache[sessionKey], set.remove(itemID) != nil else { return }
        if set.isEmpty {
            cache.removeValue(forKey: sessionKey)
        } else {
            cache[sessionKey] = set
        }
        persist()
    }

    func resetSession(for sessionKey: String) {
        guard cache.removeValue(forKey: sessionKey) != nil else { return }
        persist()
    }

    func pruneIDs(_ deletedIDs: Set<String>) {
        guard !deletedIDs.isEmpty else { return }
        var didChange = false
        for (key, ids) in cache {
            let remaining = ids.subtracting(deletedIDs)
            if remaining.count != ids.count {
                didChange = true
                if remaining.isEmpty {
                    cache.removeValue(forKey: key)
                } else {
                    cache[key] = remaining
                }
            }
        }
        if didChange {
            persist()
        }
    }

    private func persist() {
        let serialized = cache.mapValues { Array($0) }
        userDefaults.set(serialized, forKey: Self.defaultsKey)
    }
}
