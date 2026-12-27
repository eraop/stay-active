import CoreGraphics
import Foundation
import IOKit

enum Idle {
    /// HIDIdleTime from IOHIDSystem: the idle timer the screen saver and lock use.
    /// Unlike CGEventSource counters, it is also reset by synthesized mouse events.
    static func seconds() -> Double {
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"))
        defer { IOObjectRelease(svc) }
        guard svc != 0,
              let v = IORegistryEntryCreateCFProperty(svc, "HIDIdleTime" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? NSNumber else { return 0 }
        return v.doubleValue / 1_000_000_000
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
