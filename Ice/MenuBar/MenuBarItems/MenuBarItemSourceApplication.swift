//
//  MenuBarItemSourceApplication.swift
//  Ice
//

import Cocoa

/// Resolves macOS 26 status items that share a generic window title under Control Center.
struct MenuBarItemSourceApplication: Sendable {
    let bundleIdentifier: String
    let processIdentifier: pid_t

    static func find(for windows: [CGWindowID: CGRect]) async -> [CGWindowID: Self] {
        await Task.detached(priority: .utility) {
            guard AXIsProcessTrusted() else { return [:] }

            // Match each window against the source apps' AXExtrasMenuBar geometry.
            // If two apps claim the same bounds, the window's source is ambiguous.
            var sources = [CGWindowID: Self]()
            var ambiguous = Set<CGWindowID>()
            for app in NSWorkspace.shared.runningApplications {
                guard
                    app.isFinishedLaunching, !app.isTerminated, app.activationPolicy != .prohibited,
                    let bundleIdentifier = app.bundleIdentifier
                else {
                    continue
                }
                let application = AXUIElementCreateApplication(app.processIdentifier)
                AXUIElementSetMessagingTimeout(application, 0.15)
                guard
                    let bar: AXUIElement = attribute("AXExtrasMenuBar", of: application),
                    let children: [AXUIElement] = attribute(kAXChildrenAttribute, of: bar)
                else {
                    continue
                }
                let source = Self(bundleIdentifier: bundleIdentifier, processIdentifier: app.processIdentifier)
                for child in children {
                    guard let frame: AXValue = attribute("AXFrame", of: child) else { continue }
                    var bounds = CGRect.zero
                    guard AXValueGetValue(frame, .cgRect, &bounds), !bounds.isEmpty else { continue }
                    for (id, windowBounds) in windows where
                        abs(bounds.midX - windowBounds.midX) <= 1 &&
                        abs(bounds.midY - windowBounds.midY) <= 1
                    {
                        if let previous = sources[id], previous.processIdentifier != source.processIdentifier {
                            ambiguous.insert(id)
                        }
                        sources[id] = source
                    }
                }
            }
            for id in ambiguous {
                sources.removeValue(forKey: id)
            }
            return sources
        }.value
    }

    private static func attribute<Value>(_ name: String, of element: AXUIElement) -> Value? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else {
            return nil
        }
        return value as? Value
    }
}
