import AppKit
import ApplicationServices
import os

/// Full screen flow: entering or leaving full screen always switches the active space, so each
/// switch updates the saved state of the application in front. When an application opens and
/// its saved state is full screen, its first settled window is put back into full screen.
/// Nothing runs between those events, so the idle cost is close to zero.

// Saves and restores the full screen state of applications.
// Requires Accessibility permission, and must be used from the main thread.
final class FullScreenMonitor {
    private static let fullScreenAttribute = "AXFullScreen"
    // Covers the full screen animation, and gives windows that are being closed time to go.
    private static let settlingTime: TimeInterval = 1.5
    private static let restoreInterval: TimeInterval = 0.5
    private static let maximumRestoreWait: TimeInterval = 60
    private let logger = Logger(subsystem: "local.quit-on-close", category: "full-screen")
    private let history = FullScreenHistory()
    private var fullScreenWindows: [pid_t: [AXUIElement]] = [:]
    private var pendingCheck: DispatchWorkItem?
    private var observers: [NSObjectProtocol] = []

    // Starts following space switches and applications opening and quitting.
    // Repeated calls have no effect.
    func start() {
        guard observers.isEmpty else { return }
        observe(NSWorkspace.activeSpaceDidChangeNotification) { [weak self] _ in
            self?.recordFrontmostApplication()
            self?.scheduleCheck()
        }
        observe(NSWorkspace.didLaunchApplicationNotification) { [weak self] application in
            guard let self, let application, let identifier = application.bundleIdentifier,
                  self.history.contains(identifier) else { return }
            self.restore(
                application, previousWindow: nil, sightings: 0, deadline: Date() + Self.maximumRestoreWait
            )
        }
        observe(NSWorkspace.didTerminateApplicationNotification) { [weak self] application in
            guard let application else { return }
            self?.fullScreenWindows[application.processIdentifier] = nil
        }
        recordFrontmostApplication()
    }

    // Registers for a workspace notification and passes on the application it concerns, if any.
    private func observe(_ name: Notification.Name, handler: @escaping (NSRunningApplication?) -> Void) {
        let observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: name, object: nil, queue: .main
        ) { notification in
            handler(notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
        }
        observers.append(observer)
    }

    // Checks once the switch has settled, replacing any check that is still waiting.
    private func scheduleCheck() {
        pendingCheck?.cancel()
        let check = DispatchWorkItem { [weak self] in
            self?.recordWindowsThatLeftFullScreen()
            self?.recordFrontmostApplication()
        }
        pendingCheck = check
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.settlingTime, execute: check)
    }

    // Saves full screen for the application in front, and keeps its windows to notice when they leave.
    private func recordFrontmostApplication() {
        guard let application = NSWorkspace.shared.frontmostApplication,
              let windows = AXUIElement.windows(ofProcess: application.processIdentifier) else { return }
        let current = windows.filter { isFullScreen($0) == true }
        guard !current.isEmpty else { return }
        let known = fullScreenWindows[application.processIdentifier] ?? []
        let added = current.filter { window in !known.contains { CFEqual($0, window) } }
        fullScreenWindows[application.processIdentifier] = known + added
        record(isFullScreen: true, for: application)
    }

    // Saves the change when a window has left full screen, and forgets windows that have closed.
    private func recordWindowsThatLeftFullScreen() {
        for (processIdentifier, windows) in fullScreenWindows {
            guard let application = NSRunningApplication(processIdentifier: processIdentifier),
                  !application.isTerminated,
                  let listedWindows = AXUIElement.windows(ofProcess: processIdentifier) else { continue }
            let changes = windows.map { window in
                FullScreenChange.make(
                    isFullScreen: isFullScreen(window),
                    windowExists: exists(window),
                    isListed: listedWindows.contains { CFEqual($0, window) }
                )
            }
            let remaining = zip(windows, changes).filter { $0.1 == .none }.map(\.0)
            fullScreenWindows[processIdentifier] = remaining.isEmpty ? nil : remaining
            if remaining.isEmpty, changes.contains(.left) {
                record(isFullScreen: false, for: application)
            }
        }
    }

    // Saves the state of one application, and logs it when it has changed.
    private func record(isFullScreen: Bool, for application: NSRunningApplication) {
        guard let identifier = application.bundleIdentifier,
              history.record(isFullScreen: isFullScreen, for: identifier) else { return }
        let state = isFullScreen ? "full screen" : "a normal window"
        logger.notice("\(self.name(of: application), privacy: .public) will next open in \(state, privacy: .public)")
    }

    // Waits for a settled window and puts it into full screen, repeating until that is done,
    // the application restores itself, or the deadline passes.
    private func restore(
        _ application: NSRunningApplication, previousWindow: AXUIElement?, sightings: Int, deadline: Date
    ) {
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.restoreInterval) { [weak self] in
            guard let self, !application.isTerminated, Date() < deadline else { return }
            let windows = AXUIElement.windows(ofProcess: application.processIdentifier) ?? []
            let window = windows.first { $0.isStandardWindow && self.canChangeFullScreen($0) }
            let isSameWindow = window.map { current in previousWindow.map { CFEqual($0, current) } ?? false } ?? false
            let currentSightings = window == nil ? 0 : (isSameWindow ? sightings + 1 : 1)
            let decision = RestoreDecision.make(
                isAnyWindowFullScreen: windows.contains { self.isFullScreen($0) == true },
                isActive: application.isActive,
                sightings: currentSightings
            )
            switch decision {
            case .wait:
                self.restore(
                    application, previousWindow: window, sightings: currentSightings, deadline: deadline
                )
            case .restore:
                guard let window else { return }
                let result = AXUIElementSetAttributeValue(
                    window, Self.fullScreenAttribute as CFString, kCFBooleanTrue
                )
                self.logger.notice(
                    "Returned \(self.name(of: application), privacy: .public) to full screen: \(result == .success)"
                )
            case .finish:
                self.logger.notice("\(self.name(of: application), privacy: .public) opened in full screen by itself")
            }
        }
    }

    // Reads whether a window is in full screen, or returns nil if it did not answer.
    private func isFullScreen(_ window: AXUIElement) -> Bool? {
        window.attribute(Self.fullScreenAttribute) as? Bool
    }

    // Reports whether the window supports full screen, which many small windows do not.
    private func canChangeFullScreen(_ window: AXUIElement) -> Bool {
        var isSettable: DarwinBoolean = false
        return AXUIElementIsAttributeSettable(window, Self.fullScreenAttribute as CFString, &isSettable) == .success
            && isSettable.boolValue
    }

    // Reports whether the window still exists. An application that is only slow to answer
    // gives a different error, so its windows are not mistaken for closed ones.
    private func exists(_ window: AXUIElement) -> Bool {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(window, kAXRoleAttribute as CFString, &value) != .invalidUIElement
    }

    // Chooses a readable name for the log.
    private func name(of application: NSRunningApplication) -> String {
        application.localizedName ?? application.bundleIdentifier ?? "An application"
    }
}
