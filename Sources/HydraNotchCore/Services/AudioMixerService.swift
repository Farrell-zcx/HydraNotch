import AppKit
import Combine
import CoreAudio
import Foundation

@MainActor
public final class AudioMixerService: ObservableObject {
    @Published public var masterVolume: Double = 0.5
    @Published public var isMuted: Bool = false
    @Published public var inputVolume: Double = 0.5
    @Published public var isInputMuted: Bool = false
    @Published public var outputDevices: [AudioDeviceItem] = []
    @Published public var inputDevices: [AudioDeviceItem] = []
    @Published public var selectedOutputDeviceID: UInt32 = 0
    @Published public var selectedInputDeviceID: UInt32 = 0
    @Published public var activeAudioApps: [ActiveAudioProcess] = []
    @Published public var appChannels: [AppMixerChannel] = []
    @Published public var tapErrorMessage: String?

    public let spectrumStore: AudioSpectrumStore

    private let tapEngine = ProcessAudioTapEngine()
    private var savedLevels: [String: (volume: Double, muted: Bool)] = [:]
    private let workQueue = DispatchQueue(label: "com.hydranotch.audiomixer", qos: .utility)
    private var eqPauseGraceTask: Task<Void, Never>?
    private var eqPermissionFailedThisSession = false

    public init() {
        self.spectrumStore = AudioSpectrumStore(buffer: tapEngine.spectrumBuffer)
    }

    public func stop() {
        eqPauseGraceTask?.cancel()
        eqPauseGraceTask = nil
        spectrumStore.setActive(false)
        tapEngine.stopAllTaps()
    }

    public func resetEqualizerPermissionRetry() {
        eqPermissionFailedThisSession = false
    }

    // Event-driven live equalizer controller with 2.5s pause grace teardown and zero idle CPU
    public func syncLiveEqualizer(
        enabled: Bool,
        isPlaying: Bool,
        activeBundleID: String,
        runningAudioApps: [ActiveAudioProcess],
        isDisplayAsleepOrHidden: Bool
    ) {
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let shouldRun = enabled && isPlaying && !isDisplayAsleepOrHidden && !reduceMotion && !eqPermissionFailedThisSession

        if shouldRun {
            eqPauseGraceTask?.cancel()
            eqPauseGraceTask = nil

            let matched = runningAudioApps.first { $0.bundleIdentifier == activeBundleID }
                ?? runningAudioApps.first { $0.isRunningOutput }
            let targetBundle = matched?.bundleIdentifier ?? (activeBundleID.isEmpty ? nil : activeBundleID)
            let objectIDs = matched?.audioObjectIDs ?? []

            let ok = tapEngine.setSpectrumMonitoring(
                enabled: true,
                activeBundleID: targetBundle,
                processObjectIDs: objectIDs
            )
            if ok {
                spectrumStore.setActive(true)
            } else {
                eqPermissionFailedThisSession = true
                spectrumStore.setActive(false)
            }
            return
        }

        if !enabled || isDisplayAsleepOrHidden || reduceMotion {
            eqPauseGraceTask?.cancel()
            eqPauseGraceTask = nil
            _ = tapEngine.setSpectrumMonitoring(enabled: false, activeBundleID: nil, processObjectIDs: [])
            spectrumStore.setActive(false)
            return
        }

        // Media paused/stopped: keep brief 2.5s grace window so track transitions don't thrash taps
        if eqPauseGraceTask == nil && (tapEngine.isSpectrumTapRunning || spectrumStore.isLiveActive) {
            eqPauseGraceTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                guard !Task.isCancelled, let self = self else { return }
                _ = self.tapEngine.setSpectrumMonitoring(enabled: false, activeBundleID: nil, processObjectIDs: [])
                self.spectrumStore.setActive(false)
                self.eqPauseGraceTask = nil
            }
        }
    }

    public func refresh() {
        let outID = Self.getDefaultDeviceID(isInput: false)
        let inID = Self.getDefaultDeviceID(isInput: true)
        masterVolume = Self.getDeviceVolume(deviceID: outID, isInput: false)
        isMuted = Self.getDeviceMute(deviceID: outID, isInput: false)
        inputVolume = Self.getDeviceVolume(deviceID: inID, isInput: true)
        isInputMuted = Self.getDeviceMute(deviceID: inID, isInput: true)
        outputDevices = Self.listDevices(isInput: false)
        inputDevices = Self.listDevices(isInput: true)
        selectedOutputDeviceID = outID
        selectedInputDeviceID = inID

        workQueue.async { [weak self] in
            let procs = MediaService.queryActiveAudioProcesses()
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.activeAudioApps = procs
                self.reconcileChannels(with: procs)
            }
        }
    }

    private func reconcileChannels(with processes: [ActiveAudioProcess]) {
        let currentBundleIDs = Set(processes.map(\.bundleIdentifier))
        // Release taps for apps that have quit
        for bundleID in savedLevels.keys where !currentBundleIDs.contains(bundleID) {
            tapEngine.stopTap(for: bundleID)
        }

        let outputUID = Self.getDeviceUID(deviceID: selectedOutputDeviceID) ?? ""
        var nextChannels: [AppMixerChannel] = []
        for proc in processes {
            let state = savedLevels[proc.bundleIdentifier] ?? (volume: 1.0, muted: false)
            if state.muted || state.volume < 0.99 {
                let ok = tapEngine.setAppGain(
                    bundleID: proc.bundleIdentifier,
                    processObjectIDs: proc.audioObjectIDs,
                    volume: state.volume,
                    muted: state.muted,
                    outputDeviceUID: outputUID
                )
                if !ok {
                    tapErrorMessage = tapEngine.lastError
                }
            }
            nextChannels.append(
                AppMixerChannel(
                    pid: proc.id,
                    name: proc.name,
                    bundleIdentifier: proc.bundleIdentifier,
                    audioObjectIDs: proc.audioObjectIDs,
                    isRunningOutput: proc.isRunningOutput,
                    volume: state.volume,
                    isMuted: state.muted,
                    isTapActive: tapEngine.isTapActive(for: proc.bundleIdentifier)
                )
            )
        }
        appChannels = nextChannels
    }

    public func setChannelVolume(_ value: Double, bundleID: String) {
        let clamped = min(1.0, max(0.0, value))
        guard let idx = appChannels.firstIndex(where: { $0.bundleIdentifier == bundleID }) else { return }
        var ch = appChannels[idx]
        ch.volume = clamped
        if clamped > 0.01 && ch.isMuted {
            ch.isMuted = false
        }
        savedLevels[bundleID] = (volume: ch.volume, muted: ch.isMuted)

        let outputUID = Self.getDeviceUID(deviceID: selectedOutputDeviceID) ?? ""
        let ok = tapEngine.setAppGain(
            bundleID: bundleID,
            processObjectIDs: ch.audioObjectIDs,
            volume: ch.volume,
            muted: ch.isMuted,
            outputDeviceUID: outputUID
        )
        ch.isTapActive = tapEngine.isTapActive(for: bundleID)
        appChannels[idx] = ch

        if ok {
            tapErrorMessage = nil
        } else {
            // Fallback for Spotify/Apple Music via AppleScript if System Audio Recording permission is not granted yet
            if bundleID == "com.spotify.client" || bundleID == "com.apple.Music" {
                let pct = ch.isMuted ? 0 : Int(round(clamped * 100))
                let targetApp = bundleID == "com.spotify.client" ? "Spotify" : "Music"
                workQueue.async {
                    Self.runAppleScript("tell application \"\(targetApp)\" to set sound volume to \(pct)")
                }
            }
            tapErrorMessage = tapEngine.lastError
        }
    }

    public func toggleChannelMute(bundleID: String) {
        guard let idx = appChannels.firstIndex(where: { $0.bundleIdentifier == bundleID }) else { return }
        var ch = appChannels[idx]
        ch.isMuted.toggle()
        savedLevels[bundleID] = (volume: ch.volume, muted: ch.isMuted)

        let outputUID = Self.getDeviceUID(deviceID: selectedOutputDeviceID) ?? ""
        let ok = tapEngine.setAppGain(
            bundleID: bundleID,
            processObjectIDs: ch.audioObjectIDs,
            volume: ch.volume,
            muted: ch.isMuted,
            outputDeviceUID: outputUID
        )
        ch.isTapActive = tapEngine.isTapActive(for: bundleID)
        appChannels[idx] = ch

        if ok {
            tapErrorMessage = nil
        } else {
            if bundleID == "com.spotify.client" || bundleID == "com.apple.Music" {
                let pct = ch.isMuted ? 0 : Int(round(ch.volume * 100))
                let targetApp = bundleID == "com.spotify.client" ? "Spotify" : "Music"
                workQueue.async {
                    Self.runAppleScript("tell application \"\(targetApp)\" to set sound volume to \(pct)")
                }
            }
            tapErrorMessage = tapEngine.lastError
        }
    }

    public func resetChannelVolume(bundleID: String) {
        setChannelVolume(1.0, bundleID: bundleID)
    }

    public func setMasterVolume(_ value: Double) {
        let clamped = min(1.0, max(0.0, value))
        masterVolume = clamped
        Self.setDeviceVolume(deviceID: Self.getDefaultDeviceID(isInput: false), isInput: false, value: Float(clamped))
    }

    public func toggleMute() {
        let target = !isMuted
        isMuted = target
        Self.setDeviceMute(deviceID: Self.getDefaultDeviceID(isInput: false), isInput: false, mute: target)
    }

    public func setInputVolume(_ value: Double) {
        let clamped = min(1.0, max(0.0, value))
        inputVolume = clamped
        Self.setDeviceVolume(deviceID: Self.getDefaultDeviceID(isInput: true), isInput: true, value: Float(clamped))
    }

    public func toggleInputMute() {
        let target = !isInputMuted
        isInputMuted = target
        Self.setDeviceMute(deviceID: Self.getDefaultDeviceID(isInput: true), isInput: true, mute: target)
    }

    public func selectOutputDevice(_ deviceID: UInt32) {
        if Self.setDefaultDevice(deviceID: deviceID, isInput: false) {
            selectedOutputDeviceID = deviceID
            masterVolume = Self.getDeviceVolume(deviceID: deviceID, isInput: false)
            isMuted = Self.getDeviceMute(deviceID: deviceID, isInput: false)
            if let uid = Self.getDeviceUID(deviceID: deviceID) {
                tapEngine.rebuildTapsForOutputDevice(uid, channels: appChannels)
            }
        }
    }

    public func selectInputDevice(_ deviceID: UInt32) {
        if Self.setDefaultDevice(deviceID: deviceID, isInput: true) {
            selectedInputDeviceID = deviceID
            inputVolume = Self.getDeviceVolume(deviceID: deviceID, isInput: true)
            isInputMuted = Self.getDeviceMute(deviceID: deviceID, isInput: true)
        }
    }

    private static func getDefaultDeviceID(isInput: Bool) -> AudioDeviceID {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: isInput ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &deviceID)
        return deviceID
    }

    private static func getDeviceUID(deviceID: AudioDeviceID) -> String? {
        guard deviceID != 0 else { return nil }
        var uidCF: CFString = "" as CFString
        var size = UInt32(MemoryLayout<CFString>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = withUnsafeMutablePointer(to: &uidCF) {
            AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, $0)
        }
        guard status == noErr else { return nil }
        let s = uidCF as String
        return s.isEmpty ? nil : s
    }

    private static func setDefaultDevice(deviceID: AudioDeviceID, isInput: Bool) -> Bool {
        var dev = deviceID
        var addr = AudioObjectPropertyAddress(
            mSelector: isInput ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        return AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &addr,
            0,
            nil,
            UInt32(MemoryLayout<AudioDeviceID>.size),
            &dev
        ) == noErr
    }

    private static func getDeviceVolume(deviceID: AudioDeviceID, isInput: Bool) -> Double {
        guard deviceID != 0 else { return 0.5 }
        let scope = isInput ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput
        var volume: Float32 = 0.5
        var size = UInt32(MemoryLayout<Float32>.size)
        for element in [UInt32(0), UInt32(1)] {
            var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar, mScope: scope, mElement: element)
            if AudioObjectHasProperty(deviceID, &addr),
               AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &volume) == noErr {
                return Double(volume)
            }
        }
        return Double(volume)
    }

    private static func setDeviceVolume(deviceID: AudioDeviceID, isInput: Bool, value: Float) {
        guard deviceID != 0 else { return }
        let scope = isInput ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput
        var v = value
        let size = UInt32(MemoryLayout<Float32>.size)
        for element in [UInt32(0), UInt32(1), UInt32(2)] {
            var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar, mScope: scope, mElement: element)
            if AudioObjectHasProperty(deviceID, &addr) {
                AudioObjectSetPropertyData(deviceID, &addr, 0, nil, size, &v)
            }
        }
    }

    private static func getDeviceMute(deviceID: AudioDeviceID, isInput: Bool) -> Bool {
        guard deviceID != 0 else { return false }
        let scope = isInput ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        if AudioObjectHasProperty(deviceID, &addr) {
            AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &muted)
        }
        return muted != 0
    }

    private static func setDeviceMute(deviceID: AudioDeviceID, isInput: Bool, mute: Bool) {
        guard deviceID != 0 else { return }
        let scope = isInput ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput
        var val: UInt32 = mute ? 1 : 0
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        if AudioObjectHasProperty(deviceID, &addr) {
            AudioObjectSetPropertyData(deviceID, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &val)
        }
    }

    private static func listDevices(isInput: Bool) -> [AudioDeviceItem] {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &dataSize) == noErr else {
            return []
        }
        let count = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var deviceIDs = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &dataSize, &deviceIDs) == noErr else {
            return []
        }

        let scope = isInput ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput
        var result: [AudioDeviceItem] = []
        for id in deviceIDs {
            var streamAddr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: scope, mElement: kAudioObjectPropertyElementMain)
            var streamSize: UInt32 = 0
            AudioObjectGetPropertyDataSize(id, &streamAddr, 0, nil, &streamSize)
            guard streamSize > 0 else { continue }

            var nameAddr = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            var nameCF: CFString = "" as CFString
            var nameSize = UInt32(MemoryLayout<CFString>.size)
            let status = withUnsafeMutablePointer(to: &nameCF) { ptr in
                AudioObjectGetPropertyData(id, &nameAddr, 0, nil, &nameSize, ptr)
            }
            if status == noErr {
                result.append(AudioDeviceItem(id: id, name: nameCF as String, isInput: isInput))
            }
        }
        return result
    }

    @discardableResult
    nonisolated private static func runAppleScript(_ source: String) -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", source]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            return nil
        }
    }
}
