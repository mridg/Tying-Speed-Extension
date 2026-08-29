import SwiftUI
import AppKit

@main
struct TypeSpeedApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var engine = MetricsEngine()

    var body: some Scene {
        Window("TypeSpeed", id: WindowID.main) {
            StatsWindowView()
                .environmentObject(engine)
                .frame(minWidth: 640, minHeight: 520)
                .onAppear { engine.start() }
        }
        .defaultSize(width: 780, height: 620)
        .windowResizability(.contentMinSize)

        MenuBarExtra {
            MenuBarView()
                .environmentObject(engine)
        } label: {
            MenuBarLabel(wpm: Int(engine.liveWPM.rounded()), state: engine.permission)
        }
        .menuBarExtraStyle(.window)
    }
}

enum WindowID {
    static let main = "typespeed.main"
}

/// The live WPM readout shown in the system menu bar.
struct MenuBarLabel: View {
    let wpm: Int
    let state: MetricsEngine.PermissionState

    var body: some View {
        switch state {
        case .needsGrant, .stalled:
            Image(systemName: "keyboard.badge.exclamationmark")
        case .checking:
            Image(systemName: "keyboard")
        case .grantedWaiting, .healthy:
            HStack(spacing: 3) {
                Image(systemName: "keyboard")
                Text("\(wpm)").monospacedDigit()
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Keep the menu-bar agent alive after the stats window is closed. The window
    /// can be reopened from the Dock icon or the menu-bar popover.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            NSApp.activate(ignoringOtherApps: true)
            NSApp.windows.first { $0.canBecomeMain }?.makeKeyAndOrderFront(nil)
        }
        return true
    }
}
