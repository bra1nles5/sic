import CoreAudio
import AppKit

struct AudioProcess: CustomStringConvertible {
    let objectID: AudioObjectID
    let pid: pid_t
    let name: String
    let bundleID: String?
    let isOutputActive: Bool

    var description: String {
        let active = isOutputActive ? "▶" : " "
        let bundle = bundleID.map { " (\($0))" } ?? ""
        return "\(active) \(name)\(bundle)  pid=\(pid)"
    }
}

enum ProcessDiscovery {
    static func list() throws -> [AudioProcess] {
        let objectIDs = try audioObjectIDs(
            for: kAudioHardwarePropertyProcessObjectList,
            on: AudioObjectID(kAudioObjectSystemObject)
        )
        return objectIDs.compactMap { makeProcess(objectID: $0) }
    }

    static func find(bundleID: String) throws -> AudioProcess? {
        try list().first { $0.bundleID == bundleID }
    }

    static func listInputDevices() throws -> [AudioProcess] {
        let deviceIDs = try audioObjectIDs(for: kAudioHardwarePropertyDevices,
                                           on: AudioObjectID(kAudioObjectSystemObject))
        return deviceIDs.compactMap { makeInputDevice(deviceID: $0) }
    }

    // MARK: - Private

    private static func makeInputDevice(deviceID: AudioObjectID) -> AudioProcess? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioObjectPropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &addr, 0, nil, &dataSize) == noErr,
              dataSize > 0 else { return nil }
        let name = cfStringProperty(kAudioObjectPropertyName, on: deviceID) ?? "Device \(deviceID)"
        return AudioProcess(objectID: deviceID, pid: 0, name: name, bundleID: "__mic__", isOutputActive: false)
    }

    private static func cfStringProperty(_ selector: AudioObjectPropertySelector,
                                         on objectID: AudioObjectID) -> String? {
        var addr = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var ref: Unmanaged<CFString> = Unmanaged.passUnretained("" as CFString)
        var size = UInt32(MemoryLayout<Unmanaged<CFString>>.size)
        guard AudioObjectGetPropertyData(objectID, &addr, 0, nil, &size, &ref) == noErr else { return nil }
        return ref.takeRetainedValue() as String
    }

    private static func makeProcess(objectID: AudioObjectID) -> AudioProcess? {
        guard let pid = uint32Property(kAudioProcessPropertyPID, on: objectID).map({ pid_t($0) }) else {
            return nil
        }
        let app = NSRunningApplication(processIdentifier: pid)
        let isActive = boolProperty(kAudioProcessPropertyIsRunningOutput, on: objectID)
        return AudioProcess(
            objectID: objectID,
            pid: pid,
            name: app?.localizedName ?? "pid:\(pid)",
            bundleID: app?.bundleIdentifier,
            isOutputActive: isActive
        )
    }

    private static func audioObjectIDs(
        for selector: AudioObjectPropertySelector,
        on objectID: AudioObjectID
    ) throws -> [AudioObjectID] {
        var addr = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        var status = AudioObjectGetPropertyDataSize(objectID, &addr, 0, nil, &dataSize)
        guard status == noErr else { throw CoreAudioError(status: status) }

        let count = Int(dataSize) / MemoryLayout<AudioObjectID>.size
        guard count > 0 else { return [] }
        var result = [AudioObjectID](repeating: 0, count: count)
        status = AudioObjectGetPropertyData(objectID, &addr, 0, nil, &dataSize, &result)
        guard status == noErr else { throw CoreAudioError(status: status) }
        return result
    }

    private static func uint32Property(
        _ selector: AudioObjectPropertySelector,
        on objectID: AudioObjectID
    ) -> UInt32? {
        var addr = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(objectID, &addr, 0, nil, &size, &value)
        return status == noErr ? value : nil
    }

    private static func boolProperty(
        _ selector: AudioObjectPropertySelector,
        on objectID: AudioObjectID
    ) -> Bool {
        (uint32Property(selector, on: objectID) ?? 0) != 0
    }
}

struct CoreAudioError: Error, CustomStringConvertible {
    let status: OSStatus
    var description: String { "CoreAudio error: \(status)" }
}
