import Foundation

private final class LocalizationBundleToken {}

/// Thread-safe helper resolving strings from `Localizable.strings` (`id.lproj` / `en.lproj`)
/// across Views, Models, ViewModels, Services, and unit tests.
enum L10n {
    static let bundle: Bundle = {
        let tokenBundle = Bundle(for: LocalizationBundleToken.self)
        return tokenBundle
    }()

    static func tr(_ key: String) -> String {
        NSLocalizedString(key, tableName: nil, bundle: bundle, value: key, comment: "")
    }

    static func format(_ key: String, _ arguments: CVarArg...) -> String {
        let pattern = tr(key)
        return String(format: pattern, locale: Locale.current, arguments: arguments)
    }
}
