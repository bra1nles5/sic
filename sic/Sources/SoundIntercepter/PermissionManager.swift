import AVFoundation
import CoreGraphics

enum PermissionManager {
    static func requestMicrophone() async throws -> Bool {
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        switch status {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .audio)
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }

    // Process Audio Tap requires Screen & System Audio Recording permission (macOS 15+).
    // Returns true if the terminal/app has the permission, false if it needs to be granted.
    static func checkScreenCaptureAccess() -> Bool {
        CGPreflightScreenCaptureAccess()
    }
}
