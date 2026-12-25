import Foundation

private let useRussian: Bool = {
  #if STUDIO_TESTS
    return ProcessInfo.processInfo.environment["MMY_TEST_LANGUAGE"] != "en"
  #else
    let language = Bundle.preferredLocalizations(
      from: ["en", "ru"], forPreferences: Locale.preferredLanguages
    ).first
    return language == "ru"
  #endif
}()

func studioText(_ ru: String, _ en: String) -> String {
  useRussian ? ru : en
}
