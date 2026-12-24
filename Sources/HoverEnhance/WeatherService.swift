import Foundation
import Observation

/// Gets forecasts for the popup from the provider and place set in Settings. A forecast is kept ten
/// minutes; an older one, up to a few hours old, is shown at once while a new one loads.
@MainActor
final class WeatherService {
    static let shared = WeatherService()

    static let freshFor: TimeInterval = 10 * 60
    static let keptFor: TimeInterval = 3 * 60 * 60
    /// How long a provider's no (a spent allowance, a key it turned down) is taken as the answer, so each
    /// hover doesn't spend more of a small allowance being told no again.
    static let refusedFor: TimeInterval = 60

    private let http: any WeatherHTTP
    private let currentLocation: () async throws(WeatherError) -> WeatherPlace
    private let savedKey: (WeatherProviderID) -> String?
    private var reports: [Key: WeatherReport] = [:]
    private var loading: [Key: Task<Result<WeatherReport, WeatherError>, Never>] = [:]
    /// Kept with the key it was for: a new key is asked about at once.
    private var refusals: [Key: (error: WeatherError, apiKey: String?, time: Date)] = [:]

    private struct Key: Hashable {
        let provider: WeatherProviderID
        let coordinate: Coordinate
        /// A forecast from before US alerts were turned on has none, which doesn't mean there are none.
        let asksNWS: Bool

        init(_ provider: WeatherProviderID, at place: WeatherPlace, alertsFromNWS: Bool) {
            self.provider = provider
            coordinate = place.coordinate.rounded
            asksNWS = alertsFromNWS && !provider.hasAlerts && NWSAlerts.covers(place)
        }
    }

    init(http: any WeatherHTTP = URLSessionWeatherHTTP.shared,
         currentLocation: @escaping () async throws(WeatherError) -> WeatherPlace = { () async throws(WeatherError) in try await CurrentLocation.shared.place() },
         key: @escaping (WeatherProviderID) -> String? = { Keychain.string(for: $0.keychainAccount) }) {
        self.http = http
        self.currentLocation = currentLocation
        savedKey = key
    }

    /// The place a choice means: itself, or wherever the Mac is.
    func place(for choice: WeatherLocationChoice?) async throws(WeatherError) -> WeatherPlace {
        switch choice {
        case nil: throw .noLocation
        case .place(let place)?: return place
        case .current?: return try await currentLocation()
        }
    }

    /// A forecast already here for the place, however old, if it's young enough to show.
    func kept(_ provider: WeatherProviderID, at place: WeatherPlace, alertsFromNWS: Bool) -> WeatherReport? {
        reports[Key(provider, at: place, alertsFromNWS: alertsFromNWS)].flatMap {
            Date().timeIntervalSince($0.fetched) < Self.keptFor ? $0 : nil
        }
    }

    /// A forecast from the provider, unless one fetched in the last ten minutes is here. Lookups for the
    /// same place share one request.
    func report(_ provider: WeatherProviderID, at place: WeatherPlace, alertsFromNWS: Bool, now: Date = Date()) async -> Result<WeatherReport, WeatherError> {
        let key = Key(provider, at: place, alertsFromNWS: alertsFromNWS)
        if let report = reports[key], now.timeIntervalSince(report.fetched) < Self.freshFor { return .success(report) }
        if let task = loading[key] { return await task.value }
        let apiKey = savedKey(provider)
        if let refusal = refusals[key], refusal.apiKey == apiKey, now.timeIntervalSince(refusal.time) < Self.refusedFor { return .failure(refusal.error) }
        let http = http
        let asksNWS = key.asksNWS
        let lastAlerts = reports[key]?.alerts ?? []
        let task = Task { () -> Result<WeatherReport, WeatherError> in
            if provider.needsKey, apiKey?.isEmpty != false { return .failure(.needsKey) }
            // Alongside the forecast, so a slow answer doesn't hold it up.
            async let alerts = asksNWS ? try? await NWSAlerts.alerts(at: place.coordinate, using: http) : nil
            do throws(WeatherError) {
                var report = try await provider.source.report(at: place.coordinate, key: apiKey, timeZone: place.timeZone, using: http)
                // Alerts are extra: the forecast stands without them. A lookup that failed says nothing
                // about the alerts found last time, which stay until they end.
                if asksNWS { report.alerts = await alerts ?? lastAlerts }
                return .success(report)
            } catch {
                return .failure(error)
            }
        }
        loading[key] = task
        let result = await task.value
        loading[key] = nil
        switch result {
        case .success(let report):
            // Places left behind, as on a laptop that travels, aren't kept past their use.
            reports = reports.filter { now.timeIntervalSince($0.value.fetched) < Self.keptFor }
            refusals = refusals.filter { now.timeIntervalSince($0.value.time) < Self.refusedFor }
            reports[key] = report
            refusals[key] = nil
        case .failure(let error):
            if error == .rateLimited || error == .badKey { refusals[key] = (error, apiKey, now) }
        }
        return result
    }
}

/// What the popup shows, kept up to date while it's open.
@MainActor @Observable
final class WeatherPopupModel {
    enum State: Equatable {
        case loading
        case report(WeatherReport, place: WeatherPlace)
        case problem(WeatherError)
    }

    private(set) var state: State = .loading
    /// A newer forecast is loading behind the one shown.
    private(set) var isRefreshing = false
    /// The newer forecast didn't come, so the one shown is the old one.
    private(set) var refreshFailed = false
    /// Whether the place is wherever the Mac is, rather than one picked.
    var isCurrentLocation: Bool { location == .current }
    let provider: WeatherProviderID
    let units: WeatherUnits
    let hidden: Set<WeatherSection>
    @ObservationIgnored private let service: WeatherService
    @ObservationIgnored private var location: WeatherLocationChoice?
    @ObservationIgnored private let alertsFromNWS: Bool

    init(settings: AppSettings, service: WeatherService = .shared) {
        provider = settings.weatherProvider
        units = settings.weatherUnits
        hidden = settings.weatherHiddenSections
        location = settings.weatherLocation
        // Not when alerts are hidden: there'd be nothing to show for sending the location.
        alertsFromNWS = settings.weatherUsesNWSAlerts && !settings.weatherHiddenSections.contains(.alerts)
        self.service = service
    }

    /// Already showing `state`, for tests and for checking the popup's look.
    init(showing state: State, provider: WeatherProviderID, units: WeatherUnits, hidden: Set<WeatherSection> = [], service: WeatherService = .shared) {
        self.state = state
        self.provider = provider
        self.units = units
        self.hidden = hidden
        location = nil
        alertsFromNWS = false
        self.service = service
    }

    /// Starts over with another location, as when the popup's Use Current Location is clicked.
    func use(_ choice: WeatherLocationChoice) async {
        location = choice
        await retry()
    }

    func retry() async {
        state = .loading
        await load()
    }

    /// Returns once there's something to show: a kept forecast at once (a newer one keeps loading behind
    /// it), or else a new forecast or what went wrong.
    func load() async {
        let place: WeatherPlace
        do throws(WeatherError) {
            place = try await service.place(for: location)
        } catch {
            state = .problem(error)
            return
        }
        refreshFailed = false
        if let kept = service.kept(provider, at: place, alertsFromNWS: alertsFromNWS) {
            state = .report(kept, place: place)
            if Date().timeIntervalSince(kept.fetched) >= WeatherService.freshFor {
                isRefreshing = true
                Task {
                    switch await service.report(provider, at: place, alertsFromNWS: alertsFromNWS) {
                    case .success(let report): state = .report(report, place: place)
                    case .failure: refreshFailed = true
                    }
                    isRefreshing = false
                }
            }
            return
        }
        switch await service.report(provider, at: place, alertsFromNWS: alertsFromNWS) {
        case .success(let report): state = .report(report, place: place)
        case .failure(let error): state = .problem(error)
        }
    }
}
