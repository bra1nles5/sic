import CoreAudio
import AVFoundation

@available(macOS 14.2, *)
final class ProcessTap: @unchecked Sendable {
    private let process: AudioProcess
    private var tapID: AudioObjectID = kAudioObjectUnknown
    private var aggregateDeviceID: AudioObjectID = kAudioObjectUnknown
    private var deviceIOProcID: AudioDeviceIOProcID?
    nonisolated(unsafe) private var writer: AVAudioFile?
    nonisolated(unsafe) private var tapFormat: AVAudioFormat?
    nonisolated(unsafe) private var startHostTime: UInt64 = 0

    private let quiet: Bool
    private let verbose: Bool

    init(process: AudioProcess, quiet: Bool = false, verbose: Bool = false) {
        self.process = process
        self.quiet = quiet
        self.verbose = verbose
    }

    func start(outputURL: URL) throws {
        tapID = try createTap()
        aggregateDeviceID = try createAggregateDevice(tapID: tapID)

        // Tap delivers interleaved Float32 (flags=0x9, bpf=nCh*4).
        // AVAudioPCMBuffer works reliably only with non-interleaved; we deinterleave manually in handleInput.
        let baseDesc = try queryTapFormat(tapID: tapID)
        var niDesc = AudioStreamBasicDescription(
            mSampleRate: baseDesc.mSampleRate,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | kAudioFormatFlagIsNonInterleaved,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4,
            mChannelsPerFrame: baseDesc.mChannelsPerFrame,
            mBitsPerChannel: 32, mReserved: 0
        )
        guard let format = AVAudioFormat(streamDescription: &niDesc) else {
            throw TapError.invalidFormat
        }
        tapFormat = format

        var fileSettings = format.settings
        fileSettings[AVLinearPCMIsNonInterleaved] = false
        writer = try AVAudioFile(
            forWriting: outputURL,
            settings: fileSettings,
            commonFormat: .pcmFormatFloat32,
            interleaved: false
        )

        startHostTime = mach_absolute_time()
        try startIOProc(deviceID: aggregateDeviceID)
        if !quiet { print("tap [\(process.name)]: recording \(Int(format.sampleRate))Hz \(format.channelCount)ch → \(outputURL.lastPathComponent)") }
        if verbose {
            print("[verbose] tap [\(process.name)]: pid=\(process.objectID) tapID=\(tapID) aggregateDeviceID=\(aggregateDeviceID)")
            let asbd = try queryTapFormat(tapID: tapID)
            print("[verbose] tap [\(process.name)]: sampleRate=\(asbd.mSampleRate) bitsPerChannel=\(asbd.mBitsPerChannel) bytesPerFrame=\(asbd.mBytesPerFrame) formatFlags=0x\(String(asbd.mFormatFlags, radix: 16))")
            print("[verbose] tap [\(process.name)]: output=\(outputURL.path)")
        }
    }

    func stop() {
        if let procID = deviceIOProcID {
            AudioDeviceStop(aggregateDeviceID, procID)
            AudioDeviceDestroyIOProcID(aggregateDeviceID, procID)
            deviceIOProcID = nil
        }
        writer = nil
        AudioHardwareDestroyProcessTap(tapID)
        tapID = kAudioObjectUnknown
        aggregateDeviceID = kAudioObjectUnknown
        if !quiet { print("tap [\(process.name)]: stopped") }
    }

    // MARK: - Setup

    private func createTap() throws -> AudioObjectID {
        let desc = CATapDescription(stereoMixdownOfProcesses: [process.objectID])
        desc.muteBehavior = CATapMuteBehavior.unmuted
        // macOS 26+: use stable bundleIDs instead of AudioObjectIDs which can be reassigned.
        if #available(macOS 26.0, *), let bundleID = process.bundleID {
            desc.processes = []
            desc.bundleIDs = [bundleID]
            desc.isProcessRestoreEnabled = true
        }
        var tapID: AudioObjectID = kAudioObjectUnknown
        let status = AudioHardwareCreateProcessTap(desc, &tapID)
        guard status == noErr else { throw CoreAudioError(status: status) }
        return tapID
    }

    private func createAggregateDevice(tapID: AudioObjectID) throws -> AudioObjectID {
        let tapUIDStr = try tapUID(tapID: tapID)
        let outputUID = try defaultOutputDeviceUID()
        let desc: [String: Any] = [
            kAudioAggregateDeviceNameKey: "SoundIntercepter-\(process.pid)",
            kAudioAggregateDeviceUIDKey: "si-tap-\(process.pid)-\(UUID().uuidString)",
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: tapUIDStr]],
            kAudioAggregateDeviceTapAutoStartKey: true,
        ]
        var deviceID: AudioObjectID = kAudioObjectUnknown
        let status = AudioHardwareCreateAggregateDevice(desc as CFDictionary, &deviceID)
        guard status == noErr else { throw CoreAudioError(status: status) }
        return deviceID
    }

    private func startIOProc(deviceID: AudioObjectID) throws {
        let status = AudioDeviceCreateIOProcIDWithBlock(&deviceIOProcID, deviceID, nil) {
            [weak self] _, inInputData, inInputTime, _, _ in
            self?.handleInput(inInputData, capturedAt: inInputTime.pointee.mHostTime)
        }
        guard status == noErr else { throw CoreAudioError(status: status) }
        let startStatus = AudioDeviceStart(deviceID, deviceIOProcID)
        guard startStatus == noErr else { throw CoreAudioError(status: startStatus) }
    }

    private func handleInput(_ inInputData: UnsafePointer<AudioBufferList>, capturedAt hostTime: UInt64) {
        guard hostTime >= startHostTime else { return }
        guard let writer = writer, let format = tapFormat else { return }
        let srcList = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inInputData))
        guard let firstSrc = srcList.first, firstSrc.mDataByteSize > 0 else { return }

        // IOProc delivers interleaved: [L0,R0,L1,R1,...] in one buffer.
        // Deinterleave into the non-interleaved PCM buffer via floatChannelData.
        let nCh = Int(format.channelCount)
        let frameCount = firstSrc.mDataByteSize / UInt32(nCh * MemoryLayout<Float32>.size)
        guard frameCount > 0,
              let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount),
              let srcData = firstSrc.mData,
              let chData = pcm.floatChannelData else { return }
        pcm.frameLength = frameCount

        let src = srcData.assumingMemoryBound(to: Float32.self)
        for ch in 0..<nCh {
            let dst = chData[ch]
            for f in 0..<Int(frameCount) {
                dst[f] = src[f * nCh + ch]
            }
        }
        try? writer.write(from: pcm)
    }

    // MARK: - Helpers

    private func tapUID(tapID: AudioObjectID) throws -> String {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var unmanagedUID: Unmanaged<CFString> = Unmanaged.passUnretained("" as CFString)
        var size = UInt32(MemoryLayout<Unmanaged<CFString>>.size)
        let status = AudioObjectGetPropertyData(tapID, &addr, 0, nil, &size, &unmanagedUID)
        guard status == noErr else { throw CoreAudioError(status: status) }
        return unmanagedUID.takeRetainedValue() as String
    }

    private func defaultOutputDeviceUID() throws -> String {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID: AudioObjectID = kAudioObjectUnknown
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &deviceID
        )
        guard status == noErr else { throw CoreAudioError(status: status) }

        var uidAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var unmanagedUID: Unmanaged<CFString> = Unmanaged.passUnretained("" as CFString)
        size = UInt32(MemoryLayout<Unmanaged<CFString>>.size)
        status = AudioObjectGetPropertyData(deviceID, &uidAddr, 0, nil, &size, &unmanagedUID)
        guard status == noErr else { throw CoreAudioError(status: status) }
        return unmanagedUID.takeRetainedValue() as String
    }

    private func queryTapFormat(tapID: AudioObjectID) throws -> AudioStreamBasicDescription {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var asbd = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        let status = AudioObjectGetPropertyData(tapID, &addr, 0, nil, &size, &asbd)
        guard status == noErr else { throw CoreAudioError(status: status) }
        return asbd
    }
}

enum TapError: Error, CustomStringConvertible {
    case invalidFormat
    var description: String { "invalid audio format from tap device" }
}
