import Foundation

public enum MACShuffleError: LocalizedError, Equatable, Sendable {
    case noWiFiInterface
    case invalidParameters
    case userCancelled
    case commandFailed(String)

    public var errorDescription: String? {
        switch self {
        case .noWiFiInterface:
            return "No Wi-Fi interface found on this Mac."
        case .invalidParameters:
            return "Invalid network interface or MAC address."
        case .userCancelled:
            return "Authentication was cancelled."
        case .commandFailed(let detail):
            let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Could not update the MAC address." : trimmed
        }
    }
}

public enum MACAddressUtilities {
    /// Normalizes a colon-separated MAC address to canonical lowercase `xx:xx:xx:xx:xx:xx`.
    public static func normalizeMACAddress(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 6 else { return nil }

        var bytes: [UInt8] = []
        bytes.reserveCapacity(6)
        for part in parts {
            guard (1...2).contains(part.count),
                  part.allSatisfy({ $0.isHexDigit }),
                  let value = UInt8(part, radix: 16) else {
                return nil
            }
            bytes.append(value)
        }

        return bytes.map { String(format: "%02x", $0) }.joined(separator: ":")
    }

    /// Formats a MAC address in clean uppercase hex for display (`AA:BB:CC:DD:EE:FF`).
    public static func formatForDisplay(_ mac: String) -> String {
        (normalizeMACAddress(mac) ?? mac).uppercased()
    }

    /// Validates a BSD network interface name (e.g. `en0`, `en1`).
    public static func isValidInterfaceName(_ name: String) -> Bool {
        guard (2...16).contains(name.count) else { return false }
        var seenDigit = false
        var seenLetter = false
        for scalar in name.unicodeScalars {
            if scalar.value >= 97 && scalar.value <= 122 { // a-z
                if seenDigit { return false }
                seenLetter = true
            } else if scalar.value >= 48 && scalar.value <= 57 { // 0-9
                if !seenLetter { return false }
                seenDigit = true
            } else {
                return false
            }
        }
        return seenLetter && seenDigit
    }

    /// Returns `true` when `mac` is a valid non-zero, non-broadcast unicast MAC address.
    public static func isValidUnicastMACAddress(_ mac: String) -> Bool {
        guard let normalized = normalizeMACAddress(mac) else { return false }
        if normalized == "00:00:00:00:00:00" || normalized == "ff:ff:ff:ff:ff:ff" {
            return false
        }
        let firstOctetString = normalized.prefix(2)
        guard let firstByte = UInt8(firstOctetString, radix: 16) else { return false }
        // Bit 0 (multicast/group bit) must be 0 for a valid unicast interface address.
        return (firstByte & 0x01) == 0
    }

    /// Generates a cryptographically random, locally-administered unicast MAC address
    /// (IEEE 802 standard: bit 0 = 0, bit 1 = 1 — same convention as Apple Private Wi-Fi Address).
    public static func generateRandomMAC(excluding excluded: Set<String> = []) -> String {
        let normalizedExcluded = Set(excluded.compactMap { normalizeMACAddress($0) })
        while true {
            var bytes = (0..<6).map { _ in UInt8.random(in: 0...255) }
            bytes[0] = (bytes[0] & 0xFE) | 0x02
            let candidate = bytes.map { String(format: "%02x", $0) }.joined(separator: ":")
            if !normalizedExcluded.contains(candidate) {
                return candidate
            }
        }
    }

    /// Extracts the active `ether` MAC address from `ifconfig <interface>` output.
    public static func parseCurrentMAC(fromIfconfigOutput output: String) -> String? {
        for line in output.split(whereSeparator: \.isNewline) {
            let tokens = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard tokens.count >= 2, tokens[0] == "ether" else { continue }
            if let mac = normalizeMACAddress(String(tokens[1])) {
                return mac
            }
        }
        return nil
    }

    /// Returns `true` if `ifconfig <interface>` reports `status: active`.
    public static func parseInterfaceActive(fromIfconfigOutput output: String) -> Bool {
        for line in output.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces).lowercased()
            if trimmed == "status: active" {
                return true
            }
        }
        return false
    }

    /// Returns `true` if `ifconfig <interface>` has a routable IPv4 or IPv6 address assigned.
    public static func parseHasRoutableIP(fromIfconfigOutput output: String) -> Bool {
        for line in output.split(whereSeparator: \.isNewline) {
            let tokens = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard tokens.count >= 2 else { continue }
            if tokens[0] == "inet" {
                let ip = String(tokens[1])
                if !ip.hasPrefix("127.") && !ip.hasPrefix("169.254.") {
                    return true
                }
            } else if tokens[0] == "inet6" {
                let ip = String(tokens[1]).lowercased()
                if ip != "::1" && !ip.hasPrefix("fe80:") {
                    return true
                }
            }
        }
        return false
    }

    /// Extracts the permanent hardware MAC address from `networksetup -getmacaddress <interface>`.
    public static func parseHardwareMAC(fromGetMacAddressOutput output: String) -> String? {
        let tokens = output.split(whereSeparator: { $0.isWhitespace })
        for token in tokens {
            let cleaned = token.trimmingCharacters(in: CharacterSet(charactersIn: "(),;"))
            if let mac = normalizeMACAddress(cleaned) {
                return mac
            }
        }
        return nil
    }

    /// Finds the Wi-Fi BSD device name and hardware MAC from `networksetup -listallhardwareports`.
    public static func parseWiFiInterface(
        fromHardwarePortsOutput output: String
    ) -> (device: String, hardwareMAC: String?)? {
        var isWiFiPort = false
        var currentDevice: String?
        var currentMAC: String?

        func finalizeBlock() -> (device: String, hardwareMAC: String?)? {
            defer {
                isWiFiPort = false
                currentDevice = nil
                currentMAC = nil
            }
            guard isWiFiPort, let device = currentDevice, isValidInterfaceName(device) else {
                return nil
            }
            return (device, currentMAC)
        }

        for rawLine in output.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                if let match = finalizeBlock() {
                    return match
                }
                continue
            }

            if line.hasPrefix("Hardware Port:") {
                let portName = line
                    .dropFirst("Hardware Port:".count)
                    .trimmingCharacters(in: .whitespaces)
                    .lowercased()
                isWiFiPort = (portName == "wi-fi" || portName == "airport")
            } else if line.hasPrefix("Device:") {
                currentDevice = line
                    .dropFirst("Device:".count)
                    .trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("Ethernet Address:") {
                let value = line
                    .dropFirst("Ethernet Address:".count)
                    .trimmingCharacters(in: .whitespaces)
                currentMAC = normalizeMACAddress(value)
            }
        }

        return finalizeBlock()
    }

    /// Builds a POSIX shell command that disconnects Wi-Fi, applies the new MAC address
    /// during the unassociated post-power-on window (compatible with Apple Silicon & Intel
    /// across macOS Ventura, Sonoma, Sequoia, and Tahoe), and triggers reconnection.
    public static func buildPrivilegedShuffleShellScript(
        interface: String,
        targetMAC: String
    ) throws -> String {
        guard isValidInterfaceName(interface),
              let normalizedMAC = normalizeMACAddress(targetMAC),
              isValidUnicastMACAddress(normalizedMAC) else {
            throw MACShuffleError.invalidParameters
        }

        // Inputs are strictly validated (`^[a-z]+[0-9]+$` and canonical hex MAC).
        // Exporting LC_ALL=C ensures fractional sleep durations work across all locales (e.g. sv_SE).
        let commands = [
            "export LC_ALL=C",
            "IFACE='\(interface)'",
            "NEW_MAC='\(normalizedMAC)'",
            "last_err=''",
            "apply_mac() { /usr/sbin/networksetup -setairportpower \"$IFACE\" off; sleep \"$1\"; /usr/sbin/networksetup -setairportpower \"$IFACE\" on; i=0; while [ \"$i\" -lt \"$2\" ]; do if err=$(/sbin/ifconfig \"$IFACE\" ether \"$NEW_MAC\" 2>&1); then cur=$(/sbin/ifconfig \"$IFACE\" | /usr/bin/awk '$1 == \"ether\" {print tolower($2); exit}'); if [ \"$cur\" = \"$NEW_MAC\" ]; then return 0; fi; else last_err=\"$err\"; fi; sleep \"$3\"; i=$((i + 1)); done; return 1; }",
            "if ! apply_mac 0.6 25 0.1; then if ! apply_mac 1.0 30 0.08; then echo \"${last_err:-Unable to assign MAC address to $IFACE}\" >&2; exit 1; fi; fi",
            "/usr/sbin/networksetup -detectnewhardware >/dev/null 2>&1 || true",
            "/sbin/ifconfig \"$IFACE\" up >/dev/null 2>&1 || true"
        ]

        return commands.joined(separator: "; ")
    }

    /// Escapes a string for safe embedding inside an AppleScript double-quoted string literal.
    public static func escapeForAppleScript(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
    }
}
