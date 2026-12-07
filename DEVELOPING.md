# Developing QuietJump

How to build it, why it is signed the way it is, and how the code is put together. What the app *does* is in
the [README](README.md).

## Build

```sh
./install.sh
```

That builds, installs to `/Applications`, and relaunches.

`QuietJump.xcodeproj` opens in Xcode as usual and <kbd>⌘</kbd><kbd>R</kbd> runs it, fine for editing and
for anything the debugger is useful for. But **the copy that ends up with Accessibility permission should be
the one at `/Applications`**: two copies at two paths means two separate permission entries and a confusing
afternoon. Install with the script; use Xcode to work on it. See [Signing](#signing) for the details.

Note that <kbd>⌘</kbd><kbd>R</kbd> does *not* build into `build/`. That path belongs to `install.sh`, which
passes it as `-derivedDataPath` and deletes the app it produces afterwards; Xcode builds into its own
`~/Library/Developer/Xcode/DerivedData/QuietJump-*` instead and leaves the app there. So a copy of the
app outlives every Xcode run, indefinitely and out of sight: it will turn up in Spotlight with whatever icon
and behaviour it had on the day it was built. Delete that project's DerivedData folder when it does.

Then grant it Accessibility permission when macOS asks (System Settings → Privacy & Security →
Accessibility). Nothing works without it: reading other apps' window titles and moving keyboard focus to
their windows both require it. The menu bar item tells you whether the grant is in place.

Screen Recording permission is **not** required and never asked for. The WindowServer would hand over window
titles more cheaply than the Accessibility API does, but only to an app holding that permission, and it is
not a reasonable thing for a switcher with no thumbnails to ask for.

### Signing

Both `install.sh` and `release.sh` sign with the **Developer ID Application** identity in the login
keychain. Neither script commits which one: the identity is matched by name and the team ID is read off
the certificate at build time, so the repository carries neither, and anyone with their own Developer ID
can run both unchanged.

Signing an everyday build with the release identity buys two separate things.

**The grant survives rebuilds.** macOS ties a TCC grant to the app's *designated requirement*. Ad-hoc
signing produces one that pins the **code** hash:

```
identifier "com.alexvestea.QuietJump" and cdhash H"..."
```

Every build changes that hash, so every build silently orphans the grant, and the failure mode is
thoroughly misleading, because System Settings goes on showing the toggle as ON for a binary that no longer
exists while the app that is actually running has no permission and says so.

A certificate-backed signature pins the **certificate** instead, and a Developer ID one pins the team:

```
anchor apple generic and identifier "com.alexvestea.QuietJump" and (certificate leaf[...6.1.9] exists
  or certificate 1[...6.2.6] exists and certificate leaf[...6.1.13] exists
  and certificate leaf[subject.OU] = <team id>)
```

The code hash still changes on every build; that requirement does not. So the grant survives rebuilds.

**A development build and a release build stay the same app.** This is the part that is easy to miss. The
requirement is what TCC stores, so two builds signed by *different* certificates are two different apps as
far as the grant is concerned, even at the same path. Grant permission to a release build, then run
`install.sh`, and the development build that replaces it does not satisfy the requirement TCC recorded:
the app is untrusted, sits in its permission poll forever, and System Settings still shows the toggle ON.
Signing both with the same identity is what removes that whole class of afternoon.

To check a build against what TCC actually stored, pull the requirement out of the database and test the
app against it directly:

```sh
sqlite3 "/Library/Application Support/com.apple.TCC/TCC.db" \
  "select writefile('/tmp/qj.csreq', csreq) from access
   where service='kTCCServiceAccessibility' and client='com.alexvestea.QuietJump';"

csreq -r /tmp/qj.csreq -t                       # what the grant requires, in readable form
codesign --verify -R /tmp/qj.csreq /Applications/QuietJump.app   # exit 0 means the grant applies
```

Reading `TCC.db` needs Full Disk Access for whatever runs `sqlite3`, usually the terminal. Without it the
first command fails with `unable to open database file` rather than returning nothing, which is worth
telling apart from a genuinely missing row.

Note that macOS also records the grant per *path*, which the certificate does nothing about: a second copy
at a second path gets its own separate entry in the Accessibility list, and you will find yourself toggling
one while the other runs. That is why `install.sh` keeps exactly one copy, at `/Applications`.

#### Building without a Developer ID identity

`install.sh` checks for the identity first and stops if it is missing, because the alternative is
installing an app macOS will refuse to trust. If you need to build on a machine without one, override the
identity for that build:

```sh
SIGNING_IDENTITY="-" ./install.sh          # ad-hoc: works, but re-grant after every build
```

The project's own `CODE_SIGN_IDENTITY` is still the self-signed `QuietJump Local Signing` certificate, and
now only affects <kbd>⌘</kbd><kbd>R</kbd> builds from Xcode, which land in DerivedData rather than in
`/Applications` and get their own path-based entry either way. Set it to `"-"` in the target's build
settings if you would rather not keep that certificate around at all.

### Releasing

An `install.sh` build is signed by the same identity a release is, but signing is only half of what a
copy someone downloads needs. It carries the quarantine bit, and Gatekeeper will not evaluate a
quarantined app that is not *also* notarized by Apple. What the user sees is not a warning they can click past, it is *"QuietJump
is damaged and can't be opened"*, which is what Gatekeeper says about a signature it refuses to look at.

So a release is built by `release.sh` rather than by `install.sh`, and it needs two things set up once: a
**Developer ID Application** certificate in the login keychain, and a `notarytool` credential profile. The
script says how to make both, checks for them before it does anything, and then builds, signs, notarizes,
staples and verifies a DMG.

It notarizes **twice**, and the order is the point rather than belt-and-braces. A ticket can only be
stapled once the notary service has accepted the thing it belongs to, and a disk image is a snapshot:
whatever the app looked like when `hdiutil` ran is what a user drags to `/Applications` forever after.
Notarize only the image and the image gets a ticket while the app inside it gets none, so a Mac that
cannot reach Apple has nothing local to check and refuses to open it. The app is therefore notarized and
stapled first, then sealed into an image which is itself notarized and stapled.

`spctl` cannot catch that mistake, because on a machine with a network it passes either way by asking
Apple directly. So the script ends by mounting the finished image and running `stapler validate` against
the app inside it, which is the one check that fails when the ticket is genuinely missing.

Two settings differ from the everyday build, both required rather than preferred:

- `ENABLE_HARDENED_RUNTIME=YES`. Notarization rejects anything built without it. It is off in the project
  because it is no part of the designated requirement, so an everyday build gains nothing from it and the
  runtime's library validation is one more thing in the way while iterating.
- `CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO`. Xcode injects `com.apple.security.get-task-allow` into an
  ordinary build, which lets any process on the machine attach a debugger to the shipped app.

The entitlements file itself carries only `app-sandbox: false`. It briefly also disabled library
validation; that was there for an ad-hoc-signing problem that the certificate solved, it does nothing for
the TCC grant (which is pinned to the designated requirement, and entitlements are not part of one), and
under the hardened runtime it would be a real exception needing a real justification.

#### Crossing between the local and the Developer ID build

The grant is pinned to the designated requirement, and the two scripts sign with two different
certificates, so the requirement differs and the grant does **not** carry across. Install a `release.sh`
build over an `install.sh` one (or the other way round) and the Accessibility grant is orphaned in the
same misleading way as under ad-hoc signing: the bundle ID and the path are unchanged, so System Settings
goes on showing the toggle as ON, while the copy that is actually running has no permission. The app
launches fine and the switcher silently does nothing: no hotkey, no event tap.

The startup log confirms it:

```sh
log show --predicate 'subsystem == "com.alexvestea.QuietJump"' --last 10m --info
```

`AXIsProcessTrusted = false at launch` is the tell. The fix is to throw the stale decision away:

```sh
tccutil reset Accessibility com.alexvestea.QuietJump
```

then relaunch and grant the permission again when macOS asks. `tccd` can hang on to a stale decision even
after the reset; if the grant still does not take, reboot, which restarts `tccd` and clears it.

## Icons

The two images in `Resources/` (`app.icns` and the menu bar's `menubar.pdf`) are **generated, not drawn**:

```sh
swift Tools/GenerateIcons.swift    # from the repository root; overwrites both files
```

Editing them means editing `Tools/GenerateIcons.swift` and running it again. There is no source file in a
design tool to keep in step, and nothing in the bundle whose licence has to be traced anywhere: the icons are
a few hundred lines of CoreGraphics in this repository, like the rest of the app.

Both drawings are the same picture (three rows with the middle one picked out) because that is what the app
puts on screen, and their proportions are the ones in `Appearance.swift` rather than a second set invented for
the artwork. The app icon renders at every size macOS asks for, and drops the app icon and title on each row
below 128pt, where the two of them are under a pixel and a half tall and only smear the rows they sit on.

## Media

The screenshots and the demo video are **driven, not filmed**. Two tools post synthetic key events at the
running app, so a take is the same take every time and nothing is staged in an editor:

```sh
xcrun swiftc -O -o /tmp/qjshot Tools/StagePanel.swift
xcrun swiftc -O -o /tmp/qjdemo Tools/DriveDemo.swift
```

`StagePanel.swift` holds the panel open on a chosen row so a still can be taken against it. Holding it open
is the awkward part: the panel closes when <kbd>⌥</kbd> comes up, so the tool nudges Down and straight back
Up every 350 ms, which keeps the session alive the way a repeated <kbd>⇥</kbd> does while netting to zero, so
the selection cannot walk somewhere it must not land. `DriveDemo.swift` runs the take, six fixed beats, and
parks the pointer out of frame first.

Both need Accessibility permission for whatever runs them, and recording needs Screen Recording for the same
process. Order the apps first so the terminal driving this is last in the panel, then never walk that far:

```sh
osascript -e 'tell application "Xcode" to activate' -e 'delay 0.8' \
          -e 'tell application "Preview" to activate' -e 'delay 0.8' \
          -e 'tell application "Obsidian" to activate' -e 'delay 0.8' \
          -e 'tell application "Finder" to activate' -e 'delay 0.8' \
          -e 'tell application "Safari" to activate' -e 'delay 1.2'

/tmp/qjshot 4 "tab" & sleep 2; screencapture -x 01-panel.png     # a still
/tmp/qjdemo park; screencapture -v -V 32 -x raw-take.mov &       # the take
sleep 3; /tmp/qjdemo
```

**Crop the menu bar out of anything recorded.** macOS puts a purple recording indicator up there for the
whole of a `screencapture -v` run, and it is otherwise in every frame.

Shoot against the signed, notarized build in `/Applications`, not a debug build, for the same reason the
measurements are taken there. `Tools/DriveDemo-legacy.sh` is the earlier AppleScript driver, kept only as a
record: it went through System Events and needed a person to start the recording by hand.

The captured frames and video are **not in this repository**, since they are large and regenerable from the
tools above. The copies that ship are versioned where they are used: the site repository holds the post's
video, carousel images and social card, and the store holds its own gallery.


## How it works

The interesting constraint was doing this with no background work, and the answer came from noticing that
macOS already keeps the ordering a switcher needs.

**Listing windows** (`WindowList.swift`) starts before the shortcut is finished. You press <kbd>⌥</kbd>
before <kbd>⇥</kbd>, the modifier tap sees it go down, and the ~100 ms a human takes to roll from one key to
the next is several times longer than the ~10 ms build, so by the time the summon asks for the list, it is
normally already made, and the press of <kbd>⇥</kbd> pays only for putting the panel on screen. An
<kbd>⌥</kbd> pressed for anything else costs one background build, capped at one per second.

The build draws on two sources that are not equally trustworthy, and that difference drives the design:

1. `CGWindowListCopyWindowInfo` answers from the WindowServer in a few milliseconds and cannot be held up by
   anyone. The on-screen windows come back in true front-to-back order, which *is* the MRU order, and why no
   focus history has to be maintained between summons. It needs no permission for the fields read here, and
   a second call over all windows is the only thing that knows the windows *off* the current Space exist at
   all. This is the half that decides which windows exist and in what order, every time, including where
   each one is: a window's absence from the on-screen list is what places it elsewhere, so a window that has
   moved Space since the last scan is placed by this summon rather than by that one.
2. The Accessibility API supplies the rest: the window title, the subrole and the minimized flag. The
   subrole is the only reliable way to tell a real window from a dialog or an app's hidden helper window;
   from CoreGraphics they are indistinguishable. Only the subroles that name themselves a dialog are turned
   away: an app reporting `AXUnknown` has declined the question rather than answered it, and its windows are
   listed (Xcode's welcome window is one, and was invisible to the switcher until it was). But an AX read is
   a blocking round trip into the target app's own event loop, and some apps service that port on a schedule
   of their own, hundreds of
   milliseconds each, however idle they look. So every app is read in parallel on its own thread, an app
   that has answered slowly before is not waited for again (its rows come from the last scan, refreshed in
   the background) and an app being asked for the first time is bounded by a 50 ms deadline. Because
   CoreGraphics owns existence and order, a stale AX entry can never mean a phantom, missing or misplaced
   row: at worst a title or minimized flag is one summon old.

Between summons the app keeps only what it already computed (icons, the last AX scan, the LaunchServices
records that are surprisingly expensive to fault in) and never a subscription, an observer or a timer. It also
opts out of App Nap at launch: an agent idle for hours is exactly what App Nap targets, and a napped process
answers its first event late, which is the one press that most needs to be instant.

**Switching** (`Focus.swift`) is the part with no public API. Since macOS 14, `NSRunningApplication.activate`
is only an advisory request and does not reliably move key focus across processes, so it takes three private
calls: front the process and raise the one window, post a synthetic mouse-down to make it key, and raise it
within its own app's window stack. A window that was not on screen is first put somewhere focus can go,
taken out of the Dock or its app unhidden, because hiding survives activation and a minimized window has
nowhere to be key; skip that and the switch is left half done. Nothing is needed for a window on another
Space: raising it takes you to it.

**Acting on a window** (`WindowAction.swift`) is the same machinery pointed the other way: one Accessibility
call each, off the main thread, nothing awaited. Each action's key, its name and its effect are a single
declaration, and the hint line above the list is generated from them rather than written out beside them: a
legend kept in step by hand is one that is eventually wrong, and this app's whole claim on your trust is that
the small print is true.

**The shortcut** (`Hotkey.swift`) is two mechanisms, because it has two halves. `RegisterEventHotKey` owns
the key press: it is system-wide, needs no permission, and cannot be swallowed by the frontmost app. It says
nothing about the modifier coming back *up*, so a listen-only `.flagsChanged` event tap watches for that.
The tap never sees a keystroke, so it cannot interfere with typing or with input methods, and it is also
what makes the prefetch above possible, since it sees <kbd>⌥</kbd> the moment it goes down.

**Staying awake** (`Wakefulness.swift`) is one `NSProcessInfo` activity with `.idleSystemSleepDisabled` and
nothing else, which lands as a single `PreventUserIdleSystemSleep` assertion, visible in `pmset -g
assertions` under the reason string, and with no display-sleep assertion beside it, so the screen still goes
dark on its own schedule. It is a second activity rather than a reconfiguration of the App Nap one the app
holds for its whole life: that one is `.userInitiatedAllowingIdleSystemSleep` *precisely* so an idle switcher
does not pin an idle Mac awake, and the two together come to exactly `.userInitiated`. Keeping them separate
means toggling this can never drop the app back into App Nap for the moment in between.

**Drawing** (`SwitcherPanel.swift`) is one custom view that draws every row itself, rather than a view per
window; the filter strip and the hint line are the only other two, and the hint line's text is built once for
the life of the process because it is the only string here that never changes. The panel is a
`.nonactivatingPanel`, which can become the key window *without* activating its app: that is what lets an
agent app with no dock icon receive your keystrokes while the app you are switching away from stays active
underneath.
