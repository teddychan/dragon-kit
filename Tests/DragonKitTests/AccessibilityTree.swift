import AppKit
import SwiftUI

/// What VoiceOver would find in a view: the accessibility tree of the view, laid out in a window
/// that is never ordered in, so nothing appears on screen.
///
/// The panes are SwiftUI and their contents are private, so this is the one way a test can see
/// what a pane shows and press its buttons through the public API alone.
@MainActor
final class AccessibilityTree {
    struct Element {
        let object: NSObject
        let role: String
        let texts: [String]

        @MainActor var isEnabled: Bool { (object as AnyObject).isAccessibilityEnabled?() ?? true }

        /// The press VoiceOver performs, which is also what a click on the button runs.
        @MainActor func press() {
            _ = object.perform(NSSelectorFromString("accessibilityPerformPress"))
        }
    }

    private let window: NSWindow

    init(_ view: some View) {
        // SwiftUI builds its accessibility tree only once an assistive client has announced itself.
        // Sent by name: the method is deprecated with no replacement for this attribute.
        _ = NSApplication.shared.perform(
            NSSelectorFromString("accessibilitySetValue:forAttribute:"),
            with: NSNumber(value: true), with: "AXEnhancedUserInterface"
        )
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 600, height: 1200)
        window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
    }

    /// While it runs, no other main-actor work can: the wait below is inside a main-actor task.
    private(set) static var isWaiting = false

    var elements: [Element] {
        Self.isWaiting = true
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        Self.isWaiting = false
        window.contentView?.layoutSubtreeIfNeeded()
        var found: [Element] = []
        func visit(_ object: NSObject, depth: Int) {
            guard depth < 40 else { return }
            let texts = ["accessibilityLabel", "accessibilityTitle", "accessibilityValue", "accessibilityHelp"]
                .compactMap { Self.read($0, of: object) as? String }
                .filter { !$0.isEmpty }
            found.append(Element(
                object: object, role: Self.read("accessibilityRole", of: object) as? String ?? "", texts: texts
            ))
            for child in Self.read("accessibilityChildren", of: object) as? [NSObject] ?? [] {
                visit(child, depth: depth + 1)
            }
        }
        if let root = window.contentView { visit(root, depth: 0) }
        return found
    }

    var texts: [String] { elements.flatMap(\.texts) }

    var buttons: [Element] { elements.filter { $0.role == NSAccessibility.Role.button.rawValue } }

    func buttons(titled title: String) -> [Element] { buttons.filter { $0.texts.contains(title) } }

    /// Whether some element says `text`, on its own or as part of a combined row.
    func says(_ text: String) -> Bool { texts.contains { $0.contains(text) } }

    /// Lets work the view started finish: bounded, and it returns as soon as `condition` holds.
    func wait(until condition: () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(2)
        while !condition(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(10)) }
    }

    private static func read(_ name: String, of object: NSObject) -> Any? {
        let selector = NSSelectorFromString(name)
        guard object.responds(to: selector) else { return nil }
        return object.perform(selector)?.takeUnretainedValue()
    }
}
