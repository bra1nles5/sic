import Foundation
import CoreAudio

@main
struct SoundIntercepter {
    static func main() async {
        do {
            try await run()
        } catch {
            fputs("error: \(error)\n", stderr)
            exit(1)
        }
    }

    static func run() async throws {
        let args = Array(CommandLine.arguments.dropFirst())
        if args.first == "open" {
            let dir = parseFlag("--out", in: Array(args.dropFirst()))
                ?? (NSHomeDirectory() as NSString).appendingPathComponent("Documents/sic")
            Process.launchedProcess(launchPath: "/usr/bin/open", arguments: [dir])
            return
        }
        if args.first == "archive" {
            try archiveCommand(args: Array(args.dropFirst()))
            return
        }
        try await recordCommand(args: args)
    }

    static func archiveCommand(args: [String]) throws {
        let base = parseFlag("--out", in: args)
            ?? (NSHomeDirectory() as NSString).appendingPathComponent("Documents/sic")
        let fm = FileManager.default

        var byMonth: [String: [String]] = [:]
        for name in (try? fm.contentsOfDirectory(atPath: base)) ?? [] {
            var isDir: ObjCBool = false
            let full = (base as NSString).appendingPathComponent(name)
            guard fm.fileExists(atPath: full, isDirectory: &isDir), isDir.boolValue else { continue }
            guard name.range(of: "^\\d{4}-\\d{2}-\\d{2}", options: .regularExpression) != nil else { continue }
            byMonth[String(name.prefix(7)), default: []].append(name)
        }

        if byMonth.isEmpty {
            print("no recordings to archive in \(base)")
            return
        }

        for (month, dirs) in byMonth.sorted(by: { $0.key < $1.key }) {
            let archivePath = (base as NSString).appendingPathComponent("\(month).tar.xz")
            if fm.fileExists(atPath: archivePath) {
                print("skip \(month).tar.xz (exists)")
                continue
            }
            let sortedDirs = dirs.sorted()
            let total = entryCount(sortedDirs, base: base)
            print("archiving \(month) (\(dirs.count) dirs) → \(month).tar.xz")

            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
            proc.arguments = ["-cvJf", archivePath, "-C", base] + sortedDirs   // -v: one line per stored entry
            var env = ProcessInfo.processInfo.environment
            env["XZ_OPT"] = "-9e"   // maximum xz compression
            proc.environment = env

            let pipe = Pipe()
            proc.standardError = pipe              // bsdtar prints stored entries to stderr
            proc.standardOutput = FileHandle.nullDevice
            try proc.run()

            let handle = pipe.fileHandleForReading
            var done = 0
            renderProgress(0, total)
            while case let chunk = handle.availableData, !chunk.isEmpty {
                done += chunk.lazy.filter { $0 == 0x0A }.count
                renderProgress(done, total)
            }
            proc.waitUntilExit()
            renderProgress(total, total)
            print("")   // newline after the bar

            if proc.terminationStatus != 0 {
                fputs("error: tar failed for \(month)\n", stderr)
            }
        }
        print("done → \(base)")
    }

    static func entryCount(_ dirs: [String], base: String) -> Int {
        let fm = FileManager.default
        var total = 0
        for d in dirs {
            total += 1   // the directory entry itself
            let full = (base as NSString).appendingPathComponent(d)
            if let en = fm.enumerator(atPath: full) {
                for _ in en { total += 1 }
            }
        }
        return total
    }

    static func renderProgress(_ done: Int, _ total: Int) {
        let width = 30
        let frac = total > 0 ? min(1.0, Double(done) / Double(total)) : 1.0
        let filled = Int(frac * Double(width))
        let bar = String(repeating: "█", count: filled) + String(repeating: "░", count: width - filled)
        print("\r  [\(bar)] \(Int(frac * 100))%", terminator: "")
        fflush(stdout)
    }

    static func recordCommand(args: [String]) async throws {
        guard #available(macOS 14.2, *) else {
            throw CLIError.requiresMacOS142
        }

        var bundleIDs = parseFlag("--apps", in: args)?.split(separator: ",").map(String.init) ?? []
        var recordMic = !args.contains("--no-mic")
        var selectedMics: [AudioProcess] = []

        if bundleIDs.isEmpty {
            let processes = try ProcessDiscovery.list().filter { $0.bundleID != nil }
            guard !processes.isEmpty else {
                fputs("no audio processes found\n", stderr)
                return
            }
            let micItems: [AudioProcess] = {
                let devs = (try? ProcessDiscovery.listInputDevices()) ?? []
                return devs.isEmpty
                    ? [AudioProcess(objectID: 0, pid: 0, name: "Microphone", bundleID: "__mic__", isOutputActive: false)]
                    : devs
            }()
            let allItems = micItems + processes
            guard let chosen = InteractiveMenu.select(from: allItems, defaultSelected: [0]),
                  !chosen.isEmpty else { return }
            selectedMics = chosen.filter { $0.bundleID == "__mic__" }
            recordMic = !selectedMics.isEmpty
            bundleIDs = chosen.compactMap { $0.bundleID == "__mic__" ? nil : $0.bundleID }
        }

        guard PermissionManager.checkScreenCaptureAccess() else {
            throw CLIError.screenCaptureDenied
        }

        if recordMic {
            guard try await PermissionManager.requestMicrophone() else {
                throw CLIError.microphoneDenied
            }
        }
        let outBase = parseFlag("--out", in: args)
            ?? (NSHomeDirectory() as NSString).appendingPathComponent("Documents/sic")
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let name = parseFlag("--name", in: args)
        let dirName = formatter.string(from: Date()) + (name.map { "-\($0)" } ?? "")
        let outURL = URL(fileURLWithPath: outBase, isDirectory: true)
            .appendingPathComponent(dirName)
        try FileManager.default.createDirectory(at: outURL, withIntermediateDirectories: true)

        let quiet = args.contains("--hide")
        let verbose = args.contains("--verbose") || args.contains("-v")

        if verbose {
            print("[verbose] output dir: \(outURL.path)")
            print("[verbose] record mic: \(recordMic), apps: \(bundleIDs.isEmpty ? "(none)" : bundleIDs.joined(separator: ", "))")
        }

        // If --apps without the menu, selectedMics is empty — use the default mic
        let micsToRecord: [AudioProcess] = recordMic && selectedMics.isEmpty
            ? [AudioProcess(objectID: 0, pid: 0, name: "Microphone", bundleID: "__mic__", isOutputActive: false)]
            : selectedMics

        var micSources: [(MicrophoneSource, URL)] = []
        for (i, micProc) in micsToRecord.enumerated() {
            let filename = micsToRecord.count == 1 ? "mic.wav" : "mic_\(i).wav"
            let url = outURL.appendingPathComponent(filename)
            let source = MicrophoneSource(deviceID: micProc.objectID, quiet: quiet, verbose: verbose)
            try source.start(outputURL: url)
            micSources.append((source, url))
        }

        var taps: [ProcessTap] = []
        for bundleID in bundleIDs {
            guard let proc = try ProcessDiscovery.find(bundleID: bundleID) else {
                fputs("warning: no audio process found for \(bundleID)\n", stderr)
                continue
            }
            let tap = ProcessTap(process: proc, quiet: quiet, verbose: verbose)
            try tap.start(outputURL: outURL.appendingPathComponent("app_\(bundleID).wav"))
            taps.append(tap)
        }

        if quiet {
            await waitForSIGINT()
        } else {
            await withTaskGroup(of: Void.self) { group in
                group.addTask { await waitForSIGINT() }
                group.addTask { await recordingAnimation() }
                await group.next()
                group.cancelAll()
            }
        }

        taps.forEach { $0.stop() }
        micSources.forEach { $0.0.stop() }

        if !taps.isEmpty || micSources.count > 1 {
            let micURLs = micSources.map { $0.1 }
            let appURLs = bundleIDs.map { outURL.appendingPathComponent("app_\($0).wav") }
            let mixURL = outURL.appendingPathComponent("mixed.wav")
            try Mixer.mix(mics: micURLs, apps: appURLs, outputURL: mixURL)
        }

        print("saved to \(outURL.path)")
    }

    static func parseFlag(_ flag: String, in args: [String]) -> String? {
        guard let idx = args.firstIndex(of: flag), args.index(after: idx) < args.endIndex else {
            return nil
        }
        return args[args.index(after: idx)]
    }

    static func recordingAnimation() async {
        let pattern = ["▁","▂","▃","▄","▅","▆","▇","█","▇","▆","▅","▄","▃","▂",
                       "▁","▂","▄","▆","█","▆","▄","▂","▁","▃","▅","▇","█","▇","▅","▃"]
        let width = 20
        var offset = 0
        print("\u{1B}[?25l", terminator: "")
        fflush(stdout)
        while !Task.isCancelled {
            let wave = (0..<width).map { i in pattern[(offset + i) % pattern.count] }.joined()
            print("\r\u{1B}[31m◉ REC\u{1B}[0m  \(wave)  Ctrl-C to stop", terminator: "")
            fflush(stdout)
            offset = (offset + 1) % pattern.count
            try? await Task.sleep(nanoseconds: 80_000_000)
        }
        print("\r\u{1B}[K\u{1B}[?25h")
        fflush(stdout)
    }

    static func waitForSIGINT() async {
        await withCheckedContinuation { cont in
            let src = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
            signal(SIGINT, SIG_IGN)
            var resumed = false
            src.setEventHandler {
                guard !resumed else { return }
                resumed = true
                src.cancel()
                cont.resume()
            }
            src.resume()
        }
    }

    static func printUsage() {
        print("""
        usage:
          sic                                            interactive source selector
          sic --apps <bundle,...>                        record specific apps + mic
          sic --apps <bundle,...> --no-mic               record apps only, no mic
          sic --apps <bundle,...> --out <dir>            custom output directory
          sic --name <label>                             append label to output dir name
          sic --hide                                     minimal console output
          sic -v / --verbose                             debug output
          sic archive [--out <dir>]                      compress recordings by month (YYYY-MM.tar.xz)

        requires: Screen & System Audio Recording permission for the terminal app
        """)
    }
}

enum CLIError: LocalizedError {
    case microphoneDenied
    case requiresMacOS142
    case screenCaptureDenied

    var errorDescription: String? {
        switch self {
        case .microphoneDenied:
            return "microphone access denied — grant it in System Settings → Privacy → Microphone"
        case .requiresMacOS142:
            return "process taps require macOS 14.2 or later"
        case .screenCaptureDenied:
            return "Screen & System Audio Recording access required — grant it in System Settings → Privacy & Security → Screen & System Audio Recording, then restart your terminal"
        }
    }
}
