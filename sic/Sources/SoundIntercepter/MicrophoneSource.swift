import AVFoundation
import CoreAudio

final class MicrophoneSource: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let deviceID: AudioObjectID
    private let quiet: Bool
    private let verbose: Bool
    nonisolated(unsafe) private var writer: AVAudioFile?

    init(deviceID: AudioObjectID = 0, quiet: Bool = false, verbose: Bool = false) {
        self.deviceID = deviceID
        self.quiet = quiet
        self.verbose = verbose
    }

    func start(outputURL: URL) throws {
        let input = engine.inputNode
        if deviceID != 0, let au = input.audioUnit {
            var id = deviceID
            AudioUnitSetProperty(au, kAudioOutputUnitProperty_CurrentDevice,
                                 kAudioUnitScope_Global, 0, &id,
                                 UInt32(MemoryLayout<AudioDeviceID>.size))
        }
        let format = input.outputFormat(forBus: 0)

        writer = try AVAudioFile(
            forWriting: outputURL,
            settings: format.settings,
            commonFormat: .pcmFormatFloat32,
            interleaved: false
        )

        input.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, _ in
            try? self?.writer?.write(from: buffer)
        }

        try engine.start()
        if !quiet { print("mic: recording to \(outputURL.lastPathComponent)") }
        if verbose {
            print("[verbose] mic format: \(Int(format.sampleRate))Hz \(format.channelCount)ch \(format.commonFormat)")
            print("[verbose] mic output: \(outputURL.path)")
        }
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        writer = nil
        if !quiet { print("mic: stopped") }
    }
}
