import AppKit
import Combine
import Foundation
import MACShuffleCore

@MainActor
public final class MACShuffleViewModel: ObservableObject {
    public enum AddressField: Equatable {
        case current
        case original
    }

    public struct StatusNotice: Equatable {
        public enum Kind: Equatable {
            case info
            case error
        }

        public let kind: Kind
        public let message: String
    }

    @Published public private(set) var snapshot: WiFiMACSnapshot?
    @Published public private(set) var phase: ShufflePhase = .idle
    @Published public private(set) var loginItemState: LoginItemState
    @Published public private(set) var notice: StatusNotice?
    @Published public private(set) var copiedField: AddressField?

    private let service: WiFiMACService
    private var refreshTask: Task<Void, Never>?
    private var copyResetTask: Task<Void, Never>?

    public init(service: WiFiMACService = WiFiMACService()) {
        self.service = service
        self.loginItemState = LoginItemManager.currentState()

        service.startMonitoringWiFiChanges { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.phase == .idle else { return }
                self.refresh()
            }
        }

        refresh()
    }

    deinit {
        service.stopMonitoringWiFiChanges()
    }

    public var isBusy: Bool {
        phase != .idle
    }

    public var menuBarSymbolName: String {
        isBusy ? "arrow.triangle.2.circlepath" : "network"
    }

    public var actionButtonTitle: String {
        switch phase {
        case .idle:
            return "Reshuffle Address"
        case .shuffling:
            return "Shuffling…"
        case .reconnecting:
            return "Reconnecting…"
        }
    }

    public var interfaceLabel: String {
        snapshot?.interfaceName ?? "Wi-Fi"
    }

    public var currentMACDisplay: String {
        snapshot?.currentMAC ?? "Unavailable"
    }

    public var originalMACDisplay: String {
        snapshot?.originalMAC ?? "Unavailable"
    }

    public func refresh() {
        loginItemState = LoginItemManager.currentState()
        guard phase == .idle else { return }

        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            guard let self else { return }
            let updated = await self.service.readSnapshot()
            guard !Task.isCancelled else { return }
            self.snapshot = updated
        }
    }

    public func reshuffle() {
        guard phase == .idle else { return }

        notice = nil
        phase = .shuffling

        Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await self.service.reshuffleMAC { newPhase in
                    Task { @MainActor [weak self] in
                        self?.phase = newPhase
                    }
                }
                self.snapshot = result.snapshot
                self.phase = .idle

                if result.overriddenByPrivateAddress {
                    self.notice = StatusNotice(
                        kind: .info,
                        message: "Reconnected using macOS Private Wi-Fi Address. Set it to Off in System Settings → Wi-Fi to keep shuffled addresses."
                    )
                }
            } catch MACShuffleError.userCancelled {
                self.phase = .idle
                self.refresh()
            } catch {
                self.phase = .idle
                self.notice = StatusNotice(
                    kind: .error,
                    message: error.localizedDescription
                )
                self.refresh()
            }
        }
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        do {
            loginItemState = try LoginItemManager.setEnabled(enabled)
        } catch {
            loginItemState = LoginItemManager.currentState()
            notice = StatusNotice(
                kind: .error,
                message: "Could not update Start at Login: \(error.localizedDescription)"
            )
        }
    }

    public func openLoginItemsSettings() {
        LoginItemManager.openSystemSettings()
    }

    public func copyAddress(_ address: String?, field: AddressField) {
        guard let address, MACAddressUtilities.normalizeMACAddress(address) != nil else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(address, forType: .string)

        copiedField = field
        copyResetTask?.cancel()
        copyResetTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            guard !Task.isCancelled else { return }
            if self?.copiedField == field {
                self?.copiedField = nil
            }
        }
    }

    public func quit() {
        NSApplication.shared.terminate(nil)
    }
}
