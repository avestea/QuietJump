import Cocoa

// Private system APIs. Nothing here is implemented: these are the shapes of symbols macOS already exports,
// which the SDK either does not declare at all or does not declare to Swift. Each one is pinned below to
// where its interface is published; README.md collects the same list. The SLPS symbols live in
// SkyLight.framework, which the target links explicitly.

/// The only bridge from an AX window element to its `CGWindowID`. There is no public API for this, and no
/// API at all for the reverse direction, which is why `Focus` has to enumerate an app's windows and match.
@_silgen_name("_AXUIElementGetWindow") @discardableResult
func _AXUIElementGetWindow(_ element: AXUIElement, _ wid: UnsafeMutablePointer<CGWindowID>) -> AXError

/// The SLPS calls below identify a process by `ProcessSerialNumber`, and `GetProcessForPID` is the only way
/// to get one from a pid. It is public API, declared in the SDK's own `HIServices/Processes.h`, but Carbon's
/// Process Manager was deprecated in 10.9 and the modern SDK marks the function unavailable to Swift, so
/// the symbol is re-declared here under a different Swift name.
@_silgen_name("GetProcessForPID")
func getProcessForPid(_ pid: pid_t, _ psn: UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus

/// Options for `_SLPSSetFrontProcessWithOptions`, carried over from the Process Manager's old CPS calls.
enum CPSOption {
    /// `kCPSUserGenerated`. Marks the front-switch as user-initiated, which is what stops macOS from
    /// suppressing it.
    static let userGenerated: UInt32 = 0x200
}

/// Fronts a process and raises one of its windows. Passing a wid raises only THAT window rather than the
/// app's whole stack: the public `NSRunningApplication.activate` is only an advisory request since macOS 14
/// and does not reliably move key focus across apps.
@_silgen_name("_SLPSSetFrontProcessWithOptions") @discardableResult
func _SLPSSetFrontProcessWithOptions(_ psn: UnsafeMutablePointer<ProcessSerialNumber>, _ wid: CGWindowID, _ mode: UInt32) -> CGError

/// Sends a raw event record to the WindowServer.
@_silgen_name("SLPSPostEventRecordTo") @discardableResult
func SLPSPostEventRecordTo(_ psn: UnsafeMutablePointer<ProcessSerialNumber>, _ bytes: UnsafeMutablePointer<UInt8>) -> CGError

/// A `CGSEventRecord` built by hand, because no SDK declares the struct. The fields below are named as the
/// record names them, from the layout published in CGSInternal's CGSEvent.h; their offsets are where the
/// current WindowServer actually reads them, which is where that published layout (written against a
/// narrower record) has drifted, and where yabai and Hammerspoon agree.
private struct EventRecord {
    /// Byte offsets of the fields this event sets, bar the one the record has no name for.
    private enum Field {
        static let length = 0x04
        static let type = 0x08
        static let windowLocation = 0x20
        static let undocumented = 0x3a
        static let window = 0x3c
    }

    /// The record is `length` bytes, but 0x100 zeroed bytes are allocated: on macOS 14.7.4+ the
    /// WindowServer's `CGSEncodeEventRecord` reads past the record and would SIGABRT on heap garbage.
    private static let bufferSize = 0x100
    private static let length: UInt8 = 0xf8
    /// Purpose undocumented: it lands inside the record's flags word. yabai and Hammerspoon both set it
    /// to 0x10.
    private static let undocumentedFlag: UInt8 = 0x10

    private var bytes = [UInt8](repeating: 0, count: EventRecord.bufferSize)

    /// - Parameters:
    ///   - type: an `NX_` event type from IOKit's `IOLLEvent.h`.
    ///   - window: the target. The event is delivered by id, not by the point below.
    ///   - windowLocation: the click point, relative to the window.
    init(type: UInt8, window: CGWindowID, windowLocation: CGPoint) {
        bytes[Field.length] = Self.length
        bytes[Field.undocumented] = Self.undocumentedFlag
        bytes[Field.type] = type
        write(window, at: Field.window)
        write(windowLocation, at: Field.windowLocation)
    }

    private mutating func write<T>(_ value: T, at offset: Int) {
        withUnsafeBytes(of: value) { source in
            bytes.withUnsafeMutableBytes {
                $0.baseAddress!.advanced(by: offset)
                    .copyMemory(from: source.baseAddress!, byteCount: source.count)
            }
        }
    }

    mutating func post(to psn: inout ProcessSerialNumber) {
        bytes.withUnsafeMutableBufferPointer { _ = SLPSPostEventRecordTo(&psn, $0.baseAddress!) }
    }
}

/// `NX_LMOUSEDOWN`, from IOKit's `IOLLEvent.h`. Only the DOWN is posted: the down alone makes the right
/// window key, and without a matching up no control can ever be activated wherever the point lands.
private let leftMouseDown: UInt8 = 1

/// Aimed far past the bottom-right of any conceivable window: apps that sanitize an out-of-range point fall
/// back to (0, 0), and aiming positive puts that fallback on empty content rather than on a top-left
/// control. A point just outside the frame would land in the resize grab region instead, which macOS 27
/// acts on.
private let offContentPoint = CGPoint(x: 300_000, y: 300_000)

/// Makes `wid` the key window of its app by posting a synthetic left-mouse-down to the WindowServer.
/// No public API moves key focus across process boundaries.
func makeKeyWindow(_ psn: inout ProcessSerialNumber, _ wid: CGWindowID) {
    var event = EventRecord(type: leftMouseDown, window: wid, windowLocation: offContentPoint)
    event.post(to: &psn)
}
