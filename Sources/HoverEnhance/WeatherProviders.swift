import AppKit

/// The weather services a forecast can come from.
enum WeatherProviderID: String, CaseIterable, Identifiable, Codable, Sendable {
    case openMeteo, openWeatherMap, weatherAPI, tomorrow, pirateWeather, accuWeather

    var id: Self { self }

    var name: String {
        switch self {
        case .openMeteo: "Open-Meteo"
        case .openWeatherMap: "OpenWeatherMap"
        case .weatherAPI: "WeatherAPI.com"
        case .tomorrow: "Tomorrow.io"
        case .pirateWeather: "Pirate Weather"
        case .accuWeather: "AccuWeather"
        }
    }

    /// What it's good at, for Settings.
    var detail: String {
        switch self {
        case .openMeteo: "Free, no key or account. Hourly and 10-day forecasts, air quality, rain by the quarter hour in Europe and North America."
        case .openWeatherMap: "Free key. 5-day forecast in 3-hour steps, air quality."
        case .weatherAPI: "Free key. 3-day forecast, air quality, and weather alerts."
        case .tomorrow: "Free key. Rain minute by minute, 5-day forecast. The free plan allows 25 lookups an hour."
        case .pirateWeather: "Free key. Rain minute by minute, 8-day forecast, and weather alerts."
        case .accuWeather: "Paid key, after a 14-day free trial. RealFeel, pollen, and a forecaster's summary; 12-hour and 5-day forecasts."
        }
    }

    var needsKey: Bool { self != .openMeteo }

    /// Whether its key is free; AccuWeather's only lasts a trial.
    var keyIsFree: Bool { self != .accuWeather }

    /// Whether it has weather alerts of its own; for the others, US alerts come from the NWS.
    var hasAlerts: Bool { [.weatherAPI, .pirateWeather].contains(self) }

    /// Where to get a key.
    var keyPage: URL? {
        switch self {
        case .openMeteo: nil
        case .openWeatherMap: URL(string: "https://home.openweathermap.org/api_keys")
        case .weatherAPI: URL(string: "https://www.weatherapi.com/signup.aspx")
        case .tomorrow: URL(string: "https://app.tomorrow.io/development/keys")
        case .pirateWeather: URL(string: "https://pirate-weather.apiable.io/")
        case .accuWeather: URL(string: "https://developer.accuweather.com/")
        }
    }

    /// The credit each asks for wherever its data is shown.
    var attribution: (text: String, url: URL) {
        switch self {
        case .openMeteo: ("Weather data by Open-Meteo.com", URL(string: "https://open-meteo.com/")!)
        case .openWeatherMap: ("Weather data provided by OpenWeather", URL(string: "https://openweathermap.org/")!)
        case .weatherAPI: ("Powered by WeatherAPI.com", URL(string: "https://www.weatherapi.com/")!)
        case .tomorrow: ("Powered by Tomorrow.io", URL(string: "https://www.tomorrow.io/")!)
        case .pirateWeather: ("Powered by Pirate Weather", URL(string: "https://pirateweather.net/")!)
        case .accuWeather: ("Powered by AccuWeather", URL(string: "https://www.accuweather.com/")!)
        }
    }

    /// The logo it asks to be credited with, for a light or a dark background: AccuWeather's, which it
    /// asks for, linked, wherever its data is shown. Rendered from design/logos by bin/render-icons.sh,
    /// in the small-space artwork its guidelines give for logos under 110 pixels wide. Outside the app
    /// bundle (tests, `swift run`) there's none, and the credit is written out.
    func logo(dark: Bool) -> NSImage? {
        guard self == .accuWeather, let image = Bundle.main.image(forResource: dark ? "AccuWeatherLogoDark" : "AccuWeatherLogo") else { return nil }
        image.size = NSSize(width: 98, height: 14)
        return image
    }

    /// The Keychain account its key is kept under.
    var keychainAccount: String { "weather.\(rawValue)" }

    var source: any WeatherSource {
        switch self {
        case .openMeteo: OpenMeteo()
        case .openWeatherMap: OpenWeatherMap()
        case .weatherAPI: WeatherAPIcom()
        case .tomorrow: TomorrowIO()
        case .pirateWeather: PirateWeather()
        case .accuWeather: AccuWeather()
        }
    }
}

/// Why there's no forecast, in terms the popup can explain.
enum WeatherError: Error, Equatable, Sendable {
    /// No place is set, or the current one couldn't be found.
    case noLocation
    /// Location Services is off for HoverEnhance.
    case locationDenied
    /// The provider needs a key and none is saved.
    case needsKey
    /// The provider turned the key down.
    case badKey
    case rateLimited
    case offline
    /// The provider answered with something else: its status code, if any.
    case unavailable(Int?)
    /// The answer couldn't be read.
    case unreadable
}

/// A provider's way of getting a forecast for a coordinate.
protocol WeatherSource: Sendable {
    /// `timeZone` is the place's, from where it was found, for providers whose answers don't say.
    func report(at coordinate: Coordinate, key: String?, timeZone: TimeZone, using http: any WeatherHTTP) async throws(WeatherError) -> WeatherReport
}

/// Fetches for weather sources, turning HTTP failures into `WeatherError`s. Tests stand in for it.
protocol WeatherHTTP: Sendable {
    func data(for request: URLRequest) async throws(WeatherError) -> Data
}

extension URLSessionWeatherHTTP {
    static func saysQuota(_ body: Data) -> Bool {
        let text = String(decoding: body.prefix(600), as: UTF8.self).lowercased()
        return ["quota", "exceeded", "limit"].contains { text.contains($0) }
    }
}

extension WeatherHTTP {
    /// The data or what went wrong, for a request made alongside another.
    func result(for request: URLRequest) async -> Result<Data, WeatherError> {
        do throws(WeatherError) {
            return .success(try await data(for: request))
        } catch {
            return .failure(error)
        }
    }
}

struct URLSessionWeatherHTTP: WeatherHTTP {
    let session: URLSession

    static let shared = URLSessionWeatherHTTP(session: {
        let configuration = URLSessionConfiguration.ephemeral
        // A spinner is up while it loads; a forecast that takes longer isn't coming.
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 20
        configuration.httpAdditionalHeaders = ["Accept": "application/json, application/geo+json"]
        return URLSession(configuration: configuration)
    }())

    func data(for request: URLRequest) async throws(WeatherError) -> Data {
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where [.notConnectedToInternet, .networkConnectionLost, .cannotFindHost,
                                             .dnsLookupFailed].contains(error.code) {
            throw .offline
        } catch {
            throw .unavailable(nil)
        }
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw .unavailable(nil) }
        if let problem = Self.problem(status: status, saying: data) { throw problem }
        return data
    }

    /// What an answer's status means, or nil for a good one. A used-up quota comes back as 403 from
    /// WeatherAPI.com (its code 2007), which isn't a bad key, and as 409 or 503 from AccuWeather.
    static func problem(status: Int, saying data: Data) -> WeatherError? {
        switch status {
        case 200..<300: nil
        case 429: .rateLimited
        case 401, 403, 409, 503: saysQuota(data) ? .rateLimited : status < 409 ? .badKey : .unavailable(status)
        default: .unavailable(status)
        }
    }
}

/// Helpers for reading providers' JSON loosely: numbers can come as integers or decimals, and any field
/// can be missing.
enum JSON {
    static func object(_ data: Data) throws(WeatherError) -> [String: Any] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw .unreadable }
        return object
    }

    static func double(_ value: Any?) -> Double? {
        switch value {
        // Not `is Bool`, which any NSNumber holding 0 or 1 passes: only JSON's true and false are CFBooleans.
        case let number as NSNumber where CFGetTypeID(number) != CFBooleanGetTypeID(): finite(number.doubleValue)
        case let string as String: Double(string).flatMap(finite)
        default: nil
        }
    }

    /// Nothing a forecast holds is infinite or past a trillion, and turning one that is into an Int would trap.
    private static func finite(_ value: Double) -> Double? {
        value.isFinite && abs(value) < 1e12 ? value : nil
    }

    static func int(_ value: Any?) -> Int? { double(value).map { Int($0.rounded()) } }

    static func doubles(_ value: Any?) -> [Double?] { (value as? [Any])?.map(double) ?? [] }

    /// An ISO 8601 time, with or without fractional seconds.
    static func date(_ value: Any?) -> Date? {
        guard let text = value as? String else { return nil }
        return iso.date(from: text) ?? isoFractional.date(from: text)
    }

    nonisolated(unsafe) private static let iso = ISO8601DateFormatter()
    nonisolated(unsafe) private static let isoFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
}

extension Calendar {
    /// The calendar forecasts are laid out by, in a place's own time zone.
    static func gregorian(in timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}

extension URLComponents {
    /// `base` with `items` as its query, for building providers' requests.
    static func request(_ base: String, _ items: [String: String]) -> URLRequest? {
        guard var components = URLComponents(string: base) else { return nil }
        components.queryItems = items.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return components.url.map { URLRequest(url: $0) }
    }
}
