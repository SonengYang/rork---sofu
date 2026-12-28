import CoreLocation
import Foundation

/// Tomorrow's real weather: phone location → Open-Meteo forecast → city name.
/// Open-Meteo is free and needs no key; only coordinates leave the phone.
@Observable
final class WeatherService: NSObject, CLLocationManagerDelegate {
    static let shared = WeatherService()

    private let manager = CLLocationManager()
    private var authContinuations: [CheckedContinuation<CLAuthorizationStatus, Never>] = []
    private var locationContinuation: CheckedContinuation<CLLocation?, Never>?
    var status: CLAuthorizationStatus

    override init() {
        status = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    var isAuthorized: Bool { status == .authorizedWhenInUse || status == .authorizedAlways }
    var isDenied: Bool { status == .denied || status == .restricted }

    /// Shows the system prompt once. Returns true when the user allowed it.
    func requestAccess() async -> Bool {
        guard status == .notDetermined else { return isAuthorized }
        let result = await withCheckedContinuation { (c: CheckedContinuation<CLAuthorizationStatus, Never>) in
            authContinuations.append(c)
            manager.requestWhenInUseAuthorization()
        }
        return result == .authorizedWhenInUse || result == .authorizedAlways
    }

    func currentLocation() async -> CLLocation? {
        guard isAuthorized else { return nil }
        if locationContinuation != nil { return nil }
        return await withCheckedContinuation { (c: CheckedContinuation<CLLocation?, Never>) in
            locationContinuation = c
            manager.requestLocation()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let s = manager.authorizationStatus
        Task { @MainActor in
            self.status = s
            if s != .notDetermined, !self.authContinuations.isEmpty {
                let pending = self.authContinuations
                self.authContinuations = []
                pending.forEach { $0.resume(returning: s) }
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let loc = locations.last
        Task { @MainActor in
            self.locationContinuation?.resume(returning: loc)
            self.locationContinuation = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.locationContinuation?.resume(returning: nil)
            self.locationContinuation = nil
        }
    }

    /// The next 16 days at the phone's location (today first), with the city and district names.
    func daysHere() async -> [City] {
        guard let loc = await currentLocation() else { return [] }
        let names = await Self.placeName(loc)
        return (try? await Self.forecastDays(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude,
                                             name: names.city, district: names.district)) ?? []
    }

    static func placeName(_ loc: CLLocation) async -> (city: String, district: String) {
        let marks = try? await CLGeocoder().reverseGeocodeLocation(loc, preferredLocale: Locale(identifier: "zh_CN"))
        guard let p = marks?.first else { return ("当前位置", "") }
        let city = (p.locality ?? p.administrativeArea ?? "当前位置").replacingOccurrences(of: "市", with: "")
        return (city, p.subLocality ?? "")
    }

    // MARK: Open-Meteo

    nonisolated private struct Forecast: Decodable, Sendable {
        nonisolated struct Daily: Decodable, Sendable {
            var time: [String]
            var temperature_2m_max: [Double]
            var temperature_2m_min: [Double]
            var weather_code: [Int]
            var wind_speed_10m_max: [Double]
            var apparent_temperature_max: [Double?]?
            var apparent_temperature_min: [Double?]?
        }
        nonisolated struct Hourly: Decodable, Sendable {
            var time: [String]
            var apparent_temperature: [Double?]
            var relative_humidity_2m: [Double?]?
        }
        nonisolated struct Current: Decodable, Sendable {
            var time: String?
            var temperature_2m: Double?
            var apparent_temperature: Double?
            var weather_code: Int?
        }
        var daily: Daily
        var hourly: Hourly?
        var current: Current?
    }

    nonisolated private struct GeoResult: Decodable, Sendable {
        nonisolated struct Hit: Decodable, Sendable {
            var name: String
            var latitude: Double
            var longitude: Double
            var admin1: String?
        }
        var results: [Hit]?
    }

    /// Every day Open-Meteo forecasts (16), today first.
    static func forecastDays(lat: Double, lon: Double, name: String, district: String) async throws -> [City] {
        let f = try await fetch(lat: lat, lon: lon)
        let n = [f.daily.time.count, f.daily.temperature_2m_min.count, f.daily.temperature_2m_max.count,
                 f.daily.weather_code.count, f.daily.wind_speed_10m_max.count].min() ?? 0
        return (0..<n).map { city(f, i: $0, lat: lat, lon: lon, name: name, district: district) }
    }

    private static func fetch(lat: Double, lon: Double) async throws -> Forecast {
        let urlString = "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)"
            + "&daily=temperature_2m_max,temperature_2m_min,weather_code,wind_speed_10m_max,apparent_temperature_max,apparent_temperature_min"
            + "&hourly=apparent_temperature,relative_humidity_2m&current=temperature_2m,apparent_temperature,weather_code"
            + "&timezone=auto&forecast_days=16"
        guard let url = URL(string: urlString) else { throw URLError(.badURL) }
        let (data, _) = try await URLSession.shared.data(from: url)
        return try JSONDecoder().decode(Forecast.self, from: data)
    }

    /// Day `i` of a forecast. Feels-like low/high cover 7:00–21:00, the hours people are out.
    private static func city(_ f: Forecast, i: Int, lat: Double, lon: Double, name: String, district: String) -> City {
        let day = f.daily.time[i]
        var c = City(name: name, district: district,
                     low: Int(f.daily.temperature_2m_min[i].rounded()),
                     high: Int(f.daily.temperature_2m_max[i].rounded()),
                     sky: sky(f.daily.weather_code[i]),
                     wind: beaufort(f.daily.wind_speed_10m_max[i]),
                     lat: lat, lon: lon, forDate: day)
        if let h = f.hourly {
            var vals: [Double] = []
            var hums: [Double] = []
            for (k, t) in h.time.enumerated() where t.hasPrefix(day) && k < h.apparent_temperature.count {
                let hour = Int(t.dropFirst(11).prefix(2)) ?? 0
                if (7...21).contains(hour), let v = h.apparent_temperature[k] { vals.append(v) }
                if (7...21).contains(hour), let hs = h.relative_humidity_2m, k < hs.count, let v = hs[k] { hums.append(v) }
            }
            if !hums.isEmpty { c.humidity = Int((hums.reduce(0, +) / Double(hums.count)).rounded()) }
            if let lo = vals.min(), let hi = vals.max() {
                c.feelsLow = Int(lo.rounded())
                c.feelsHigh = Int(hi.rounded())
            }
        }
        if c.feelsLow == nil, let lo = f.daily.apparent_temperature_min?[safe: i] ?? nil,
           let hi = f.daily.apparent_temperature_max?[safe: i] ?? nil {
            c.feelsLow = Int(lo.rounded())
            c.feelsHigh = Int(hi.rounded())
        }
        if let cur = f.current, cur.time?.hasPrefix(day) == true {
            c.nowTemp = cur.temperature_2m.map { Int($0.rounded()) }
            c.nowFeels = cur.apparent_temperature.map { Int($0.rounded()) }
            if let code = cur.weather_code { c.nowSky = sky(code) }
        }
        return c
    }

    /// SF Symbol for a sky word.
    static func symbol(_ sky: String) -> String {
        switch sky {
        case "晴": "sun.max"
        case "阴": "cloud"
        case "雾": "cloud.fog"
        case "毛毛雨", "小雨": "cloud.drizzle"
        case "中雨", "大雨", "冻雨": "cloud.rain"
        case "小雪", "中雪", "大雪": "cloud.snow"
        case "雷阵雨": "cloud.bolt.rain"
        case "": "location.slash"
        default: "cloud.sun"
        }
    }

    /// Forecast for `date` at a coordinate.
    static func forecast(lat: Double, lon: Double, name: String, district: String,
                         date: Date = .now) async throws -> City {
        let f = try await fetch(lat: lat, lon: lon)
        let key = DateKey.string(date)
        guard let i = f.daily.time.firstIndex(of: key) else { throw URLError(.cannotParseResponse) }
        guard i < f.daily.weather_code.count, i < f.daily.temperature_2m_min.count,
              i < f.daily.temperature_2m_max.count, i < f.daily.wind_speed_10m_max.count
        else { throw URLError(.cannotParseResponse) }
        #if DEBUG
        print("weather_loaded \(name) \(key) code=\(f.daily.weather_code[i])")
        #endif
        return city(f, i: i, lat: lat, lon: lon, name: name, district: district)
    }

    /// A place name typed by the user ("三亚", "东京") → its weather on `date`.
    static func forecast(place: String, date: Date) async -> City? {
        let days = await forecastDays(place: place)
        return days.first { $0.forDate == DateKey.string(date) }
    }

    static func forecastDays(place: String) async -> [City] {
        let name = place.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, var parts = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search") else { return [] }
        parts.queryItems = [URLQueryItem(name: "name", value: name), URLQueryItem(name: "count", value: "1"),
                            URLQueryItem(name: "language", value: "zh"), URLQueryItem(name: "format", value: "json")]
        guard let url = parts.url, let (data, _) = try? await URLSession.shared.data(from: url),
              let hit = (try? JSONDecoder().decode(GeoResult.self, from: data))?.results?.first,
              !Task.isCancelled else { return [] }
        return (try? await forecastDays(lat: hit.latitude, lon: hit.longitude, name: hit.name, district: "")) ?? []
    }

    static func sky(_ code: Int) -> String {
        switch code {
        case 0: "晴"
        case 1, 2: "多云"
        case 3: "阴"
        case 45, 48: "雾"
        case 51, 53, 55, 56, 57: "毛毛雨"
        case 61, 80: "小雨"
        case 63, 81: "中雨"
        case 65, 82: "大雨"
        case 66, 67: "冻雨"
        case 71, 85: "小雪"
        case 73: "中雪"
        case 75, 77, 86: "大雪"
        case 95, 96, 99: "雷阵雨"
        default: "多云"
        }
    }

    /// km/h → 风力等级
    static func beaufort(_ kmh: Double) -> Int {
        let limits: [Double] = [1, 6, 12, 20, 29, 39, 50, 62, 75, 89, 103, 118]
        return limits.firstIndex { kmh < $0 } ?? 12
    }
}

extension Array {
    nonisolated subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
