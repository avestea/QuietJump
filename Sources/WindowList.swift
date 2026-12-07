import Cocoa
import Darwin

/// Where a window is, relative to the person looking at the screen, and, because the cases are ordered by
/// increasing distance from them, the order the list is grouped in.
///
/// Only the first of these is somewhere CoreGraphics gives a position for. The other three are all "not on
/// this Space", told apart by *why*, which is worth knowing for exactly two reasons: the grouping above, and
/// the fact that each needs a different thing done to it before it can be focused. See `Focus`.
enum WindowPlacement: Int {
    /// On the current Space, and so carrying a front-to-back position of its own.
    case onScreen
    /// On another Space, or belonging to a full-screen app that is not the one in front.
    case otherSpace
    /// Its app is hidden: ⌘H, or "Hide Others" from someone else's menu.
    case hidden
    /// In the Dock.
    case minimized

    /// Everything that is not on screen is drawn the same way: dimmed, and after the windows that are. The
    /// distinction the eye needs is "here" against "not here"; which kind of not-here it is, the ordering
    /// already says without spending any ink on it.
    var isElsewhere: Bool { self != .onScreen }
}

/// One switchable window, as shown in a row of the panel.
struct SwitcherWindow {
    let wid: CGWindowID
    let pid: pid_t
    let appName: String
    let title: String
    let placement: WindowPlacement
    let icon: NSImage?
    /// Pre-built once when the list is assembled, so drawing a frame never formats a string.
    let label: NSAttributedString
    /// `NSAttributedString.size()` lays the text out afresh on every call and caches nothing, and the two
    /// callers both want it repeatedly: the panel measures every row to size itself, and each redraw (one
    /// per press of Tab) measures every visible row again. Measured once here instead.
    let labelSize: CGSize
    /// App name and window title, folded once here so that a keystroke costs one plain substring search per
    /// row and no allocation at all. See `fold`.
    let searchText: String

    /// Case- and diacritic-insensitive, so "safari" finds "Safari" and "resume" finds "Résumé". Both sides
    /// of the comparison go through this, which is the only thing that makes the fold meaningful.
    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }

    /// The same window, put somewhere else, for a row that has just been minimized or hidden from the panel
    /// and has to stop looking like one you can see.
    ///
    /// The label is rebuilt rather than redrawn differently, because the dimming lives in the string's own
    /// colours: it is baked in once at build time precisely so that drawing a frame never has to decide
    /// anything. One string per keystroke is the same work one row costs when the list is assembled.
    func placed(_ placement: WindowPlacement) -> SwitcherWindow {
        let label = WindowList.label(appName: appName, title: title, placement: placement)
        return SwitcherWindow(
            wid: wid, pid: pid, appName: appName, title: title, placement: placement, icon: icon,
            label: label, labelSize: label.size(), searchText: searchText)
    }
}

/// Builds the window list on every summon. No timers run and nothing is observed in the background, which
/// is the whole point: this app costs zero CPU until you press the shortcut. What it keeps between summons
/// is only what it already computed (icons and the last AX scan of each app) and never a subscription.
///
/// The list is assembled from two sources:
///   * `CGWindowListCopyWindowInfo`: cheap, no permission needed for the fields we read, and the on-screen
///     list comes back in true front-to-back z-order. That z-order IS the MRU order for the current Space,
///     so there is no focus history to maintain.
///   * the Accessibility API, per app, in parallel, for the title, the subrole and the minimized flag.
///     Window titles from the WindowServer (`kCGWindowName`, `SLSWindowIteratorCopyTitle`) would need
///     Screen Recording permission; AX needs only Accessibility, which we already require in order to
///     focus windows at all.
///
/// The two are not equally trustworthy, and the difference drives the design below. CoreGraphics answers
/// from the WindowServer in about five milliseconds and cannot be held up by anyone. An AX read is a
/// blocking IPC round trip into another app's main thread, answered only when that app gets around to it,
/// and some never do so promptly. Godot, idle, takes ~200ms per call and so ~600ms to describe one window.
/// So CoreGraphics decides what exists, AX only decorates it, and no single app is allowed to hold up the
/// panel: see `axDeadline`.
enum WindowList {
    /// Icons are the one thing worth keeping between summons: `NSRunningApplication.icon` decodes an image
    /// off disk, and an app's icon does not change while it runs. Keyed by pid, pruned to live pids on
    /// every build so it can't grow unbounded.
    private static var iconCache = [pid_t: NSImage]()

    /// AX reads on an unresponsive app block, so every read needs a ceiling or the thread doing it never
    /// comes back. This is not the budget for a summon: `axDeadline` is, and it is twenty times shorter.
    /// It is the point at which an app is presumed wedged rather than slow, and the parked thread is given
    /// up on. A healthy app answers in under a millisecond, so a second is generous by three orders of
    /// magnitude and costs nothing to be generous with: no one is waiting on it.
    private static let axTimeout = Float(1)

    /// How long a summon will wait for the AX pass before drawing the panel from what it already has.
    ///
    /// This is the ceiling on the visible delay, and it applies only to apps we have never heard from: see
    /// `isWorthWaitingFor`. It is set by what a person notices rather than by what an app needs: nothing
    /// short of the ~100ms perceptual threshold is felt, and 50ms leaves a wide margin under it.
    ///
    /// Waiting longer buys nothing. An app that has not answered in 50ms is not slightly late, it is an app
    /// that services its AX port on its own schedule and will take hundreds of milliseconds no matter how
    /// long we hold the panel back, so we take its last known windows from `axCache` and move on.
    private static let axDeadline = DispatchTimeInterval.milliseconds(50)

    /// An app whose last scan took longer than this is not waited for again while its cache still stands.
    ///
    /// A healthy app answers in 2-3ms, so this is a tenfold margin: crossing it does not mean "busy right
    /// now", it means the app services its AX port on a schedule of its own, a property of how it is built,
    /// which is why the last scan predicts the next one so well. Waiting on such an app is the mistake this
    /// avoids: its answer will not arrive inside any deadline worth having, and we already hold a perfectly
    /// good copy of it. Being generous here is what makes the common case fast, because the summon then
    /// costs whatever the *healthy* apps need and nothing more.
    private static let axSlowApp: TimeInterval = 0.025

    /// The last completed AX scan of each app, and the reason a short deadline is safe: a slow app's rows
    /// come from here rather than being dropped from the list.
    ///
    /// Correctness rests on this only ever standing in for an app that is still running and still owns the
    /// window, both re-checked against CoreGraphics on every build, which is fresh even when AX is not.
    /// A scan that is not waited for is not cancelled; it lands here a moment later, so an app is at most
    /// one summon out of date, and only ever in its title and minimized flag. Which windows exist, and the
    /// order they are shown in, always come from this summon's CoreGraphics survey.
    ///
    /// Unlike `iconCache` this is written from the scan threads, so it needs a lock. It holds four small
    /// fields per open window and is pruned to live pids on every build.
    private static let cacheLock = NSLock()
    private static var axCache = [pid_t: [RawWindow]]()
    /// pid → app, kept alive on purpose. See `runningApp(_:)` for why holding these matters so much.
    private static var appCache = [pid_t: NSRunningApplication]()
    /// How long each app's last scan took, which is what `isWorthWaitingFor` reads.
    private static var lastScanDuration = [pid_t: TimeInterval]()
    /// Apps whose scan has not come back yet. A slow app's scan outlives the summon that started it, and
    /// without this every further summon would start another one and leave another thread blocked on it,
    /// so holding Option and leaning on Tab would pile up threads against exactly the app least able to
    /// answer them.
    private static var inFlight = Set<pid_t>()

    /// Whether this summon should hold the panel back for `pid`, or show its cached rows and let the scan
    /// land in its own time. Callers hold `cacheLock`.
    ///
    /// An app with nothing cached must be waited for whatever it costs, or it would simply be missing from
    /// the list: that is the one case `axDeadline` exists to bound. Everything else is only worth waiting
    /// for if it has shown it can answer quickly. An app is re-judged on every scan, so one that stops
    /// being slow is waited for again on the next summon.
    private static func isWorthWaitingFor(_ pid: pid_t) -> Bool {
        guard axCache[pid] != nil else { return true }
        guard let last = lastScanDuration[pid] else { return true }
        return last <= axSlowApp
    }

    static func setUpAxTimeout() {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), axTimeout)
    }

    // MARK: - when a build runs

    /// Every build (the summon, the Option-down prefetch and the launch warm-up) runs on this one serial
    /// queue. That is what lets them overlap freely: a summon landing mid-prefetch queues behind it rather
    /// than racing it for the caches, and `iconCache` (unlocked) is only ever touched from here.
    private static let buildQueue = DispatchQueue(
        label: "com.alexvestea.QuietJump.windowlist", qos: .userInteractive)

    /// Where a scan goes when nothing is waiting for its answer. Serial, so that the apps which park a
    /// thread for the length of the AX timeout hold one thread between them rather than one each. Only a
    /// notch below the summon in priority, because it takes `cacheLock` on the same path the summon does
    /// and a queue that can be starved while holding it would slow down the thing it exists to protect.
    private static let refreshQueue = DispatchQueue(
        label: "com.alexvestea.QuietJump.windowlist.refresh", qos: .userInitiated)

    /// A prefetched list older than this is discarded and the summon rebuilds. Between Option going down
    /// and Tab arriving nothing the user does can reorder windows (they are holding a key, not clicking)
    /// so within a key-roll the list cannot be wrong. The ceiling only matters when someone rests a finger
    /// on Option and dawdles, and a rebuild at that point costs ~10ms nobody feels.
    private static let maxPrefetchAge: UInt64 = 1_000_000_000
    /// Guarded by `cacheLock`; `prefetched` is consumed at most once.
    private static var prefetched: [SwitcherWindow]?
    private static var prefetchedAt = DispatchTime(uptimeNanoseconds: 0)
    private static var prefetchInFlight = false

    /// The first enumeration of the process pays ~50ms of one-time framework and IPC warm-up. Doing it at
    /// launch on a background queue means the user never sees it.
    ///
    /// This is a full assemble rather than a bare AX sweep so that every cache is left populated: `appCache`
    /// so no summon pays to fault in a LaunchServices record, `axCache` so a slow app that misses the
    /// deadline has something to fall back to, and `iconCache` so the first summon does not pay to decode
    /// every icon on screen.
    ///
    /// The deadline is the summon's own, and that is not a detail. Nobody is waiting on this build, but
    /// `build()` is `sync` on this queue, so a summon that lands while it is still running waits out
    /// whatever is left of it, and the app opens at login, which puts the first summon of the day
    /// squarely inside that window. A generous deadline here bought a warmer cache at the price of
    /// blocking the main thread for as long as the slowest app on the system took to answer.
    static func warmUp() {
        buildQueue.async { _ = assemble(deadline: axDeadline) }
    }

    /// Starts building the list the moment Option goes down, so the work runs during the gap before Tab.
    ///
    /// This is where the remaining latency actually goes to die. A summon costs ~10-25ms of honest work
    /// (two CGWindowList snapshots, the AX pass, icons and labels) and none of it can be skipped, but all
    /// of it can be *early*. The human gap between pressing Option and pressing Tab is ~100ms even in a
    /// fast key-roll, which is several times longer than the build; started on the modifier, the list is
    /// waiting in `prefetched` before the hotkey fires, and `build()` collects it for the cost of a queue
    /// hop.
    ///
    /// Called from the event-tap thread on every Option press, including Option held for typing special
    /// characters, a build the summon never collects. That is the deliberate price of this design: a few
    /// milliseconds of parked-thread work per Option press, bounded to at most one per `maxPrefetchAge` by
    /// the freshness test below, and zero whenever the keyboard is idle.
    static func prefetch() {
        cacheLock.lock()
        let stillFresh = prefetched != nil
            && DispatchTime.now().uptimeNanoseconds &- prefetchedAt.uptimeNanoseconds < maxPrefetchAge
        let skip = prefetchInFlight || stillFresh
        if !skip { prefetchInFlight = true }
        cacheLock.unlock()
        guard !skip else { return }
        buildQueue.async {
            let windows = assemble(deadline: axDeadline)
            cacheLock.lock()
            prefetched = windows
            prefetchedAt = DispatchTime.now()
            prefetchInFlight = false
            cacheLock.unlock()
        }
    }

    /// Windows on the current Space, in front-to-back order, followed by whichever of the ones that are
    /// elsewhere the Options say to show. Returns the prefetched list when Option-down already built one;
    /// assembles otherwise.
    ///
    /// The `sync` is also the ordering guarantee: a prefetch still running when Tab lands is ahead of this
    /// block on the serial queue, so rather than duplicating its work we wait out its tail end (always
    /// cheaper than starting over) and collect its result.
    static func build() -> [SwitcherWindow] {
        buildQueue.sync {
            cacheLock.lock()
            let windows = prefetched
            let age = DispatchTime.now().uptimeNanoseconds &- prefetchedAt.uptimeNanoseconds
            prefetched = nil
            cacheLock.unlock()
            if let windows, age < maxPrefetchAge { return windows }
            return assemble(deadline: axDeadline)
        }
    }

    /// The build itself. `buildQueue` only.
    private static func assemble(deadline: DispatchTimeInterval) -> [SwitcherWindow] {
        let survey = survey()
        guard !survey.pids.isEmpty else { return [] }

        let found = axWindows(of: survey, deadline: deadline)
        // Everything kept between summons is keyed by pid and pruned here, against the one cache that knows
        // whether a pid is still alive. An app that is running but owns no window right now keeps its
        // entries: it was not asked about this time, and will be again the moment a window comes back.
        cacheLock.lock()
        appCache = appCache.filter { !$0.value.isTerminated }
        let livePids = Set(appCache.keys)
        axCache = axCache.filter { livePids.contains($0.key) }
        lastScanDuration = lastScanDuration.filter { livePids.contains($0.key) }
        cacheLock.unlock()
        iconCache = iconCache.filter { livePids.contains($0.key) }

        return found
            .sorted { rank($0, survey) < rank($1, survey) }
            .map { raw in
                let appName = survey.appNames[raw.pid] ?? ""
                let icon = icon(for: raw.pid, survey.runningApps[raw.pid])
                let placement = placement(of: raw, survey)
                let label = label(appName: appName, title: raw.title, placement: placement)
                return SwitcherWindow(
                    wid: raw.wid, pid: raw.pid, appName: appName, title: raw.title,
                    placement: placement, icon: icon,
                    label: label, labelSize: label.size(),
                    searchText: SwitcherWindow.fold("\(appName) \(raw.title)"))
            }
    }

    // MARK: - the CoreGraphics survey

    /// What CoreGraphics and NSWorkspace know before any app is asked anything. All of it is cheap (~5ms)
    /// and none of it can block on another process, which is what makes it the trustworthy half: every
    /// judgement about whether a window still exists is made from here, never from `axCache`.
    private struct Survey {
        let appNames: [pid_t: String]
        let runningApps: [pid_t: NSRunningApplication]
        /// Front-to-back position of each window on the current Space.
        let zOrder: [CGWindowID: Int]
        /// Every window CoreGraphics reports at layer 0, on this Space or not. An AX element missing from
        /// this set is an app's hidden helper window.
        let knownWindows: Set<CGWindowID>
        /// The apps to ask: those owning a layer-0 window and running as ordinary apps.
        let pids: [pid_t]
        /// The apps under ⌘H. Hiding is a property of the app, not of any one of its windows, so it is read
        /// once here rather than asked of each window, and it is the only thing that tells a window put away
        /// with ⌘H apart from one that is simply on another Space.
        let hiddenPids: Set<pid_t>
        let includeMinimized: Bool
        let includeElsewhere: Bool
    }

    /// CoreGraphics runs first and NSWorkspace second, which is the opposite of the obvious order and worth
    /// keeping that way. `NSRunningApplication.activationPolicy` is not a stored property: reading it is a
    /// LaunchServices lookup costing ~0.15ms, invisible once and 11ms across the ~76 processes on a normal
    /// Mac. Asking every process was the single most expensive thing a summon did. CoreGraphics narrows the
    /// field to the handful that actually own a window first, so the lookup is paid only for those.
    private static func survey() -> Survey {
        // Read once per build rather than per window: the answer must not change halfway through assembling
        // a list, or the second CoreGraphics pass and the AX pass end up disagreeing about what is in it.
        let includeMinimized = Settings.showsMinimizedWindows
        let includeElsewhere = Settings.showsWindowsElsewhere
        let selfPid = ProcessInfo.processInfo.processIdentifier

        // The on-screen list is the current Space, front to back. Layer 0 is where ordinary application
        // windows live; everything else is chrome (menu bar, Control Center, wallpaper).
        //
        // Windows belonging to something that turns out not to be an ordinary app still take their place in
        // `zOrder` here, because whether it is one is not known yet. That is harmless: those windows are
        // dropped below and the ranks that remain are still in the right order, which is all rank is for.
        var zOrder = [CGWindowID: Int]()
        var knownWindows = Set<CGWindowID>()
        var candidatePids = Set<pid_t>()
        if let onScreen = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            var next = 0
            for window in onScreen where (window[kCGWindowLayer as String] as? Int) == 0 {
                guard let wid = window[kCGWindowNumber as String] as? CGWindowID,
                      let pid = window[kCGWindowOwnerPID as String] as? pid_t,
                      pid != selfPid, zOrder[wid] == nil else { continue }
                zOrder[wid] = next
                next += 1
                knownWindows.insert(wid)
                candidatePids.insert(pid)
            }
        }
        // A window that is not on the current Space is absent from the on-screen list above, whether it is
        // minimized, hidden or simply somewhere else. This pass is the only thing that knows those windows
        // exist at all; which of the three they are is decided below and in the AX pass. Skipped entirely
        // when both of the settings that want them are off: it walks every window on the system, and its
        // only purpose is to widen the set of windows and apps asked about.
        if includeMinimized || includeElsewhere, let all = CGWindowListCopyWindowInfo(
            [.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            for window in all where (window[kCGWindowLayer as String] as? Int) == 0 {
                guard let pid = window[kCGWindowOwnerPID as String] as? pid_t, pid != selfPid else { continue }
                candidatePids.insert(pid)
                if let wid = window[kCGWindowNumber as String] as? CGWindowID { knownWindows.insert(wid) }
            }
        }

        var appNames = [pid_t: String]()
        var runningApps = [pid_t: NSRunningApplication]()
        var pidsToQuery = [pid_t]()
        var hiddenPids = Set<pid_t>()
        for pid in candidatePids {
            guard let app = runningApp(pid) else { continue }
            var displayApp = app
            if app.activationPolicy != .regular {
                // Some apps put their real, on-screen window on a helper process rather than their main one.
                // Steam's Apple Silicon build is one: its whole library/friends window is rendered by a
                // "Steam Helper" process (.accessory), while the process most people would call "Steam"
                // (.regular) owns nothing but an offscreen 1x1 window that never reaches layer 0. A pid whose
                // own policy fails the test above gets one more chance: if its parent is the ordinary app it
                // is helping, the window is real and admitted under the parent's name, icon and hidden state,
                // because that is the identity a person switching windows actually means. AX is still queried
                // against the helper's own pid below, since that is the process that actually owns the window.
                guard let parentPid = parentPid(of: pid),
                      let parent = runningApp(parentPid), parent.activationPolicy == .regular else { continue }
                displayApp = parent
            }
            appNames[pid] = displayApp.localizedName ?? ""
            runningApps[pid] = displayApp
            // ~100ns, because the two reads above have already faulted this app's LaunchServices record in.
            // That is the whole reason this sits here rather than anywhere else in the build: it is the same
            // ~0.15ms fault that makes `activationPolicy` expensive, paid once, and every property read after
            // it is free. Measured at 98ns against 97ns for `activationPolicy` on a record already in hand.
            if displayApp.isHidden { hiddenPids.insert(pid) }
            pidsToQuery.append(pid)
        }

        return Survey(appNames: appNames, runningApps: runningApps, zOrder: zOrder,
                      knownWindows: knownWindows, pids: pidsToQuery, hiddenPids: hiddenPids,
                      includeMinimized: includeMinimized, includeElsewhere: includeElsewhere)
    }

    /// The app owning `pid`, or nil if there is none.
    ///
    /// The cache is the point. An `NSRunningApplication`'s properties are not stored on it: the first read
    /// of any of them faults the app's record in from LaunchServices at ~0.15ms, and letting the object go
    /// throws that away. Enumerating `NSWorkspace.runningApplications` and reading nothing but the pid off
    /// each of the ~76 processes on a normal Mac therefore cost ~11ms, *on every summon*, and was the single
    /// most expensive thing left in a build. Holding the objects is what makes them cheap.
    ///
    /// So there is no enumeration here at all: CoreGraphics has already said which handful of pids own a
    /// window, and only those are ever resolved. Reached from `warmUp`'s thread as well as the main one,
    /// hence the lock.
    private static func runningApp(_ pid: pid_t) -> NSRunningApplication? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        // A pid is only reused after the process holding it is long gone, so a live cached app is this app.
        if let app = appCache[pid], !app.isTerminated { return app }
        let app = NSRunningApplication(processIdentifier: pid)
        appCache[pid] = app
        return app
    }

    /// The parent of `pid`, or nil if it cannot be read. Public API (`sysctl`, not an entitlement-gated
    /// call), needed only to recognise a window-owning helper process as belonging to the ordinary app that
    /// spawned it; see `survey()`.
    private static func parentPid(of pid: pid_t) -> pid_t? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info.kp_eproc.e_ppid
    }

    // MARK: - the Accessibility pass

    private struct RawWindow {
        let wid: CGWindowID
        let pid: pid_t
        let title: String
        let isMinimized: Bool
    }

    /// Where a window is, decided from this summon's CoreGraphics survey rather than from the AX scan that
    /// found it. That is what makes it safe to place a window from `axCache`: on-screen-ness is re-read from
    /// `zOrder` every time, so a window that has moved to this Space since the cached scan is placed here and
    /// now, not where it used to be. Only the minimized flag can be a summon out of date, which is the same
    /// bound the title already carries.
    private static func placement(of window: RawWindow, _ survey: Survey) -> WindowPlacement {
        if survey.zOrder[window.wid] != nil { return .onScreen }
        if window.isMinimized { return .minimized }
        return survey.hiddenPids.contains(window.pid) ? .hidden : .otherSpace
    }

    /// Whether a window in that state belongs in the list at all, which is the whole of what the two Options
    /// toggles do. Applied both when a scan lands and when a cached one stands in for it, so a setting
    /// changed between summons takes effect on the next one either way.
    private static func isListed(_ placement: WindowPlacement, _ survey: Survey) -> Bool {
        switch placement {
        case .onScreen: true
        case .minimized: survey.includeMinimized
        case .otherSpace, .hidden: survey.includeElsewhere
        }
    }

    /// Scans every candidate app at once and returns when they have all answered or `deadline` passes,
    /// whichever comes first.
    ///
    /// One thread per app, on the global queue rather than through `concurrentPerform`. The distinction
    /// matters here and is easy to get wrong: `concurrentPerform` caps its width at the core count and
    /// cannot grow it when its threads block, and an AX read is nothing *but* a blocking IPC round trip.
    /// So on a 12-core machine, 40 apps ran as four sequential waves (each costing the full time of its
    /// slowest member) which is precisely why the delay grew with the number of windows open. Dispatching
    /// them individually lets libdispatch overcommit past the core count, and 40 apps take as long as one.
    /// The extra threads cost no CPU: every one of them is parked on a mach port, not running.
    private static func axWindows(of survey: Survey, deadline: DispatchTimeInterval) -> [RawWindow] {
        let group = DispatchGroup()
        let queue = DispatchQueue.global(qos: .userInteractive)
        var fresh = [pid_t: [RawWindow]]()

        for pid in survey.pids {
            cacheLock.lock()
            let alreadyScanning = !inFlight.insert(pid).inserted
            let waitForIt = isWorthWaitingFor(pid)
            cacheLock.unlock()
            // A scan from an earlier summon is still waiting on this app. Let it finish rather than start a
            // second one; this summon reads its answer from the cache below.
            guard !alreadyScanning else { continue }

            let scan = {
                let started = DispatchTime.now().uptimeNanoseconds
                let windows = axWindows(of: pid, survey: survey)
                let elapsed = Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000_000
                cacheLock.lock()
                // Recorded even when the app did not answer, so an app that timed out is judged slow (which
                // it demonstrably is) and is not waited for again while its cache stands.
                lastScanDuration[pid] = elapsed
                // Only a real answer is allowed near the cache. An app that never replied returns nil, and
                // recording that as "this app has no windows" would be far worse than being slow: it would
                // evict the very entry the deadline relies on and drop the app from every later summon too.
                // An app that genuinely has no windows answers with an empty list, which is stored.
                if let windows {
                    axCache[pid] = windows
                    fresh[pid] = windows
                }
                inFlight.remove(pid)
                cacheLock.unlock()
            }
            // Both refresh the cache identically. What differs is the thread they are allowed to spend.
            //
            // An app worth waiting for is dispatched to the global queue, one thread each, because the wait
            // below is measured in milliseconds and the whole point is that it does not lengthen with the
            // number of apps. An app that is NOT worth waiting for has already been measured taking longer
            // than `axSlowApp`, up to the full `axTimeout` of a second, and nothing is waiting on its
            // answer: those go to one serial queue between them. It bounds the only work here that parks a
            // thread for long enough to matter, which keeps the summon from leaning on the shared global
            // pool that `Focus` also has to get a thread out of, and costs a refresh nobody is reading
            // arriving a little later than it used to.
            if waitForIt {
                queue.async(group: group, execute: scan)
            } else {
                refreshQueue.async(execute: scan)
            }
        }
        // Returns as soon as the apps worth waiting for have answered, so in the steady state this costs
        // what the healthy apps cost (a few milliseconds) no matter how slow the worst app on the system
        // is. The deadline only bites on an app being scanned for the very first time.
        _ = group.wait(timeout: .now() + deadline)

        cacheLock.lock()
        defer { cacheLock.unlock() }
        return survey.pids.flatMap { pid -> [RawWindow] in
            // A straggler that landed between the deadline and this lock is still fresh, so take it.
            if let windows = fresh[pid] { return windows }
            // Otherwise stand in with the last scan, keeping only what CoreGraphics still vouches for. This
            // is what stops a stale entry becoming a phantom row: a window that has since been closed is
            // gone from `knownWindows`, and one that has moved is re-placed from this summon's `zOrder`
            // rather than from where the cached scan found it.
            return (axCache[pid] ?? []).filter { window in
                guard survey.knownWindows.contains(window.wid) else { return false }
                return isListed(placement(of: window, survey), survey)
            }
        }
    }

    /// The app's switchable windows, or nil if it did not answer within `axTimeout`, a distinction the
    /// caller needs in order to keep an unanswered app's cache entry rather than blank it.
    private static func axWindows(of pid: pid_t, survey: Survey) -> [RawWindow]? {
        let zOrder = survey.zOrder
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &value) == .success,
            let elements = value as? [AXUIElement] else { return nil }
        var result = [RawWindow]()
        for element in elements {
            var wid = CGWindowID(0)
            guard _AXUIElementGetWindow(element, &wid) == .success else { continue }
            let isOnCurrentSpace = zOrder[wid] != nil
            // CoreGraphics knows every real window, on this Space or not, so an element missing from its
            // list is one of the hidden helper windows an app keeps around, and cannot survive the filters
            // below whatever its attributes say. Dropping it here rather than after the fact saves an IPC
            // round trip against an app that may be in no hurry to answer, which is the whole cost of this
            // pass. Apps built on Electron and Chromium carry several of these each.
            guard isOnCurrentSpace || survey.knownWindows.contains(wid) else { continue }
            var attributes: CFArray?
            let keys = [kAXSubroleAttribute, kAXMinimizedAttribute, kAXTitleAttribute] as CFArray
            let status = AXUIElementCopyMultipleAttributeValues(element, keys, [], &attributes)
            // `cannotComplete` is what an app that did not answer in time returns, and it says nothing about
            // this window: abandoning the whole scan keeps the app's last good entry in the cache. Any
            // other failure is about the element itself, most often one destroyed since the list above was
            // read, so it is skipped and the rest of the app's windows still count.
            guard status != .cannotComplete else { return nil }
            guard status == .success,
                  let values = attributes as? [CFTypeRef], values.count == 3 else { continue }
            let subrole = values[0] as? String
            let isMinimized = values[1] as? Bool ?? false
            let window = RawWindow(
                wid: wid, pid: pid, title: values[2] as? String ?? "", isMinimized: isMinimized)
            guard isListed(placement(of: window, survey), survey) else { continue }
            // The subrole is still the only reliable way to tell a real window from a dialog, a popover or
            // an app's hidden helper window: they all sit at layer 0 and look identical from CoreGraphics.
            //
            // A window that has been put away does not keep AXStandardWindow, though. Ordinary windows come
            // back as AXDialog once they are in the Dock, and the same is true of every window of an app
            // hidden with ⌘H: one TextEdit window, unchanged and unmoved, reports AXStandardWindow while
            // visible and AXDialog the moment its app is hidden. So this is macOS demoting the subrole of
            // anything stowed away rather than any app's quirk, and testing the standard subrole alone
            // silently drops every stowed window there is.
            //
            // Forgiving it for those two states specifically is what keeps the filter honest. An app that is
            // hidden exposes only its real windows through kAXWindowsAttribute (the helper windows this
            // filter exists to exclude are not in that list at all) so the exception admits what was asked
            // for and nothing else. It stops short of "any window not on this Space", which would let a
            // dialog left open on another Space back in.
            //
            // Windows on another Space are believed to keep the standard subrole, being neither stowed nor
            // demoted, but that is the one case here not confirmed by measurement. If one ever goes missing
            // from the list, this guard is where to look first.
            //
            // `AXUnknown` is admitted outright, because it is what an app says when it has never been asked
            // the question rather than a claim about the window. Xcode's "Welcome to Xcode" is one: role
            // `AXWindow`, on the current Space, in front of you, and the only window that app has open when
            // it is not editing anything, yet reporting `AXUnknown` and so dropped from every summon. An
            // app entirely absent from a switcher is the worst thing this list can do, and it does not
            // announce itself: nothing is missing on screen, so the shortcut simply looks broken for that
            // one app. Windows that really are dialogs and popovers say so, in `AXDialog`,
            // `AXFloatingWindow` or `AXSystemDialog`, and are still turned away here; what gets in on this
            // clause is a window whose app declared nothing at all, and CoreGraphics has already vouched
            // for it existing at layer 0 above.
            guard subrole == kAXStandardWindowSubrole || subrole == kAXUnknownSubrole
                    || ((isMinimized || survey.hiddenPids.contains(pid))
                        && subrole == kAXDialogSubrole) else { continue }
            result.append(window)
        }
        return result
    }

    // MARK: - ordering and presentation

    /// Front-to-back for what is on screen, then everything that is not, grouped by how far away it is:
    /// another Space, then hidden, then the Dock. Only the first group has an order the WindowServer knows;
    /// within the others the window id stands in, which is stable across summons and roughly the order the
    /// windows were opened in.
    private static func rank(_ window: RawWindow, _ survey: Survey) -> (Int, Int, CGWindowID) {
        (placement(of: window, survey).rawValue, survey.zOrder[window.wid] ?? Int.max, window.wid)
    }

    private static func icon(for pid: pid_t, _ app: NSRunningApplication?) -> NSImage? {
        if let cached = iconCache[pid] { return cached }
        guard let icon = app?.icon else { return nil }
        icon.size = NSSize(width: Appearance.iconSize, height: Appearance.iconSize)
        iconCache[pid] = icon
        return icon
    }

    /// "Finder — Music", or just the app name when a window has no title of its own. The two halves are set
    /// differently, see `Appearance.descriptionFont`. A window that is not on this Space is dimmed rather
    /// than badged, which keeps the row free of extra assets.
    /// Shared with `SwitcherWindow.placed`, which rebuilds a row's label when its window moves out from
    /// under it mid-session.
    static func label(appName: String, title: String,
                      placement: WindowPlacement) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        let dimming: CGFloat = placement.isElsewhere ? Appearance.elsewhereOpacity : 1

        // An app with no name at all is not worth a blank row: fall back to the window's own title, set as
        // the primary half so the row still reads as something.
        let primary = appName.isEmpty ? title : appName
        let label = NSMutableAttributedString(string: primary, attributes: [
            .font: Appearance.font,
            .foregroundColor: NSColor.labelColor.withAlphaComponent(dimming),
            .paragraphStyle: paragraph,
        ])
        guard !appName.isEmpty, !title.isEmpty, title != appName else { return label }
        // Appended as a second run rather than a second line: the smaller font shares the baseline of the
        // one above, so the row stays a single line of text at the same height.
        label.append(NSAttributedString(string: " — \(title)", attributes: [
            .font: Appearance.descriptionFont,
            .foregroundColor: NSColor.labelColor.withAlphaComponent(dimming * Appearance.descriptionOpacity),
            .paragraphStyle: paragraph,
        ]))
        return label
    }
}
