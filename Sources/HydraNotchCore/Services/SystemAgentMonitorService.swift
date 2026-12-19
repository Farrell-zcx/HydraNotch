import AppKit
import Combine
import Darwin
import Foundation
import IOKit

public struct CPUTicksSnapshot: Equatable, Sendable {
    public let activeTicks: UInt64
    public let totalTicks: UInt64

    public init(activeTicks: UInt64, totalTicks: UInt64) {
        self.activeTicks = activeTicks
        self.totalTicks = totalTicks
    }

    public static func usagePercent(previous: CPUTicksSnapshot?, current: CPUTicksSnapshot) -> Double {
        guard let prev = previous,
              current.totalTicks > prev.totalTicks,
              current.activeTicks >= prev.activeTicks else {
            return 0
        }
        let deltaActive = current.activeTicks - prev.activeTicks
        let deltaTotal = current.totalTicks - prev.totalTicks
        guard deltaTotal > 0 else { return 0 }
        return min(100.0, max(0.0, (Double(deltaActive) / Double(deltaTotal)) * 100.0))
    }
}

public enum MonitoredProcessClassifier {
    public struct Classification: Equatable, Sendable {
        public let displayName: String
        public let category: MonitoredProcessCategory
        public let summary: String
    }

    nonisolated public static func classify(execName: String, commandLine: String) -> Classification? {
        let exec = execName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cmdLower = commandLine.lowercased()
        guard !exec.isEmpty else { return nil }

        // Agent & AI CLI runtimes
        if exec == "agy" || cmdLower.contains("/agy ") || cmdLower.hasSuffix("/agy") {
            return Classification(displayName: "agy", category: .agent, summary: compactSummary(commandLine, fallback: "Antigravity CLI"))
        }
        if exec == "orca" || exec == "orca-server" {
            return Classification(displayName: exec, category: .agent, summary: compactSummary(commandLine, fallback: "Orca Agent"))
        }
        if exec == "claude" || exec == "codex" || exec == "gemini" {
            return Classification(displayName: exec, category: .agent, summary: compactSummary(commandLine, fallback: "AI CLI"))
        }

        // Python / Node / Bun / Deno web servers & bundlers
        if exec == "uvicorn" || (isPython(exec) && cmdLower.contains("uvicorn")) {
            return Classification(displayName: "uvicorn", category: .devServer, summary: compactSummary(commandLine, fallback: "ASGI Server"))
        }
        if exec == "gunicorn" || (isPython(exec) && cmdLower.contains("gunicorn")) {
            return Classification(displayName: "gunicorn", category: .devServer, summary: compactSummary(commandLine, fallback: "WSGI Server"))
        }
        if isPython(exec) && (cmdLower.contains("fastapi") || cmdLower.contains("manage.py runserver") || cmdLower.contains("flask run")) {
            return Classification(displayName: "python-server", category: .devServer, summary: compactSummary(commandLine, fallback: "Python Dev Server"))
        }
        if isNodeFamily(exec) {
            if cmdLower.contains("vite") {
                return Classification(displayName: "vite (\(exec))", category: .devServer, summary: compactSummary(commandLine, fallback: "Vite Dev Server"))
            }
            if cmdLower.contains("next-server") || cmdLower.contains("next dev") || cmdLower.contains("/next ") {
                return Classification(displayName: "next (\(exec))", category: .devServer, summary: compactSummary(commandLine, fallback: "Next.js Server"))
            }
            if cmdLower.contains("nuxt") {
                return Classification(displayName: "nuxt (\(exec))", category: .devServer, summary: compactSummary(commandLine, fallback: "Nuxt Dev Server"))
            }
            if cmdLower.contains("astro") {
                return Classification(displayName: "astro (\(exec))", category: .devServer, summary: compactSummary(commandLine, fallback: "Astro Dev Server"))
            }
            if cmdLower.contains("webpack") {
                return Classification(displayName: "webpack (\(exec))", category: .devServer, summary: compactSummary(commandLine, fallback: "Webpack Server"))
            }
            if cmdLower.contains("claude") || cmdLower.contains("codex") || cmdLower.contains("gemini") || cmdLower.contains("mcp") {
                return Classification(displayName: "\(exec) (agent)", category: .agent, summary: compactSummary(commandLine, fallback: "Agent Worker"))
            }
            return Classification(displayName: exec, category: .devServer, summary: compactSummary(commandLine, fallback: "JS Runtime"))
        }

        // Native build & language toolchains
        if exec == "swift" || exec == "swift-build" || exec == "swift-frontend" || exec == "swiftc" {
            return Classification(displayName: exec, category: .toolchain, summary: compactSummary(commandLine, fallback: "Swift Toolchain"))
        }
        if exec == "cargo" || exec == "rustc" {
            return Classification(displayName: exec, category: .toolchain, summary: compactSummary(commandLine, fallback: "Rust Toolchain"))
        }
        if exec == "go" {
            return Classification(displayName: "go", category: .toolchain, summary: compactSummary(commandLine, fallback: "Go Toolchain"))
        }

        return nil
    }

    nonisolated private static func isPython(_ exec: String) -> Bool {
        exec == "python" || exec == "python3" || exec.hasPrefix("python3.")
    }

    nonisolated private static func isNodeFamily(_ exec: String) -> Bool {
        exec == "node" || exec == "bun" || exec == "deno"
    }

    nonisolated private static func compactSummary(_ raw: String, fallback: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return fallback }
        if trimmed.count <= 48 { return trimmed }
        return String(trimmed.prefix(45)) + "..."
    }
}

// Non-locking structural scanner for task-*.log under ~/.gemini and ~/Library/Application Support/orca/agy-sessions
public final class TaskLogWatchdog: @unchecked Sendable {
    private var previousSizes: [String: (size: Int64, observedAt: Date)] = [:]
    private let lock = NSLock()

    public init() {}

    public func scan(
        roots: [URL],
        warningThresholdBytes: Int64,
        rapidGrowthThresholdBytes: Int64,
        now: Date = Date()
    ) -> [TaskLogAlertItem] {
        let fm = FileManager.default
        var foundFiles: [(url: URL, sessionLabel: String, size: Int64, modified: Date)] = []

        for root in roots {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: root.path, isDirectory: &isDir), isDir.boolValue else {
                continue
            }
            let taskDirs = discoverTasksDirectories(under: root, fileManager: fm)
            for (tasksDir, sessionLabel) in taskDirs {
                guard let entries = try? fm.contentsOfDirectory(
                    at: tasksDir,
                    includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey],
                    options: [.skipsHiddenFiles]
                ) else {
                    continue
                }
                for entry in entries {
                    let name = entry.lastPathComponent
                    // Strict filename filter: ONLY task-*.log, never touch .db / .sqlite / .wal / .shm
                    guard name.hasPrefix("task-"), name.hasSuffix(".log") else { continue }
                    guard let vals = try? entry.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]),
                          vals.isRegularFile == true else {
                        continue
                    }
                    let size = Int64(vals.fileSize ?? 0)
                    let mod = vals.contentModificationDate ?? now
                    foundFiles.append((url: entry, sessionLabel: sessionLabel, size: size, modified: mod))
                }
            }
        }

        lock.lock()
        defer { lock.unlock() }

        var activePaths = Set<String>()
        var alerts: [TaskLogAlertItem] = []

        for item in foundFiles {
            let path = item.url.path
            activePaths.insert(path)

            var growthPer30s: Int64 = 0
            if let prev = previousSizes[path] {
                let dt = max(1.0, now.timeIntervalSince(prev.observedAt))
                let delta = max(0, item.size - prev.size)
                if delta > 0 {
                    growthPer30s = Int64(Double(delta) * (30.0 / dt))
                }
            }
            previousSizes[path] = (size: item.size, observedAt: now)

            let criticalBytes = max(warningThresholdBytes * 5, 25 * 1_048_576)
            let isCritical = item.size >= criticalBytes
            let isRapid = growthPer30s >= rapidGrowthThresholdBytes
            let isSizeWarn = item.size >= warningThresholdBytes

            if isCritical || isRapid || isSizeWarn {
                let severity: TaskLogSeverity = isCritical ? .critical : (isRapid ? .rapidGrowth : .sizeWarning)
                alerts.append(
                    TaskLogAlertItem(
                        path: path,
                        filename: item.url.lastPathComponent,
                        sessionLabel: item.sessionLabel,
                        sizeBytes: item.size,
                        growthBytesPer30s: growthPer30s,
                        severity: severity,
                        modifiedAt: item.modified
                    )
                )
            }
        }

        // Prune deleted paths so memory stays bounded
        previousSizes = previousSizes.filter { activePaths.contains($0.key) }

        return alerts.sorted { a, b in
            if a.sizeBytes != b.sizeBytes { return a.sizeBytes > b.sizeBytes }
            return a.growthBytesPer30s > b.growthBytesPer30s
        }
    }

    // Structural jump directly to */brain/*/.system_generated/tasks (avoids cache, builtin, conversations, and .db files)
    private func discoverTasksDirectories(under root: URL, fileManager fm: FileManager) -> [(URL, String)] {
        var result: [(URL, String)] = []
        let ignoredTopNames: Set<String> = ["cache", "builtin", "conversations", "crashes", "updater", "config", "log", "plugin_bin", "presence", "annotations", "implicit"]

        func collectBrainConversations(brainDir: URL, sessionPrefix: String) {
            guard let convs = try? fm.contentsOfDirectory(
                at: brainDir,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else {
                return
            }
            for conv in convs {
                let name = conv.lastPathComponent
                if name.hasSuffix(".db") || name.hasSuffix(".sqlite") { continue }
                guard (try? conv.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
                let tasksDir = conv
                    .appendingPathComponent(".system_generated", isDirectory: true)
                    .appendingPathComponent("tasks", isDirectory: true)
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: tasksDir.path, isDirectory: &isDir), isDir.boolValue {
                    let shortConv = String(name.prefix(8))
                    result.append((tasksDir, "\(sessionPrefix)/\(shortConv)"))
                }
            }
        }

        // Layout 1: <root>/brain/<conv>/.system_generated/tasks
        let directBrain = root.appendingPathComponent("brain", isDirectory: true)
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: directBrain.path, isDirectory: &isDir), isDir.boolValue {
            collectBrainConversations(brainDir: directBrain, sessionPrefix: root.lastPathComponent)
        }

        // Layout 2: <root>/<session-or-antigravity-cli>/brain/<conv>/.system_generated/tasks
        guard let children = try? fm.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return result
        }
        for child in children {
            let name = child.lastPathComponent
            if ignoredTopNames.contains(name) || name.hasSuffix(".db") || name.hasSuffix(".sqlite") {
                continue
            }
            guard (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
            let brainDir = child.appendingPathComponent("brain", isDirectory: true)
            var isBrainDir: ObjCBool = false
            if fm.fileExists(atPath: brainDir.path, isDirectory: &isBrainDir), isBrainDir.boolValue {
                let shortSess = name.count > 10 ? String(name.prefix(8)) : name
                collectBrainConversations(brainDir: brainDir, sessionPrefix: shortSess)
            }
        }

        return result
    }
}

@MainActor
public final class SystemAgentMonitorService: ObservableObject {
    @Published public var metrics: SystemMetricsSnapshot = .empty
    @Published public var activeProcesses: [MonitoredProcessItem] = []
    @Published public var taskLogAlerts: [TaskLogAlertItem] = []
    @Published public var dismissedAlertPaths: Set<String> = []
    @Published public var lastLogScanAt: Date?

    public var onTaskLogAlertTriggered: ((TaskLogAlertItem) -> Void)?

    public var activeUnacknowledgedAlerts: [TaskLogAlertItem] {
        taskLogAlerts.filter { !dismissedAlertPaths.contains($0.path) }
    }

    private let watchdog = TaskLogWatchdog()
    private let workQueue = DispatchQueue(label: "com.hydranotch.sysmonitor", qos: .utility)
    private var detailTimer: Timer?
    private var logTimer: Timer?
    private var thermalObserver: NSObjectProtocol?
    private var previousCPUTicks: CPUTicksSnapshot?
    private var notifiedSeverityByPath: [String: TaskLogSeverity] = [:]

    private var guardEnabled: Bool = true
    private var warningMB: Int = 5
    private var rapidGrowthMBPer30s: Double = 1.0
    private var showBatteryTemp: Bool = true
    private var isDetailActive: Bool = false

    public init() {
        metrics = SystemMetricsSnapshot(
            cpuPercent: 0,
            memoryUsedGB: 0,
            memoryTotalGB: Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824.0,
            memoryPressure: .normal,
            thermalLevel: ThermalLevel.from(ProcessInfo.processInfo.thermalState),
            batteryTempCelsius: nil
        )
    }

    public func configure(settings: AppSettings) {
        guardEnabled = settings.taskLogGuardEnabled
        warningMB = settings.taskLogWarningMB
        rapidGrowthMBPer30s = settings.taskLogRapidGrowthMBPer30s
        showBatteryTemp = settings.showBatteryTempInMonitor
        if !guardEnabled {
            taskLogAlerts = []
        }
    }

    public func start() {
        if thermalObserver == nil {
            thermalObserver = NotificationCenter.default.addObserver(
                forName: ProcessInfo.thermalStateDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    guard let self = self else { return }
                    let current = self.metrics
                    self.metrics = SystemMetricsSnapshot(
                        cpuPercent: current.cpuPercent,
                        memoryUsedGB: current.memoryUsedGB,
                        memoryTotalGB: current.memoryTotalGB,
                        memoryPressure: current.memoryPressure,
                        thermalLevel: ThermalLevel.from(ProcessInfo.processInfo.thermalState),
                        batteryTempCelsius: current.batteryTempCelsius,
                        sampledAt: Date()
                    )
                }
            }
        }

        // Low-frequency bounded task-*.log watchdog (30s with 5s coalescing tolerance -> < 0.01% CPU)
        logTimer?.invalidate()
        let lt = Timer.scheduledTimer(withTimeInterval: 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.scanTaskLogsNow()
            }
        }
        lt.tolerance = 5.0
        logTimer = lt
        scanTaskLogsNow()
    }

    public func stop() {
        detailTimer?.invalidate()
        detailTimer = nil
        logTimer?.invalidate()
        logTimer = nil
        if let obs = thermalObserver {
            NotificationCenter.default.removeObserver(obs)
            thermalObserver = nil
        }
    }

    // CPU/RAM and CLI process listing run ONLY while the Monitor tab is actively expanded (0% CPU when closed)
    public func setDetailPollingActive(_ active: Bool) {
        guard active != isDetailActive else { return }
        isDetailActive = active
        if active {
            refreshDetailsNow()
            detailTimer?.invalidate()
            let dt = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    self?.refreshDetailsNow()
                }
            }
            dt.tolerance = 0.5
            detailTimer = dt
        } else {
            detailTimer?.invalidate()
            detailTimer = nil
        }
    }

    public func refreshDetailsNow() {
        let includeBattTemp = showBatteryTemp
        let prevTicks = previousCPUTicks
        workQueue.async { [weak self] in
            let currentTicks = Self.readCPUTicks()
            let cpuPct = currentTicks.map { CPUTicksSnapshot.usagePercent(previous: prevTicks, current: $0) } ?? 0
            let mem = Self.readMemoryStats()
            let thermal = ThermalLevel.from(ProcessInfo.processInfo.thermalState)
            let battTemp = includeBattTemp ? Self.readAppleSmartBatteryTempCelsius() : nil
            let procs = Self.listActiveDevAndAgentProcesses()

            let snap = SystemMetricsSnapshot(
                cpuPercent: cpuPct,
                memoryUsedGB: mem.usedGB,
                memoryTotalGB: mem.totalGB,
                memoryPressure: mem.pressure,
                thermalLevel: thermal,
                batteryTempCelsius: battTemp,
                sampledAt: Date()
            )
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let t = currentTicks {
                    self.previousCPUTicks = t
                }
                self.metrics = snap
                self.activeProcesses = procs
            }
        }
        scanTaskLogsNow()
    }

    public func scanTaskLogsNow() {
        guard guardEnabled else { return }
        let warnBytes = Int64(warningMB) * 1_048_576
        let rapidBytes = Int64(rapidGrowthMBPer30s * 1_048_576.0)
        let roots = Self.defaultTaskLogRoots()
        let wd = self.watchdog

        workQueue.async { [weak self] in
            let alerts = wd.scan(
                roots: roots,
                warningThresholdBytes: warnBytes,
                rapidGrowthThresholdBytes: rapidBytes
            )
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.taskLogAlerts = alerts
                self.lastLogScanAt = Date()
                let activePaths = Set(alerts.map(\.path))
                self.dismissedAlertPaths = self.dismissedAlertPaths.intersection(activePaths)
                self.notifiedSeverityByPath = self.notifiedSeverityByPath.filter { activePaths.contains($0.key) }

                for alert in alerts where !self.dismissedAlertPaths.contains(alert.path) {
                    let prev = self.notifiedSeverityByPath[alert.path]
                    if prev == nil || (prev != .critical && alert.severity == .critical) {
                        self.notifiedSeverityByPath[alert.path] = alert.severity
                        self.onTaskLogAlertTriggered?(alert)
                    }
                }
            }
        }
    }

    public func dismissAlert(path: String) {
        dismissedAlertPaths.insert(path)
    }

    public func revealInFinder(path: String) {
        let url = URL(fileURLWithPath: path)
        if FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(url.deletingLastPathComponent())
        }
    }

    public func copyTruncateCommand(for alert: TaskLogAlertItem) -> String {
        let cmd = alert.safeTruncateCommand
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(cmd, forType: .string)
        return cmd
    }

    nonisolated public static func defaultTaskLogRoots() -> [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            home.appendingPathComponent(".gemini", isDirectory: true),
            home.appendingPathComponent("Library/Application Support/orca/agy-sessions", isDirectory: true)
        ]
    }

    // MARK: - Unprivileged Apple Silicon Native Metrics

    nonisolated public static func readCPUTicks() -> CPUTicksSnapshot? {
        var numCPUs: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var numCPUInfo: mach_msg_type_number_t = 0

        let kr = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &numCPUs,
            &cpuInfo,
            &numCPUInfo
        )
        guard kr == KERN_SUCCESS, let info = cpuInfo else {
            return nil
        }
        defer {
            let byteSize = vm_size_t(numCPUInfo) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), byteSize)
        }

        var active: UInt64 = 0
        var total: UInt64 = 0
        let stride = Int(CPU_STATE_MAX)
        for cpu in 0..<Int(numCPUs) {
            let base = cpu * stride
            let user = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]))
            let sys = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]))
            let nice = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]))
            let idle = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]))
            active += user + sys + nice
            total += user + sys + nice + idle
        }
        return CPUTicksSnapshot(activeTicks: active, totalTicks: total)
    }

    nonisolated public static func readMemoryStats() -> (usedGB: Double, totalGB: Double, pressure: MemoryPressureLevel) {
        let totalBytes = ProcessInfo.processInfo.physicalMemory
        let totalGB = Double(totalBytes) / 1_073_741_824.0

        var vmStat = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &vmStat) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }

        var usedGB = 0.0
        if kr == KERN_SUCCESS {
            let pageSize = UInt64(vm_kernel_page_size)
            let internalPages = UInt64(vmStat.internal_page_count)
            let purgeablePages = UInt64(vmStat.purgeable_count)
            let appPages = internalPages >= purgeablePages ? (internalPages - purgeablePages) : 0
            let wiredPages = UInt64(vmStat.wire_count)
            let compressedPages = UInt64(vmStat.compressor_page_count)
            let usedBytes = (appPages + wiredPages + compressedPages) * pageSize
            usedGB = Double(usedBytes) / 1_073_741_824.0
        }

        var pressureVal: Int32 = 1
        var pSize = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &pressureVal, &pSize, nil, 0) != 0 {
            pressureVal = 1
        }
        let pressure: MemoryPressureLevel
        switch pressureVal {
        case 4...: pressure = .critical
        case 2...3: pressure = .warn
        default: pressure = .normal
        }

        return (usedGB: usedGB, totalGB: totalGB, pressure: pressure)
    }

    // Optional unprivileged read-only chassis/battery temperature from AppleSmartBattery IORegistry
    nonisolated public static func readAppleSmartBatteryTempCelsius() -> Double? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        guard let prop = IORegistryEntryCreateCFProperty(service, "Temperature" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue(),
              let raw = prop as? Int else {
            return nil
        }
        // Apple Silicon AppleSmartBattery reports centi-Celsius (e.g. 3055 -> 30.55 C)
        if raw >= 1500 && raw <= 9500 {
            return Double(raw) / 100.0
        }
        return nil
    }

    // MARK: - Unprivileged Darwin libproc + KERN_PROCARGS2 CLI / Dev Server Detector

    nonisolated public static func listActiveDevAndAgentProcesses() -> [MonitoredProcessItem] {
        let myUID = getuid()
        let selfPID = ProcessInfo.processInfo.processIdentifier

        let estimatedBytes = proc_listallpids(nil, 0)
        guard estimatedBytes > 0 else { return [] }
        let capacity = Int(estimatedBytes) + 64
        var pids = [pid_t](repeating: 0, count: capacity)
        let actualCount = pids.withUnsafeMutableBufferPointer { buf in
            proc_listallpids(buf.baseAddress, Int32(buf.count * MemoryLayout<pid_t>.stride))
        }
        guard actualCount > 0 else { return [] }

        let targetExecs: Set<String> = [
            "agy", "orca", "orca-server", "claude", "codex", "gemini",
            "node", "bun", "deno", "uvicorn", "gunicorn",
            "python", "python3", "swift", "swift-build", "swift-frontend", "swiftc",
            "cargo", "rustc", "go"
        ]

        var items: [MonitoredProcessItem] = []
        for idx in 0..<Int(actualCount) {
            let pid = pids[idx]
            guard pid > 0, pid != selfPID else { continue }

            var bsd = proc_bsdinfo()
            let bsdLen = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, Int32(MemoryLayout<proc_bsdinfo>.stride))
            guard bsdLen == MemoryLayout<proc_bsdinfo>.stride, bsd.pbi_uid == myUID else {
                continue
            }

            let execName = withUnsafeBytes(of: bsd.pbi_comm) { raw -> String in
                let ptr = raw.bindMemory(to: CChar.self).baseAddress!
                return String(cString: ptr)
            }
            let lowerExec = execName.lowercased()
            let isPythonLike = lowerExec.hasPrefix("python3.")
            guard targetExecs.contains(lowerExec) || isPythonLike else {
                continue
            }

            let cmdLine = readProcessCommandLine(pid: pid) ?? execName
            guard let cls = MonitoredProcessClassifier.classify(execName: execName, commandLine: cmdLine) else {
                continue
            }

            var taskInfo = proc_taskinfo()
            let taskLen = proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &taskInfo, Int32(MemoryLayout<proc_taskinfo>.stride))
            let rssMB = taskLen == MemoryLayout<proc_taskinfo>.stride
                ? Double(taskInfo.pti_resident_size) / 1_048_576.0
                : 0.0

            items.append(
                MonitoredProcessItem(
                    pid: pid,
                    displayName: cls.displayName,
                    category: cls.category,
                    commandSummary: cls.summary,
                    memoryMB: rssMB
                )
            )
        }

        return items.sorted { a, b in
            if a.category != b.category {
                return categoryRank(a.category) < categoryRank(b.category)
            }
            return a.memoryMB > b.memoryMB
        }
    }

    nonisolated private static func categoryRank(_ c: MonitoredProcessCategory) -> Int {
        switch c {
        case .agent: return 0
        case .devServer: return 1
        case .toolchain: return 2
        }
    }

    nonisolated private static func readProcessCommandLine(pid: pid_t) -> String? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size: Int = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size, size <= 65_536 else {
            return nil
        }
        var buf = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0 else {
            return nil
        }
        let argc = buf.withUnsafeBytes { $0.load(as: Int32.self) }
        guard argc > 0 else { return nil }

        var cursor = MemoryLayout<Int32>.size
        // Skip executable path + trailing NUL padding
        while cursor < size && buf[cursor] != 0 { cursor += 1 }
        while cursor < size && buf[cursor] == 0 { cursor += 1 }

        var args: [String] = []
        let maxArgs = min(Int(argc), 6)
        while cursor < size && args.count < maxArgs {
            let start = cursor
            while cursor < size && buf[cursor] != 0 { cursor += 1 }
            if cursor > start, let str = String(bytes: buf[start..<cursor], encoding: .utf8) {
                args.append(str)
            }
            cursor += 1
        }
        guard !args.isEmpty else { return nil }
        return args.joined(separator: " ")
    }
}
