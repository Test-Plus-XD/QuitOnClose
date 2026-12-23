import Foundation

/// Test flow: each check records a failure instead of stopping, and the process exits with a
/// non-zero status if any failed. This avoids XCTest, which needs the full Xcode application.

var failureCount = 0

// Prints the result of one check and counts it if it failed.
func check(_ condition: Bool, _ description: String) {
    print(condition ? "PASS" : "FAIL", description)
    if !condition {
        failureCount += 1
    }
}

// Creates a minimal application bundle and returns its location.
func makeApplication(at location: URL, identifier: String) throws -> URL {
    let contents = location.appending(path: "Contents")
    let information = ["CFBundleIdentifier": identifier, "CFBundlePackageType": "APPL"]
    try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
    try PropertyListSerialization
        .data(fromPropertyList: information, format: .xml, options: 0)
        .write(to: contents.appending(path: "Info.plist"))
    return location
}

let folder = FileManager.default.temporaryDirectory.appending(path: "QuitOnCloseTests-\(UUID().uuidString)")
let excluded = try makeApplication(at: folder.appending(path: "Excluded.app"), identifier: "test.Excluded")
let helper = try makeApplication(at: excluded.appending(path: "Contents/Helpers/Helper.app"), identifier: "other.helper")
let ordinary = try makeApplication(at: folder.appending(path: "Ordinary.app"), identifier: "test.ordinary")
let finder = try makeApplication(at: folder.appending(path: "Finder.app"), identifier: "com.apple.finder")
let list = ExclusionList(contents: "# Comment\n\n  TEST.excluded   # Trailing comment\n#test.ordinary\n")
check(list.contains(applicationAt: excluded), "Listed application is excluded, ignoring case and comments")
check(list.contains(applicationAt: helper), "Helper inside a listed application is excluded")
check(!list.contains(applicationAt: ordinary), "Unlisted and commented-out application is not excluded")
check(ExclusionList(contents: "").contains(applicationAt: finder), "Finder is protected by an empty list")

let missingFile = folder.appending(path: "missing.txt")
let defaultFile = folder.appending(path: "default.txt")
try "test.excluded".write(to: defaultFile, atomically: true, encoding: .utf8)
check(ExclusionList.load(from: [missingFile]) == nil, "Unreadable list is reported rather than treated as empty")
check(
    ExclusionList.load(from: [missingFile, defaultFile])?.contains(applicationAt: excluded) == true,
    "Default list is used when the user's file is missing"
)

check(CloseDecision.make(closingWindowIsOpen: true, otherWindowCount: 0) == .wait, "Open window is waited for")
check(CloseDecision.make(closingWindowIsOpen: false, otherWindowCount: 1) == .keepRunning, "Other windows keep it running")
check(CloseDecision.make(closingWindowIsOpen: false, otherWindowCount: 0) == .quit, "Closing the last window quits")

// Represents a control in a simulated window.
final class Control {
    let role: String
    let subrole: String?
    let children: [Control]

    // Creates a control with optional details, so that each layout below stays short.
    init(_ role: String, subrole: String? = nil, children: [Control] = []) {
        self.role = role
        self.subrole = subrole
        self.children = children
    }
}

// Creates a tab strip in the arrangement that Chrome reports.
func makeTabStrip(tabCount: Int) -> Control {
    Control("AXTabGroup", children: (0..<tabCount).map { _ in Control("AXRadioButton", subrole: "AXTabButton") })
}

// Runs the tab search on a window that contains the given controls.
func hasMultipleTabs(_ controls: [Control]) -> Bool {
    TabSearch.hasMultipleTabs(in: Control("AXWindow", children: controls)) { control in
        ElementDetails(role: control.role, subrole: control.subrole, children: control.children)
    }
}

let webPage = Control("AXWebArea", children: [makeTabStrip(tabCount: 5)])
check(!hasMultipleTabs([]), "Window without tabs is recognised")
check(!hasMultipleTabs([makeTabStrip(tabCount: 1)]), "Single tab does not keep the application running")
check(hasMultipleTabs([Control("AXGroup", children: [makeTabStrip(tabCount: 2)])]), "Two nested tabs are recognised")
check(!hasMultipleTabs([makeTabStrip(tabCount: 1), webPage]), "Tabs inside a web page are ignored")

// Verify the shipped list against the real Grammarly bundles when they are installed.
let shippedList = ExclusionList.load(from: [URL(filePath: "Resources/exclusions.txt")])
let grammarly = URL(filePath: "/Applications/Grammarly Desktop.app")
let grammarlyHelper = grammarly.appending(
    path: "Contents/Frameworks/ProjectLlamaContent.framework/Versions/A/Frameworks/WebUI.framework/Versions/A/Helpers/Superhuman Web UI.app"
)
for location in [grammarly, grammarlyHelper] where FileManager.default.fileExists(atPath: location.path) {
    check(shippedList?.contains(applicationAt: location) == true, "\(location.lastPathComponent) is excluded")
}

try FileManager.default.removeItem(at: folder)
print(failureCount == 0 ? "All checks passed" : "\(failureCount) check(s) failed")
exit(failureCount == 0 ? 0 : 1)
