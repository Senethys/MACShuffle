import CoreWLAN
import Foundation
import Network

public struct WiFiMACSnapshot: Equatable, Sendable {
    public let interfaceName: String
    public let currentMAC: String?
    public let originalMAC: String?
    public let isWiFiPoweredOn: Bool
    public let isConnected: Bool

    public init(
        interfaceName: String,
        currentMAC: String?,
        originalMAC: String?,
        isWiFiPoweredOn: Bool,
        isConnected: Bool
    ) {
        self.interfaceName = interfaceName
        self.currentMAC = currentMAC
        self.originalMAC = originalMAC
        self.isWiFiPoweredOn = isWiFiPoweredOn
        self.isConnected = isConnected
    }

    public var isRandomized: Bool {
        guard let currentMAC, let originalMAC else { return false }
        return currentMAC.caseInsensitiveCompare(originalMAC) != .orderedSame
    }
}

public enum ShufflePhase: Equatable, Sendable {
    case idle
    case shuffling
    case reconnecting
}

public struct ShuffleResult: Equatable, Sendable {
    public let snapshot: WiFiMACSnapshot
    public let targetMAC: String
    public let overriddenByPrivateAddress: Bool

    public init(
        snapshot: WiFiMACSnapshot,
        targetMAC: String,
        overriddenByPrivateAddress: Bool
    ) {
        self.snapshot = snapshot
        self.targetMAC = targetMAC
        self.overriddenByPrivateAddress = overriddenByPrivateAddress
    }
}

public final class WiFiMACService: @unchecked Sendable {
    private let monitorQueue = DispatchQueue(label: "com.macshuffle.netmonitor", qos: .utility)
    private var pathMonitor: NWPathMonitor?

    public init() {}

    deinit {
        pathMonitor?.cancel()
    }

    /// Starts observing Wi-Fi path transitions so the UI stays current when switching networks or waking from sleep.
    public func startMonitoringWiFiChanges(onChange: @Sendable @escaping () -> Void) {
        pathMonitor?.cancel()
        let monitor = NWPathMonitor(requiredInterfaceType: .wifi)
        monitor.pathUpdateHandler = { _ in
            onChange()
        }
        monitor.start(queue: monitorQueue)
        pathMonitor = monitor
    }

    /// Stops observing Wi-Fi path transitions.
    public func stopMonitoringWiFiChanges() {
        pathMonitor?.cancel()
        pathMonitor = nil
    }

    /// Reads the current Wi-Fi interface, active MAC address, original hardware MAC address,
    /// and connection state asynchronously.
    public func readSnapshot() async -> WiFiMACSnapshot {
        await Task.detached(priority: .userInitiated) { [self] in
            self.readSnapshotSync()
        }.value
    }

    /// Disconnects from Wi-Fi, applies a newly randomized locally-administered MAC address,
    /// and waits for Wi-Fi to reconnect.
    public func reshuffleMAC(
        onProgress: @Sendable @escaping (ShufflePhase) -> Void
    ) async throws -> ShuffleResult {
        let initialSnapshot = await readSnapshot()
        guard MACAddressUtilities.isValidInterfaceName(initialSnapshot.interfaceName) else {
            throw MACShuffleError.noWiFiInterface
        }

        var excluded: Set<String> = []
        if let current = initialSnapshot.currentMAC { excluded.insert(current) }
        if let original = initialSnapshot.originalMAC { excluded.insert(original) }

        let targetMAC = MACAddressUtilities.generateRandomMAC(excluding: excluded)
        let shellScript = try MACAddressUtilities.buildPrivilegedShuffleShellScript(
            interface: initialSnapshot.interfaceName,
            targetMAC: targetMAC
        )

        onProgress(.shuffling)
        try await runPrivilegedShellScript(shellScript)

        onProgress(.reconnecting)
        await waitForWiFiReconnection(interface: initialSnapshot.interfaceName, timeoutSeconds: 10.0)

        // Allow macOS a brief moment after association to settle DHCP / Private Wi-Fi Address state.
        try? await Task.sleep(nanoseconds: 600_000_000)

        let finalSnapshot = await readSnapshot()
        let formattedTarget = MACAddressUtilities.formatForDisplay(targetMAC)
        let overridden: Bool
        if let active = finalSnapshot.currentMAC, finalSnapshot.isConnected {
            overridden = active.caseInsensitiveCompare(formattedTarget) != .orderedSame
        } else {
            overridden = false
        }

        return ShuffleResult(
            snapshot: finalSnapshot,
            targetMAC: formattedTarget,
            overriddenByPrivateAddress: overridden
        )
    }

    // MARK: - Private Helpers

    private func readSnapshotSync() -> WiFiMACSnapshot {
        let cwInterface = CWWiFiClient.shared().interface()
        var interfaceName = cwInterface?.interfaceName
        var hardwareMAC: String?

        if let detectedInterface = interfaceName,
           MACAddressUtilities.isValidInterfaceName(detectedInterface) {
            if let result = runCommand("/usr/sbin/networksetup", arguments: ["-getmacaddress", detectedInterface]),
               result.exitCode == 0 {
                hardwareMAC = MACAddressUtilities.parseHardwareMAC(fromGetMacAddressOutput: result.stdout)
            }
        }

        if interfaceName == nil || hardwareMAC == nil {
            if let result = runCommand("/usr/sbin/networksetup", arguments: ["-listallhardwareports"]),
               result.exitCode == 0,
               let parsed = MACAddressUtilities.parseWiFiInterface(fromHardwarePortsOutput: result.stdout) {
                if interfaceName == nil {
                    interfaceName = parsed.device
                }
                if hardwareMAC == nil {
                    hardwareMAC = parsed.hardwareMAC
                }
            }
        }

        if hardwareMAC == nil, let cwHardware = cwInterface?.hardwareAddress() {
            hardwareMAC = MACAddressUtilities.normalizeMACAddress(cwHardware)
        }

        let resolvedInterface = interfaceName ?? "en0"
        let ifconfigOutput = runCommand("/sbin/ifconfig", arguments: [resolvedInterface])?.stdout ?? ""
        let currentMAC = MACAddressUtilities.parseCurrentMAC(fromIfconfigOutput: ifconfigOutput)
        let isActive = MACAddressUtilities.parseInterfaceActive(fromIfconfigOutput: ifconfigOutput)

        let poweredOn: Bool
        if let cwInterface {
            poweredOn = cwInterface.powerOn()
        } else if let powerOutput = runCommand(
            "/usr/sbin/networksetup",
            arguments: ["-getairportpower", resolvedInterface]
        )?.stdout {
            poweredOn = powerOutput.lowercased().contains("on")
        } else {
            poweredOn = isActive
        }

        return WiFiMACSnapshot(
            interfaceName: resolvedInterface,
            currentMAC: currentMAC.map(MACAddressUtilities.formatForDisplay),
            originalMAC: hardwareMAC.map(MACAddressUtilities.formatForDisplay),
            isWiFiPoweredOn: poweredOn,
            isConnected: isActive
        )
    }

    private func waitForWiFiReconnection(interface: String, timeoutSeconds: TimeInterval) async {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while Date() < deadline {
            let output = await Task.detached(priority: .utility) { [self] in
                self.runCommand("/sbin/ifconfig", arguments: [interface])?.stdout ?? ""
            }.value

            if MACAddressUtilities.parseInterfaceActive(fromIfconfigOutput: output),
               MACAddressUtilities.parseHasRoutableIP(fromIfconfigOutput: output) {
                return
            }

            try? await Task.sleep(nanoseconds: 400_000_000)
        }
    }

    private func runPrivilegedShellScript(_ shellScript: String) async throws {
        let escapedScript = MACAddressUtilities.escapeForAppleScript(shellScript)
        let prompt = "MACShuffle needs administrator privileges to change your Wi-Fi MAC address."
        let appleScriptSource = "do shell script \"\(escapedScript)\" with prompt \"\(prompt)\" with administrator privileges"

        let result = await Task.detached(priority: .userInitiated) { [self] in
            self.runCommand("/usr/bin/osascript", arguments: ["-e", appleScriptSource])
        }.value

        guard let result else {
            throw MACShuffleError.commandFailed("Could not launch macOS authorization prompt.")
        }

        if result.exitCode != 0 {
            let errorText = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            if errorText.contains("-128") || errorText.localizedCaseInsensitiveContains("user canceled") {
                throw MACShuffleError.userCancelled
            }
            throw MACShuffleError.commandFailed(errorText)
        }
    }

    private struct CommandOutput {
        let exitCode: Int32
        let stdout: String
        let stderr: String
    }

    private func runCommand(_ executablePath: String, arguments: [String]) -> CommandOutput? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        process.standardInput = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return nil
        }

        // Read stdout & stderr concurrently before waiting so pipes can never fill and deadlock.
        let group = DispatchGroup()
        var stdoutData = Data()
        var stderrData = Data()

        group.enter()
        DispatchQueue.global(qos: .utility).async {
            stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        group.enter()
        DispatchQueue.global(qos: .utility).async {
            stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        group.wait()
        process.waitUntilExit()

        return CommandOutput(
            exitCode: process.terminationStatus,
            stdout: String(data: stdoutData, encoding: .utf8) ?? "",
            stderr: String(data: stderrData, encoding: .utf8) ?? ""
        )
    }
}
