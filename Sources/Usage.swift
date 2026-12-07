import Foundation
import Darwin

/// System-wide CPU, memory and disk, read when the menu bar menu opens and at no other time. There is no
/// timer here and nothing cached between opens.
///
/// A percentage is a rate, not a quantity. The kernel only offers counters that accumulate (ticks since
/// boot) so the only honest way to answer "what is it using *now*" is to read them twice and divide by the
/// gap, which means blocking for the length of that gap. That is affordable in exactly one place in this
/// app: a menu the user has just clicked open, where 100ms is below the threshold of feeling slow. It would
/// not be affordable on the ⌥Tab path, and this is deliberately not called there.
enum Usage {
    struct Snapshot {
        /// Share of the whole machine, 0–100 no matter how many cores it has.
        let cpu: Double
        let memoryUsed: UInt64
        let memoryTotal: UInt64
        /// Nil when the boot volume declines to describe itself, which is not something to hold up the rest
        /// of the readings over.
        let disk: (used: UInt64, total: UInt64)?
    }

    /// Blocks the calling thread for `interval`, and that wait *is* the measurement window, not overhead around
    /// it. The readings either side of it cost about a microsecond in total.
    static func sample(over interval: TimeInterval = 0.1) -> Snapshot? {
        guard let before = cpuTicks() else { return nil }
        Thread.sleep(forTimeInterval: interval)
        guard let after = cpuTicks(), let memory = memory() else { return nil }

        // Wraparound arithmetic, because the counters below are 32-bit. The difference stays correct across
        // a wrap as long as the window is short, and ours is 100ms.
        let busy = after.busy &- before.busy
        let total = after.total &- before.total

        return Snapshot(
            cpu: total > 0 ? Double(busy) / Double(total) * 100 : 0,
            memoryUsed: memory.used,
            memoryTotal: memory.total,
            disk: disk())
    }

    // MARK: - readings

    /// Ticks accumulated across every core since boot, split into work and idle. They tick at 100Hz per core
    /// into 32-bit fields, so on a many-core Mac they wrap after a matter of weeks of uptime, hence the
    /// wrapping subtraction at the call site.
    private static func cpuTicks() -> (busy: UInt32, total: UInt32)? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(
            MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer -> kern_return_t in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let user = info.cpu_ticks.0, system = info.cpu_ticks.1
        let idle = info.cpu_ticks.2, nice = info.cpu_ticks.3
        return (user &+ system &+ nice, user &+ system &+ nice &+ idle)
    }

    /// Deliberately the same arithmetic Activity Monitor's "Memory Used" uses: App Memory + Wired +
    /// Compressed. Compressed pages are counted because they still occupy RAM, and free pages are not the
    /// same thing as available ones.
    ///
    /// App Memory is anonymous pages minus purgeable ones, *not* the active count, which is a different
    /// question with a similar-looking answer. Active means recently touched, so it includes file-backed
    /// pages the kernel is caching (Activity Monitor files those under "Cached Files") and it leaves out
    /// anonymous pages that have gone cold on the inactive list (which are still App Memory). Those two
    /// errors point opposite ways and usually cancel to within a few hundred MB, which is exactly why the
    /// wrong formula looks almost right.
    private static func memory() -> (used: UInt64, total: UInt64)? {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer -> kern_return_t in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let page = UInt64(vm_kernel_page_size)
        // Purgeable pages are a subset of the internal ones, so this subtraction is safe on every kernel
        // that has ever shipped. It is floored anyway because it is unsigned: were that invariant ever to
        // stop holding, the cost of trusting it is not a wrong reading in a menu, it is a trap and a
        // crashed switcher.
        let internalPages = UInt64(info.internal_page_count)
        let appMemory = internalPages - min(UInt64(info.purgeable_count), internalPages)
        let used = (appMemory + UInt64(info.wire_count)
            + UInt64(info.compressor_page_count)) * page
        return (used, ProcessInfo.processInfo.physicalMemory)
    }

    /// The boot volume, counted the way Finder counts it.
    ///
    /// "Important usage" is the key word in that resource key and the reason it is the one asked for: it
    /// reports the space that would actually come back if you needed it, which counts APFS's purgeable
    /// space (local Time Machine snapshots above all) as available. `volumeAvailableCapacity` alone does
    /// not, and reads tens of gigabytes lower than every other number the user can see for the same disk.
    ///
    /// One `statfs` plus a purgeable-space query: sub-millisecond, and on the menu-open path where a tenth
    /// of a second is already being spent measuring CPU.
    private static func disk() -> (used: UInt64, total: UInt64)? {
        let keys: Set<URLResourceKey> = [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey,
        ]
        guard let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
              let capacity = values.volumeTotalCapacity, capacity > 0 else { return nil }
        let total = UInt64(capacity)
        // The important-usage figure is the one wanted; the plain one is a fallback for a volume that does
        // not report it rather than a second opinion.
        let free = values.volumeAvailableCapacityForImportantUsage.map { UInt64(max(0, $0)) }
            ?? values.volumeAvailableCapacity.map { UInt64(max(0, $0)) }
            ?? 0
        return (total - min(free, total), total)
    }
}
