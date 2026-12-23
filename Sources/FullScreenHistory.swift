import Foundation

// Remembers which applications were last used in full screen, by bundle identifier.
struct FullScreenHistory {
    private static let key = "fullScreenApplications"
    private let defaults: UserDefaults

    // Takes the storage as a parameter, so that the checks can use a temporary one.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    // Reports whether the application should open in full screen.
    func contains(_ bundleIdentifier: String) -> Bool {
        identifiers.contains(bundleIdentifier)
    }

    // Saves the application's latest state, and returns whether that changed anything.
    @discardableResult
    func record(isFullScreen: Bool, for bundleIdentifier: String) -> Bool {
        guard contains(bundleIdentifier) != isFullScreen else { return false }
        let others = identifiers.filter { $0 != bundleIdentifier }
        defaults.set(isFullScreen ? others + [bundleIdentifier] : others, forKey: Self.key)
        return true
    }

    private var identifiers: [String] {
        defaults.stringArray(forKey: Self.key) ?? []
    }
}

// Describes what a window that used to be in full screen is doing now.
enum FullScreenChange: Equatable {
    case none
    case left
    case closed

    // Works out the change from the window's current details.
    // A closed window must not count as leaving full screen, because quitting an application
    // closes its windows and would otherwise erase the state that has to be remembered.
    // The full screen value is nil when the window did not answer or no longer exists.
    static func make(isFullScreen: Bool?, windowExists: Bool, isListed: Bool) -> FullScreenChange {
        guard windowExists else { return .closed }
        guard let isFullScreen, !isFullScreen else { return .none }
        return isListed ? .left : .closed
    }
}

// Describes the next step while a newly opened application is being returned to full screen.
enum RestoreDecision: Equatable {
    case wait
    case restore
    case finish

    // The number of checks in a row that must find the same window before it is changed.
    private static let requiredSightings = 3

    // Chooses the next step from the application's current windows.
    // Waiting for a settled window lets applications restore full screen themselves, and
    // waiting for the application to be in front avoids pulling the user away from another one.
    static func make(isAnyWindowFullScreen: Bool, isActive: Bool, sightings: Int) -> RestoreDecision {
        if isAnyWindowFullScreen {
            return .finish
        }
        return isActive && sightings >= requiredSightings ? .restore : .wait
    }
}
