import Foundation

// Holds the applications that must keep running after their windows are closed.
// Matching ignores letter case, because macOS treats bundle identifiers that way.
struct ExclusionList {
    // Finder is always protected, since quitting it removes the desktop.
    private static let permanentIdentifiers: Set<String> = ["com.apple.finder"]
    private let bundleIdentifiers: Set<String>

    // Parses one bundle identifier per line, ignoring blank lines and anything after a "#".
    init(contents: String) {
        let identifiers = contents
            .split(whereSeparator: \.isNewline)
            .map { line in
                line.prefix { $0 != "#" }.trimmingCharacters(in: .whitespaces).lowercased()
            }
            .filter { !$0.isEmpty }
        bundleIdentifiers = Self.permanentIdentifiers.union(identifiers)
    }

    // Loads the first readable file, so the user's list takes priority over the bundled default.
    // Returns nil when nothing can be read; callers must then avoid quitting anything.
    static func load(from fileLocations: [URL]) -> ExclusionList? {
        for location in fileLocations {
            if let contents = try? String(contentsOf: location, encoding: .utf8) {
                return ExclusionList(contents: contents)
            }
        }
        return nil
    }

    // Reports whether the application, or any application that contains it, is excluded.
    // Checking the containers matters for Grammarly, whose windows can belong to a nested
    // helper application with an unrelated bundle identifier.
    func contains(applicationAt applicationLocation: URL) -> Bool {
        var location = applicationLocation.standardizedFileURL
        while location.pathComponents.count > 1 {
            if location.pathExtension == "app",
               let identifier = Bundle(url: location)?.bundleIdentifier,
               bundleIdentifiers.contains(identifier.lowercased()) {
                return true
            }
            location.deleteLastPathComponent()
        }
        return false
    }
}
