import AppKit
import MACShuffleCore
import SwiftUI

struct MenuBarContentView: View {
    @ObservedObject var viewModel: MACShuffleViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerSection
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 10)

            Divider()
                .padding(.horizontal, 12)

            addressesSection
                .padding(.horizontal, 10)
                .padding(.vertical, 8)

            actionSection
                .padding(.horizontal, 14)
                .padding(.bottom, 12)

            Divider()
                .padding(.horizontal, 12)

            footerSection
                .padding(.horizontal, 6)
                .padding(.vertical, 6)
        }
        .frame(width: 272)
        .onAppear {
            viewModel.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            viewModel.refresh()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in
            viewModel.refresh()
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(alignment: .center, spacing: 8) {
            Text("MACShuffle")
                .font(.headline)

            Spacer()

            HStack(spacing: 5) {
                Circle()
                    .fill(statusDotColor)
                    .frame(width: 7, height: 7)

                Text(statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var statusDotColor: Color {
        if viewModel.isBusy {
            return .orange
        }
        guard let snapshot = viewModel.snapshot else {
            return .secondary
        }
        return snapshot.isConnected ? .green : .secondary
    }

    private var statusText: String {
        switch viewModel.phase {
        case .shuffling:
            return "Updating"
        case .reconnecting:
            return "Reconnecting"
        case .idle:
            guard let snapshot = viewModel.snapshot else {
                return "Wi-Fi"
            }
            if !snapshot.isWiFiPoweredOn {
                return "Wi-Fi Off"
            }
            return snapshot.isConnected ? snapshot.interfaceName : "Disconnected"
        }
    }

    // MARK: - Addresses

    private var addressesSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            AddressRowView(
                label: "Current MAC",
                value: viewModel.currentMACDisplay,
                isPrimary: true,
                badge: viewModel.snapshot?.isRandomized == true ? "Randomized" : nil,
                isCopied: viewModel.copiedField == .current
            ) {
                viewModel.copyAddress(viewModel.snapshot?.currentMAC, field: .current)
            }

            AddressRowView(
                label: "Original MAC",
                value: viewModel.originalMACDisplay,
                isPrimary: false,
                badge: nil,
                isCopied: viewModel.copiedField == .original
            ) {
                viewModel.copyAddress(viewModel.snapshot?.originalMAC, field: .original)
            }
        }
    }

    // MARK: - Primary Action

    private var actionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                viewModel.reshuffle()
            } label: {
                HStack(spacing: 6) {
                    if viewModel.isBusy {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "shuffle")
                    }
                    Text(viewModel.actionButtonTitle)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(viewModel.isBusy)

            if let notice = viewModel.notice {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: notice.kind == .error ? "exclamationmark.triangle.fill" : "info.circle.fill")
                        .font(.caption)
                        .foregroundStyle(notice.kind == .error ? Color.orange : Color.secondary)
                        .padding(.top, 1)

                    Text(notice.message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 2)
            }
        }
    }

    // MARK: - Footer

    private var footerSection: some View {
        VStack(alignment: .leading, spacing: 2) {
            if viewModel.loginItemState != .unavailable {
                HStack {
                    Text("Start at Login")
                        .font(.callout)
                    Spacer()
                    Toggle("Start at Login", isOn: launchAtLoginBinding)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)

                if viewModel.loginItemState == .requiresApproval {
                    Button {
                        viewModel.openLoginItemsSettings()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "exclamationmark.circle")
                            Text("Approve in Login Items Settings…")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 4)
                }

                Divider()
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
            }

            MenuFooterButton(title: "Quit MACShuffle", shortcut: "⌘Q") {
                viewModel.quit()
            }
            .keyboardShortcut("q", modifiers: .command)
        }
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { viewModel.loginItemState == .enabled },
            set: { viewModel.setLaunchAtLogin($0) }
        )
    }
}

// MARK: - Supporting HIG Subviews

private struct AddressRowView: View {
    let label: String
    let value: String
    let isPrimary: Bool
    let badge: String?
    let isCopied: Bool
    let onCopy: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: onCopy) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(label)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Spacer()

                    if isCopied {
                        Label("Copied", systemImage: "checkmark")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                    } else if let badge {
                        Text(badge)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.primary.opacity(0.08), in: Capsule())
                    } else if isHovered {
                        Image(systemName: "doc.on.doc")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }

                Text(value)
                    .font(
                        isPrimary
                            ? Font.system(.body, design: .monospaced).weight(.medium)
                            : Font.system(.callout, design: .monospaced)
                    )
                    .foregroundStyle(isPrimary ? Color.primary : Color.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.07) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .help("Click to copy \(label)")
    }
}

private struct MenuFooterButton: View {
    let title: String
    let shortcut: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.callout)
                Spacer()
                Text(shortcut)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.08) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}
