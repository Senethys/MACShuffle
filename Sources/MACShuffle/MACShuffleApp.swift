import AppKit
import MACShuffleCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Keep MACShuffle strictly in the top menu bar with no Dock icon.
        NSApplication.shared.setActivationPolicy(.accessory)

        // Register for Launch at Login automatically on first launch from an installed .app bundle.
        LoginItemManager.registerInitialLaunchAtLoginIfNeeded()
    }
}

@main
struct MACShuffleApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var viewModel = MACShuffleViewModel()

    var body: some Scene {
        MenuBarExtra {
            MenuBarContentView(viewModel: viewModel)
        } label: {
            Image(systemName: viewModel.menuBarSymbolName)
                .accessibilityLabel("MACShuffle")
        }
        .menuBarExtraStyle(.window)
    }
}
