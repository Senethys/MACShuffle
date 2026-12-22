import Foundation
import ServiceManagement

public enum LoginItemState: Equatable, Sendable {
    case enabled
    case disabled
    case requiresApproval
    case unavailable
}

public enum LoginItemManager {
    private static let initialRegistrationKey = "MACShuffle.didAttemptInitialLoginRegistration"

    /// `SMAppService.mainApp` only functions reliably when launched from a `.app` bundle.
    public static var isRunningFromAppBundle: Bool {
        Bundle.main.bundleURL.pathExtension.lowercased() == "app"
    }

    /// Reads the live registration state directly from macOS Service Management.
    public static func currentState() -> LoginItemState {
        guard isRunningFromAppBundle else {
            return .unavailable
        }

        switch SMAppService.mainApp.status {
        case .enabled:
            return .enabled
        case .requiresApproval:
            return .requiresApproval
        case .notRegistered, .notFound:
            return .disabled
        @unknown default:
            return .disabled
        }
    }

    /// Automatically registers MACShuffle to start at login on the very first launch
    /// from an installed `.app` bundle, while respecting any subsequent user opt-out.
    @discardableResult
    public static func registerInitialLaunchAtLoginIfNeeded() -> LoginItemState {
        guard isRunningFromAppBundle else {
            return .unavailable
        }

        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: initialRegistrationKey) {
            defaults.set(true, forKey: initialRegistrationKey)
            if SMAppService.mainApp.status == .notRegistered {
                try? SMAppService.mainApp.register()
            }
        }

        return currentState()
    }

    /// Updates Launch at Login registration and returns the resulting system state.
    public static func setEnabled(_ enabled: Bool) throws -> LoginItemState {
        guard isRunningFromAppBundle else {
            return .unavailable
        }

        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }

        return currentState()
    }

    /// Opens System Settings directly to General → Login Items.
    public static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
