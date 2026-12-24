import Foundation

/// A place on Earth, in degrees.
struct Coordinate: Codable, Hashable, Sendable {
    var latitude: Double
    var longitude: Double

    /// "40.71,-74.01": enough for any forecast (about a kilometer), and no closer, for privacy.
    var query: String { String(format: "%.2f,%.2f", latitude, longitude) }

    /// Rounded to about a kilometer, as `query` sends it, for keying caches.
    var rounded: Coordinate {
        Coordinate(latitude: (latitude * 100).rounded() / 100, longitude: (longitude * 100).rounded() / 100)
    }
}

/// A forecast for one place, whichever provider it came from, in metric units: degrees Celsius, meters
/// per second, hectopascals, millimeters, and kilometers. Anything a provider doesn't give is nil or empty.
struct WeatherReport: Sendable, Equatable {
    var provider: WeatherProviderID
    /// When it was fetched.
    var fetched: Date
    /// The place's time zone, for its hours and days.
    var timeZone: TimeZone
    var current: Current
    /// The next hour, minute by minute or every 15 minutes, where the provider has it.
    var minutely: [Minute] = []
    var hourly: [Hour] = []
    var daily: [Day] = []
    var air: AirQuality?
    /// Today's pollen, by kind, where the provider forecasts it.
    var pollen: [Pollen] = []
    var alerts: [WeatherAlert] = []
    /// A forecaster's line on the days ahead, as "Rain Tuesday night into Wednesday".
    var summary: String?
    /// The provider's own page for the place.
    var link: URL?

    struct Current: Sendable, Equatable {
        var condition: WeatherCondition
        var isDay = true
        var temperature: Double
        var feelsLike: Double?
        /// How it feels out of the sun.
        var feelsLikeInShade: Double?
        /// Percent.
        var humidity: Double?
        var dewPoint: Double?
        /// At sea level.
        var pressure: Double?
        /// Where the provider says which way pressure is heading; otherwise it comes from the hours ahead.
        var pressureTendency: PressureTrend?
        var windSpeed: Double?
        var windGust: Double?
        /// Where the wind comes from, in degrees clockwise from north.
        var windDirection: Double?
        var visibility: Double?
        var uvIndex: Double?
        /// Percent.
        var cloudCover: Double?
        /// Degrees warmer than this time yesterday, or colder when negative.
        var changeSinceYesterday: Double?
        /// Millimeters in the last 24 hours.
        var precipitationLast24Hours: Double?
    }

    struct Minute: Sendable, Equatable {
        var time: Date
        /// Millimeters an hour.
        var intensity: Double
    }

    struct Hour: Sendable, Equatable {
        var time: Date
        var condition: WeatherCondition
        var isDay = true
        var temperature: Double
        /// Percent.
        var precipitationChance: Double?
        /// Millimeters in the hour.
        var precipitation: Double?
        var pressure: Double?
    }

    struct Day: Sendable, Equatable {
        /// The day's start, in the place's time zone.
        var date: Date
        var condition: WeatherCondition
        var high: Double
        var low: Double
        /// Percent.
        var precipitationChance: Double?
        /// Millimeters in the day.
        var precipitation: Double?
        var sunrise: Date?
        var sunset: Date?
        var uvIndexMax: Double?
    }

    struct AirQuality: Sendable, Equatable {
        /// The US EPA's index for these concentrations, in micrograms per cubic meter, from its breakpoints
        /// for particles (PM2.5 as revised in 2024) and ozone: for providers that give the amounts but not
        /// the index.
        /// shortcut: takes the reading now for the 8 to 24 hours the EPA averages, so it can run high at a
        /// day's peak; use averages if a provider starts to give them.
        static func usIndex(pm25: Double?, pm10: Double?, ozone: Double? = nil) -> Int? {
            func index(_ value: Double?, _ breakpoints: [(Double, Double, Int, Int)]) -> Int? {
                guard let value, value >= 0 else { return nil }
                for (low, high, indexLow, indexHigh) in breakpoints where value <= high {
                    return Int((Double(indexHigh - indexLow) / (high - low) * (value - low) + Double(indexLow)).rounded())
                }
                return 500
            }
            let fine = index(pm25.map { ($0 * 10).rounded(.down) / 10 }, [(0, 9, 0, 50), (9.1, 35.4, 51, 100), (35.5, 55.4, 101, 150),
                                                                         (55.5, 125.4, 151, 200), (125.5, 225.4, 201, 300), (225.5, 325.4, 301, 500)])
            let coarse = index(pm10.map { $0.rounded(.down) }, [(0, 54, 0, 50), (55, 154, 51, 100), (155, 254, 101, 150), (255, 354, 151, 200),
                                                                (355, 424, 201, 300), (425, 604, 301, 500)])
            // In parts per billion, 1.962 micrograms each at 25°C.
            let gas = index(ozone.map { ($0 / 1.962).rounded(.down) }, [(0, 54, 0, 50), (55, 70, 51, 100), (71, 85, 101, 150), (86, 105, 151, 200),
                                                                        (106, 200, 201, 300), (201, 604, 301, 500)])
            return [fine, coarse, gas].compactMap { $0 }.max()
        }

        /// The US EPA's index, 0–500.
        var usIndex: Int?
        /// The European Environment Agency's index, 0–100+.
        var europeanIndex: Int?
        /// The provider's own rating, for providers that give no index.
        var rating: Rating?
        /// What most of it is, in the provider's words: "Ozone", "PM2.5".
        var mainPollutant: String?
        /// Micrograms per cubic meter.
        var pm25: Double?
    }

    /// A provider's word for a level, as "Moderate", and where it stands, from 0 for the least up to 5.
    struct Rating: Sendable, Equatable {
        var name: String
        var level: Int
    }

    /// One kind of pollen's forecast for the day.
    struct Pollen: Sendable, Equatable {
        enum Kind: String, Sendable, CaseIterable {
            case tree, grass, ragweed, mold

            var name: String {
                switch self {
                case .tree: "Tree"
                case .grass: "Grass"
                case .ragweed: "Ragweed"
                case .mold: "Mold"
                }
            }
        }

        var kind: Kind
        /// "Low", "Moderate", "High", "Very high".
        var rating: Rating
    }

    /// The steps from the one under way on, at most `count`.
    func upcomingHours(_ count: Int, from now: Date = Date()) -> [Hour] {
        Array(hourly.drop { $0.time.addingTimeInterval(stepLength) <= now }.prefix(count))
    }

    /// The forecast for the next day, from the step now on: 25 hours, or nine 3-hour steps where that's
    /// what the provider gives.
    func nextDay(from now: Date = Date()) -> [Hour] {
        let upcoming = hourly.drop { $0.time.addingTimeInterval(stepLength) <= now }
        guard let start = upcoming.first?.time else { return [] }
        return Array(upcoming.prefix { $0.time <= start.addingTimeInterval(24 * 3600) })
    }

    /// Seconds between forecast steps: an hour, or three.
    var stepLength: TimeInterval {
        guard hourly.count >= 2 else { return 3600 }
        return max(3600, hourly[1].time.timeIntervalSince(hourly[0].time))
    }

    /// Whether air pressure is rising or falling: as the provider says, or over the next three hours of
    /// the hourly forecast.
    func pressureTrend(from now: Date = Date()) -> PressureTrend? {
        if let tendency = current.pressureTendency { return tendency }
        // Forecast against forecast: a station's reading can differ from the model by a hectopascal or so.
        guard let start = upcomingHours(1, from: now).first, let first = start.pressure ?? current.pressure,
              let later = hourly.first(where: { $0.time >= start.time.addingTimeInterval(3 * 3600) })?.pressure else { return nil }
        let change = later - first
        return abs(change) < 1 ? .steady : change > 0 ? .rising : .falling
    }

    enum PressureTrend: Sendable { case rising, steady, falling }

    /// Alerts that haven't ended: a report is kept a while, and an alert in it can end meanwhile.
    func activeAlerts(at now: Date = Date()) -> [WeatherAlert] { alerts.current(at: now) }

    /// What the next hour holds for rain or snow, from minute-by-minute data where there is some, or the
    /// next hour's chance otherwise.
    func nextHourPrecipitation(from now: Date = Date()) -> NextHour? {
        // Each entry covers its step, a minute or a quarter hour, from its time: the one under way counts.
        let step = minutely.count >= 2 ? minutely[1].time.timeIntervalSince(minutely[0].time) : 60
        let minutes = minutely.filter { $0.time.addingTimeInterval(step) > now && $0.time < now.addingTimeInterval(3600) }
        // A forecast kept a while has fewer minutes left, too few to say how the whole hour goes.
        let coversHour = minutes.last.map { $0.time.addingTimeInterval(step) >= now.addingTimeInterval(45 * 60) } ?? false
        // A tenth of a millimeter an hour is the least anyone notices.
        if let start = minutes.first(where: { $0.intensity >= 0.1 }) {
            if start.time > now { return .starting(start.time) }
            let end = minutes.drop { $0.intensity >= 0.1 }.first { $0.intensity < 0.1 }
            if end != nil || coversHour { return .now(until: end?.time) }
        } else if coversHour {
            return .dry
        }
        // A 3-hour step's chance is for the hours up to its time.
        if stepLength > 3600 {
            guard let next = hourly.first(where: { $0.time > now }), let chance = next.precipitationChance else { return nil }
            return .chance(chance, by: next.time)
        }
        return upcomingHours(1, from: now).first?.precipitationChance.map { .chance($0) }
    }

    enum NextHour: Sendable, Equatable {
        /// Falling now, stopping then if it does within the hour.
        case now(until: Date?)
        case starting(Date)
        /// Nothing falling all hour.
        case dry
        /// Only a chance is known, in percent: this hour's, or the one up to a time.
        case chance(Double, by: Date? = nil)
    }
}

/// What the sky's doing, in the few kinds every provider can be mapped onto.
enum WeatherCondition: String, Sendable, CaseIterable {
    case clear, mostlyClear, partlyCloudy, cloudy, fog, haze, drizzle, rain, heavyRain, freezingRain, sleet,
         snow, heavySnow, thunderstorm, hail, windy

    var name: String {
        switch self {
        case .clear: "Clear"
        case .mostlyClear: "Mostly clear"
        case .partlyCloudy: "Partly cloudy"
        case .cloudy: "Cloudy"
        case .fog: "Fog"
        case .haze: "Haze"
        case .drizzle: "Drizzle"
        case .rain: "Rain"
        case .heavyRain: "Heavy rain"
        case .freezingRain: "Freezing rain"
        case .sleet: "Sleet"
        case .snow: "Snow"
        case .heavySnow: "Heavy snow"
        case .thunderstorm: "Thunderstorms"
        case .hail: "Hail"
        case .windy: "Windy"
        }
    }

    /// An SF Symbol, meant for multicolor rendering.
    func symbol(isDay: Bool) -> String {
        switch self {
        case .clear: isDay ? "sun.max.fill" : "moon.stars.fill"
        case .mostlyClear: isDay ? "sun.max.fill" : "moon.fill"
        case .partlyCloudy: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case .cloudy: "cloud.fill"
        case .fog: "cloud.fog.fill"
        case .haze: isDay ? "sun.haze.fill" : "moon.haze.fill"
        case .drizzle: "cloud.drizzle.fill"
        case .rain: isDay ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill"
        case .heavyRain: "cloud.heavyrain.fill"
        case .freezingRain, .sleet: "cloud.sleet.fill"
        case .snow: "cloud.snow.fill"
        case .heavySnow: "snowflake"
        case .thunderstorm: isDay ? "cloud.sun.bolt.fill" : "cloud.moon.bolt.fill"
        case .hail: "cloud.hail.fill"
        case .windy: "wind"
        }
    }

    /// How much it matters, for a day's summary: storms over snow over rain over gray skies over clear.
    private var severity: Int {
        [.clear, .mostlyClear, .partlyCloudy, .cloudy, .windy, .haze, .fog, .drizzle, .rain, .sleet, .freezingRain, .snow,
         .heavyRain, .heavySnow, .hail, .thunderstorm].firstIndex(of: self) ?? 0
    }

    /// The most notable of several, as a day's worth of steps is summed up.
    static func worst(_ conditions: [WeatherCondition]) -> WeatherCondition {
        conditions.max { $0.severity < $1.severity } ?? .cloudy
    }

    /// What's falling, in a word, for "Rain starting around…": snow or sleet where the sky says so.
    var precipitationWord: String {
        switch self {
        case .snow, .heavySnow: "Snow"
        case .sleet: "Sleet"
        case .freezingRain: "Freezing rain"
        case .hail: "Hail"
        default: "Rain"
        }
    }

    /// Whether anything is falling.
    var isPrecipitation: Bool {
        switch self {
        case .drizzle, .rain, .heavyRain, .freezingRain, .sleet, .snow, .heavySnow, .thunderstorm, .hail: true
        case .clear, .mostlyClear, .partlyCloudy, .cloudy, .fog, .haze, .windy: false
        }
    }
}

/// A watch or warning for the place.
struct WeatherAlert: Sendable, Equatable {
    enum Severity: Int, Sendable, Comparable {
        case unknown, minor, moderate, severe, extreme

        init(_ text: String?) {
            switch text?.lowercased() {
            case "extreme": self = .extreme
            case "severe": self = .severe
            case "moderate": self = .moderate
            case "minor": self = .minor
            default: self = .unknown
            }
        }

        static func < (lhs: Severity, rhs: Severity) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    var title: String
    var severity: Severity = .unknown
    var ends: Date?
    /// Who issued it.
    var source: String?
    /// More about it, on the web.
    var url: URL?
}

/// The Moon's phase, worked out from the date: every provider's answer would be the same.
struct MoonPhase: Sendable, Equatable {
    /// 0 at new moon, 0.5 at full, back to 1.
    let fraction: Double

    /// A new moon to count from (6 January 2000, 18:14 UTC) and the average lunar month, in days.
    private static let knownNewMoon = Date(timeIntervalSince1970: 947_182_440)
    private static let synodicMonth = 29.530_588_853

    init(at date: Date) {
        let days = date.timeIntervalSince(Self.knownNewMoon) / 86400
        let cycles = days / Self.synodicMonth
        fraction = cycles - cycles.rounded(.down)
    }

    /// The share of the face that's lit, 0 to 1.
    var illumination: Double { (1 - cos(2 * .pi * fraction)) / 2 }

    private var index: Int { Int((fraction * 8).rounded()) % 8 }

    var name: String {
        ["New moon", "Waxing crescent", "First quarter", "Waxing gibbous", "Full moon", "Waning gibbous", "Last quarter",
         "Waning crescent"][index]
    }

    var symbol: String {
        ["moonphase.new.moon", "moonphase.waxing.crescent", "moonphase.first.quarter", "moonphase.waxing.gibbous",
         "moonphase.full.moon", "moonphase.waning.gibbous", "moonphase.last.quarter", "moonphase.waning.crescent"][index]
    }
}

/// The menu bar item hovering shows the forecast for: Apple's Weather.
enum WeatherTrigger {
    static let bundleID = "com.apple.weather.menu"

    static func matches(_ info: HoverInfo) -> Bool {
        info.bundleID == bundleID && info.subrole == "AXMenuExtra"
    }
}

extension [WeatherAlert] {
    /// Without those that have ended or that repeat another, as updates to an alert do; most severe first.
    func current(at now: Date) -> [WeatherAlert] {
        var seen = Set<String>()
        return filter { alert in
            if let ends = alert.ends, ends < now { return false }
            return seen.insert("\(alert.title)|\(alert.ends?.timeIntervalSince1970 ?? 0)").inserted
        }
        .sorted { $0.severity > $1.severity }
    }
}
