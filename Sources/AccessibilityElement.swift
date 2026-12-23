import ApplicationServices

// Shared helpers for reading other applications through the Accessibility API.
extension AXUIElement {
    // Reads one attribute, returning nil when it is missing or unavailable.
    func attribute(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success else { return nil }
        return value
    }

    // Reads an attribute that holds another element, such as the window of a button.
    func element(_ name: String) -> AXUIElement? {
        guard let value = attribute(name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    // Lists an application's windows, or returns nil if they cannot be read.
    // Failure is kept distinct from an empty list, which would cause the application to quit.
    static func windows(ofProcess processIdentifier: pid_t) -> [AXUIElement]? {
        AXUIElementCreateApplication(processIdentifier).attribute(kAXWindowsAttribute) as? [AXUIElement]
    }

    // Tells ordinary windows apart from dialogs, palettes and splash screens.
    var isStandardWindow: Bool {
        attribute(kAXSubroleAttribute) as? String == kAXStandardWindowSubrole
    }
}
