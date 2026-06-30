import AVFoundation

enum Mixer {
    static func mix(mics micURLs: [URL], apps appURLs: [URL], outputURL: URL) throws {
        let micFiles = micURLs.compactMap { try? AVAudioFile(forReading: $0) }
        let appFiles = try appURLs.map { try AVAudioFile(forReading: $0) }
        guard !micFiles.isEmpty || !appFiles.isEmpty else { return }

        let sampleRate = (micFiles.first ?? appFiles[0]).fileFormat.sampleRate
        let stereoFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: sampleRate,
            channels: 2,
            interleaved: false
        )!

        let totalFrames = (micFiles + appFiles)
            .map { AVAudioFrameCount($0.length) }
            .max() ?? 0
        guard totalFrames > 0 else { return }

        var outSettings = stereoFormat.settings
        outSettings[AVLinearPCMIsNonInterleaved] = false
        let outFile = try AVAudioFile(
            forWriting: outputURL,
            settings: outSettings,
            commonFormat: .pcmFormatFloat32,
            interleaved: false
        )

        let micConverters = micFiles.map { AVAudioConverter(from: $0.processingFormat, to: stereoFormat) }

        let blockSize: AVAudioFrameCount = 4096
        var position: AVAudioFrameCount = 0

        while position < totalFrames {
            let toProcess = min(blockSize, totalFrames - position)
            guard let mixed = AVAudioPCMBuffer(pcmFormat: stereoFormat, frameCapacity: toProcess) else { break }
            mixed.frameLength = toProcess
            zeroPCM(mixed)

            for (micFile, converter) in zip(micFiles, micConverters) {
                if let buf = readBlock(from: micFile, at: AVAudioFramePosition(position), count: toProcess, into: converter) {
                    addMono(buf, to: mixed)
                }
            }

            for appFile in appFiles {
                if let buf = readStereoBlock(from: appFile, at: AVAudioFramePosition(position), count: toProcess, format: stereoFormat) {
                    addStereo(buf, to: mixed)
                }
            }

            let sources = Float(micFiles.count + appFiles.count)
            normalize(mixed, by: sources)

            try outFile.write(from: mixed)
            position += toProcess
        }

        print("mixed → \(outputURL.lastPathComponent) (\(totalFrames) frames at \(Int(sampleRate))Hz)")
    }

    // MARK: - Helpers

    private static func readBlock(
        from file: AVAudioFile,
        at position: AVAudioFramePosition,
        count: AVAudioFrameCount,
        into converter: AVAudioConverter?
    ) -> AVAudioPCMBuffer? {
        file.framePosition = position
        guard let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: count) else { return nil }
        try? file.read(into: buf, frameCount: count)
        guard buf.frameLength > 0 else { return nil }

        // If mono, return as-is (addMono will duplicate channels)
        return buf
    }

    private static func readStereoBlock(
        from file: AVAudioFile,
        at position: AVAudioFramePosition,
        count: AVAudioFrameCount,
        format: AVAudioFormat
    ) -> AVAudioPCMBuffer? {
        file.framePosition = position
        guard let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: count) else { return nil }
        try? file.read(into: buf, frameCount: count)
        guard buf.frameLength > 0 else { return nil }

        if file.processingFormat == format { return buf }

        // Convert to target stereo format
        guard let converter = AVAudioConverter(from: file.processingFormat, to: format),
              let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count) else { return buf }
        try? converter.convert(to: out, from: buf)
        return out.frameLength > 0 ? out : buf
    }

    private static func zeroPCM(_ buf: AVAudioPCMBuffer) {
        guard let data = buf.floatChannelData else { return }
        for ch in 0..<Int(buf.format.channelCount) {
            memset(data[ch], 0, Int(buf.frameCapacity) * MemoryLayout<Float>.size)
        }
    }

    private static func addMono(_ src: AVAudioPCMBuffer, to dst: AVAudioPCMBuffer) {
        guard let srcData = src.floatChannelData,
              let dstData = dst.floatChannelData else { return }
        let frames = Int(min(src.frameLength, dst.frameLength))
        let srcCh = srcData[0]
        // Mono → duplicate to both stereo channels
        for ch in 0..<Int(dst.format.channelCount) {
            let dstCh = dstData[ch]
            for i in 0..<frames { dstCh[i] += srcCh[i] }
        }
    }

    private static func addStereo(_ src: AVAudioPCMBuffer, to dst: AVAudioPCMBuffer) {
        guard let srcData = src.floatChannelData,
              let dstData = dst.floatChannelData else { return }
        let frames = Int(min(src.frameLength, dst.frameLength))
        let chCount = Int(min(src.format.channelCount, dst.format.channelCount))
        for ch in 0..<chCount {
            let s = srcData[ch], d = dstData[ch]
            for i in 0..<frames { d[i] += s[i] }
        }
    }

    private static func normalize(_ buf: AVAudioPCMBuffer, by count: Float) {
        guard let data = buf.floatChannelData else { return }
        let frames = Int(buf.frameLength)
        let gain = 1.0 / count
        for ch in 0..<Int(buf.format.channelCount) {
            let ch_data = data[ch]
            for i in 0..<frames { ch_data[i] *= gain }
        }
    }
}
