import AppKit
import ApplicationServices

enum Accessibility {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func requestTrust() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }
}

extension AXUIElement {
    func value<T>(_ attribute: String, as type: T.Type = T.self) -> T? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, attribute as CFString, &result) == .success else { return nil }
        return result as? T
    }

    func element(_ attribute: String) -> AXUIElement? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, attribute as CFString, &result) == .success,
              let result, CFGetTypeID(result) == AXUIElementGetTypeID() else { return nil }
        return (result as! AXUIElement)
    }

    @discardableResult
    func set(_ attribute: String, _ value: CFTypeRef) -> Bool {
        AXUIElementSetAttributeValue(self, attribute as CFString, value) == .success
    }

    var isStandardWindow: Bool {
        value(kAXRoleAttribute) == kAXWindowRole && value(kAXSubroleAttribute) == kAXStandardWindowSubrole
    }

    var isFullScreen: Bool { value("AXFullScreen") ?? false }
    var isMinimized: Bool { value(kAXMinimizedAttribute) ?? false }

    /// Nil when the app does not answer.
    var isResizable: Bool? {
        var settable: DarwinBoolean = false
        let result = AXUIElementIsAttributeSettable(self, kAXSizeAttribute as CFString, &settable)
        return result == .success ? settable.boolValue : nil
    }

    var isGone: Bool { roleError == .invalidUIElement }
    var isResponding: Bool { roleError != .cannotComplete }

    private var roleError: AXError {
        var role: CFTypeRef?
        return AXUIElementCopyAttributeValue(self, kAXRoleAttribute as CFString, &role)
    }

    /// The window frame with a top-left origin, as Accessibility reports it.
    var frame: CGRect? {
        get {
            var position: CFTypeRef?
            var size: CFTypeRef?
            guard AXUIElementCopyAttributeValue(self, kAXPositionAttribute as CFString, &position) == .success,
                  AXUIElementCopyAttributeValue(self, kAXSizeAttribute as CFString, &size) == .success,
                  let position, let size,
                  CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID()
            else { return nil }
            var frame = CGRect.zero
            AXValueGetValue(position as! AXValue, .cgPoint, &frame.origin)
            AXValueGetValue(size as! AXValue, .cgSize, &frame.size)
            return frame
        }
        set {
            guard var frame = newValue,
                  let position = AXValueCreate(.cgPoint, &frame.origin),
                  let size = AXValueCreate(.cgSize, &frame.size) else { return }
            // careful: macOS clamps the size to the current display, so setting it before the move leaves the wrong size.
            set(kAXPositionAttribute, position)
            set(kAXSizeAttribute, size)
            set(kAXPositionAttribute, position)
        }
    }
}

extension CGRect {
    func isClose(to other: CGRect, tolerance: CGFloat = 2) -> Bool {
        abs(minX - other.minX) <= tolerance && abs(minY - other.minY) <= tolerance
            && abs(width - other.width) <= tolerance && abs(height - other.height) <= tolerance
    }
}
