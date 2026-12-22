// Describes what to do with an application after its red button has been pressed.
enum CloseDecision: Equatable {
    case wait
    case keepRunning
    case quit

    // Chooses the next step from the application's current windows.
    // A window that is still open may be showing a save prompt, or the press may have been
    // abandoned, so the application is never quit until that window has actually closed.
    static func make(closingWindowIsOpen: Bool, otherWindowCount: Int) -> CloseDecision {
        if closingWindowIsOpen {
            return .wait
        }
        return otherWindowCount > 0 ? .keepRunning : .quit
    }
}
