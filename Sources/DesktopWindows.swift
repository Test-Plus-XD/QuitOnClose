import CoreGraphics
import Foundation

/// The Accessibility API only lists windows on the desktop in view, so windows on another
/// desktop or in full screen look as if they do not exist. macOS has no public way to find
/// them reliably, so the window server is asked through the private functions below. They are
/// looked up while running, so if a macOS update removes them the application still works.

// Finds windows on every desktop, including those in full screen.
enum DesktopWindows {
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias CopyDisplays = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private typealias CopyWindows = @convention(c) (
        Int32, Int32, CFArray, Int32, UnsafeMutablePointer<UInt64>, UnsafeMutablePointer<UInt64>
    ) -> Unmanaged<CFArray>?

    // Leaves out hidden and minimised windows, which applications often keep after closing them.
    private static let visibleWindowsOption: Int32 = 2

    // Lists an application's visible windows that are not on a desktop currently in view.
    static func onOtherDesktops(ofProcess processIdentifier: pid_t) -> Set<Int> {
        windows(ofProcess: processIdentifier) { !$0.isInView }
    }

    // Lists an application's visible windows on all desktops.
    static func onAllDesktops(ofProcess processIdentifier: pid_t) -> Set<Int> {
        windows(ofProcess: processIdentifier) { _ in true }
    }

    // Lists every desktop, or returns nil if macOS did not provide them.
    static func desktops() -> [(identifier: Int, isInView: Bool)]? {
        guard let connection, let copyDisplays: CopyDisplays = function("CGSCopyManagedDisplaySpaces"),
              let displays = copyDisplays(connection)?.takeRetainedValue() as? [[String: Any]] else { return nil }
        return displays.flatMap { display in
            let current = (display["Current Space"] as? [String: Any])?["id64"] as? Int
            let identifiers = (display["Spaces"] as? [[String: Any]] ?? []).compactMap { $0["id64"] as? Int }
            return identifiers.map { (identifier: $0, isInView: $0 == current) }
        }
    }

    // Reports whether a window description is an ordinary window of the given application.
    // Menus and overlays use other layers, and transparent windows are only helpers.
    static func isOrdinary(_ description: [String: Any], ofProcess processIdentifier: pid_t) -> Bool {
        description[kCGWindowOwnerPID as String] as? Int == Int(processIdentifier)
            && description[kCGWindowLayer as String] as? Int == 0
            && (description[kCGWindowAlpha as String] as? Double ?? 0) > 0
    }

    // Lists an application's ordinary windows on the desktops that pass the filter.
    private static func windows(
        ofProcess processIdentifier: pid_t, where isIncluded: ((identifier: Int, isInView: Bool)) -> Bool
    ) -> Set<Int> {
        let identifiers = (desktops() ?? []).filter(isIncluded).map(\.identifier)
        guard !identifiers.isEmpty, let connection,
              let copyWindows: CopyWindows = function("CGSCopyWindowsWithOptionsAndTags"),
              let descriptions = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]]
        else { return [] }
        var includedTags: UInt64 = 0
        var excludedTags: UInt64 = 0
        let visible = copyWindows(
            connection, 0, identifiers as CFArray, visibleWindowsOption, &includedTags, &excludedTags
        )?.takeRetainedValue() as? [Int] ?? []
        let ordinary = descriptions
            .filter { isOrdinary($0, ofProcess: processIdentifier) }
            .compactMap { $0[kCGWindowNumber as String] as? Int }
        return Set(visible).intersection(ordinary)
    }

    // Identifies this process to the window server.
    private static var connection: Int32? {
        let mainConnection: MainConnection? = function("CGSMainConnectionID")
        return mainConnection?()
    }

    // Looks up a private function by name, returning nil if this version of macOS lacks it.
    private static func function<Function>(_ name: String) -> Function? {
        let allLoadedLibraries = UnsafeMutableRawPointer(bitPattern: -2)
        return dlsym(allLoadedLibraries, name).map { unsafeBitCast($0, to: Function.self) }
    }
}
