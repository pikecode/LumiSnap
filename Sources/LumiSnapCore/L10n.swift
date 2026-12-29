import Foundation

public enum AppLanguage: String, CaseIterable, Codable, Identifiable, Sendable {
    case system = "system"
    case zhHans = "zh-Hans"
    case en = "en"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: return L10n.tr("跟随系统", "System Default")
        case .zhHans: return "简体中文"
        case .en: return "English"
        }
    }
}

/// Lightweight zero-dependency bilingual localization helper (Chinese & English).
/// Works identically in `swift test`, `swift run`, and `.app` bundles without `.lproj` extraction.
public enum L10n {
    private static let lock = NSLock()
    private static var _overrideLanguage: AppLanguage?
    public static let defaultsKey = "lumisnap.appLanguage"

    public static var currentLanguage: AppLanguage {
        get {
            lock.withLock {
                if let ov = _overrideLanguage { return ov }
                if let raw = UserDefaults.standard.string(forKey: defaultsKey),
                   let lang = AppLanguage(rawValue: raw) {
                    return lang
                }
                return .system
            }
        }
        set {
            lock.withLock {
                _overrideLanguage = newValue
            }
            UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey)
        }
    }

    public static var isEnglish: Bool {
        switch currentLanguage {
        case .en:
            return true
        case .zhHans:
            return false
        case .system:
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? "zh"
            return !preferred.hasPrefix("zh")
        }
    }

    @inline(__always)
    public static func tr(_ zh: String, _ en: String) -> String {
        isEnglish ? en : zh
    }
}
