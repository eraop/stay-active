import CoreGraphics
import Foundation
import IOKit

enum Idle {
    /// HIDIdleTime from IOHIDSystem: the system idle timer behind the screen saver, display sleep and lock.
    /// Synthesized events reset it even without Accessibility, so it alone cannot confirm a nudge.
    static func seconds() -> Double {
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"))
        defer { IOObjectRelease(svc) }
        guard svc != 0,
              let v = IORegistryEntryCreateCFProperty(svc, "HIDIdleTime" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? NSNumber else { return 0 }
        return v.doubleValue / 1_000_000_000
    }

    /// Seconds since the last user input, as apps read it to tell whether you are present.
    /// Synthesized events reset it only when Accessibility is granted.
    static func eventSeconds() -> Double {
        CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: CGEventType(rawValue: ~0)!)
    }

    /// Moves the pointer 1 px and back. Requires Accessibility permission.
    static func nudgePointer() {
        guard let pos = CGEvent(source: nil)?.location else { return }
        for p in [CGPoint(x: pos.x + 1, y: pos.y), pos] {
            CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)?
                .post(tap: .cghidEventTap)
            usleep(50_000)
        }
    }
}
