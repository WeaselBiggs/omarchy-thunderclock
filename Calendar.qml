import QtQuick
import Quickshell
import Quickshell.Io

// The Thunderbird side of the clock. All extraction lives in bin/collect,
// which snapshots Thunderbird's calendar databases and writes one JSON record
// of day -> events to the state directory. This item runs the collector on a
// timer, re-runs it the moment Thunderbird writes to its calendar-data folder,
// and keeps the parsed record for BarWidget.qml and Panel.qml to read.
Item {
  id: root
  visible: false

  property var settings: ({})

  readonly property string home: Quickshell.env("HOME") || ""
  readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || home + "/.local/state") + "/omarchy/thunderbird-calendar"
  readonly property string recordPath: stateDir + "/events.json"
  readonly property string collectorPath: String(Qt.resolvedUrl("bin/collect")).replace(/^file:\/\//, "")

  // ---------------------------------------------------------------- record

  property var record: null
  property string collectorError: ""

  readonly property var days: record && record.days && typeof record.days === "object" ? record.days : ({})
  readonly property var calendars: record && Array.isArray(record.calendars) ? record.calendars : []
  readonly property int eventCount: record ? numberValue(record.eventCount) : 0
  readonly property double updatedAtMs: record ? Number(record.updatedAtMs || 0) : 0
  readonly property string calendarDataDir: record ? String(record.calendarDataDir || "") : ""
  readonly property string errorText: record && String(record.error || "") !== "" ? String(record.error) : collectorError
  readonly property bool available: !!record && errorText === ""

  FileView {
    id: recordFile
    path: root.recordPath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.parse(text())
    onLoadFailed: root.record = null
  }

  function parse(content) {
    try {
      var parsed = JSON.parse(String(content || ""))
      root.record = parsed && typeof parsed === "object" ? parsed : null
    } catch (e) {
      console.warn("thunderbird-calendar", "Ignoring bad record", root.recordPath, e)
      root.record = null
    }
  }

  // --------------------------------------------------------------- queries

  function eventsFor(key) {
    var list = days[String(key)]
    return Array.isArray(list) ? list : []
  }

  function hasEvents(key) {
    return eventsFor(key).length > 0
  }

  // Days with at least one event between `fromKey` and `fromKey + lookahead`
  // (inclusive). Keys are "yyyy-MM-dd", so string comparison is date order.
  function hasEventsWithin(fromDate, lookahead) {
    for (var i = 0; i <= Math.max(0, lookahead); i++) {
      var d = new Date(fromDate.getFullYear(), fromDate.getMonth(), fromDate.getDate() + i)
      if (hasEvents(keyFor(d))) return true
    }
    return false
  }

  function keyFor(date) {
    var m = date.getMonth() + 1
    var d = date.getDate()
    return date.getFullYear() + "-" + (m < 10 ? "0" : "") + m + "-" + (d < 10 ? "0" : "") + d
  }

  // How many events fall inside a given month of the loaded window.
  function countInMonth(year, month) {
    var m = month + 1
    var prefix = year + "-" + (m < 10 ? "0" : "") + m + "-"
    var total = 0
    for (var key in days)
      if (key.indexOf(prefix) === 0 && Array.isArray(days[key])) total += days[key].length
    return total
  }

  // One line per event: time (or "all day") then the title. The calendar
  // name is only appended when more than one calendar is in play.
  function tooltipFor(key, heading) {
    var list = eventsFor(key)
    if (list.length === 0) return ""
    var lines = heading ? [heading] : []
    for (var i = 0; i < list.length; i++) {
      var item = list[i]
      var line = item.allDay ? "All day" : String(item.time || "")
      line = (line !== "" ? line + "  " : "") + String(item.title || "")
      if (calendars.length > 1 && item.calendar) line += "  ·  " + item.calendar
      lines.push(line)
    }
    return lines.join("\n")
  }

  function formatAgo(thenMs, nowMs) {
    var seconds = Math.max(0, Math.round((nowMs - thenMs) / 1000))
    if (seconds < 60) return "just now"
    var minutes = Math.round(seconds / 60)
    if (minutes < 60) return minutes + "m ago"
    var hours = Math.round(minutes / 60)
    if (hours < 48) return hours + "h ago"
    return Math.round(hours / 24) + "d ago"
  }

  // --------------------------------------------------------------- refresh

  readonly property int refreshIntervalSec: Math.max(60, numberValue(setting("refreshIntervalSec", 300)))
  property bool refreshQueued: false

  Timer {
    interval: root.refreshIntervalSec * 1000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  Process {
    id: collector
    running: false
    onExited: function(exitCode) {
      if (exitCode !== 0) root.collectorError = "Collector exited with status " + exitCode
      recordFile.reload()
      if (root.refreshQueued) {
        root.refreshQueued = false
        root.refresh()
      }
    }

    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var message = text.trim()
        if (message !== "") console.warn("thunderbird-calendar", message)
      }
    }
  }

  function collectorCommand() {
    return [
      root.collectorPath,
      "--days-back", String(Math.max(0, numberValue(setting("daysBack", 90)))),
      "--days-ahead", String(Math.max(1, numberValue(setting("daysAhead", 400))))
    ]
  }

  function refresh() {
    if (collector.running) {
      refreshQueued = true
      return
    }
    collectorError = ""
    collector.command = collectorCommand()
    collector.running = true
  }

  onSettingsChanged: refresh()

  // Thunderbird syncs on its own schedule (every 30 minutes for a CalDAV
  // calendar by default). Watching its calendar-data folder means the dots
  // follow a sync within seconds instead of waiting for the next timer tick.
  // The folder path comes from the collector's record, so nothing about the
  // profile layout is duplicated here.
  Process {
    id: watcher
    running: root.calendarDataDir !== ""
    command: [
      "inotifywait", "-m", "-q",
      "-e", "close_write,modify,moved_to,create",
      "--format", "%f",
      root.calendarDataDir
    ]
    stdout: SplitParser {
      onRead: function(name) {
        if (/\.sqlite(-wal)?$/.test(String(name).trim())) debounce.restart()
      }
    }
    onExited: watcherRestart.restart()
  }

  // Thunderbird writes in bursts; wait for it to go quiet before reading.
  Timer {
    id: debounce
    interval: 4000
    repeat: false
    onTriggered: root.refresh()
  }

  Timer {
    id: watcherRestart
    interval: 15000
    repeat: false
    onTriggered: if (root.calendarDataDir !== "") watcher.running = true
  }

  // ---------------------------------------------------------------- actions

  function thunderbirdCommand() {
    return "uwsm-app -- thunderbird -calendar"
  }

  // ---------------------------------------------------------------- helpers

  function setting(name, fallback) {
    var value = settings ? settings[name] : undefined
    return value === undefined || value === null ? fallback : value
  }

  function numberValue(value) {
    var n = Number(value || 0)
    return isFinite(n) ? Math.round(n) : 0
  }
}
