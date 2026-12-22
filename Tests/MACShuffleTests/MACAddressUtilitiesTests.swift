import XCTest
@testable import MACShuffleCore

final class MACAddressUtilitiesTests: XCTestCase {
    func testNormalizeMACAddress() {
        XCTAssertEqual(
            MACAddressUtilities.normalizeMACAddress("A2:4F:09:8c:3b:d4"),
            "a2:4f:09:8c:3b:d4"
        )
        XCTAssertEqual(
            MACAddressUtilities.normalizeMACAddress("2:f:9:c:b:4"),
            "02:0f:09:0c:0b:04"
        )
        XCTAssertNil(MACAddressUtilities.normalizeMACAddress("not-a-mac"))
        XCTAssertNil(MACAddressUtilities.normalizeMACAddress("aa:bb:cc:dd:ee"))
        XCTAssertNil(MACAddressUtilities.normalizeMACAddress("aa:bb:cc:dd:ee:gg"))
    }

    func testFormatForDisplay() {
        XCTAssertEqual(
            MACAddressUtilities.formatForDisplay("a2:4f:09:8c:3b:d4"),
            "A2:4F:09:8C:3B:D4"
        )
    }

    func testInterfaceValidation() {
        XCTAssertTrue(MACAddressUtilities.isValidInterfaceName("en0"))
        XCTAssertTrue(MACAddressUtilities.isValidInterfaceName("en12"))
        XCTAssertFalse(MACAddressUtilities.isValidInterfaceName(""))
        XCTAssertFalse(MACAddressUtilities.isValidInterfaceName("en"))
        XCTAssertFalse(MACAddressUtilities.isValidInterfaceName("0en"))
        XCTAssertFalse(MACAddressUtilities.isValidInterfaceName("EN0"))
        XCTAssertFalse(MACAddressUtilities.isValidInterfaceName("en0; rm -rf /"))
    }

    func testUnicastValidation() {
        XCTAssertTrue(MACAddressUtilities.isValidUnicastMACAddress("a2:4f:19:8c:3b:d4"))
        XCTAssertFalse(MACAddressUtilities.isValidUnicastMACAddress("01:4f:19:8c:3b:d4")) // multicast
        XCTAssertFalse(MACAddressUtilities.isValidUnicastMACAddress("ff:ff:ff:ff:ff:ff")) // broadcast
        XCTAssertFalse(MACAddressUtilities.isValidUnicastMACAddress("00:00:00:00:00:00")) // zero
    }

    func testGenerateRandomMACConstraints() {
        let excluded: Set<String> = ["a2:4f:19:8c:3b:d4", "88:66:5a:12:34:56"]
        for _ in 0..<100 {
            let mac = MACAddressUtilities.generateRandomMAC(excluding: excluded)
            XCTAssertTrue(MACAddressUtilities.isValidUnicastMACAddress(mac))
            XCTAssertFalse(excluded.contains(mac))

            let firstOctet = UInt8(mac.prefix(2), radix: 16)!
            XCTAssertEqual(firstOctet & 0x01, 0, "Multicast bit must be 0")
            XCTAssertEqual(firstOctet & 0x02, 0x02, "Locally-administered bit must be 1")
        }
    }

    func testParseIfconfigOutputConnected() {
        let sample = """
        en0: flags=8863<UP,BROADCAST,SMART,RUNNING,SIMPLEX,MULTICAST> mtu 1500
        \toptions=6460<TSO4,TSO6,CHANNEL_IO,PARTIAL_CSUM,ZEROINVERT_CSUM>
        \tether a2:4f:19:8c:3b:d4
        \tinet6 fe80::1c2b:3dff:fe4e:5f6a%en0 prefixlen 64 secured scopeid 0x6
        \tinet 192.168.1.42 netmask 0xffffff00 broadcast 192.168.1.255
        \tmedia: autoselect
        \tstatus: active
        """

        XCTAssertEqual(MACAddressUtilities.parseCurrentMAC(fromIfconfigOutput: sample), "a2:4f:19:8c:3b:d4")
        XCTAssertTrue(MACAddressUtilities.parseInterfaceActive(fromIfconfigOutput: sample))
        XCTAssertTrue(MACAddressUtilities.parseHasRoutableIP(fromIfconfigOutput: sample))
    }

    func testParseIfconfigOutputInactiveAndLinkLocal() {
        let sample = """
        en0: flags=8863<UP,BROADCAST,SMART,RUNNING,SIMPLEX,MULTICAST> mtu 1500
        \tether 88:66:5a:12:34:56
        \tinet 169.254.12.34 netmask 0xffff0000 broadcast 169.254.255.255
        \tinet6 fe80::1234%en0 prefixlen 64 scopeid 0x6
        \tstatus: inactive
        """

        XCTAssertEqual(MACAddressUtilities.parseCurrentMAC(fromIfconfigOutput: sample), "88:66:5a:12:34:56")
        XCTAssertFalse(MACAddressUtilities.parseInterfaceActive(fromIfconfigOutput: sample))
        XCTAssertFalse(MACAddressUtilities.parseHasRoutableIP(fromIfconfigOutput: sample))
    }

    func testParseGetMacAddressOutput() {
        let output = "Ethernet Address: 88:66:5a:12:34:56 (Device: en0)\n"
        XCTAssertEqual(
            MACAddressUtilities.parseHardwareMAC(fromGetMacAddressOutput: output),
            "88:66:5a:12:34:56"
        )
    }

    func testParseHardwarePortsOutput() {
        let output = """
        Hardware Port: Ethernet Adapter (en3)
        Device: en3
        Ethernet Address: 00:11:22:33:44:55

        Hardware Port: Wi-Fi
        Device: en0
        Ethernet Address: 88:66:5a:12:34:56

        Hardware Port: Thunderbolt Bridge
        Device: bridge0
        Ethernet Address: aa:bb:cc:dd:ee:00
        """

        let parsed = MACAddressUtilities.parseWiFiInterface(fromHardwarePortsOutput: output)
        XCTAssertEqual(parsed?.device, "en0")
        XCTAssertEqual(parsed?.hardwareMAC, "88:66:5a:12:34:56")
    }

    func testBuildPrivilegedShellScriptValidation() throws {
        let script = try MACAddressUtilities.buildPrivilegedShuffleShellScript(
            interface: "en0",
            targetMAC: "A2:4F:19:8C:3B:D4"
        )
        XCTAssertTrue(script.contains("export LC_ALL=C"))
        XCTAssertTrue(script.contains("IFACE='en0'"))
        XCTAssertTrue(script.contains("NEW_MAC='a2:4f:19:8c:3b:d4'"))

        XCTAssertThrowsError(
            try MACAddressUtilities.buildPrivilegedShuffleShellScript(
                interface: "en0; touch /tmp/pwn",
                targetMAC: "a2:4f:19:8c:3b:d4"
            )
        )
        XCTAssertThrowsError(
            try MACAddressUtilities.buildPrivilegedShuffleShellScript(
                interface: "en0",
                targetMAC: "01:4f:19:8c:3b:d4"
            )
        )
    }

    func testEscapeForAppleScript() {
        let input = #"echo "hello\world""#
        XCTAssertEqual(
            MACAddressUtilities.escapeForAppleScript(input),
            #"echo \"hello\\world\""#
        )
    }
}
