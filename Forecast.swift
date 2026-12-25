import Foundation
import SwiftUI

struct ForecastPlace: Codable, Hashable, Sendable {
  var name: String
  let latitude: Double
  let longitude: Double

  init(name: String, latitude: Double, longitude: Double) {
    self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    self.latitude = latitude
    self.longitude = longitude
  }

  var isValid: Bool {
    (1...80).contains(name.count) && !name.isEmpty
      && name.rangeOfCharacter(from: .controlCharacters) == nil && (-90...90).contains(latitude)
      && (-180...180).contains(longitude)
  }

  init(from decoder: Decoder) throws {
    let fields = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      name: try fields.decode(String.self, forKey: .name),
      latitude: try fields.decode(Double.self, forKey: .latitude),
      longitude: try fields.decode(Double.self, forKey: .longitude))
    guard isValid else {
      throw DecodingError.dataCorrupted(
        .init(
          codingPath: decoder.codingPath,
          debugDescription: studioText("Некорректный город", "Invalid city"))
      )
    }
  }
}

enum MeteoService {
  private static let client: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 7
    config.timeoutIntervalForResource = 10
    config.httpShouldSetCookies = false
    config.urlCache = nil
    return URLSession(configuration: config)
  }()

  static func request(search: Bool = false, parameters: [URLQueryItem]) async throws -> Data {
    var url = URLComponents()
    url.scheme = "https"
    url.host = search ? "geocoding-api.open-meteo.com" : "api.open-meteo.com"
    url.path = search ? "/v1/search" : "/v1/forecast"
    url.queryItems = parameters
    guard let address = url.url else { throw URLError(.badURL) }
    let (data, response) = try await client.data(from: address)
    guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 250_000
    else { throw URLError(.badServerResponse) }
    return data
  }
}

struct Forecast: Codable, Sendable {
  struct Slot: Codable, Sendable {
    let label: String
    let icon: String
    let temperature: Int
    let low: Int?
  }

  let place: ForecastPlace
  let temperature: Int
  let icon: String
  let summary: String
  let low: Int
  let high: Int
  let hours: [Slot]
  let days: [Slot]

  private static let cache = ForecastCache()

  static func load(_ place: ForecastPlace) async -> Forecast? {
    guard place.isValid, !Task.isCancelled else { return nil }
    return await cache.read(place)
  }

  private struct Response: Decodable {
    struct Current: Decodable {
      enum CodingKeys: String, CodingKey {
        case time
        case temperature = "temperature_2m"
        case isDay = "is_day"
        case weatherCode = "weather_code"
      }
      let time: Int
      let temperature: Double
      let isDay: Int
      let weatherCode: Int
    }
    struct Hourly: Decodable {
      typealias CodingKeys = Current.CodingKeys
      let time: [Int]
      let temperature: [Double?]
      let weatherCode: [Int?]
      let isDay: [Int?]
    }
    struct Daily: Decodable {
      enum CodingKeys: String, CodingKey {
        case time
        case lowest = "temperature_2m_min"
        case highest = "temperature_2m_max"
        case weatherCode = "weather_code"
      }
      let time: [Int]
      let lowest: [Double?]
      let highest: [Double?]
      let weatherCode: [Int?]
    }
    enum CodingKeys: String, CodingKey {
      case current, hourly, daily, timezone
      case utcOffset = "utc_offset_seconds"
    }
    let current: Current
    let hourly: Hourly
    let daily: Daily
    let utcOffset: Int
    let timezone: String
  }

  static func decode(_ data: Data, for city: ForecastPlace) throws -> Forecast {
    let response = try JSONDecoder().decode(Response.self, from: data)
    let now = response.current
    let h = response.hourly
    let d = response.daily
    func degrees(_ t: Double?) -> Int? {
      guard let t, (-130...90).contains(t) else { return nil }
      return Int(t.rounded())
    }
    let validTime = 0...4_102_444_800
    guard city.isValid, validTime.contains(now.time), (-64800...64800).contains(response.utcOffset),
      h.time.allSatisfy(validTime.contains), d.time.allSatisfy(validTime.contains),
      let current = degrees(now.temperature),
      let low = degrees(d.lowest.first ?? nil),
      let high = degrees(d.highest.first ?? nil), low <= high,
      h.time.count == h.temperature.count, h.time.count == h.isDay.count,
      h.time.count == h.weatherCode.count, d.time.count == d.weatherCode.count,
      d.time.count == d.lowest.count, d.time.count == d.highest.count,
      let zone = TimeZone(identifier: response.timezone)
        ?? TimeZone(secondsFromGMT: response.utcOffset),
      let dailyZone = TimeZone(secondsFromGMT: response.utcOffset)
    else { throw URLError(.cannotParseResponse) }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    let hours = h.time.indices.filter { h.time[$0] > now.time }.prefix(8).compactMap { i -> Slot? in
      guard let t = degrees(h.temperature[i]), let code = h.weatherCode[i],
        let day = h.isDay[i]
      else { return nil }
      let hour = calendar.component(.hour, from: Date(timeIntervalSince1970: Double(h.time[i])))
      return Slot(
        label: String(format: "%02d", hour), icon: symbol(code, day == 1).0, temperature: t,
        low: nil)
    }
    // Daily boundaries follow the fixed UTC offset supplied by the service even across DST.
    calendar.timeZone = dailyZone
    let labels = [
      studioText("Вс", "Su"), studioText("Пн", "Mo"), studioText("Вт", "Tu"),
      studioText("Ср", "We"), studioText("Чт", "Th"), studioText("Пт", "Fr"),
      studioText("Сб", "Sa"),
    ]
    let days = d.time.indices.dropFirst().prefix(5).compactMap { i -> Slot? in
      guard let t = degrees(d.highest[i]), let min = degrees(d.lowest[i]),
        let code = d.weatherCode[i], min <= t
      else { return nil }
      let day = calendar.component(.weekday, from: Date(timeIntervalSince1970: Double(d.time[i])))
      return Slot(label: labels[day - 1], icon: symbol(code, true).0, temperature: t, low: min)
    }
    let condition = symbol(now.weatherCode, now.isDay == 1)
    return Forecast(
      place: city, temperature: current, icon: condition.0, summary: condition.1,
      low: low, high: high, hours: hours, days: days)
  }

  // WMO codes from https://open-meteo.com/en/docs#weathervariables.
  static func symbol(_ code: Int, _ day: Bool) -> (String, String) {
    switch code {
    case 0: return (day ? "sun.max.fill" : "moon.stars.fill", studioText("Ясно", "Clear"))
    case 1, 2:
      return (
        day ? "cloud.sun.fill" : "cloud.moon.fill",
        code == 1
          ? studioText("Малооблачно", "Mostly clear") : studioText("Облачно", "Partly cloudy")
      )
    case 3: return ("cloud.fill", studioText("Пасмурно", "Overcast"))
    case 45, 48: return ("cloud.fog.fill", studioText("Туман", "Fog"))
    case 51...57: return ("cloud.drizzle.fill", studioText("Морось", "Drizzle"))
    case 61, 63: return ("cloud.rain.fill", studioText("Дождь", "Rain"))
    case 65, 80...82: return ("cloud.heavyrain.fill", studioText("Ливень", "Showers"))
    case 66, 67: return ("cloud.sleet.fill", studioText("Ледяной дождь", "Freezing rain"))
    case 71, 73, 75, 77, 85, 86: return ("cloud.snow.fill", studioText("Снег", "Snow"))
    case 95, 97: return ("cloud.bolt.rain.fill", studioText("Гроза", "Thunderstorm"))
    case 96, 99: return ("cloud.hail.fill", studioText("Гроза с градом", "Thunderstorm with hail"))
    default: return ("thermometer.medium", studioText("Температура", "Temperature"))
    }
  }
}

private actor ForecastCache {
  private var saved: [ForecastPlace: (date: Date, value: Forecast)] = [:]
  private var loading: [ForecastPlace: Task<Forecast?, Never>] = [:]

  func read(_ city: ForecastPlace) async -> Forecast? {
    saved = saved.filter { abs($0.value.date.timeIntervalSinceNow) < 900 }
    if let current = saved[city] { return current.value }
    if let task = loading[city] { return await task.value }
    let task = Task<Forecast?, Never> {
      let params: [URLQueryItem] = [
        .init(name: "latitude", value: String(city.latitude)),
        .init(name: "longitude", value: String(city.longitude)),
        .init(name: "current", value: "temperature_2m,weather_code,is_day"),
        .init(name: "hourly", value: "temperature_2m,weather_code,is_day"),
        .init(name: "daily", value: "temperature_2m_min,temperature_2m_max,weather_code"),
        .init(name: "forecast_days", value: "6"),
        .init(name: "timeformat", value: "unixtime"),
        .init(name: "timezone", value: "auto"),
      ]
      do {
        let response = try await MeteoService.request(parameters: params)
        return try Forecast.decode(response, for: city)
      } catch {
        return nil
      }
    }
    loading[city] = task
    let result = await task.value
    loading[city] = nil
    if let result {
      if saved.count >= 12, let oldest = saved.min(by: { $0.value.date < $1.value.date })?.key {
        saved[oldest] = nil
      }
      saved[city] = (Date(), result)
    }
    return result
  }
}

struct ForecastFace: View {
  let layer: Piece
  let weather: Forecast?
  var loading = false

  private var ink: Color { Color(hex: layer.color) }
  private var accent: Color { Color(hex: layer.accent) }
  private var multiplier: CGFloat { min(1.35, max(0.65, layer.fontSize / 24)) }
  private func text(_ value: String, _ size: CGFloat, _ delta: Int = 0) -> Text {
    layer.styledText(value, size: size * multiplier, delta: delta)
  }
  private func type(_ size: CGFloat, _ delta: Int = 0) -> Font {
    return StudioFonts.font(layer.font, size: size * multiplier, weight: layer.weight + delta)
  }

  var body: some View {
    GeometryReader { bounds in
      let w = bounds.size.width
      let h = bounds.size.height
      let horizontal = w >= h * 1.65
      let showHours = !horizontal && h > 190 && w >= 200
      let showDays = showHours && h > 265
      let tall = showDays && h >= 425 && h > 1.38 * w
      let unit = max(0.1, min((h - 14) / (showDays ? 285 : 197), w / 218))
      let scale =
        showHours
        ? min(2.1, 1.12 * unit) / max(1, multiplier)
        : min(2.1, max(0.38, min(w / (horizontal ? 258 : 132), h / 132)))
      let rowSize = min(1.35, unit) / max(1, multiplier)
      Group {
        if let place = layer.place, let weather, weather.place == place {
          VStack(alignment: .leading, spacing: 6 * scale) {
            HStack(alignment: .center, spacing: 14 * scale) {
              conditions(weather, scale: scale)
                .frame(maxWidth: horizontal ? 124 * scale : .infinity, alignment: .leading)
              if horizontal && !weather.hours.isEmpty {
                slots(weather.hours, count: w / scale > 325 ? 5 : 4, scale: scale)
              }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            if showHours && !weather.hours.isEmpty {
              slots(weather.hours, count: w >= 300 ? 6 : 5, scale: rowSize)
            }
            if showDays && !weather.days.isEmpty {
              if tall {
                dailyRows(weather.days, scale: min(rowSize, h / 430 / max(1, multiplier)))
              } else {
                slots(weather.days, count: 5, scale: rowSize)
              }
            }
            Text("Open-Meteo")
              .font(.system(size: max(8, min(11, 9 * scale)), weight: .medium))
              .foregroundStyle(ink.opacity(0.78))
          }
        } else {
          prompt(scale: max(0.38, min(2.2, min(w / 144, h / 139))))
        }
      }
      .foregroundStyle(ink)
      .lineLimit(1)
      .minimumScaleFactor(0.5)
      .frame(width: w, height: h, alignment: .leading)
      .clipped()
    }
  }

  private func conditions(_ info: Forecast, scale s: CGFloat) -> some View {
    let custom = layer.title.trimmingCharacters(in: .whitespacesAndNewlines)
    let city =
      custom.isEmpty || custom == "Погода" || custom == "Weather" ? info.place.name : custom
    return VStack(alignment: .leading, spacing: 2 * s) {
      text(city, 16 * s, 100)
      HStack(spacing: 4 * s) {
        text("\(info.temperature)°", 40 * s, -200).tracking(-1.5 * s)
        Spacer(minLength: 0)
        Image(systemName: info.icon).symbolRenderingMode(.hierarchical)
          .font(.system(size: 26 * s)).foregroundStyle(accent).accessibilityHidden(true)
      }
      Text(info.summary).font(type(13 * s, 100))
      HStack(spacing: 7 * s) {
        text("↑ \(info.high)°", 12 * s)
        text("↓ \(info.low)°", 12 * s).foregroundStyle(ink.opacity(0.8))
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  private func slots(_ values: [Forecast.Slot], count: Int, scale s: CGFloat) -> some View {
    HStack(spacing: 3 * s) {
      ForEach(Array(values.prefix(count).enumerated()), id: \.offset) { _, slot in
        VStack(spacing: 5 * s) {
          text(slot.label, 11 * s).foregroundStyle(ink.opacity(0.82))
          Image(systemName: slot.icon).symbolRenderingMode(.hierarchical).foregroundStyle(accent)
            .font(.system(size: 15 * s)).frame(height: 18 * s)
          text("\(slot.temperature)°", 12 * s, 100)
          if let low = slot.low {
            text("\(low)°", 11 * s).foregroundStyle(ink.opacity(0.75))
          }
        }.frame(maxWidth: .infinity)
      }
    }.frame(maxWidth: .infinity)
  }

  private func dailyRows(_ days: [Forecast.Slot], scale s: CGFloat) -> some View {
    let lowest = days.compactMap(\.low).min() ?? 0
    let highest = days.map(\.temperature).max() ?? lowest
    let span = Double(max(1, highest - lowest))
    return VStack(spacing: 0) {
      ForEach(Array(days.prefix(5).enumerated()), id: \.offset) { _, slot in
        let low = slot.low ?? slot.temperature
        let start = Double(low - lowest) / span
        let fraction = Double(slot.temperature - low) / span
        Rectangle().fill(ink.opacity(0.25)).frame(height: 0.8)
        HStack(spacing: 7 * s) {
          text(slot.label, 13 * s, 100).frame(width: 24 * s, alignment: .leading)
          Image(systemName: slot.icon).symbolRenderingMode(.hierarchical).foregroundStyle(accent)
            .font(.system(size: 15 * s)).frame(width: 20 * s)
          text("\(low)°", 13 * s, 100).foregroundStyle(ink.opacity(0.82)).frame(
            width: 35 * s, alignment: .trailing)
          GeometryReader { proxy in
            let length = max(0, proxy.size.width - proxy.size.height)
            Capsule().fill(ink.opacity(0.22)).overlay(alignment: .leading) {
              Capsule().fill(accent)
                .frame(width: max(1, proxy.size.height + length * fraction))
                .offset(x: length * start)
            }
          }.frame(height: 5 * s)
          text("\(slot.temperature)°", 13 * s, 100).frame(width: 35 * s, alignment: .trailing)
        }.font(type(13 * s, 100)).monospacedDigit().frame(height: 34 * s)
      }
    }
  }

  private func prompt(scale s: CGFloat) -> some View {
    let needed = layer.place == nil
    return VStack(alignment: .leading, spacing: 7 * s) {
      Image(systemName: needed ? "cloud.sun.fill" : (loading ? "cloud.fill" : "wifi.slash"))
        .symbolRenderingMode(.hierarchical).foregroundStyle(accent).font(.system(size: 26 * s))
        .accessibilityHidden(true)
      Text(
        needed
          ? studioText("Выберите город", "Choose a city")
          : (layer.place?.name ?? studioText("Погода", "Weather"))
      )
      .font(type(15 * s, 100))
      Text(
        needed
          ? studioText("В Make macOS Yours", "In Make macOS Yours")
          : (loading
            ? studioText("Загружаем прогноз…", "Loading forecast…")
            : studioText("Прогноз недоступен", "Forecast unavailable"))
      )
      .font(type(12 * s)).foregroundStyle(ink.opacity(0.82)).lineLimit(2)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}
