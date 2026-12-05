# Thunderclock

Omarchy's clock and calendar popup, with Thunderbird's events showing through.
A clone of the built-in `omarchy.clock` bar widget, so everything the stock
clock does still works: label formats, week numbers, the year bar, keyboard
navigation.

## Install

```bash
omarchy plugin add https://github.com/WeaselBiggs/omarchy-thunderclock.git --enable
```

Plugins land disabled by default so you can read the code first; `--enable`
skips that. Because Thunderclock declares itself a clone of `omarchy.clock`,
enabling it takes the stock clock's place in the bar (position and settings
carried over) and disabling or removing it hands the slot back. Needs
Thunderbird with at least one calendar, plus `python3` and `inotify-tools`,
both of which Omarchy ships.

## What it adds

- Every day in the calendar popup that has a Thunderbird event carries a dot.
- Hovering a dotted day lists the events (time, title; calendar name when
  more than one calendar is enabled).
- The bar label shows a small dot when today has an event. `barDotLookahead`
  widens that to the next N days.
- A footer under the month grid says how many events the month on screen
  holds and when Thunderbird last synced. Clicking it opens Thunderbird's
  calendar tab (`thunderbird -calendar`, which remotes to a running instance).

## How it works

`bin/collect` (Python, standard library only) finds the default profile via
`~/.thunderbird/profiles.ini`, snapshots `calendar-data/cache.sqlite` (offline
cache of CalDAV/ICS calendars) and `local.sqlite` (local calendars) together
with their WAL files, expands recurring events inside a window around today,
skips disabled calendars and cancelled events, and writes
`~/.local/state/omarchy/thunderbird-calendar/events.json`.

`Calendar.qml` runs the collector every `refreshIntervalSec` seconds and
whenever `inotifywait` sees Thunderbird write to `calendar-data/`, then
watches the JSON record. `BarWidget.qml` owns it and hands it to `Panel.qml`.

Recurrence: if `python-dateutil` is installed its RRULE parser is used
(`omarchy pkg add python-dateutil`). Otherwise the built-in expander covers
DAILY/WEEKLY/MONTHLY/YEARLY with INTERVAL, COUNT, UNTIL, a plain BYDAY list,
plus RDATE/EXDATE and modified single occurrences.

Caveat: the cache only updates while Thunderbird is running (CalDAV refresh
is every 30 minutes by default), so the dots are as fresh as the last sync.

## Settings (shell.json, on the `dan.thunderclock` entry)

| key | default | meaning |
|-----|---------|---------|
| `barDot` | `true` | dot on the bar label when an event is coming up |
| `barDotLookahead` | `0` | days beyond today the bar dot looks at |
| `dayTooltips` | `true` | hover a dotted day to list its events |
| `refreshIntervalSec` | `300` | fallback poll of the Thunderbird databases |
| `daysBack` / `daysAhead` | `90` / `400` | window of events loaded |

Force a re-read: `omarchy-shell omarchy.clock refreshCalendar` (calls to the
stock id are routed to the clone).

## Compatibility

Tracks the stock clock shipped with Omarchy 4.6.0. Upstream changes folded in
so far:

- 4.0.3 moved third-party bar widgets behind a bar facade whose
  `centerHoverRevealSuppressed` property is read-only; the panel calls the
  bar's `setCenterHoverRevealSuppressed()` the way the stock clock does, with
  the direct assignment kept as a fallback for older shells. Before that the
  popup could not be dismissed: closing threw a `TypeError` before the panel
  was hidden.
- 4.0.6 qualifies the shell's `Color` singleton as `Commons.Color` so it no
  longer collides with Qt 6.12's palette type, walks the month grid in UTC so
  zones that start DST at midnight never repeat a day, and anchors the viewed
  month at local noon. Thunderclock's own additions follow the same
  qualification.
- 4.6.0 replaces `SystemClock` with the stock `WallClock.qml` (shipped here
  too), which re-reads the time after suspend through a `resync` IPC call,
  formats dates in the Omarchy language, and stops the label shrinking on
  click. The bar tooltip falls back to the stock "toggle format" hint when no
  event is coming up.

To re-sync after an Omarchy update: extract the previous release's
`usr/share/omarchy/shell/plugins/panels/clock/` from the package in
`/var/cache/pacman/pkg/` as the merge base, use the newly installed copy as
"theirs", and run `git merge-file` per file against this repo. If the popup
breaks, check `journalctl --user -t quickshell` for errors naming `Panel.qml`.

## License

MIT.

## Related plugins

More of the same for the Omarchy shell, each installed with `omarchy plugin add <url> --enable`:

- [omarchy-dock](https://github.com/WeaselBiggs/omarchy-dock) — the stock dock with an accent line under each icon whose app has a window open.
- [omarchy-vapour](https://github.com/WeaselBiggs/omarchy-vapour) — playtime for Steam, Battle.net and anything else that opens a window, in the bar.
- [omarchy-thermals](https://github.com/WeaselBiggs/omarchy-thermals) — system temperatures and fans from hwmon, with a panel listing every probe.
