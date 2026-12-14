import CoreAudio
import Foundation

// Lock-free atomic gain ramp container read directly on the real-time CoreAudio IO thread
final class RealtimeGainState: @unchecked Sendable {
    private let targetPtr: UnsafeMutablePointer<Float>
    private var currentGain: Float = 1.0

    init(initialGain: Float) {
        targetPtr = UnsafeMutablePointer<Float>.allocate(capacity: 1)
        targetPtr.initialize(to: initialGain)
        currentGain = initialGain
    }

    deinit {
        targetPtr.deinitialize(count: 1)
        targetPtr.deallocate()
    }

    func setTarget(_ value: Float) {
        targetPtr.pointee = min(1.0, max(0.0, value))
    }

    @inline(__always)
    func nextSmoothedGain() -> Float {
        let target = targetPtr.pointee
        currentGain += (target - currentGain) * 0.008
        if abs(target - currentGain) < 0.0001 {
            currentGain = target
        }
        return currentGain
    }
}

@available(macOS 14.2, *)
private final class ActiveAppTap {
    let bundleID: String
    let objectIDs: [AudioObjectID]
    let outputDeviceUID: String
    let tapID: AudioObjectID
    let aggregateDeviceID: AudioObjectID
    let ioProcID: AudioDeviceIOProcID
    let gainState: RealtimeGainState

    init(
        bundleID: String,
        objectIDs: [AudioObjectID],
        outputDeviceUID: String,
        tapID: AudioObjectID,
        aggregateDeviceID: AudioObjectID,
        ioProcID: AudioDeviceIOProcID,
        gainState: RealtimeGainState
    ) {
        self.bundleID = bundleID
        self.objectIDs = objectIDs
        self.outputDeviceUID = outputDeviceUID
        self.tapID = tapID
        self.aggregateDeviceID = aggregateDeviceID
        self.ioProcID = ioProcID
        self.gainState = gainState
    }

    func teardown() {
        _ = AudioDeviceStop(aggregateDeviceID, ioProcID)
        _ = AudioDeviceDestroyIOProcID(aggregateDeviceID, ioProcID)
        _ = AudioHardwareDestroyAggregateDevice(aggregateDeviceID)
        _ = AudioHardwareDestroyProcessTap(tapID)
    }
}

// Per-app output volume controller using macOS 14.2+ CoreAudio Process Taps (leaves system master volume untouched)
public final class ProcessAudioTapEngine {
    public private(set) var lastError: String?

    private var activeTaps: [String: AnyObject] = [:]
    private let lock = NSLock()

    public init() {}

    deinit {
        stopAllTaps()
    }

    public static func perceptualGain(volume: Double, muted: Bool) -> Float {
        if muted { return 0.0 }
        let clamped = min(1.0, max(0.0, volume))
        // Smooth perceptual audio taper so 50% slider feels naturally half as loud
        return Float(pow(clamped, 1.5))
    }

    public func isTapActive(for bundleID: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return activeTaps[bundleID] != nil
    }

    @discardableResult
    public func setAppGain(
        bundleID: String,
        processObjectIDs: [AudioObjectID],
        volume: Double,
        muted: Bool,
        outputDeviceUID: String
    ) -> Bool {
        guard #available(macOS 14.2, *) else {
            lastError = "Per-app volume membutuhkan macOS 14.2 atau lebih baru."
            return false
        }

        let needsTap = muted || volume < 0.99
        let targetGain = Self.perceptualGain(volume: volume, muted: muted)

        lock.lock()
        defer { lock.unlock() }

        if !needsTap {
            if let existing = activeTaps.removeValue(forKey: bundleID) as? ActiveAppTap {
                existing.teardown()
            }
            lastError = nil
            return true
        }

        let sortedIDs = processObjectIDs.sorted()
        guard !sortedIDs.isEmpty, !outputDeviceUID.isEmpty else {
            lastError = "Proses audio aplikasi belum terdeteksi."
            return false
        }

        if let existing = activeTaps[bundleID] as? ActiveAppTap {
            if existing.objectIDs == sortedIDs && existing.outputDeviceUID == outputDeviceUID {
                existing.gainState.setTarget(targetGain)
                lastError = nil
                return true
            } else {
                existing.teardown()
                activeTaps.removeValue(forKey: bundleID)
            }
        }

        switch createTap(
            bundleID: bundleID,
            objectIDs: sortedIDs,
            outputDeviceUID: outputDeviceUID,
            initialGain: targetGain
        ) {
        case .success(let tap):
            activeTaps[bundleID] = tap
            lastError = nil
            return true
        case .failure(let err):
            lastError = err.localizedDescription
            return false
        }
    }

    public func rebuildTapsForOutputDevice(_ newOutputUID: String, channels: [AppMixerChannel]) {
        guard !newOutputUID.isEmpty else { return }
        for ch in channels where ch.isMuted || ch.volume < 0.99 {
            _ = setAppGain(
                bundleID: ch.bundleIdentifier,
                processObjectIDs: ch.audioObjectIDs,
                volume: ch.volume,
                muted: ch.isMuted,
                outputDeviceUID: newOutputUID
            )
        }
    }

    public func stopTap(for bundleID: String) {
        guard #available(macOS 14.2, *) else { return }
        lock.lock()
        defer { lock.unlock() }
        if let existing = activeTaps.removeValue(forKey: bundleID) as? ActiveAppTap {
            existing.teardown()
        }
    }

    public func stopAllTaps() {
        guard #available(macOS 14.2, *) else { return }
        lock.lock()
        let taps = activeTaps.values.compactMap { $0 as? ActiveAppTap }
        activeTaps.removeAll()
        lock.unlock()
        for tap in taps {
            tap.teardown()
        }
    }

    private enum TapError: LocalizedError {
        case tapCreateFailed(OSStatus)
        case aggregateFailed(OSStatus)
        case ioProcFailed(OSStatus)
        case startFailed(OSStatus)

        var errorDescription: String? {
            switch self {
            case .tapCreateFailed(let code):
                return "Izin System Audio Recording diperlukan untuk volume per-app (kode \(code))."
            case .aggregateFailed(let code):
                return "Gagal membuat perangkat mixer virtual (kode \(code))."
            case .ioProcFailed(let code):
                return "Gagal memasang pemroses audio per-app (kode \(code))."
            case .startFailed(let code):
                return "Gagal memulai jalur audio per-app (kode \(code))."
            }
        }
    }

    @available(macOS 14.2, *)
    private func createTap(
        bundleID: String,
        objectIDs: [AudioObjectID],
        outputDeviceUID: String,
        initialGain: Float
    ) -> Result<ActiveAppTap, TapError> {
        let tapDesc = CATapDescription(stereoMixdownOfProcesses: objectIDs)
        tapDesc.name = "HydraNotch-\(bundleID)"
        let tapUUID = UUID()
        tapDesc.uuid = tapUUID
        tapDesc.muteBehavior = .mutedWhenTapped
        tapDesc.isPrivate = true
        tapDesc.isExclusive = false

        var tapID = AudioObjectID(kAudioObjectUnknown)
        let tapStatus = AudioHardwareCreateProcessTap(tapDesc, &tapID)
        guard tapStatus == noErr, tapID != kAudioObjectUnknown else {
            return .failure(.tapCreateFailed(tapStatus))
        }

        let tapUID = Self.queryTapUID(tapID: tapID) ?? tapUUID.uuidString
        let aggUID = "com.farrel.HydraNotch.mixer.\(UUID().uuidString)"
        let subDevices: [[String: Any]] = [
            [
                kAudioSubDeviceUIDKey as String: outputDeviceUID,
                kAudioSubDeviceDriftCompensationKey as String: false
            ]
        ]
        let tapList: [[String: Any]] = [
            [
                kAudioSubTapUIDKey as String: tapUID,
                kAudioSubTapDriftCompensationKey as String: true
            ]
        ]
        let aggDesc: [String: Any] = [
            kAudioAggregateDeviceNameKey as String: "HydraNotch Mixer (\(bundleID))",
            kAudioAggregateDeviceUIDKey as String: aggUID,
            kAudioAggregateDeviceMainSubDeviceKey as String: outputDeviceUID,
            kAudioAggregateDeviceClockDeviceKey as String: outputDeviceUID,
            kAudioAggregateDeviceSubDeviceListKey as String: subDevices,
            kAudioAggregateDeviceTapListKey as String: tapList,
            kAudioAggregateDeviceIsPrivateKey as String: true,
            kAudioAggregateDeviceIsStackedKey as String: false,
            kAudioAggregateDeviceTapAutoStartKey as String: true
        ]

        var aggregateDeviceID = AudioObjectID(kAudioObjectUnknown)
        let aggStatus = AudioHardwareCreateAggregateDevice(aggDesc as CFDictionary, &aggregateDeviceID)
        guard aggStatus == noErr, aggregateDeviceID != kAudioObjectUnknown else {
            _ = AudioHardwareDestroyProcessTap(tapID)
            return .failure(.aggregateFailed(aggStatus))
        }

        let gainState = RealtimeGainState(initialGain: initialGain)
        var ioProcID: AudioDeviceIOProcID?
        let ioStatus = AudioDeviceCreateIOProcIDWithBlock(&ioProcID, aggregateDeviceID, nil) { _, inInputData, _, outOutputData, _ in
            let inBuffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inInputData))
            let outBuffers = UnsafeMutableAudioBufferListPointer(outOutputData)

            // Zero all output buffers first to prevent uninitialized audio noise
            for buf in outBuffers {
                if let ptr = buf.mData, buf.mDataByteSize > 0 {
                    memset(ptr, 0, Int(buf.mDataByteSize))
                }
            }
            guard !inBuffers.isEmpty, !outBuffers.isEmpty else { return }

            if inBuffers.count == 1 && outBuffers.count == 1 {
                guard let srcRaw = inBuffers[0].mData, let dstRaw = outBuffers[0].mData else { return }
                let src = srcRaw.assumingMemoryBound(to: Float.self)
                let dst = dstRaw.assumingMemoryBound(to: Float.self)
                let inCh = max(1, Int(inBuffers[0].mNumberChannels))
                let outCh = max(1, Int(outBuffers[0].mNumberChannels))
                let inFrames = Int(inBuffers[0].mDataByteSize) / (MemoryLayout<Float>.size * inCh)
                let outFrames = Int(outBuffers[0].mDataByteSize) / (MemoryLayout<Float>.size * outCh)
                let frames = min(inFrames, outFrames)

                for f in 0..<frames {
                    let g = gainState.nextSmoothedGain()
                    if inCh == outCh {
                        let base = f * inCh
                        for c in 0..<inCh {
                            dst[base + c] = src[base + c] * g
                        }
                    } else {
                        let sBase = f * inCh
                        let dBase = f * outCh
                        for c in 0..<outCh {
                            dst[dBase + c] = src[sBase + min(c, inCh - 1)] * g
                        }
                    }
                }
            } else if inBuffers.count == 1 && outBuffers.count >= 2 {
                // Interleaved stereo tap -> non-interleaved hardware output buffers
                guard let srcRaw = inBuffers[0].mData else { return }
                let src = srcRaw.assumingMemoryBound(to: Float.self)
                let inCh = max(1, Int(inBuffers[0].mNumberChannels))
                let inFrames = Int(inBuffers[0].mDataByteSize) / (MemoryLayout<Float>.size * inCh)
                let outFrames = Int(outBuffers[0].mDataByteSize) / MemoryLayout<Float>.size
                let frames = min(inFrames, outFrames)

                for f in 0..<frames {
                    let g = gainState.nextSmoothedGain()
                    let sBase = f * inCh
                    for c in 0..<outBuffers.count {
                        if let dstRaw = outBuffers[c].mData {
                            let dst = dstRaw.assumingMemoryBound(to: Float.self)
                            dst[f] = src[sBase + min(c, inCh - 1)] * g
                        }
                    }
                }
            } else {
                // Non-interleaved tap -> non-interleaved output buffers
                let chCount = min(inBuffers.count, outBuffers.count)
                let frames = Int(min(inBuffers[0].mDataByteSize, outBuffers[0].mDataByteSize)) / MemoryLayout<Float>.size
                for f in 0..<frames {
                    let g = gainState.nextSmoothedGain()
                    for c in 0..<chCount {
                        if let sRaw = inBuffers[c].mData, let dRaw = outBuffers[c].mData {
                            let src = sRaw.assumingMemoryBound(to: Float.self)
                            let dst = dRaw.assumingMemoryBound(to: Float.self)
                            dst[f] = src[f] * g
                        }
                    }
                }
            }
        }

        guard ioStatus == noErr, let validProc = ioProcID else {
            _ = AudioHardwareDestroyAggregateDevice(aggregateDeviceID)
            _ = AudioHardwareDestroyProcessTap(tapID)
            return .failure(.ioProcFailed(ioStatus))
        }

        let startStatus = AudioDeviceStart(aggregateDeviceID, validProc)
        guard startStatus == noErr else {
            _ = AudioDeviceDestroyIOProcID(aggregateDeviceID, validProc)
            _ = AudioHardwareDestroyAggregateDevice(aggregateDeviceID)
            _ = AudioHardwareDestroyProcessTap(tapID)
            return .failure(.startFailed(startStatus))
        }

        return .success(
            ActiveAppTap(
                bundleID: bundleID,
                objectIDs: objectIDs,
                outputDeviceUID: outputDeviceUID,
                tapID: tapID,
                aggregateDeviceID: aggregateDeviceID,
                ioProcID: validProc,
                gainState: gainState
            )
        )
    }

    nonisolated private static func queryTapUID(tapID: AudioObjectID) -> String? {
        var uidCF: CFString = "" as CFString
        var size = UInt32(MemoryLayout<CFString>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = withUnsafeMutablePointer(to: &uidCF) {
            AudioObjectGetPropertyData(tapID, &addr, 0, nil, &size, $0)
        }
        guard status == noErr else { return nil }
        let str = uidCF as String
        return str.isEmpty ? nil : str
    }
}
