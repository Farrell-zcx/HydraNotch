import Combine
import CoreLocation
import Foundation

@MainActor
public final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published public var resolvedLocation: ResolvedPrayerLocation?
    @Published public var isDetecting: Bool = false
    @Published public var statusMessage: String = ""

    private let persistence: PersistenceService
    private let cacheFilename = "resolved-location.json"
    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private var fallbackTimer: Task<Void, Never>?

    public var onLocationUpdated: ((ResolvedPrayerLocation) -> Void)?

    public init(persistence: PersistenceService) {
        self.persistence = persistence
        self.resolvedLocation = persistence.load(ResolvedPrayerLocation.self, filename: cacheFilename)
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    public func detectLocation() {
        guard !isDetecting else { return }
        isDetecting = true
        statusMessage = "Mendeteksi lokasi Mac..."

        // Unbundled test binaries cannot prompt CoreLocation; jump straight to IP/timezone fallback
        guard Bundle.main.bundleIdentifier != nil else {
            fetchIPGeolocationFallback()
            return
        }

        let auth = manager.authorizationStatus
        switch auth {
        case .authorized, .authorizedAlways:
            manager.requestLocation()
            scheduleFallbackAfterTimeout()
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
            manager.requestLocation()
            scheduleFallbackAfterTimeout()
        case .denied, .restricted:
            fetchIPGeolocationFallback()
        @unknown default:
            fetchIPGeolocationFallback()
        }
    }

    private func scheduleFallbackAfterTimeout() {
        fallbackTimer?.cancel()
        fallbackTimer = Task {
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            if !Task.isCancelled && self.isDetecting {
                self.fetchIPGeolocationFallback()
            }
        }
    }

    nonisolated public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            let st = manager.authorizationStatus
            if st == .authorized || st == .authorizedAlways {
                if self.isDetecting || self.resolvedLocation?.sourceLabel != "GPS / Lokasi Mac" {
                    self.isDetecting = true
                    manager.requestLocation()
                }
            } else if self.isDetecting && (st == .denied || st == .restricted) {
                self.fetchIPGeolocationFallback()
            }
        }
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        Task { @MainActor in
            self.fallbackTimer?.cancel()
            self.reverseGeocodeAndSave(location: loc)
        }
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            if self.isDetecting {
                self.fallbackTimer?.cancel()
                self.fetchIPGeolocationFallback()
            }
        }
    }

    private func reverseGeocodeAndSave(location: CLLocation) {
        let tzHours = Double(TimeZone.current.secondsFromGMT()) / 3600.0
        geocoder.reverseGeocodeLocation(location) { [weak self] placemarks, _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                let place = placemarks?.first
                let city = place?.locality ?? place?.subAdministrativeArea ?? place?.administrativeArea ?? "Lokasi Mac"
                let region = place?.administrativeArea ?? place?.country ?? "Indonesia"
                let resolved = ResolvedPrayerLocation(
                    cityName: city,
                    region: region,
                    latitude: location.coordinate.latitude,
                    longitude: location.coordinate.longitude,
                    timezoneHours: tzHours,
                    sourceLabel: "GPS / Lokasi Mac"
                )
                self.commit(resolved)
            }
        }
    }

    public func fetchIPGeolocationFallback() {
        guard let url = URL(string: "https://ipwho.is/") else {
            applyTimezoneFallback()
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 5
        req.setValue("HydraNotch/1.1", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: req) { [weak self] data, _, error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if error == nil, let data = data,
                   let parsed = Self.parseIPWhoIsJSON(data) {
                    self.commit(parsed)
                } else {
                    self.applyTimezoneFallback()
                }
            }
        }.resume()
    }

    nonisolated public static func parseIPWhoIsJSON(_ data: Data) -> ResolvedPrayerLocation? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (obj["success"] as? Bool) == true,
              let lat = obj["latitude"] as? Double,
              let lon = obj["longitude"] as? Double else {
            return nil
        }
        let city = (obj["city"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Lokasi Terdeteksi"
        let region = (obj["region"] as? String) ?? ""
        var tzHours = Double(TimeZone.current.secondsFromGMT()) / 3600.0
        if let tzDict = obj["timezone"] as? [String: Any], let offsetSec = tzDict["offset"] as? Int {
            tzHours = Double(offsetSec) / 3600.0
        }
        return ResolvedPrayerLocation(
            cityName: city,
            region: region,
            latitude: lat,
            longitude: lon,
            timezoneHours: tzHours,
            sourceLabel: "Lokasi Jaringan"
        )
    }

    private func applyTimezoneFallback() {
        if let cached = resolvedLocation {
            isDetecting = false
            statusMessage = "Memakai lokasi tersimpan: \(cached.cityName)"
            onLocationUpdated?(cached)
            return
        }
        let tz = TimeZone.current.identifier
        let fallbackCity: PrayerCity
        if tz.contains("Makassar") {
            fallbackCity = PrayerCity.presets.first { $0.name == "Makassar" } ?? PrayerCity.presets[1]
        } else if tz.contains("Jayapura") {
            fallbackCity = PrayerCity.presets.first { $0.name == "Jayapura" } ?? PrayerCity.presets[1]
        } else {
            fallbackCity = PrayerCity.presets.first { $0.name == "Jakarta" } ?? PrayerCity.presets[1]
        }
        let resolved = ResolvedPrayerLocation(
            cityName: fallbackCity.name,
            region: fallbackCity.province,
            latitude: fallbackCity.latitude,
            longitude: fallbackCity.longitude,
            timezoneHours: fallbackCity.timezoneHours,
            sourceLabel: "Zona Waktu Mac"
        )
        commit(resolved)
    }

    private func commit(_ location: ResolvedPrayerLocation) {
        resolvedLocation = location
        isDetecting = false
        statusMessage = "\(location.cityName) (\(location.sourceLabel))"
        persistence.save(location, filename: cacheFilename)
        onLocationUpdated?(location)
    }
}
