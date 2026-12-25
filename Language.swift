import Foundation

// Secondary languages are fallback choices for other apps. This app uses English
// whenever the primary macOS (or per-app) language is not Russian.
func studioPrefersRussian(_ languages: [String]) -> Bool {
  guard let primary = languages.first else { return false }
  return Locale.Language(identifier: primary).languageCode?.identifier == "ru"
}

private let useRussian: Bool = {
  #if STUDIO_TESTS
    return studioPrefersRussian([ProcessInfo.processInfo.environment["MMY_TEST_LANGUAGE"] ?? "ru"])
  #else
    return studioPrefersRussian(Locale.preferredLanguages)
  #endif
}()

func studioText(_ ru: String, _ en: String) -> String {
  useRussian ? ru : en
}
