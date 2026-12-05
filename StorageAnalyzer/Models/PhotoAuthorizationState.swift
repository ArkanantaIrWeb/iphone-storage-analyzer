import Foundation
import Photos

/// Represents the app's photo library authorization state mapped from PhotoKit.
enum PhotoAuthorizationState: Equatable, Sendable {
    case notDetermined
    case restricted
    case denied
    case authorized
    case limited

    /// Initializes the authorization state from a PhotoKit `PHAuthorizationStatus`.
    init(status: PHAuthorizationStatus) {
        switch status {
        case .notDetermined:
            self = .notDetermined
        case .restricted:
            self = .restricted
        case .denied:
            self = .denied
        case .authorized:
            self = .authorized
        case .limited:
            self = .limited
        @unknown default:
            self = .denied
        }
    }

    /// Indicates whether the user has granted full or limited access to scan media.
    var canAccessLibrary: Bool {
        self == .authorized || self == .limited
    }
}
