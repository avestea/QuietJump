# QuietJump

**Unmaintained.** QuietJump is published under the [MIT license](LICENCE.md). You are welcome to fork it.

A window switcher for macOS. Hold <kbd>⌥</kbd> and press <kbd>⇥</kbd> to get a list of your windows; release
<kbd>⌥</kbd> to switch to the highlighted one.

It does that, and two things to the window it is pointing at. No thumbnails, no settings window, no
preferences, no update checker, no telemetry, no live window tracking.

It uses no CPU at all until you touch <kbd>⌥</kbd>, and that is measured rather than intended. Across three
separate idle windows of two minutes each, the process's CPU counter advanced by one hundredth of a second in
two of them and by nothing at all in the third, and its resident size did not move by a page in any of them.

What it holds while doing that is 13 MB after launch, settling around 24 MB once it has cached the icons and
titles of the apps you actually use. That is the physical footprint, which is what Activity Monitor shows in
its Memory column and the figure worth comparing: resident size also counts cache pages that are clean and
reclaimable, so it reads higher and means less. In resident size it is 55 MB at launch and about 69 MB
settled, against ~30 MB for a bare AppKit agent that does nothing whatsoever, which is the floor this kind of
app is built on. The panel is on screen about 3 ms after <kbd>⇥</kbd> goes down.

Drawing the panel is the one expensive moment, and it is worth knowing about because it looks alarming in
Activity Monitor: while the panel is on screen the process holds about 100 MB of *graphics* memory, none of
it heap. Almost all of it is 24 slabs of exactly 4 MB, which is a render pool taken in one go rather than
surfaces measured to fit the window. That is why it does not scale with the number of rows: a three-row panel
and a four-row panel both take the same 96 MB, and four rows cost what thirty do. It is not the blur or the
shadow either. A build with both turned off as far as the app can turn them off does not measure any lower,
it comes out 4 MB higher, which is noise, because the blur is composited in WindowServer's address space
rather than in this one.

What matters is that it saturates and then stops. Twenty redraws reach the ceiling and six hundred sit in the
same place, so holding <kbd>⌥</kbd> and leaning on <kbd>⇥</kbd> costs no more than one press does. All of it is
returned when the panel closes, repeatably, to the same figure every time. None of it is a leak: `leaks`
reports none at all.

The one thing those figures do not count is compositing. A large translucent window is drawn by WindowServer
rather than by this process, and that work is charged to WindowServer: while the panel is on screen it costs
roughly five times what the panel costs this app. That is true of any window like it, and it is the honest
answer to what showing the panel costs the machine rather than what it costs the app.

## Install

Requires macOS 14 or later. To install from source, follow the [build instructions](#build).
If you already have a disk image, follow these steps.

1. Open `QuietJump.dmg`.
2. Drag QuietJump onto the Applications shortcut beside it.
3. Open it from your Applications folder.
4. Grant Accessibility permission when macOS asks for it.

There is no Dock icon and no window. QuietJump lives in the menu bar, and that icon is where its options
are and where it says so if something is wrong.

The permission takes effect the moment you give it. Most apps that ask for Accessibility have to be quit
and reopened before it counts; this one watches for the grant and finishes starting up on its own, so
<kbd>⌥</kbd><kbd>⇥</kbd> works as soon as you have flipped the switch.

### The app has to come out of the disk image first

Step 2 is not a formality, and QuietJump refuses to start and says so if it is skipped.

macOS ties the Accessibility permission to where an app lives. Opened from the disk image, the app is
running from a read-only volume. Opened from anywhere else outside the Applications folder, a downloaded
app is *translocated*: macOS quietly runs it from a randomised temporary path that is different again the
next time. Either way the permission is filed against a location the app will never have again, so it is
asked for, given, apparently accepted, and gone by the next launch. Granting it a second time does exactly
the same thing.

### Why it needs the permission at all

Reading the titles of other apps' windows and moving focus to one are both Accessibility APIs, and there is
no version of this app that works without them. It is the only thing asked for. There is no network code,
no telemetry, no update checker and no analytics, and the app is unsandboxed only because the sandbox
forbids both of the things above.

If the prompt is missed, the menu bar icon carries a warning, and the item under it opens the right pane of
System Settings.

## Controls

| Key | Action |
| --- | --- |
| <kbd>⌥</kbd><kbd>⇥</kbd> | Show the switcher / move down the list |
| <kbd>⌥</kbd><kbd>⇧</kbd><kbd>⇥</kbd> | Show the switcher / move up the list |
| <kbd>↑</kbd> <kbd>↓</kbd> <kbd>←</kbd> <kbd>→</kbd> | Move the selection |
| type anything | Filter the list |
| <kbd>⌫</kbd> | Delete a character from the filter |
| <kbd>⇧</kbd><kbd>M</kbd> | Minimize the selected window |
| <kbd>⇧</kbd><kbd>H</kbd> | Hide its app |
| release <kbd>⌥</kbd>, or <kbd>↩</kbd> / <kbd>space</kbd> | Switch to the selected window |
| <kbd>⎋</kbd> | Close without switching |
| click a row | Switch to that window |
| scroll | Scroll the list, when there are more windows than fit |

Quit it from the menu bar icon.

## What it shows

Windows on your current Space, ordered front to back (so the first press always lands on the window you
were in previously), followed by every window that is open but not in front of you, dimmed and grouped by
how far away it is: another Space, then apps hidden with <kbd>⌘</kbd><kbd>H</kbd>, then the Dock. Choosing
one of those does whatever it takes to get you there (switches Space, unhides the app, or takes the window
back out of the Dock) before moving focus to it. The panel never shrinks below 30% of your display's
width, so it does not collapse around a short list and can be aimed at from muscle memory; a window title too
long to fit is truncated with an ellipsis rather than stretching the panel across the display, which it stops
doing at 660pt: about 65 characters, and as far as a line can run and still be read at a glance. Above the rows
is one quiet line naming what can be done to the selected window, built from the same declarations that
handle the keys so it cannot come to disagree with them.

## Acting on a window

Two things can be done to the selected window without leaving the switcher: <kbd>⇧</kbd><kbd>M</kbd>
minimizes it, <kbd>⇧</kbd><kbd>H</kbd> hides its app. A single line at the top of the panel says so, because
nothing else about a switcher would.

The session stays open, so putting four stale windows away is four keystrokes with <kbd>⌥</kbd> held down
throughout rather than four summons. No row ever leaves the list: a minimized or hidden window still exists
and is still switchable (this list shows both, and picking one brings it back), so its row stays exactly
where it is and is redrawn dimmed, like every other window that is not on this Space. The selection moves off
it, which is not a nicety: switching to a minimized window restores it, so a selection left sitting there
would undo the whole thing the moment <kbd>⌥</kbd> came up.

Rows are not re-sorted into the group they now belong to. The list is the snapshot of the moment <kbd>⌥</kbd>
went down, and rows rearranging themselves under a selection being moved with a held key would be a worse
thing than a group briefly out of order. The next summon puts them where they belong.

<kbd>⇧</kbd> is what lifts these out of the filter's namespace, and it is free to do so because matching folds
case: `M` and `m` narrow the list identically, so a shifted letter has no filtering meaning to take away. The
test is on the modifier rather than on the letter, which matters: Caps Lock reports itself as Caps Lock and
not as Shift, so a filter typed in capitals cannot fire any of these.

What it costs is one collision, and it is worth knowing before it happens: a filter begun with a capital (`M`
for Mail, `H` for Home) acts on the selected window instead of narrowing the list, and the selected window at
that moment is the one *behind* the one being reached for. Affordable only because both announce themselves by
dimming the row in front of you and are undone from this same list, which shows minimized and hidden windows
either way.

**Closing a window and quitting an app are deliberately not here**, and both are left on the app's own
<kbd>⌘</kbd><kbd>W</kbd> and <kbd>⌘</kbd><kbd>Q</kbd>. They are the two actions that cannot be taken back, so
they want a chord that cannot be fired by accident with <kbd>⌥</kbd> held, and in the case of closing, one
that reports honestly, which this app could not.

Closing was here briefly and was taken out on the evidence. There is no close action on an Accessibility
window, so the only way through the API is to press the button a person would have clicked. And Safari
accepts that press, returns success, and leaves the window open. Since nothing waits for an answer, the row
vanished from the list while the window stayed on screen. A list that says one thing while the screen says
another undermines every other row in it, which is a far worse trade than typing <kbd>⌘</kbd><kbd>W</kbd>
yourself.

Both remaining actions are one Accessibility call, made off the main thread like every other cross-process
call here, and nothing waits for an answer. Neither needs one: the row is redrawn as a window that is
elsewhere, which is what it now is, so an app that ignores the request leaves a row one summon stale rather
than a row describing something that is not true. Nothing is polled, nothing is observed, and a session that
ends without either being pressed costs precisely what it did before they existed.

## Filtering

Keep <kbd>⌥</kbd> held and type: the list narrows to the windows whose app name or title contains what you
typed, and releasing <kbd>⌥</kbd> switches to the first match. Matching ignores case and accents, so `resume`
finds *Résumé*. <kbd>⌫</kbd> takes a character back; <kbd>⇥</kbd> and the arrows move through what is left;
<kbd>⎋</kbd> closes the whole thing, filter and all.

The panel keeps the width it opened at while you type (only the rows change, so it does not twitch under
the pointer), and the list itself is the one built when <kbd>⌥</kbd> went down, never re-surveyed mid-session.
Filtering costs one substring comparison per window per keystroke, against a string folded once when the list
was built.

<kbd>space</kbd> stays a switch rather than becoming a character, so a filter is a single word.

A filter narrowed past the last match says **No matching windows**, and a summon that finds no windows at
all says **No windows**: two different nothings, and worth telling apart, since telling the second person
there is nothing *matching* would send them looking for a filter they never typed. The second used to open
no panel at all, which on screen is the same thing as a shortcut that never registered.

Windows away from the current Space are listed, but they are not in most-recently-used order: nothing here
is, beyond what the WindowServer already knows. The front-to-back order of the current Space is handed over
for free and *is* the MRU order for those windows, which is why the app keeps no focus history and runs no
background work at all; there is no equivalent for a window you last touched on another Space two hours ago,
and finding out would mean watching focus over time. So those windows are grouped after the ones in front of
you and ordered by window id within their group, stable between summons, and roughly the order they were
opened in. The trade is deliberate and it is the one place this app is worse than a switcher that keeps
history: the windows are all reachable, but the *order* of the ones you cannot see means nothing. Typing to
filter is the intended way through them.

## Options

All five live in the menu bar icon's menu, which is the app's entire interface. There is no settings window.
The menu is the five switches and a quit; everything that is only ever *read* (the machine's readings, and
whether Accessibility permission is in place) sits one hover away under **System**, so that a menu opened to
flip a switch is not mostly numbers.

**Include minimized windows** and **Include other Spaces and hidden apps**: both on by default, and between
them the behaviour described above. Either one costs the same second `CGWindowListCopyWindowInfo` pass over
every window on the system, so turning one off saves nothing while the other is on; what each additionally
costs is an Accessibility read for every app that owns one of the windows it brings in and nothing on screen.
Turn both off and a summon surveys only what is in front of you.

**Open at login**: off by default. Registers the app with `SMAppService`, which is macOS's own login-item
mechanism rather than a copy of the state kept here: the check mark is read back from the system every time
the menu opens, so switching it off in System Settings → General → Login Items is reflected here rather than
silently disagreed with. If it has been switched off there, the item says so and takes you to it. An app
cannot re-enable itself once a person has said no. It matters more than it looks for an app like this one,
which is invisible while it works: a switcher that is not running is not a slow switcher, it is a shortcut
that does nothing, and there is no dock icon missing to tell you why.

**Keep the Mac awake**: off, and never saved across launches. Holds off the idle sleep that would otherwise
suspend whatever is running unattended: a long build, a sync, a coding agent working through a task list.
Worth being precise about what sleep does to those, because it is not what "sleep" sounds like: the CPU
stops. A background process does not run slowly while the Mac is asleep, it does not run at all, and it
resumes mid-instruction whenever something wakes the machine. Power Nap is not a way around it either: it
wakes the system briefly for a fixed list of Apple's own errands (mail, calendar, Time Machine, software
update) and runs nothing of yours.

**The display is deliberately left alone** and goes dark on its usual schedule, which is the useful half of
the trade: a Mac with its panel off and its cores working draws a fraction of what an awake one does. Whether
a dark display also *locks* is a separate setting and the user's own: System Settings → Lock Screen →
"Require password after screen saver begins or display is turned off", set to Never. This app does not touch
it and should not: turning off someone's lock screen is not a switcher's business, and a security setting
changed by a background app is exactly the kind of thing you would want to have been asked about. Set it
yourself once and the two together give you what is wanted here: screen off, machine working, no password
to type on the way back in.

Two kinds of sleep it cannot stop, both by the OS's design rather than by choice here: closing the lid, and
the emergency sleep at critical battery. So it keeps an unattended job alive; it does not make a laptop on
battery immortal.

While it is on, the menu bar icon becomes a cup: the mode changes nothing on screen and costs nothing you
can see, and a Mac that has quietly stopped sleeping should say so before the battery does. It is not saved
across launches for the same reason: a switch set for the length of one job, still set three weeks later,
is a flat battery with nothing to explain it. Quitting or force-quitting the app releases it too, since the
assertion belongs to the process that made it.

**Keyboard cleaning mode**: disables every key, so the keyboard can be wiped down without typing into
whatever happens to be in front. Modifiers and the media keys on the function row go with them; the pointer
is deliberately left working, because it is the way back out.

Three ways out, in the order you are likely to reach for them: click the overlay that appears, click the menu
bar icon (which turns into a keyboard while the mode is on, taking precedence over the cup) and pick the item
again, or quit the app. That
last one matters more than it looks: the event tap doing the suppressing belongs to this process, so if the
app crashes or is force-quit the keyboard comes back on its own. Nothing is left behind to un-wedge, and for
the same reason the mode is never saved across launches.

Two things it cannot suppress, both by design of the OS rather than by choice here: Caps Lock, which the
keyboard firmware handles below the level any app can see, and everything typed while macOS has Secure Input
active: a password field in the frontmost app switches it on, and no event tap gets a look in. Neither is
worth working around, but both are worth knowing before you assume the keyboard is inert.

## System readouts

Hovering **System** in the same menu shows CPU, memory and disk, each as a percentage with the absolute
figures beside it, and below them whether Accessibility permission is in place. They are read when that
submenu opens and at no other time: there is no timer, and nothing is cached between opens.

Opening it holds it for 100 ms. That is the CPU reading: the kernel only offers counters that accumulate
since boot, so the only honest way to answer "what is it using *now*" is to read them twice and divide by
the gap. Memory and disk are single reads either side of that wait and cost nothing. The wait is the reason
these are behind a hover rather than laid out at the top of the menu, which is where they used to be: it is
now paid by someone who went looking for a number instead of by everyone who opened the menu at all.

The readings line up as a column: each label starts at a fixed offset rather than after however wide its
number happened to be, so the three sit in two clean columns instead of three ragged ones. The width is
measured from the longest percentage that can occur rather than from whatever is on screen, which is what
stops the labels shifting sideways every time a number gains a digit.

Two readings that used to sit below these are gone, and the reasoning is in the git history rather than
here: CPU and GPU die temperatures over the SMC, which could not be trusted on hardware other than the
machine they were written on, and then thermal pressure, which replaced them and was honest and free but
never said anything other than "None" on a Mac that does not throttle. A row that always reads the same is a
row this menu is better without.

Below the readings are the two things that can stop this app working while leaving it looking perfectly
healthy: whether Accessibility permission is in place, and whether <kbd>⌥</kbd><kbd>⇥</kbd> is reaching the
app at all. The second has two ways to fail and they are worth telling apart: another app can already own
<kbd>⌥</kbd><kbd>⇥</kbd> system-wide, in which case the press is never seen and nothing happens; or the
event tap that watches for <kbd>⌥</kbd> coming back up can be switched off by the system, in which case the
panel opens and then will not close. Until now the only way to find out that either had happened was
`log show`.

Both lines move rather than merely change. Working, they stay in this submenu, worth being able to check,
not worth a line of the menu proper. Broken, they come out to the top of the menu in orange, above
everything else, because nothing below them means anything while the app cannot work. The shortcut warning
is a button: both of its failures are the kind that stop being true (the app holding the shortcut may since
have quit, and a tap switched off comes straight back when asked), so clicking it asks again for whichever
half is missing.

Memory is counted as Activity Monitor counts it (App Memory + Wired + Compressed) and is reported in
binary units, the way RAM is always counted. Disk is the boot volume in decimal units, the way Finder counts
it, and its free space includes what APFS would purge on demand, so it agrees with the number in System
Settings rather than sitting tens of gigabytes below it. Note that Activity Monitor's own headline "Memory
Used" runs above the three components it prints next to it; the figure here matches the components.

## Build

```sh
./install.sh
```

If you do not have a Developer ID signing certificate, use `SIGNING_IDENTITY="-" ./install.sh`. With this option, you may need to grant Accessibility permission again after rebuilding.

The script builds, installs to `/Applications`, and relaunches. Grant it Accessibility permission when macOS
asks: nothing works without it, and the menu bar item tells you whether the grant is in place.

[DEVELOPING.md](DEVELOPING.md) has the rest: why an everyday build is signed with the same Developer ID
identity as a release and what that has to do with the permission surviving rebuilds, why the copy at
`/Applications` is the one that should hold the permission, and how the thing is put together file by file.

## Licence

QuietJump is available under the [MIT license](LICENCE.md).

`PrivateApis.swift` declares symbols macOS exports but the SDK does not, and `Focus.swift` uses them in the
order that makes a switch stick. None of that is invented here, and none of it is anyone's to license: it is
the shape of Apple's own symbols and the layout of a record the WindowServer reads. Where each piece is
published:

| | |
|---|---|
| `GetProcessForPID` | the SDK's own `HIServices/Processes.h` (public, just deprecated and hidden from Swift) |
| The event type | `NX_LMOUSEDOWN` in IOKit's `IOLLEvent.h` |
| `CGSEventRecord` field names and layout | [CGSInternal](https://github.com/NUIKit/CGSInternal) (MIT) |
| The SkyLight and AX declarations, `kCPSUserGenerated`, the record's offsets, the three-call raise | [yabai](https://github.com/koekeishiya/yabai) (MIT) |

The two places this app departs from all of them (a 0x100 buffer rather than a 0xf8 one, and a click point
past the bottom-right rather than a fill of `0xff`) are measurements taken here, and each is explained where
it is made.
