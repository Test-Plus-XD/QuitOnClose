import AppKit
import ApplicationServices
import os

/// Click flow: a global mouse monitor finds the control under each left click. If it is an
/// enabled red button of an application that is not excluded, the window is watched until
/// it closes, and the application is then asked to quit if no standard windows remain.
/// A window with several tabs never causes its application to quit, and neither does closing
/// a window while the application has others on another desktop or in full screen.
/// Nothing runs between clicks, so the idle cost is close to zero.

// Watches for red button presses and quits applications whose last window has closed.
// Requires Accessibility permission, and must be used from the main thread.
final class CloseButtonMonitor {
    private static let checkInterval: TimeInterval = 0.25
    private static let maximumWait: TimeInterval = 60
    private let systemElement = AXUIElementCreateSystemWide()
    private let logger = Logger(subsystem: "local.quit-on-close", category: "monitor")
    private let loadExclusions: () -> ExclusionList?
    private var eventMonitor: Any?

    // Takes a loader rather than a fixed list, so edits to the file apply on the next click.
    init(loadExclusions: @escaping () -> ExclusionList?) {
        self.loadExclusions = loadExclusions
        // Setting this on the system-wide element limits every Accessibility request made by
        // this process, which stops a frozen application from blocking the monitor for long.
        AXUIElementSetMessagingTimeout(systemElement, 0.5)
    }

    // Starts listening for left clicks in other applications. Repeated calls have no effect.
    func start() {
        guard eventMonitor == nil else { return }
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            guard let location = event.cgEvent?.location else { return }
            self?.handleClick(at: location)
        }
        logger.notice("Monitoring started")
    }

    // Identifies the clicked control and begins watching its window when it is a red button.
    // The location uses the top-left origin that the Accessibility API expects.
    private func handleClick(at location: CGPoint) {
        var clickedElement: AXUIElement?
        guard AXUIElementCopyElementAtPosition(
            systemElement, Float(location.x), Float(location.y), &clickedElement
        ) == .success,
            let button = clickedElement,
            button.attribute(kAXSubroleAttribute) as? String == kAXCloseButtonSubrole,
            button.attribute(kAXEnabledAttribute) as? Bool != false,
            let window = button.element(kAXWindowAttribute) else { return }

        var processIdentifier: pid_t = 0
        guard AXUIElementGetPid(button, &processIdentifier) == .success,
              let application = NSRunningApplication(processIdentifier: processIdentifier),
              let applicationLocation = application.bundleURL else { return }

        let name = application.localizedName ?? applicationLocation.lastPathComponent
        guard let exclusions = loadExclusions() else {
            logger.error("No exclusion list could be read, so \(name, privacy: .public) was left running")
            return
        }
        if exclusions.contains(applicationAt: applicationLocation) {
            logger.notice("\(name, privacy: .public) is excluded and was left running")
            return
        }
        // Tabs must be read now, because they disappear along with the window.
        if hasMultipleTabs(window) {
            logger.notice("\(name, privacy: .public) had several tabs open and was left running")
            return
        }
        // Windows elsewhere must also be noted now, because closing a full screen window switches
        // desktops, and the window that is closing could then be mistaken for one of them.
        let windowsElsewhere = DesktopWindows.onOtherDesktops(ofProcess: processIdentifier)
        scheduleCheck(
            of: window, in: application, name: name, windowsElsewhere: windowsElsewhere,
            deadline: Date() + Self.maximumWait
        )
    }

    // Checks the window after a short delay, repeating until it closes or the deadline passes.
    private func scheduleCheck(
        of closingWindow: AXUIElement, in application: NSRunningApplication, name: String,
        windowsElsewhere: Set<Int>, deadline: Date
    ) {
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.checkInterval) { [weak self] in
            guard let self, !application.isTerminated, Date() < deadline,
                  let windows = AXUIElement.windows(ofProcess: application.processIdentifier) else { return }
            let otherWindows = windows.filter { !CFEqual($0, closingWindow) && $0.isStandardWindow }
            let remainingElsewhere = windowsElsewhere.isEmpty ? [] : windowsElsewhere.intersection(
                DesktopWindows.onAllDesktops(ofProcess: application.processIdentifier)
            )
            let decision = CloseDecision.make(
                closingWindowIsOpen: windows.contains { CFEqual($0, closingWindow) },
                otherWindowCount: otherWindows.count + remainingElsewhere.count
            )
            switch decision {
            case .wait:
                self.scheduleCheck(
                    of: closingWindow, in: application, name: name, windowsElsewhere: windowsElsewhere,
                    deadline: deadline
                )
            case .keepRunning:
                self.logger.notice("\(name, privacy: .public) still has windows open")
            case .quit:
                // This is a polite request, so the application can still ask about unsaved work.
                let requested = application.terminate()
                self.logger.notice("Asked \(name, privacy: .public) to quit: \(requested)")
            }
        }
    }

    // Reports whether the window holds more than one tab.
    // Settings windows also use tabs for their pages, but they normally have a disabled zoom
    // button, so that is used to leave them out.
    private func hasMultipleTabs(_ window: AXUIElement) -> Bool {
        if window.element(kAXZoomButtonAttribute)?.attribute(kAXEnabledAttribute) as? Bool == false {
            return false
        }
        return TabSearch.hasMultipleTabs(in: window, details: details)
    }

    // Reads an element's role, subrole and children in one request, which keeps the search quick.
    private func details(of element: AXUIElement) -> ElementDetails<AXUIElement>? {
        let names = [kAXRoleAttribute, kAXSubroleAttribute, kAXChildrenAttribute] as CFArray
        var values: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, names, [], &values) == .success,
              let results = values as? [AnyObject], results.count == 3 else { return nil }
        return ElementDetails(
            role: results[0] as? String,
            subrole: results[1] as? String,
            children: results[2] as? [AXUIElement] ?? []
        )
    }
}
