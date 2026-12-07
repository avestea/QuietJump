# Measurements

What the app costs at rest and under use, measured twice: once before it was signed, and once after it
was signed with a Developer ID certificate, built against the hardened runtime and notarized. Those
three change page protections, library validation and first-launch checks, so the run was worth
repeating rather than assuming.

**Signing changed nothing that can be measured.** Idle is still not one CPU tick in two minutes, the
graphics pool is still the same 96 MB in the same 24 slabs, and the heap still does not move when the
panel opens. The one figure that moved is CPU under load, by about 6 ms a cycle, and the panel had a
fourth row in the second run that it did not have in the first.

The second run also answers the question the first one left open, which is what the panel costs
WindowServer rather than the app. It is about five times what it costs the app.

## What was measured

| | before | after |
| --- | --- | --- |
| Date | 2026-09-06 | 2026-09-08 |
| Binary | `/Applications/QuietJump.app`, 1.0, built 19:31 | same path, 1.0, built 13:25 |
| Signature | `QuietJump Local Signing`, no team identifier | `Developer ID Application` |
| Runtime | `flags=0x0(none)` | `flags=0x10000(runtime)`, Runtime Version 26.5.0 |
| Notarisation | none | ticket stapled |
| `spctl -a` | rejected | `accepted`, `source=Notarized Developer ID` |
| Machine | Apple M4 Pro, 12 cores | same |
| OS | macOS 26.6.2 (25G83) | same |
| Process | PID 36548, ~4 min uptime at the first sample | PID 4318, ~4 min uptime at the first sample |
| Panel | 540 by 206 points, 3 rows | 660 by 256 points, 4 rows |
| Sampler | `ps -o rss,time` plus `vmmap --summary`, every 5s of sleep plus ~0.6s for `vmmap`, so ~5.6s apart | same |

CPU is read as the process's cumulative CPU time, so a percentage is a difference between two samples
divided by the wall time between them. Nothing is lost between samples the way an instantaneous `%CPU`
reading would lose it. Percentages are of one core: divide by 12 for a share of the machine.

The uptime row matters more than it looks. The first attempt at the signed run was taken against a
process that had been up for 53 minutes and in use, and it idled at 34.0 MB rather than 24 MB. That is
not a cost of signing, it is icon and title caches that an hour of use had warmed, and reading it as a
signing cost would have been the easiest wrong conclusion available. The run reported here was taken
against a process relaunched and brought to the same ~4 minutes of uptime the first run had, with the
panel opened a few times first so that its graphics pool had been allocated once, which is the state
the 2026-09-06 process was in.

## Signing changed nothing

| | before | after | |
| --- | --- | --- | --- |
| Idle CPU | 0.00%, zero ticks | 0.00%, zero ticks | unchanged |
| Idle footprint | 24.2 MB, flat | 24.3 MB, flat | unchanged |
| Idle RSS | 65.5 MB, flat | 68.8 MB, flat | +3.3 MB |
| Driven CPU | 2.07% of one core | 2.39% and 2.38% of one core | +0.3 points |
| Per interaction cycle | ~43 ms | ~49 ms | +6 ms |
| Footprint, panel open | 123.5 to 126.7 MB | 124.9 to 133.3 MB | +2 to 7 MB |
| Peak footprint | 129.2 MB | 133.3 MB, rising to 137.4 MB | +8 MB |
| Settle CPU | zero ticks | zero ticks | unchanged |
| Settle footprint | 23.2 MB, flat | 24.5 MB, flat | +1.3 MB |
| Graphics dirty on open | +96.0 MB, 24 regions of 4096K | +96.0 MB, 24 regions of 4096K | identical |
| Malloc dirty, closed to open | no change | no change | unchanged |

Everything that moved moved by an amount the fourth row accounts for, and nothing that would show a
hardened-runtime cost moved at all. The graphics figure is the strongest of these: 24 slabs of exactly
4096K before and 24 slabs of exactly 4096K after, which is the same allocator making the same decision
and not a number that would survive a coincidence.

The driven CPU is the only line worth arguing about. Six milliseconds a cycle on a panel with a third
more rows to draw is consistent with the extra row and nothing else, but the two runs cannot be made to
agree on window count without closing the user's windows, so this is the one row where the confound is
real rather than dismissed. It is worth noting that it is 6 ms in the direction of more work to do, on
a cycle that opens a panel and walks it.

## Idle, 2 minutes, 22 samples

| | value |
| --- | --- |
| CPU | 0.53s cumulative at the first sample, 0.53s at the last. **0.00%**, not one tick |
| RSS | 68.8 MB, identical in all 22 samples |
| Physical footprint | 24.3 MB, identical in samples 2 to 22 |

The first sample reads 26.2 MB, which is the tail of the panel that was opened a moment earlier to read
its frame for the click point. Every sample after it is byte for byte the same. No timer, observer or
polling loop woke the process.

A second idle window was recorded later, after the driven run, to give WindowServer a clean baseline.
It is the same: 0.01s of CPU across 117 seconds, footprint flat at 24.5 MB.

## Driven, 2 minutes, 57 cycles

Input was posted with `CGEventPost` rather than typed, so the mix is exact: 57 panel opens, about 115
Tab presses, 11 row clicks, plus filter typing, backspace, four-way arrow navigation and Escape.
Roughly one interaction every two seconds. The five cycle shapes rotate: plain Opt-Tab switch; a
two-Tab walk then switch; open, type `sa`, backspace, Escape; open, four arrow moves, Escape; open and
click the second row.

The run was done twice, back to back, because the WindowServer figure needed a repeat and the app's own
figure came along with it.

| | run A | run B |
| --- | --- | --- |
| CPU | 0.53s to 3.33s, **2.80s over 117s = 2.39% of one core** | 3.38s to 6.17s, **2.79s over 117s = 2.38%** |
| CPU, share of the machine | 0.20% | 0.20% |
| CPU per 5s window | 1.67% to 3.20% | 1.80% to 3.20% |
| CPU per interaction cycle | ~49 ms | ~49 ms |
| RSS | 68.8 MB to 70.6 MB | 69.6 MB to 70.8 MB |
| Footprint, panel closed | 24.3 to 33.7 MB | 24.6 to 33.8 MB |
| Footprint, panel on screen | 125.0 to 133.3 MB | 124.9 to 129.9 MB |
| Peak footprint | 133.3 MB rising to 137.4 MB | 137.4 MB, unchanged |

Two runs of 57 cycles agreeing to 0.01s of CPU is the reason the 6 ms difference against the unsigned
build can be read as a real difference rather than as noise. The peak advanced by 4 MB during run A and
then did not move again through run B, the hold run or anything after, so it is a ceiling being found
once rather than a leak.

## Settle, 45 seconds after driving

| | value |
| --- | --- |
| CPU | 3.37s at every sample. Back to zero ticks immediately |
| RSS | 69.6 MB, flat |
| Physical footprint | **24.5 MB**, flat, against the 24.3 MB it idled at before the run |

## What the panel costs WindowServer

This is the figure the first run was missing. Compositing a large translucent panel is WindowServer's
work and is charged to WindowServer, so the app's own CPU time is an underestimate of what showing the
panel costs the machine by an amount that measuring the app cannot see.

`vmmap` cannot read another user's process without root, so only WindowServer's `cpu_time_s` column
means anything here. The memory columns record zero and should be ignored.

| what the screen was doing | WindowServer | the app |
| --- | --- | --- |
| still, nothing moving | 0.55s over 117s = **0.47%** of one core | 0.01% |
| panel held on screen for a minute | 4.42s over 56s = **7.89%** | 1.55% |
| the full driven mix, run A | 17.00s over 116s = **14.66%** | 2.39% |
| the full driven mix, run B | 17.43s over 116s = **15.03%** | 2.38% |

Read against the still-screen baseline, holding the panel up costs WindowServer 7.4% of a core while
the app spends 1.6%, so the app's own number is about a fifth of the true cost. The driven mix costs
WindowServer 14.6% of a core against the app's 2.4%, which is a sixth, but that figure is not purely
the panel: the driven mix switches windows, and raising another application's window makes WindowServer
redraw that window too. The hold figure is the cleaner one for what the panel itself costs, and the
driven figure is the more honest one for what a session of switching costs, since raising the window is
the point of the app rather than an artefact of measuring it.

### The baseline this nearly got wrong

The first two WindowServer idle windows recorded 7.43% and 7.06% of a core, and the third recorded
0.47%. The first two are wrong, and they were wrong in a way that would have quietly cancelled most of
the result: subtracting a 7% baseline from a 15% driven figure gives 8 points instead of 14.

Nothing about the app changed between them. What changed is that the terminal driving the measurement
was frontmost for the first two, with an animation running in it, and had been left behind another
window by the time of the third. WindowServer composites for every process on the machine, and an
occluded animation costs it nothing while a visible one costs it 7% of a core.

That is the caveat the procedure below already carries, which is that the subtraction is only honest if
the screen is still for both halves of it. It is repeated here because it is not a small correction,
and because "the screen is still" turns out to mean something stricter than "nobody is touching the
machine": it means nothing is animating anywhere it can be seen, including in the window the
measurement is being run from.

## Where the panel's 100 MB is

Two full `vmmap` captures of the signed process, panel closed and then panel open. The panel closes
itself after about a second and a half even with Option still held, so it was kept up by re-posting Tab
every 400 ms for the length of the capture.

Dirty memory by region type. Only the rows that move are listed; every other row is identical in the
two captures.

| region type | closed | open | delta | regions |
| --- | --- | --- | --- | --- |
| owned unmapped (graphics) | 0.8 MB | 96.8 MB | **+96.0 MB** | 11 to 35 |
| IOSurface | 4.0 MB | 7.6 MB | +3.7 MB | 3 to 4 |
| IOAccelerator (graphics) | 3.4 MB | 5.9 MB | +2.5 MB | 31 to 31 |
| owned unmapped | 0.0 MB | 1.9 MB | +1.9 MB | 15 to 15 |
| Stack | 0.3 MB | 0.4 MB | +0.2 MB | 4 to 7 |
| **total dirty, all types** | **24.8 MB** | **129.0 MB** | **+104.2 MB** | |

`vmmap` reported a footprint of 24.8 MB for the closed capture, which matches its dirty total exactly,
and 132.7 MB for the open one against a dirty total of 129.0 MB. The footprint line and the region
table are computed at different points in a `vmmap` run, and the open capture was taken against a panel
being redrawn every 400 ms, so the two are 3.7 MB apart rather than equal. The unsigned run's two
captures matched to 0.1 MB because nothing was moving in either.

The 96 MB is 24 regions of exactly 4096K, which is what the unsigned build did as well. Closed, the
process holds 11 graphics regions and all of them are small change (1024K, 272K, 160K, 144K, 80K, 32K,
five of 16K); opening the panel adds those 24 four-megabyte regions to that line and nothing else, and
closing it gives all 24 back.

Slabs of one identical size are an allocator's pool rather than surfaces measured to fit the window,
and the panel's own frame settles it: 660 by 256 points, which is a 1320 by 512 backing store at 2x,
about 2.6 MB. The pool is nearly forty times the window it is drawing. That is the same thing the row
count says from the other direction, that four rows cost what thirty do. The unsigned build drew a
540 by 206 panel out of the same 96 MB, which says it again from a third.

The heap does not move. Malloc dirty is 10.9 MB in both captures, `QuartzCore`'s own zone is 528K in
both, and the whole difference in the malloc tables is 297 more live allocations holding about 45K.
Nothing that opens the panel is written in Swift. The unsigned run found 298.

### The control: blur and shadow off

Since the figure is the one people ask about, it is worth having the negative result written down
rather than reasoned about. This was measured on the unsigned build and has not been repeated, because
the graphics pool came out identical after signing and there is no mechanism by which the hardened
runtime would change what the answer is.

A build with the panel's visual effect turned off as far as the app can turn it off
(`blendingMode = .withinWindow`, `state = .inactive`, `isOpaque = true`, `hasShadow = false`) was
installed and measured the same way:

| build | graphics dirty | footprint, panel open |
| --- | --- | --- |
| as shipped | 96.7 MB | 125.7 MB |
| blur off, shadow off, opaque | 100.7 MB | 129.3 MB |

It goes up by 4 MB, which is noise, and certainly not a saving. The blur blends `.behindWindow`, so the
backdrop is sampled and composited in WindowServer's address space; this process only ever owned the
backing stores and the render pool, and it owns those for a flat window of that size too. There is no
setting to add here, because there is nothing on the other side of it.

## What these numbers do not say

The WindowServer figures above are a share of one core measured on an otherwise still screen, and a
real machine is not still. Anything animating anywhere visible lands in that number, so the honest
reading of "the panel costs WindowServer 7.4% of a core" is that it costs that much more than an idle
screen, not that a machine showing the panel is 7.4% busier than one being used.

RSS keeps about 1 MB after use and the footprint keeps 0.2 MB. The difference is the icon and title
caches warming up on pages that stay resident but are clean and reclaimable. The footprint is the
figure to compare, and the 53-minute process described in "What was measured" is what happens to RSS
when the warming carries on for an hour.

Sampling every ~5.6s catches the footprint wherever it happens to be, which is why that column reads as
two clusters rather than a curve. It is not a time series of anything continuous.

The panel had three rows in the first run and four in the second, because the machine had a different
set of windows open on the two days. Everything structural came out identical anyway, but the CPU and
peak-footprint rows carry that difference and cannot be cleanly separated from it.

## Repeating it

```sh
PID=$(pgrep -x QuietJump)
WS=$(pgrep -x WindowServer)

# Idle. Do not touch the machine for two minutes, and make sure nothing is animating anywhere it can
# be seen, including in this terminal: see "The baseline this nearly got wrong" above.
Tools/Sample.sh "$WS" 120 5 ws-idle.csv & Tools/Sample.sh "$PID" 120 5 idle.csv; wait

# Driven. This takes over the keyboard and moves focus between windows for two minutes.
# The two numbers are a screen point inside the panel, for the click cycle: read them from the panel's
# own frame rather than reusing these, since it is sized to the window list.
xcrun swiftc -O -o /tmp/drive Tools/DriveSwitcher.swift
Tools/Sample.sh "$WS" 120 5 ws-drive.csv & Tools/Sample.sh "$PID" 120 5 drive.csv \
  & /tmp/drive 118 900 592 > drive.log; wait

# Settle.
Tools/Sample.sh "$PID" 45 5 settle.csv

# The panel held on screen and nothing else, which is the cleaner WindowServer figure: the driven run
# above also charges WindowServer for raising the windows it switches to.
xcrun swiftc -O -o /tmp/hold Tools/HoldPanel.swift
Tools/Sample.sh "$WS" 60 5 ws-hold.csv & Tools/Sample.sh "$PID" 60 5 hold.csv & /tmp/hold 62; wait
```

Compare a process to a process of the same age. Relaunch, open the panel a few times so its graphics
pool has been allocated once, then let it sit until it is about four minutes old, which is the state
both runs above were sampled in.

Only the `cpu_time_s` column of the `ws-` files means anything, since `vmmap` cannot read another
user's process without root and the memory columns record zero. Read it the way the app's is read
(cumulative time at the last sample minus the first, over the wall time between them), and then driven
minus idle is the share the switcher caused.

The region breakdown, which needs the panel held open for longer than a full `vmmap` takes:

```sh
vmmap "$PID" > closed.txt
(sleep 1; vmmap "$PID" > open.txt) & /tmp/hold 8; wait

# The graphics line from each summary table, then the sizes of the regions behind the open one.
for f in closed.txt open.txt; do printf '%-11s' "$f"; grep "owned unmapped (graphics)" "$f" | tail -1; done
grep "owned unmapped (graphics)" open.txt | grep -o '\[ *[0-9.]*[KMG]' | tr -d '[ ' | sort | uniq -c | sort -rn
```

The panel's frame, for the click point. The list sits at the bottom of the panel with 18pt below it,
rows are 44pt on a 50pt stride, so the second row's centre is 72pt above the panel's bottom edge:

```sh
osascript -e 'tell application "System Events"
  key down option
  key code 48
  delay 0.6
  tell process "QuietJump" to set f to {position, size} of window 1
  key code 53
  key up option
  return f
end tell'
```

Checking that what is running is what is meant to be running:

```sh
spctl -a -vvv /Applications/QuietJump.app     # accepted, source=Notarized Developer ID
codesign -dvvv /Applications/QuietJump.app    # flags=0x10000(runtime), Notarization Ticket=stapled
```

## Raw samples

`t_s` is seconds since the first sample, `cpu_time_s` is cumulative process CPU time, the rest are
kilobytes.

### Signed, hardened and notarised, 2026-09-08

Idle:

```
t_s,cpu_time_s,rss_kb,footprint_kb,peak_kb
0,0.53,70480,26829,136499
5,0.53,70480,24883,136499
11,0.53,70480,24883,136499
16,0.53,70480,24883,136499
22,0.53,70480,24883,136499
27,0.53,70480,24883,136499
33,0.53,70480,24883,136499
38,0.53,70480,24883,136499
44,0.53,70480,24883,136499
50,0.53,70480,24883,136499
55,0.53,70480,24883,136499
61,0.53,70480,24883,136499
66,0.53,70480,24883,136499
72,0.53,70480,24883,136499
77,0.53,70480,24883,136499
83,0.53,70480,24883,136499
88,0.53,70480,24883,136499
94,0.53,70480,24883,136499
99,0.53,70480,24883,136499
105,0.53,70480,24883,136499
110,0.53,70480,24883,136499
116,0.53,70480,24883,136499
```

Driven, run A:

```
t_s,cpu_time_s,rss_kb,footprint_kb,peak_kb
0,0.53,70480,24883,136499
6,0.67,71168,34509,136499
11,0.82,71040,128000,140493
17,0.94,71360,128307,140493
22,1.05,71136,128205,140493
28,1.22,71456,136499,140493
33,1.31,71120,128000,140493
39,1.50,71504,128819,140493
44,1.61,71280,131789,140493
50,1.76,71568,128717,140493
56,1.86,71264,128102,140493
61,2.02,71696,27648,140493
67,2.12,71312,29594,140493
72,2.26,71808,128102,140698
78,2.38,72320,130662,140698
83,2.51,71360,128000,140698
89,2.66,71696,132915,140698
95,2.78,71376,27238,140698
100,2.94,71600,34406,140698
106,3.08,71600,128102,140698
111,3.21,71888,32154,140698
117,3.33,71664,128000,140698
```

Settle:

```
t_s,cpu_time_s,rss_kb,footprint_kb,peak_kb
0,3.37,71296,25088,140698
5,3.37,71296,25088,140698
11,3.37,71296,25088,140698
16,3.37,71296,25088,140698
22,3.37,71296,25088,140698
27,3.37,71296,25088,140698
33,3.37,71296,25088,140698
38,3.37,71296,25088,140698
44,3.37,71296,25088,140698
```

WindowServer, first and last sample of each window, since only the difference is used:

```
window                       t_s   cpu_time_s
idle, terminal frontmost       0       226.73     discarded, see the caveat above
                             116       235.35
idle, still screen             0       302.61
                             117       303.16
driven A                       0       284.82
                             116       301.82
driven B                       0       303.28
                             116       320.71
panel held                     0       323.01
                              56       327.43
```

### Locally signed, before the hardened runtime, 2026-09-06

Idle:

```
t_s,cpu_time_s,rss_kb,footprint_kb,peak_kb
0,0.41,67040,24781,132301
6,0.41,67040,24781,132301
11,0.41,67040,24781,132301
17,0.41,67040,24781,132301
22,0.41,67040,24781,132301
28,0.41,67040,24781,132301
34,0.41,67040,24781,132301
39,0.41,67040,24781,132301
45,0.41,67040,24781,132301
50,0.41,67040,24781,132301
56,0.41,67040,24781,132301
62,0.41,67040,24781,132301
67,0.41,67040,24781,132301
73,0.41,67040,24781,132301
78,0.41,67040,24781,132301
84,0.41,67040,24781,132301
90,0.41,67040,24781,132301
95,0.41,67040,24781,132301
101,0.41,67040,24781,132301
106,0.41,67040,24781,132301
112,0.41,67040,24781,132301
118,0.41,67040,24781,132301
```

Driven:

```
t_s,cpu_time_s,rss_kb,footprint_kb,peak_kb
0,0.58,67072,26317,132301
6,0.69,67632,31027,132301
11,0.81,67376,126464,132301
17,0.94,67776,126669,132301
22,1.03,67536,25600,132301
28,1.18,67968,129331,132301
34,1.28,70496,129126,132301
39,1.42,70912,127181,132301
45,1.52,70640,126771,132301
50,1.65,71152,26112,132301
56,1.74,70752,28160,132301
62,1.87,70992,126976,132301
67,1.97,71488,128614,132301
73,2.08,70704,126669,132301
79,2.22,71056,129536,132301
84,2.32,70832,25805,132301
90,2.44,71056,31130,132301
95,2.57,70912,126874,132301
101,2.68,71184,129741,132301
107,2.79,70880,126771,132301
112,2.93,71440,129536,132301
118,3.02,70992,126771,132301
```

Settle:

```
t_s,cpu_time_s,rss_kb,footprint_kb,peak_kb
0,3.03,70720,23757,132301
6,3.03,70720,23757,132301
11,3.03,70720,23757,132301
17,3.03,70720,23757,132301
23,3.03,70720,23757,132301
28,3.03,70720,23757,132301
34,3.03,70720,23757,132301
39,3.03,70720,23757,132301
45,3.03,70720,23757,132301
```
