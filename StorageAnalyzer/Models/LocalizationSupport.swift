import Foundation

private final class LocalizationBundleToken {}

/// User-selectable app display language persisted in `UserDefaults`.
enum AppLanguage: String, CaseIterable, Identifiable, Equatable {
    case system
    case indonesian
    case english

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system:
            return L10n.tr("language.system")
        case .indonesian:
            return "Bahasa Indonesia"
        case .english:
            return "English"
        }
    }
}

/// Thread-safe localization resolver supporting live in-app switching between System, Indonesian (`id.lproj`),
/// and English (`en.lproj`) across Views, Models, ViewModels, Services, and unit tests.
enum L10n {
    static let storageKey = "preferredAppLanguage_v1"

    private static let lock = NSLock()
    private static let baseBundle = Bundle(for: LocalizationBundleToken.self)
    private static var dateFormatterCache: [String: DateFormatter] = [:]
    private static var cachedLanguage: AppLanguage = {
        let raw = UserDefaults.standard.string(forKey: storageKey) ?? AppLanguage.system.rawValue
        return AppLanguage(rawValue: raw) ?? .system
    }()

    static var currentLanguage: AppLanguage {
        lock.lock()
        defer { lock.unlock() }
        return cachedLanguage
    }

    static func setLanguage(_ language: AppLanguage, userDefaults: UserDefaults = .standard) {
        lock.lock()
        cachedLanguage = language
        lock.unlock()
        userDefaults.set(language.rawValue, forKey: storageKey)
    }

    static var effectiveBundle: Bundle {
        let lang = currentLanguage
        let code: String?
        switch lang {
        case .system:
            code = nil
        case .indonesian:
            code = "id"
        case .english:
            code = "en"
        }

        if let code = code,
           let path = baseBundle.path(forResource: code, ofType: "lproj"),
           let subBundle = Bundle(path: path) {
            return subBundle
        }
        return baseBundle
    }

    static var effectiveLocale: Locale {
        switch currentLanguage {
        case .system:
            return .current
        case .indonesian:
            return Locale(identifier: "id_ID")
        case .english:
            return Locale(identifier: "en_US")
        }
    }

    static func tr(_ key: String) -> String {
        NSLocalizedString(key, tableName: nil, bundle: effectiveBundle, value: key, comment: "")
    }

    static func format(_ key: String, _ arguments: CVarArg...) -> String {
        let pattern = tr(key)
        return String(format: pattern, locale: effectiveLocale, arguments: arguments)
    }

    static func formatDate(
        _ date: Date,
        dateStyle: DateFormatter.Style = .medium,
        timeStyle: DateFormatter.Style = .none
    ) -> String {
        let locale = effectiveLocale
        let key = "s|\(locale.identifier)|\(dateStyle.rawValue)|\(timeStyle.rawValue)"
        lock.lock()
        let formatter: DateFormatter
        if let existing = dateFormatterCache[key] {
            formatter = existing
        } else {
            let created = DateFormatter()
            created.locale = locale
            created.dateStyle = dateStyle
            created.timeStyle = timeStyle
            dateFormatterCache[key] = created
            formatter = created
        }
        let formatted = formatter.string(from: date)
        lock.unlock()
        return formatted
    }

    static func formatDateTemplate(_ date: Date, template: String) -> String {
        let locale = effectiveLocale
        let key = "t|\(locale.identifier)|\(template)"
        lock.lock()
        let formatter: DateFormatter
        if let existing = dateFormatterCache[key] {
            formatter = existing
        } else {
            let created = DateFormatter()
            created.locale = locale
            created.setLocalizedDateFormatFromTemplate(template)
            dateFormatterCache[key] = created
            formatter = created
        }
        let formatted = formatter.string(from: date)
        lock.unlock()
        return formatted
    }
}
