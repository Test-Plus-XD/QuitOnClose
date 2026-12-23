// Holds the details of one Accessibility element that the tab search needs.
struct ElementDetails<Element> {
    let role: String?
    let subrole: String?
    let children: [Element]
}

// Looks for tabs in a window's controls, such as the tab strip of a browser.
enum TabSearch {
    // Limits the work for unusually large windows, so that a click is always handled promptly.
    private static let maximumElementCount = 600

    // Reports whether the window has at least two tabs, stopping as soon as the second is found.
    // The search goes level by level because tab strips sit near the top of the hierarchy.
    // Web pages are skipped, since they can contain tabs of their own.
    static func hasMultipleTabs<Element>(
        in window: Element, details: (Element) -> ElementDetails<Element>?
    ) -> Bool {
        var queue = [window]
        var position = 0
        var tabCount = 0
        while position < queue.count, position < maximumElementCount {
            let current = details(queue[position])
            position += 1
            guard let current, current.role != "AXWebArea" else { continue }
            if current.subrole == "AXTabButton" {
                tabCount += 1
                if tabCount > 1 {
                    return true
                }
            } else {
                queue.append(contentsOf: current.children)
            }
        }
        return false
    }
}
