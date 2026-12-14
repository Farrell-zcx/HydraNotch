import Combine
import Foundation
import IOKit.ps

public struct BatterySnapshot: Equatable, Sendable {
    public let hasBattery: Bool
    public let percentage: Int
    public let isCharging: Bool
    public let isPluggedIn: Bool
    public let isLowPowerMode: Bool
    public let timeRemainingMinutes: Int?

    public static let unknown = BatterySnapshot(
        hasBattery: false,
        percentage: 100,
        isCharging: false,
        isPluggedIn: true,
        isLowPowerMode: false,
        timeRemainingMinutes: nil
    )

    public var isLowBattery: Bool {
        hasBattery && !isCharging && !isPluggedIn && percentage <= 20
    }

    public var statusText: String {
        if !hasBattery { return "Adaptor Daya" }
        if isCharging { return "Mengisi Daya" }
        if isPluggedIn && percentage >= 99 { return "Penuh (Adaptor)" }
        if isPluggedIn { return "Terhubung Adaptor" }
        if isLowPowerMode { return "Mode Daya Rendah" }
        return "Baterai"
    }

    public var symbolName: String {
        if isCharging { return "battery.100percent.bolt" }
        switch percentage {
        case 88...100: return "battery.100percent"
        case 63..<88: return "battery.75percent"
        case 38..<63: return "battery.50percent"
        case 15..<38: return "battery.25percent"
        default: return "battery.0percent"
        }
    }

    public static func from(description: [String: Any], lowPowerMode: Bool) -> BatterySnapshot {
        let current = description[kIOPSCurrentCapacityKey as String] as? Int ?? 100
        let maxCap = max(1, description[kIOPSMaxCapacityKey as String] as? Int ?? 100)
        let pct = min(100, max(0, Int(round(Double(current) * 100.0 / Double(maxCap)))))
        let isCharging = (description[kIOPSIsChargingKey as String] as? Bool) ?? false
        let powerSource = (description[kIOPSPowerSourceStateKey as String] as? String) ?? ""
        let isPlugged = powerSource == (kIOPSACPowerValue as String) || isCharging
        let timeToEmpty = description[kIOPSTimeToEmptyKey as String] as? Int
        let timeToFull = description[kIOPSTimeToFullChargeKey as String] as? Int
        let remaining: Int?
        if isCharging, let f = timeToFull, f > 0 {
            remaining = f
        } else if !isPlugged, let e = timeToEmpty, e > 0 {
            remaining = e
        } else {
            remaining = nil
        }
        return BatterySnapshot(
            hasBattery: true,
            percentage: pct,
            isCharging: isCharging,
            isPluggedIn: isPlugged,
            isLowPowerMode: lowPowerMode,
            timeRemainingMinutes: remaining
        )
    }
}

@MainActor
public final class BatteryService: ObservableObject {
    @Published public var snapshot: BatterySnapshot = .unknown

    private var runLoopSource: CFRunLoopSource?
    private var powerModeObserver: NSObjectProtocol?
    private var timer: Timer?

    public init() {
        refresh()
    }

    public func start() {
        refresh()
        installPowerSourceObserver()
        if powerModeObserver == nil {
            powerModeObserver = NotificationCenter.default.addObserver(
                forName: Notification.Name.NSProcessInfoPowerStateDidChange,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.refresh()
                }
            }
        }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
        if let src = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .defaultMode)
            runLoopSource = nil
        }
        if let obs = powerModeObserver {
            NotificationCenter.default.removeObserver(obs)
            powerModeObserver = nil
        }
    }

    public func refresh() {
        snapshot = Self.querySystemBattery()
    }

    private func installPowerSourceObserver() {
        guard runLoopSource == nil else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOPowerSourceCallbackType = { ctx in
            guard let ctx = ctx else { return }
            let service = Unmanaged<BatteryService>.fromOpaque(ctx).takeUnretainedValue()
            DispatchQueue.main.async {
                service.refresh()
            }
        }
        if let src = IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
            self.runLoopSource = src
        }
    }

    nonisolated public static func querySystemBattery() -> BatterySnapshot {
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else {
            return .unknown
        }
        for item in list {
            if let desc = IOPSGetPowerSourceDescription(info, item)?.takeUnretainedValue() as? [String: Any],
               (desc[kIOPSTypeKey as String] as? String) == (kIOPSInternalBatteryType as String) {
                return BatterySnapshot.from(description: desc, lowPowerMode: lowPower)
            }
        }
        return .unknown
    }
}
