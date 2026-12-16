import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Ui

// Named Workspaces: Omarchy's workspaces widget, plus names that you set
// from the bar and that last across logins. Derived from Omarchy's
// plugins/bar/widgets/Workspaces.qml (MIT, Copyright (c) David Heinemeier
// Hansson); see LICENSE.
BarWidget {
  id: root
  moduleName: "artbit.named-workspaces"

  // Every monitor has workspaces 1-10 of its own, which Hyprland numbers in a
  // block of ten per monitor: 1-10, 11-20, and so on (see
  // default/hypr/monitor-workspaces.lua). Each bar shows its own monitor's block,
  // numbered 1-10, and the one that monitor shows, whichever monitor has focus.
  readonly property int slots: 10

  readonly property var monitor: {
    var window = root.QsWindow.window
    var screen = window ? window.screen : null
    return screen ? Hyprland.monitorFor(screen) : Hyprland.focusedMonitor
  }
  readonly property string monitorName: root.monitor ? root.monitor.name : ""

  // --- Workspace names ----------------------------------------------------
  // Any rename Hyprland reports is saved to names.json, however it was made:
  // the right-click prompt, the rename IPC call, or a plain hyprctl dispatch.
  // Saved names go back whenever Hyprland forgets them: at startup, after a
  // config reload, and when it recreates a workspace it dropped for being
  // empty. Names are stored bare; the bar adds the workspace number.

  readonly property int maxNameLength: 40
  readonly property bool showNumber: root.setting("showNumber", true) !== false
  readonly property int maxLabelLength: Math.max(4, Number(root.setting("maxLabelLength", 24)) || 24)
  readonly property string renameScript: decodeURIComponent(Qt.resolvedUrl("rename.sh").toString().replace(/^file:\/\//, ""))
  readonly property string projectsScript: decodeURIComponent(Qt.resolvedUrl("projects.sh").toString().replace(/^file:\/\//, ""))

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  property var savedNames: ({})
  // Nothing is saved until the file has been read, so an early rename can't
  // replace every saved name with just itself.
  property bool namesLoaded: false

  // One bar per monitor runs this widget; only the first saves and restores.
  // Until Quickshell knows the monitors, none does: the catch-up below covers
  // anything renamed in the meantime.
  readonly property bool keeper: {
    var monitors = Hyprland.monitors.values
    return monitors.length > 0 && monitors[0].name === root.monitorName
  }
  onKeeperChanged: root.catchUp()

  // Renames made while this widget wasn't loaded (a shell restart, or the bar
  // reloading it after a shell.json change) were never reported to it. So once,
  // when it starts, it asks Hyprland for every name: a real name that differs
  // from the saved one is newer and is saved; a workspace back to its number
  // was forgotten by Hyprland and gets its saved name back.
  property bool caughtUp: false

  function catchUp() {
    if (root.caughtUp || !root.namesLoaded || !root.keeper || catchUpProc.running) return
    catchUpProc.running = true
  }

  function reconcile(text) {
    var workspaces
    try {
      workspaces = JSON.parse(text)
    } catch (e) {
      return
    }
    if (!Array.isArray(workspaces)) return
    root.caughtUp = true
    for (var i = 0; i < workspaces.length; i++) {
      var id = Number(workspaces[i].id)
      var name = String(workspaces[i].name)
      if (!(id > 0)) continue
      if (name !== String(id)) root.saveName(id, name)
      else root.restoreName(id, name)
    }
  }

  Process {
    id: catchUpProc
    command: ["hyprctl", "workspaces", "-j"]
    stdout: StdioCollector {
      onStreamFinished: root.reconcile(text)
    }
  }

  FileView {
    id: namesFile
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/artbit.named-workspaces/names.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      root.savedNames = root.parseNames(text())
      root.namesLoaded = true
      // The first read catches up with Hyprland; later ones are edits to the
      // file, which win.
      if (root.caughtUp) root.restoreNames()
      else root.catchUp()
    }
    onLoadFailed: {
      root.savedNames = ({})
      root.namesLoaded = true
      root.catchUp()
    }
  }

  // Only "<positive id>": "<non-empty string>" pairs survive a hand-edited file.
  function parseNames(text) {
    var clean = {}
    try {
      var parsed = JSON.parse(text || "{}")
      if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return clean
      for (var key in parsed) {
        var name = root.cleanName(parsed[key])
        if (/^[1-9][0-9]*$/.test(key) && name !== "") clean[key] = name
      }
    } catch (e) {}
    return clean
  }

  // One line, trimmed, at most maxNameLength characters (code points, so a
  // name is never cut inside an emoji or a multibyte letter).
  function cleanName(value) {
    if (typeof value !== "string") return ""
    var flat = value.replace(/[\r\n\t]+/g, " ").trim()
    return Array.from(flat).slice(0, root.maxNameLength).join("").trim()
  }

  function shorten(text) {
    var chars = Array.from(text)
    return chars.length <= root.maxLabelLength ? text : chars.slice(0, root.maxLabelLength - 1).join("").trim() + "…"
  }

  function saveName(id, name) {
    if (!root.keeper || !root.namesLoaded || id <= 0) return
    var key = String(id)
    var clean = name === key ? "" : root.cleanName(name)
    if ((root.savedNames[key] || "") === clean) return
    var next = Object.assign({}, root.savedNames)
    if (clean === "") delete next[key]
    else next[key] = clean
    root.savedNames = next
    namesFile.setText(JSON.stringify(next, null, 2) + "\n")
  }

  function luaString(value) {
    return "\"" + String(value).replace(/\\/g, "\\\\").replace(/"/g, "\\\"").replace(/[\r\n]/g, " ") + "\""
  }

  function restoreName(id, currentName) {
    if (!root.keeper) return
    var saved = root.savedNames[String(id)]
    if (typeof saved !== "string" || saved === "" || saved === currentName) return
    root.dispatch("hl.dsp.workspace.rename({ workspace = " + id + ", name = " + root.luaString(saved) + " })")
  }

  function restoreNames() {
    var values = Hyprland.workspaces.values
    for (var i = 0; i < values.length; i++) {
      if (values[i].id > 0) root.restoreName(values[i].id, values[i].name)
    }
  }

  function focusedWorkspaceId() {
    var focused = Hyprland.focusedMonitor
    return focused && focused.activeWorkspace ? focused.activeWorkspace.id : -1
  }

  function renameWorkspace(id) {
    if (!root.bar || id <= 0) return
    var prompt = strings.t("rename.prompt").arg(root.slotLabel(id))
    root.bar.run(Util.shellQuote(root.renameScript) + " --id " + id + " --prompt " + Util.shellQuote(prompt))
  }

  // The number the bar shows for a workspace: 1-9, and 0 for the tenth.
  function slotLabel(id) {
    var slot = root.slotOf(id)
    return slot === root.slots ? "0" : String(slot)
  }

  function label(id, name, shown) {
    var lead = shown ? root.modeGlyph(root.activeMode) : (root.showNumber ? root.slotLabel(id) : "")
    if (name === "" || root.vertical) return shown ? root.modeGlyph(root.activeMode) : root.slotLabel(id)
    var trimmed = root.shorten(name)
    return lead === "" ? trimmed : lead + " " + trimmed
  }

  ShellIpc {
    target: "artbit.named-workspaces"

    // Prompt for a new name for the focused workspace.
    function rename(): void { root.renameWorkspace(root.focusedWorkspaceId()) }
    // Put every saved name back.
    function restore(): void { root.restoreNames() }
    // Open the projects picker: load, save, update or delete a set of names.
    function projects(): void { root.openProjects() }
    // Save a name for a workspace Hyprland hasn't created yet; it gets the
    // name when it is. rename.sh calls this, since renaming one that doesn't
    // exist is refused and so never reported.
    function remember(id: int, name: string): void { root.rememberName(id, name) }
  }

  function openProjects() {
    if (root.bar) root.bar.run(Util.shellQuote(root.projectsScript))
  }

  // Whichever bar answers IPC passes the name to the one that keeps them.
  function rememberName(id, name) {
    var items = root.bar && typeof root.bar.moduleWidgets === "function" ? root.bar.moduleWidgets(root.moduleName) : [root]
    for (var i = 0; i < items.length; i++) {
      if (items[i] && items[i].keeper && typeof items[i].saveName === "function") items[i].saveName(id, name)
    }
  }
  // ------------------------------------------------------------------------

  // Connector -> block, from the file Hyprland keeps them in.
  property var blocks: ({})

  function readBlocks(text) {
    var next = {}
    var lines = String(text || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var fields = lines[i].split("\t")
      if (fields.length >= 3 && fields[1] !== "") next[fields[1]] = parseInt(fields[0], 10)
    }
    root.blocks = next
  }

  FileView {
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omarchy/monitor-workspaces"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.readBlocks(text())
    onLoadFailed: root.readBlocks("")
  }

  function blockOf(id) {
    return Math.floor((id - 1) / root.slots)
  }

  function slotOf(id) {
    return (id - 1) % root.slots + 1
  }

  function activeWorkspaceId() {
    return root.monitor && root.monitor.activeWorkspace ? root.monitor.activeWorkspace.id : -1
  }

  // Until Hyprland has written the file, the workspace a monitor shows is in
  // its own block.
  readonly property int block: {
    var block = root.blocks[root.monitorName]
    if (block !== undefined) return block
    var active = root.activeWorkspaceId()
    return active > 0 ? root.blockOf(active) : 0
  }

  function workspaceById(id) {
    var values = Hyprland.workspaces.values
    for (var i = 0; i < values.length; i++) {
      if (values[i].id === id) return values[i]
    }

    return null
  }

  // The first five of the monitor's own, and any of the rest that exist. After
  // them come workspaces that are only visiting: those of a monitor that is
  // unplugged, which had no room to join this one's.
  function workspaceIds() {
    var base = root.block * root.slots
    var ids = [base + 1, base + 2, base + 3, base + 4, base + 5]
    var guests = []
    var values = Hyprland.workspaces.values

    for (var i = 0; i < values.length; i++) {
      var id = values[i].id
      if (id <= 0) continue
      if (root.blockOf(id) === root.block) {
        if (ids.indexOf(id) === -1) ids.push(id)
      } else if (values[i].monitor && values[i].monitor.name === root.monitorName) {
        guests.push(id)
      }
    }

    ids.sort(function(left, right) { return left - right })
    guests.sort(function(left, right) { return left - right })
    return ids.concat(guests)
  }

  function dispatch(expression) {
    if (root.bar) root.bar.run("hyprctl dispatch " + Util.shellQuote(expression))
  }

  function focusWorkspace(id) {
    if (root.blockOf(id) === root.block) {
      root.dispatch("o.workspaces.focus(" + root.slotOf(id) + ", \"" + root.monitorName + "\")")
    } else {
      root.dispatch("hl.dsp.focus({ workspace = \"" + id + "\" })")
    }
  }

  // A wheel notch moves one entry along the row, and a touchpad adds up its
  // smaller deltas until they make a notch's worth.
  property real wheelAccumulator: 0

  function scrollWorkspaces(delta) {
    var wheel = Util.wheelSteps(root.wheelAccumulator, delta)
    root.wheelAccumulator = wheel.remainder
    if (wheel.steps === 0) return

    // Holds at either end rather than wrapping, so a touchpad swipe that runs
    // long stops on the last workspace.
    var ids = root.workspaceIds()
    var index = ids.indexOf(root.activeWorkspaceId())
    if (index === -1) return
    var target = ids[Util.clamp(index - wheel.steps, 0, ids.length - 1)]
    if (target !== ids[index]) root.focusWorkspace(target)
  }

  // The workspace each monitor shows carries its layout: a square tiles, a
  // circle scrolls, and a triangle floats. Clicking it cycles to the next one,
  // as Super + L does.
  property string activeMode: "dwindle"
  property bool modeStale: false

  function modeGlyph(mode) {
    if (mode === "scrolling") return "󰝥"
    if (mode === "floating") return "󰔶"
    return "󱓻"
  }

  // A layout only changes through the layout commands, which ask for a refresh,
  // or a config reload, so each workspace's mode is read once and cached rather
  // than running the script on every workspace switch.
  property var modeCache: ({})
  property int modeGeneration: 0
  property int modeProcWorkspace: -1
  property int modeProcGeneration: 0

  function showActiveMode() {
    var mode = root.modeCache[root.activeWorkspaceId()]
    if (mode !== undefined) root.activeMode = mode
    else readMode()
  }

  function readMode() {
    if (modeProc.running) {
      root.modeStale = true
      return
    }
    var id = root.activeWorkspaceId()
    if (id === -1) return
    root.modeProcWorkspace = id
    root.modeProcGeneration = root.modeGeneration
    modeProc.command = ["omarchy-hyprland-workspace-layout-current", String(id)]
    modeProc.running = true
  }

  function refresh() {
    root.modeCache = ({})
    root.modeGeneration++
    readMode()
  }

  // The layout commands act on the focused workspace, so a click on another
  // monitor's bar focuses that monitor first.
  function cycleLayout() {
    if (!root.bar) return
    var command = "omarchy-hyprland-workspace-layout-toggle"
    if (root.monitor && !root.monitor.focused) {
      command = "hyprctl dispatch " + Util.shellQuote("hl.dsp.focus({ monitor = \"" + root.monitorName + "\" })") + " >/dev/null && " + command
    }
    root.bar.run(command)
  }

  Component.onCompleted: refresh()
  onMonitorChanged: root.showActiveMode()

  Connections {
    target: root.monitor
    function onActiveWorkspaceChanged() { root.showActiveMode() }
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      var name = event ? String(event.name) : ""
      if (name === "configreloaded") {
        root.refresh()
        root.restoreNames()
      }
      // "id,name": a new workspace, which starts with its number for a name.
      if (name === "createworkspacev2") {
        var fields = String(event.data || "").split(",")
        var created = parseInt(fields[0], 10)
        if (created > 0) root.restoreName(created, fields.slice(1).join(","))
      }
      // "id,name": saved whatever made the rename. Back to the number forgets it.
      if (name === "renameworkspace") {
        var renamed = String(event.data || "").split(",")
        var renamedId = parseInt(renamed[0], 10)
        if (renamedId > 0) root.saveName(renamedId, renamed.slice(1).join(","))
      }
      // Quickshell credits every workspace switch to the focused monitor, as
      // the event doesn't say which one switched, and misses the workspace a
      // monitor falls back to when its own is moved away. Moving workspaces
      // between monitors switches the others, so ask Hyprland for the truth.
      // A workspace that changes number is only learned by asking too. Every
      // bar shares what Hyprland answers, so one asks after a plain switch.
      var switched = name === "workspacev2" && root.monitor !== null && root.monitor.focused
      if (switched || name === "moveworkspacev2" || name === "changeworkspaceid" || name === "renameworkspace") {
        Hyprland.refreshMonitors()
        Hyprland.refreshWorkspaces()
      }
    }
  }

  Process {
    id: modeProc
    stdout: StdioCollector {
      onStreamFinished: {
        var mode = text.trim()
        // A read that started before a refresh may predate the change.
        if (!mode || root.modeProcGeneration !== root.modeGeneration) return
        root.modeCache[root.modeProcWorkspace] = mode
        if (root.modeProcWorkspace === root.activeWorkspaceId()) root.activeMode = mode
      }
    }
    onExited: {
      if (!root.modeStale) return
      root.modeStale = false
      // Deferred: the process still reports running while it signals exit.
      Qt.callLater(root.showActiveMode)
    }
  }

  // Super + L and the default layout change the mode without a focus change,
  // so they ask every bar to read it again.
  ShellIpc {
    target: "omarchy.workspaces"

    function refresh(): void { root.broadcast("refresh") }
  }

  readonly property real trailingGap: root.vertical ? 0 : Style.spaceReal(1.5)

  implicitWidth: grid.implicitWidth + trailingGap
  implicitHeight: grid.implicitHeight

  GridLayout {
    id: grid
    anchors.fill: parent
    anchors.rightMargin: root.trailingGap
    columns: root.vertical ? 1 : root.workspaceIds().length
    columnSpacing: root.vertical ? 0 : Style.space(1)
    rowSpacing: root.vertical ? Style.space(2) : 0

    Repeater {
      model: root.workspaceIds()

      WidgetButton {
        required property int modelData

        readonly property var workspace: root.workspaceById(modelData)
        readonly property bool occupied: workspace !== null && workspace.toplevels.values.length > 0
        readonly property bool shown: root.monitor !== null && root.monitor.activeWorkspace !== null && root.monitor.activeWorkspace.id === modelData
        readonly property int slot: root.slotOf(modelData)
        readonly property bool firstGuest: root.blockOf(modelData) !== root.block && index > 0 && root.blockOf(root.workspaceIds()[index - 1]) === root.block
        required property int index

        // A gap sets visiting workspaces apart from the monitor's own.
        Layout.leftMargin: firstGuest && !root.vertical ? Style.space(6) : 0
        Layout.topMargin: firstGuest && root.vertical ? Style.space(6) : 0

        bar: root.bar
        // A workspace named in Hyprland (anything other than its own number)
        // shows that name; the vertical bar has no room, so it keeps numbers.
        // A workspace named in Hyprland (anything but its own number).
        readonly property string wsName: workspace !== null && workspace.name !== String(modelData) ? workspace.name : ""
        text: root.label(modelData, wsName, shown)
        tooltipText: wsName !== "" && Array.from(wsName).length > root.maxLabelLength ? wsName : ""
        opacity: occupied || shown ? 1 : 0.5
        horizontalMargin: 6
        verticalPadding: 6
        fixedWidth: root.vertical ? root.barSize : (wsName !== "" ? -1 : Style.space(20))
        fixedHeight: root.barSize
        onPressed: function(button) {
          if (button === Qt.RightButton) root.renameWorkspace(modelData)
          else if (button === Qt.MiddleButton) root.openProjects()
          else if (shown) root.cycleLayout()
          else root.focusWorkspace(modelData)
        }
        onWheelMoved: function(delta) { root.scrollWorkspaces(delta) }
      }
    }
  }
}
