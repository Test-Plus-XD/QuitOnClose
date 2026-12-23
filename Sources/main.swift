import AppKit
import ApplicationServices

/// Startup flow: launchd opens the application at login, the delegate waits for Accessibility
/// permission, and the monitors then run until logout. There is no window, Dock icon or menu.
/// A second copy exits at once, so each click is only ever handled by one process.

let settingsFolder = FileManager.default.homeDirectoryForCurrentUser
    .appending(path: "Library/Application Support/QuitOnClose")

// Claims a lock file that macOS releases automatically when this process ends.
// Returns false only when another copy already holds the lock; if the file cannot be opened,
// running without the protection is better than not running at all.
func claimSingleInstance() -> Bool {
    try? FileManager.default.createDirectory(at: settingsFolder, withIntermediateDirectories: true)
    let descriptor = open(settingsFolder.appending(path: "instance.lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
    return descriptor < 0 || flock(descriptor, LOCK_EX | LOCK_NB) == 0
}

// Waits for Accessibility permission and then starts the red button and full screen monitors.
final class ApplicationDelegate: NSObject, NSApplicationDelegate {
    private static let permissionCheckInterval: TimeInterval = 2
    private let fullScreenMonitor = FullScreenMonitor()
    private let closeButtonMonitor = CloseButtonMonitor {
        ExclusionList.load(from: ApplicationDelegate.exclusionFileLocations)
    }

    // Lists the user's editable file first, followed by the default stored in the application.
    private static var exclusionFileLocations: [URL] {
        let userFile = settingsFolder.appending(path: "exclusions.txt")
        let bundledFile = Bundle.main.url(forResource: "exclusions", withExtension: "txt")
        return [userFile, bundledFile].compactMap { $0 }
    }

    // Asks macOS to show its permission prompt if access has not been granted yet.
    func applicationDidFinishLaunching(_ notification: Notification) {
        let promptOption = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        if AXIsProcessTrustedWithOptions([promptOption: true] as CFDictionary) {
            startMonitors()
        } else {
            waitForPermission()
        }
    }

    // Begins the work that needs Accessibility permission.
    private func startMonitors() {
        closeButtonMonitor.start()
        fullScreenMonitor.start()
    }

    // Rechecks permission quietly, so that no restart is needed once the user grants it.
    private func waitForPermission() {
        Timer.scheduledTimer(withTimeInterval: Self.permissionCheckInterval, repeats: true) { [weak self] timer in
            guard AXIsProcessTrusted() else { return }
            timer.invalidate()
            self?.startMonitors()
        }
    }
}

guard claimSingleInstance() else { exit(0) }

let application = NSApplication.shared
// Launchd already starts the application at login, so macOS must not reopen it as well.
application.disableRelaunchOnLogin()
let applicationDelegate = ApplicationDelegate()
application.delegate = applicationDelegate
application.run()
