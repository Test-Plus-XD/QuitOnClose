import AppKit
import ApplicationServices

/// Startup flow: launchd opens the application at login, the delegate waits for Accessibility
/// permission, and the monitor then runs until logout. There is no window, Dock icon or menu.

// Waits for Accessibility permission and then starts the red button monitor.
final class ApplicationDelegate: NSObject, NSApplicationDelegate {
    private static let permissionCheckInterval: TimeInterval = 2
    private let monitor = CloseButtonMonitor {
        ExclusionList.load(from: ApplicationDelegate.exclusionFileLocations)
    }

    // Lists the user's editable file first, followed by the default stored in the application.
    private static var exclusionFileLocations: [URL] {
        let userFile = FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support/QuitOnClose/exclusions.txt")
        let bundledFile = Bundle.main.url(forResource: "exclusions", withExtension: "txt")
        return [userFile, bundledFile].compactMap { $0 }
    }

    // Asks macOS to show its permission prompt if access has not been granted yet.
    func applicationDidFinishLaunching(_ notification: Notification) {
        let promptOption = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        if AXIsProcessTrustedWithOptions([promptOption: true] as CFDictionary) {
            monitor.start()
        } else {
            waitForPermission()
        }
    }

    // Rechecks permission quietly, so that no restart is needed once the user grants it.
    private func waitForPermission() {
        Timer.scheduledTimer(withTimeInterval: Self.permissionCheckInterval, repeats: true) { [weak self] timer in
            guard AXIsProcessTrusted() else { return }
            timer.invalidate()
            self?.monitor.start()
        }
    }
}

let application = NSApplication.shared
let applicationDelegate = ApplicationDelegate()
application.delegate = applicationDelegate
application.run()
