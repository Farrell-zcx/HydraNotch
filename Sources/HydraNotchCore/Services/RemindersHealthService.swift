import AppKit
import Combine
import Foundation
import UserNotifications

// Offline Kemenag Indonesia astronomical prayer time calculator (Fajr 20 deg, Isha 18 deg, +2 min ihtiyat).
public enum PrayerCalculator {
    public static func calculate(for city: PrayerCity, date: Date = Date()) -> [PrayerTimeEntry] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: Int(city.timezoneHours * 3600)) ?? .current
        let comps = cal.dateComponents([.year, .month, .day], from: date)
        let year = comps.year ?? 2026
        let month = comps.month ?? 1
        let day = comps.day ?? 1

        let jd = julianDay(year: year, month: month, day: day) - city.longitude / (15.0 * 24.0)
        let (decl, eqt) = sunPosition(jd: jd)
        let noonHours = 12.0 + city.timezoneHours - (city.longitude / 15.0) - (eqt / 60.0)

        let subuhH = timeForAngle(angleDeg: -20.0, latDeg: city.latitude, declRad: decl, noon: noonHours, isMorning: true) + (2.0 / 60.0)
        let terbitH = timeForAngle(angleDeg: -0.833, latDeg: city.latitude, declRad: decl, noon: noonHours, isMorning: true) - (2.0 / 60.0)
        let dzuhurH = noonHours + (2.0 / 60.0)
        let asharAngle = asharElevationDeg(latDeg: city.latitude, declRad: decl, shadowFactor: 1.0)
        let asharH = timeForAngle(angleDeg: asharAngle, latDeg: city.latitude, declRad: decl, noon: noonHours, isMorning: false) + (2.0 / 60.0)
        let maghribH = timeForAngle(angleDeg: -0.833, latDeg: city.latitude, declRad: decl, noon: noonHours, isMorning: false) + (2.0 / 60.0)
        let isyaH = timeForAngle(angleDeg: -18.0, latDeg: city.latitude, declRad: decl, noon: noonHours, isMorning: false) + (2.0 / 60.0)

        let items: [(String, Double)] = [
            ("Subuh", subuhH),
            ("Terbit", terbitH),
            ("Dzuhur", dzuhurH),
            ("Ashar", asharH),
            ("Maghrib", maghribH),
            ("Isya", isyaH)
        ]

        let baseDay = cal.startOfDay(for: date)
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        fmt.timeZone = cal.timeZone

        return items.map { name, hours in
            let normalized = ((hours.truncatingRemainder(dividingBy: 24.0)) + 24.0).truncatingRemainder(dividingBy: 24.0)
            let secs = Int(round(normalized * 3600.0))
            let targetDate = baseDay.addingTimeInterval(TimeInterval(secs))
            return PrayerTimeEntry(name: name, date: targetDate, formattedTime: fmt.string(from: targetDate))
        }
    }

    private static func julianDay(year: Int, month: Int, day: Int) -> Double {
        var y = year
        var m = month
        if m <= 2 {
            y -= 1
            m += 12
        }
        let a = Double(y / 100)
        let b = 2.0 - a + floor(a / 4.0)
        return floor(365.25 * Double(y + 4716)) + floor(30.6001 * Double(m + 1)) + Double(day) + b - 1524.5
    }

    private static func sunPosition(jd: Double) -> (declinationRad: Double, eqTimeMinutes: Double) {
        let d = jd - 2451545.0
        let g = deg2rad((357.529 + 0.98560028 * d).truncatingRemainder(dividingBy: 360.0))
        let q = (280.459 + 0.98564736 * d).truncatingRemainder(dividingBy: 360.0)
        let l = deg2rad((q + 1.915 * sin(g) + 0.020 * sin(2 * g)).truncatingRemainder(dividingBy: 360.0))
        let e = deg2rad(23.439 - 0.00000036 * d)
        let ra = rad2deg(atan2(cos(e) * sin(l), cos(l))) / 15.0
        let decl = asin(sin(e) * sin(l))
        var eqt = q / 15.0 - fixHour(ra)
        if eqt > 12 { eqt -= 24 }
        if eqt < -12 { eqt += 24 }
        return (decl, eqt * 60.0)
    }

    private static func timeForAngle(angleDeg: Double, latDeg: Double, declRad: Double, noon: Double, isMorning: Bool) -> Double {
        let lat = deg2rad(latDeg)
        let alt = deg2rad(angleDeg)
        let cosHA = (sin(alt) - sin(lat) * sin(declRad)) / (cos(lat) * cos(declRad))
        let clamped = min(1.0, max(-1.0, cosHA))
        let haHours = rad2deg(acos(clamped)) / 15.0
        return isMorning ? (noon - haHours) : (noon + haHours)
    }

    private static func asharElevationDeg(latDeg: Double, declRad: Double, shadowFactor: Double) -> Double {
        let lat = deg2rad(latDeg)
        let diff = abs(lat - declRad)
        return rad2deg(atan(1.0 / (shadowFactor + tan(diff))))
    }

    private static func fixHour(_ h: Double) -> Double {
        ((h.truncatingRemainder(dividingBy: 24.0)) + 24.0).truncatingRemainder(dividingBy: 24.0)
    }

    private static func deg2rad(_ d: Double) -> Double { d * .pi / 180.0 }
    private static func rad2deg(_ r: Double) -> Double { r * 180.0 / .pi }
}

private struct StoredScreenTimeDay: Codable {
    var dateKey: String
    var entries: [String: ScreenTimeEntry]
}

@MainActor
public final class RemindersHealthService: ObservableObject {
    @Published public var prayerSchedule: [PrayerTimeEntry] = []
    @Published public var activeCityLabel: String = "Purwokerto"
    @Published public var activeLocationSource: String = "Manual"
    @Published public var nextPrayer: PrayerTimeEntry?
    @Published public var nextPrayerCountdown: String = ""
    @Published public var screenTimeToday: [ScreenTimeEntry] = []
    @Published public var totalScreenTimeSeconds: Int = 0
    @Published public var drinkSecondsRemaining: Int = 3600
    @Published public var moveSecondsRemaining: Int = 2700
    @Published public var activeNudgeBanner: String?

    private let persistence: PersistenceService
    private let screenTimeFilename = "screentime.json"
    private var dayKey: String = ""
    private var screenMap: [String: ScreenTimeEntry] = [:]
    private var notifiedPrayerKeys: Set<String> = []
    private var lastMinuteKey: String = ""
    private var tickCounter = 0
    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var cancellables: Set<AnyCancellable> = []

    private var city: PrayerCity = PrayerCity.presets[0]
    private var locationMode: PrayerLocationMode = .auto
    private var hasConfiguredOnce = false
    private var drinkEnabled = true
    private var drinkInterval = 60
    private var moveEnabled = true
    private var moveInterval = 45
    private var prayerEnabled = true

    public let locationService: LocationService
    public var onAlertTriggered: ((String) -> Void)?

    public init(persistence: PersistenceService) {
        self.persistence = persistence
        self.locationService = LocationService(persistence: persistence)
        loadTodayScreenTime()
        self.locationService.onLocationUpdated = { [weak self] resolved in
            guard let self = self, self.locationMode == .auto else { return }
            self.city = resolved.asPrayerCity
            self.activeCityLabel = resolved.cityName
            self.activeLocationSource = resolved.sourceLabel
            self.recalculatePrayers()
        }
        self.locationService.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    public func configure(settings: AppSettings) {
        let switchedToAuto = (!hasConfiguredOnce || locationMode != .auto) && settings.prayerLocationMode == .auto
        hasConfiguredOnce = true
        locationMode = settings.prayerLocationMode
        if locationMode == .auto {
            if let resolved = locationService.resolvedLocation {
                city = resolved.asPrayerCity
                activeCityLabel = resolved.cityName
                activeLocationSource = resolved.sourceLabel
                let isStale = Date().timeIntervalSince(resolved.updatedAt) > 1800
                if switchedToAuto || isStale {
                    locationService.detectLocation()
                }
            } else {
                let fallback = PrayerCity.presets.first { $0.name == settings.prayerCityName } ?? PrayerCity.presets[0]
                city = fallback
                activeCityLabel = fallback.name
                activeLocationSource = "Mendeteksi..."
                locationService.detectLocation()
            }
        } else {
            let matched = PrayerCity.presets.first { $0.name == settings.prayerCityName } ?? PrayerCity.presets[0]
            city = matched
            activeCityLabel = matched.name
            activeLocationSource = "Manual"
        }
        drinkEnabled = settings.drinkReminderEnabled
        drinkInterval = max(5, settings.drinkIntervalMinutes)
        moveEnabled = settings.moveReminderEnabled
        moveInterval = max(5, settings.moveIntervalMinutes)
        prayerEnabled = settings.prayerReminderEnabled
        drinkSecondsRemaining = min(drinkSecondsRemaining, drinkInterval * 60)
        moveSecondsRemaining = min(moveSecondsRemaining, moveInterval * 60)
        recalculatePrayers()
    }

    public func refreshLocationNow() {
        locationMode = .auto
        locationService.detectLocation()
    }

    public func start() {
        recalculatePrayers()
        timer?.invalidate()
        let t = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.stepFiveSeconds()
            }
        }
        t.tolerance = 1.0
        timer = t
        if wakeObserver == nil {
            wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    guard let self = self, self.locationMode == .auto else { return }
                    self.locationService.detectLocation()
                }
            }
        }
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
        if let obs = wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            wakeObserver = nil
        }
    }

    public func triggerTestReminder(title: String, body: String) {
        fireAlert(title: title, body: body)
    }

    public func dismissBanner() {
        activeNudgeBanner = nil
    }

    public func recalculatePrayers(now: Date = Date()) {
        prayerSchedule = PrayerCalculator.calculate(for: city, date: now)
        if let upcoming = prayerSchedule.first(where: { $0.name != "Terbit" && $0.date > now }) {
            nextPrayer = upcoming
            let diff = max(0, Int(upcoming.date.timeIntervalSince(now)))
            let h = diff / 3600
            let m = (diff % 3600) / 60
            nextPrayerCountdown = h > 0 ? "\(h)j \(m)m" : "\(m)m"
        } else {
            let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: now) ?? now
            let nextDay = PrayerCalculator.calculate(for: city, date: tomorrow)
            if let subuh = nextDay.first {
                nextPrayer = subuh
                let diff = max(0, Int(subuh.date.timeIntervalSince(now)))
                nextPrayerCountdown = "\(diff / 3600)j \((diff % 3600) / 60)m"
            }
        }
    }

    private func stepFiveSeconds() {
        let now = Date()
        recordActiveApp(seconds: 5, now: now)

        if drinkEnabled {
            drinkSecondsRemaining -= 5
            if drinkSecondsRemaining <= 0 {
                drinkSecondsRemaining = drinkInterval * 60
                fireAlert(title: "Waktunya Minum Air", body: "Sudah \(drinkInterval) menit. Minum segelas air dulu.")
            }
        }
        if moveEnabled {
            moveSecondsRemaining -= 5
            if moveSecondsRemaining <= 0 {
                moveSecondsRemaining = moveInterval * 60
                fireAlert(title: "Waktunya Bergerak", body: "Kamu sudah duduk \(moveInterval) menit. Regangkan badan sebentar.")
            }
        }

        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        let hhmm = fmt.string(from: now)
        if hhmm != lastMinuteKey {
            lastMinuteKey = hhmm
            recalculatePrayers(now: now)
            if prayerEnabled {
                for p in prayerSchedule where p.name != "Terbit" && p.formattedTime == hhmm {
                    let key = "\(dayKey)-\(p.name)"
                    if !notifiedPrayerKeys.contains(key) {
                        notifiedPrayerKeys.insert(key)
                        fireAlert(title: "Waktu Sholat \(p.name)", body: "Sudah masuk waktu \(p.name) untuk \(city.name) (\(p.formattedTime)).")
                    }
                }
            }
        }

        tickCounter += 1
        if tickCounter % 6 == 0 {
            persistScreenTime()
        }
        // Re-check device location hourly in auto mode in case the user moved to another city
        if locationMode == .auto && tickCounter % 720 == 0 {
            locationService.detectLocation()
        }
    }

    private func recordActiveApp(seconds: Int, now: Date) {
        let today = currentDayKey(now)
        if today != dayKey {
            dayKey = today
            screenMap = [:]
            notifiedPrayerKeys = []
        }
        guard let front = NSWorkspace.shared.frontmostApplication,
              let bundleID = front.bundleIdentifier else {
            return
        }
        let name = front.localizedName ?? bundleID
        var entry = screenMap[bundleID] ?? ScreenTimeEntry(bundleIdentifier: bundleID, appName: name, seconds: 0)
        entry.seconds += seconds
        screenMap[bundleID] = entry
        screenTimeToday = screenMap.values.sorted { $0.seconds > $1.seconds }
        totalScreenTimeSeconds = screenTimeToday.reduce(0) { $0 + $1.seconds }
    }

    private func fireAlert(title: String, body: String) {
        activeNudgeBanner = "\(title): \(body)"
        onAlertTriggered?(activeNudgeBanner ?? title)
        guard Bundle.main.bundleIdentifier != nil else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    private func loadTodayScreenTime() {
        let today = currentDayKey(Date())
        dayKey = today
        if let saved = persistence.load(StoredScreenTimeDay.self, filename: screenTimeFilename), saved.dateKey == today {
            screenMap = saved.entries
            screenTimeToday = screenMap.values.sorted { $0.seconds > $1.seconds }
            totalScreenTimeSeconds = screenTimeToday.reduce(0) { $0 + $1.seconds }
        }
    }

    private func persistScreenTime() {
        persistence.save(StoredScreenTimeDay(dateKey: dayKey, entries: screenMap), filename: screenTimeFilename)
    }

    private func currentDayKey(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        return fmt.string(from: date)
    }
}
