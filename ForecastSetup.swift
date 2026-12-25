import SwiftUI

private struct CityMatch: Identifiable, Decodable {
  let id: Int
  let name: String
  let country: String?
  let admin1: String?
  let latitude: Double
  let longitude: Double

  var place: ForecastPlace {
    ForecastPlace(name: name, latitude: latitude, longitude: longitude)
  }

  var detail: String {
    [admin1, country].compactMap { $0 }.filter { $0 != name }.joined(separator: ", ")
  }
}

@MainActor
private final class CitySearch: ObservableObject {
  @Published var query = "" {
    didSet { if oldValue != query { reset() } }
  }
  @Published var busy = false
  @Published var message = ""
  @Published var results = [CityMatch]()
  private var pending: Task<Void, Never>?

  private struct Results: Decodable { let results: [CityMatch]? }
  var requested: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
  var canSearch: Bool {
    !busy && (2...80).contains(requested.count)
      && requested.rangeOfCharacter(from: .controlCharacters) == nil
  }

  func reset() {
    pending?.cancel()
    pending = nil
    results = []
    message = ""
    busy = false
  }

  // Nothing is sent while typing. Only a button press or Return starts the lookup.
  func submit() {
    guard canSearch else { return }
    reset()
    busy = true
    let city = requested
    pending = Task { [weak self] in
      do {
        let data = try await MeteoService.request(
          search: true,
          parameters: [
            .init(name: "name", value: city), .init(name: "count", value: "5"),
            .init(name: "language", value: studioText("ru", "en")),
          ])
        let matches = try JSONDecoder().decode(Results.self, from: data).results ?? []
        guard !Task.isCancelled, let self else { return }
        results = matches.filter { $0.place.isValid }
        if results.isEmpty {
          message = studioText(
            "Ничего не найдено. Уточните город или страну.",
            "No results. Try a city or country name.")
        }
        busy = false
      } catch {
        guard !Task.isCancelled, let self else { return }
        message = studioText(
          "Поиск недоступен. Проверьте подключение и попробуйте ещё раз.",
          "Search unavailable. Check your connection and try again.")
        busy = false
      }
    }
  }
}

struct ForecastSetup: View {
  @Binding var place: ForecastPlace?
  @StateObject private var search = CitySearch()

  private static let popular = [
    ForecastPlace(name: studioText("Москва", "Moscow"), latitude: 55.756, longitude: 37.617),
    ForecastPlace(
      name: studioText("Санкт-Петербург", "Saint Petersburg"), latitude: 59.938, longitude: 30.315),
    ForecastPlace(name: studioText("Казань", "Kazan"), latitude: 55.797, longitude: 49.109),
    ForecastPlace(
      name: studioText("Екатеринбург", "Yekaterinburg"), latitude: 56.839, longitude: 60.606),
    ForecastPlace(
      name: studioText("Новосибирск", "Novosibirsk"), latitude: 55.03, longitude: 82.92),
    ForecastPlace(name: studioText("Сочи", "Sochi"), latitude: 43.585, longitude: 39.724),
    ForecastPlace(name: studioText("Минск", "Minsk"), latitude: 53.9, longitude: 27.567),
    ForecastPlace(name: studioText("Алматы", "Almaty"), latitude: 43.25, longitude: 76.95),
    ForecastPlace(name: studioText("Тбилиси", "Tbilisi"), latitude: 41.694, longitude: 44.833),
    ForecastPlace(name: studioText("Стамбул", "Istanbul"), latitude: 41.009, longitude: 28.95),
    ForecastPlace(name: studioText("Дубай", "Dubai"), latitude: 25.204, longitude: 55.27),
    ForecastPlace(name: studioText("Лондон", "London"), latitude: 51.507, longitude: -0.128),
    ForecastPlace(name: studioText("Нью-Йорк", "New York"), latitude: 40.713, longitude: -74.006),
    ForecastPlace(name: studioText("Токио", "Tokyo"), latitude: 35.68, longitude: 139.692),
  ]

  private func select(_ value: ForecastPlace?) {
    search.query = ""
    search.reset()
    place = value
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      HStack(spacing: 6) {
        Image(systemName: "mappin.and.ellipse").foregroundStyle(.secondary)
        Text(place?.name ?? studioText("Выберите город", "Choose a city"))
          .font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.tail)
        Spacer(minLength: 3)
        if place != nil {
          Button {
            select(nil)
          } label: {
            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
          }
          .buttonStyle(.plain).help(
            studioText("Убрать город и отключить прогноз", "Remove city and disable forecast")
          )
          .accessibilityLabel(studioText("Убрать город", "Remove City"))
        }
      }
      Menu {
        ForEach(Self.popular, id: \.name) { city in
          Button {
            select(city)
          } label: {
            if place == city { Label(city.name, systemImage: "checkmark") } else { Text(city.name) }
          }
        }
      } label: {
        Text(studioText("Популярные города", "Popular Cities")).frame(
          maxWidth: .infinity, alignment: .leading)
      }
      .menuStyle(.button)
      HStack(spacing: 6) {
        TextField(studioText("Город, страна", "City, country"), text: $search.query)
          .textFieldStyle(.roundedBorder)
          .onSubmit { search.submit() }
        Button(studioText("Найти", "Search")) { search.submit() }.disabled(!search.canSearch)
      }
      if search.busy {
        ProgressView(studioText("Ищем город…", "Searching…")).controlSize(.small)
      }
      if !search.message.isEmpty {
        Text(search.message).font(.caption).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      ForEach(search.results) { match in
        Button {
          select(match.place)
        } label: {
          HStack {
            VStack(alignment: .leading, spacing: 2) {
              Text(match.name).font(.system(size: 13, weight: .medium))
              if !match.detail.isEmpty {
                Text(match.detail).font(.caption).foregroundStyle(.secondary)
              }
            }.lineLimit(1)
            Spacer(minLength: 3)
            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
          }.contentShape(Rectangle())
        }.buttonStyle(.plain).help([match.name, match.detail].joined(separator: ", "))
      }
      Text(
        LocalizedStringKey(
          studioText(
            "Поиск отправляет запрос в [Open-Meteo](https://open-meteo.com/). Для прогноза передаются координаты выбранного города.",
            "Search sends your query to [Open-Meteo](https://open-meteo.com/). Forecasts use the coordinates of the city you select."
          ))
      )
      .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      Text(
        LocalizedStringKey(
          studioText(
            "Города — [GeoNames](https://www.geonames.org/). Данные — [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).",
            "Cities from [GeoNames](https://www.geonames.org/). Data under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)."
          ))
      )
      .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .onDisappear { search.reset() }
  }
}
