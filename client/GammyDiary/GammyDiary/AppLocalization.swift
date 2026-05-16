import Combine
import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
  case english = "en"
  case turkish = "tr"

  var id: String { rawValue }

  var localeIdentifier: String { rawValue }

  var flag: String {
    switch self {
    case .english: "🇬🇧"
    case .turkish: "🇹🇷"
    }
  }

  static func from(_ rawValue: String?) -> AppLanguage {
    guard let normalized = rawValue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    else {
      return .english
    }
    return AppLanguage(rawValue: normalized) ?? .english
  }
}

@MainActor
final class AppLocalization: ObservableObject {
  @Published private(set) var language: AppLanguage {
    didSet {
      UserDefaults.standard.set(language.rawValue, forKey: Self.storageKey)
    }
  }

  private static let storageKey = "GammyDiary.selectedLanguage"

  init() {
    language = AppLanguage.from(UserDefaults.standard.string(forKey: Self.storageKey))
  }

  var locale: Locale {
    Locale(identifier: language.localeIdentifier)
  }

  func string(_ key: String.LocalizationValue) -> String {
    String(localized: key, bundle: .main, locale: locale)
  }

  /// String Catalog anahtarı çalışma anında (ör. `dashboard.title`) verildiğinde seçilen dil ile çözer.
  func string(catalogKey key: String) -> String {
    String(localized: String.LocalizationValue(stringLiteral: key), bundle: .main, locale: locale)
  }

  func languageName(_ language: AppLanguage) -> String {
    switch language {
    case .english: string("English")
    case .turkish: string("Turkish")
    }
  }

  func setLanguage(_ nextLanguage: AppLanguage) {
    guard language != nextLanguage else { return }
    language = nextLanguage
  }

  func syncServerLanguageCode(_ code: String?) {
    setLanguage(AppLanguage.from(code))
  }
}
