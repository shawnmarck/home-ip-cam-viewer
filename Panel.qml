import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Ui

// Frigate cameras: bar icon + Omarchy panel + optional mpv popout or
// bar-docked notch. Backend: bin/frigate-cam (Frigate HTTP API + go2rtc
// RTSP). No camera credentials in this process — streams go through go2rtc
// on the NVR host.
//
// Idle: polls Frigate /api/events (MQTT often disabled). Live decode only
// while the panel is open, a popout window is running, or the dock is up.
// Pin keeps the dropdown open; Popout detaches to mpv; Dock hangs a mini
// live view from the bar. Opening dock or popout closes the panel.
Panel {
  id: root

  moduleName: "shawnmarck.frigate-cameras"
  ipcTarget: "shawnmarck.frigate-cameras"

  readonly property string iconCamera: "\uf03d"

  readonly property string script:
    Qt.resolvedUrl("bin/frigate-cam").toString().replace(/^file:\/\//, "")

  readonly property string host: setting("host", "192.168.1.1")
  readonly property int port: setting("port", 8971)
  readonly property string scheme: setting("scheme", "http")
  readonly property int rtspPort: setting("rtspPort", 8554)
  readonly property int go2rtcPort: setting("go2rtcPort", 1984)
  readonly property int archiveKeep: setting("archiveKeep", 60)
  readonly property int pollMs: setting("pollMs", 2000)
  readonly property string alertLabels: setting("alertLabels", "person,car,dog,cat,bicycle")
  readonly property string viewerCommand: setting("viewerCommand", "xdg-open {path}")
  readonly property string defaultCamera: setting("defaultCamera", "front_door")
  readonly property var portraitCameraIds: {
    var raw = setting("portraitCameras", "")
    var parts = Array.isArray(raw) ? raw : String(raw).split(",")
    var names = []
    for (var i = 0; i < parts.length; i++) {
      var name = String(parts[i]).trim().toLowerCase()
      if (name !== "") names.push(name)
    }
    return names
  }

  function cmd(args) {
    return [root.script,
            "--host", root.host,
            "--port", String(root.port),
            "--scheme", root.scheme,
            "--rtsp-port", String(root.rtspPort),
            "--go2rtc-port", String(root.go2rtcPort),
            "--archive-keep", String(root.archiveKeep),
            "--labels", root.alertLabels,
            "--poll-ms", String(root.pollMs),
            "--viewer", root.viewerCommand].concat(args)
  }

  readonly property color foreground: bar ? bar.foreground : Color.foreground
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property int panelWidth: setting("panelWidth", 800)
  readonly property int refreshMs: setting("refreshMs", 1000)
  readonly property int motionHoldMs: setting("motionHoldMs", 45000)
  readonly property int captureThrottleMs: setting("captureThrottleMs", 25000)
  readonly property bool notify: setting("notify", true)
  readonly property bool testIpc: setting("testIpc", false) === true
  readonly property bool liveThumbs: setting("liveThumbs", true) === true

  property var cameras: []
  property bool reachable: true
  property string selectedId: ""
  property var frames: ({})
  property var events: []
  property string reviewPath: ""
  property var lastCapture: ({})
  property string motionId: ""
  property string popoutId: ""
  property string dockId: ""
  property bool panelPinned: false
  property bool thumbsMayLive: false
  property bool showHelp: false

  function close() {
    // SUPER+CTRL+M is shell toggle → hide → close(). When pinned, treat that
    // as "come back" instead of a no-op, so keys land here again.
    if (root.panelPinned) {
      root.refocusPanel()
      return
    }
    root.controller.hide()
  }

  function refocusPanel() {
    if (!root.opened) {
      root.controller.show()
      return
    }
    popup.focusPrimed = false
    popup.beginFocusPrime()
    Qt.callLater(function() {
      if (!root.opened || !popup.focusTarget) return
      popup.focusTarget.forceActiveFocus()
    })
  }

  function toggle() {
    if (root.opened) {
      root.panelPinned = false
      root.controller.hide()
    } else {
      root.controller.show()
    }
  }

  readonly property var alertCameras: {
    var raw = setting("alertCameras", "")
    var parts = Array.isArray(raw) ? raw : String(raw).split(",")
    var names = []
    for (var i = 0; i < parts.length; i++) {
      var name = String(parts[i]).trim()
      if (name !== "") names.push(name.toLowerCase())
    }
    return names
  }

  function alerts(id) {
    if (alertCameras.length === 0) return true
    var name = nameOf(id).toLowerCase()
    var idLower = String(id).toLowerCase()
    for (var i = 0; i < alertCameras.length; i++) {
      if (alertCameras[i] === name || alertCameras[i] === idLower) return true
    }
    return false
  }

  readonly property bool hasCameras: cameras.length > 0

  function cameraById(id) {
    for (var i = 0; i < cameras.length; i++) if (cameras[i].id === id) return cameras[i]
    return null
  }

  readonly property var selected: cameraById(selectedId)
  readonly property var motionCamera: cameraById(motionId)
  readonly property bool reviewing: reviewPath !== ""
  readonly property var reviewEvent: {
    for (var i = 0; i < events.length; i++)
      if (events[i].path === reviewPath) return events[i]
    return null
  }
  readonly property string reviewCamera: reviewEvent ? reviewEvent.camera : ""
  readonly property int reviewTs: reviewEvent ? reviewEvent.ts : 0

  function frameFor(id) {
    var p = frames[id]
    return p ? "file://" + p : ""
  }

  function setFrame(id, path) {
    var next = {}
    for (var k in frames) next[k] = frames[k]
    next[id] = path
    frames = next
  }

  function setFrames(map) {
    var next = {}
    for (var k in frames) next[k] = frames[k]
    for (var id in map) {
      if (map[id]) next[id] = map[id]
    }
    frames = next
  }

  function streamUrl(id) {
    if (!/^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$/.test(id)) return ""
    if (!/^[A-Za-z0-9][A-Za-z0-9.-]{0,253}$/.test(root.host) || root.host.indexOf("..") >= 0)
      return ""
    return "rtsp://" + root.host + ":" + root.rtspPort + "/" + id + "_sub"
  }

  readonly property string selectedStream: root.opened && !root.reviewing
    ? root.streamUrl(root.selectedId) : ""

  function streamFor(id) {
    return root.streamUrl(id)
  }

  implicitWidth: button.implicitWidth + (hasAlert ? label.implicitWidth + Style.space(6) : 0)
  implicitHeight: button.implicitHeight
  readonly property bool hasAlert: motionId !== "" && motionCamera !== null

  Behavior on implicitWidth {
    NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
  }

  // ---------------------------------------------------------------- cameras

  Process {
    id: listProc
    command: root.cmd(["list"])
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var data = JSON.parse(text)
          root.reachable = data.ok === true
          root.cameras = data.cameras || []
          if (root.selectedId === "" && root.cameras.length > 0) {
            var pref = root.defaultCamera
            var found = false
            for (var i = 0; i < root.cameras.length; i++) {
              if (root.cameras[i].id === pref) {
                root.selectedId = pref
                found = true
                break
              }
            }
            if (!found) root.selectedId = root.cameras[0].id
          }
          root.warmupFrames(true)
          if (root.dockId !== "" && !root.cameraById(root.dockId))
            root.dockId = ""
        } catch (e) {
          root.reachable = false
        }
      }
    }
    onExited: function(exitCode) {
      if (exitCode !== 0) root.reachable = false
    }
  }

  Process {
    id: pingProc
    command: root.cmd(["ping"])
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var data = JSON.parse(text)
          root.reachable = data.ok === true
        } catch (e) {
          root.reachable = false
        }
      }
    }
    onExited: function(exitCode) {
      if (exitCode !== 0) root.reachable = false
    }
  }

  function refreshRoster() {
    if (!listProc.running) listProc.running = true
    if (!pingProc.running) pingProc.running = true
  }

  // Cheap reachability only — /api/version, every 5 minutes.
  Timer {
    interval: 300000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: if (!pingProc.running) pingProc.running = true
  }

  Timer {
    interval: 600000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: if (!listProc.running) listProc.running = true
  }

  // --------------------------------------------------------------- snapshots

  Process {
    id: mainShot
    property string cameraId: ""
    stdout: StdioCollector {
      onStreamFinished: {
        var path = text.trim()
        if (path !== "" && path.charAt(0) === "/") root.setFrame(mainShot.cameraId, path)
      }
    }
  }

  Process {
    id: thumbShot
    property string cameraId: ""
    stdout: StdioCollector {
      onStreamFinished: {
        var path = text.trim()
        if (path !== "" && path.charAt(0) === "/") root.setFrame(thumbShot.cameraId, path)
      }
    }
  }

  Process {
    id: snapsProc
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var data = JSON.parse(text)
          if (data.ok && data.frames) root.setFrames(data.frames)
        } catch (e) {}
      }
    }
  }

  function warmupFrames(force) {
    if (snapsProc.running || root.cameras.length === 0) return
    var ids = []
    for (var i = 0; i < root.cameras.length; i++) {
      var id = root.cameras[i].id
      if (force || !root.frames[id]) ids.push(id)
    }
    if (ids.length === 0) return
    snapsProc.command = root.cmd(["snapshots"].concat(ids))
    snapsProc.running = true
  }

  function grab(proc, id) {
    if (id === "" || proc.running) return
    proc.cameraId = id
    proc.command = root.cmd(["snapshot", id])
    proc.running = true
  }

  Timer {
    id: mainTimer
    interval: root.refreshMs
    running: root.opened && root.selectedId !== ""
      && !mainView.playing && root.frameFor(root.selectedId) === ""
    repeat: true
    triggeredOnStart: true
    onTriggered: root.grab(mainShot, root.selectedId)
  }

  Timer {
    id: thumbTimer
    property int cursor: 0
    interval: 2500
    // Fill any thumb that still has no still. Live thumbs start later.
    running: root.opened && root.cameras.length > 1
    repeat: true
    triggeredOnStart: true
    onTriggered: {
      if (root.cameras.length === 0) return
      cursor = (cursor + 1) % root.cameras.length
      var id = root.cameras[cursor].id
      if (root.frameFor(id) !== "") return
      root.grab(thumbShot, id)
    }
  }

  Timer {
    id: thumbLiveTimer
    interval: 350
    onTriggered: if (root.opened && root.liveThumbs) root.thumbsMayLive = true
  }

  Timer {
    id: eventsDelay
    interval: 200
    onTriggered: root.refreshEvents()
  }

  onOpenedChanged: {
    if (opened) {
      thumbTimer.cursor = 0
      root.thumbsMayLive = false
      if (root.cameras.length === 0) root.refreshRoster()
      if (root.selectedId !== "" && !root.frames[root.selectedId])
        root.grab(mainShot, root.selectedId)
      root.warmupFrames(false)
      eventsDelay.restart()
      if (root.liveThumbs) thumbLiveTimer.restart()
    } else {
      root.thumbsMayLive = false
      root.showHelp = false
      root.reviewPath = ""
    }
  }

  // ------------------------------------------------------------------ alerts

  Process {
    id: watchProc
    running: true
    command: root.cmd(["watch"])
    stdout: SplitParser {
      onRead: function(line) {
        var event
        try {
          event = JSON.parse(line)
        } catch (e) {
          return
        }
        if (event.type !== "motion" || !event.camera) return
        if (!root.alerts(event.camera)) return
        if (event.ended) {
          if (root.motionId === event.camera) {
            root.motionId = ""
            motionTimer.stop()
          }
          return
        }
        root.onMotion(event.camera)
      }
    }
    onExited: watchRestart.restart()
  }

  Timer {
    id: watchRestart
    interval: 2000
    onTriggered: {
      if (!watchProc.running) {
        watchProc.command = root.cmd(["watch"])
        watchProc.running = true
      }
    }
  }

  Timer {
    id: motionTimer
    interval: root.motionHoldMs
    onTriggered: root.motionId = ""
  }

  function onMotion(id) {
    motionId = id
    motionTimer.restart()
    capture(id)
    if (opened) archiveTimer.restart()
  }

  Timer {
    id: archiveTimer
    interval: 4000
    onTriggered: root.refreshEvents()
  }

  Process {
    id: captureProc
  }

  function capture(id) {
    var now = Date.now()
    if (lastCapture[id] && now - lastCapture[id] < captureThrottleMs) return
    if (captureProc.running) return

    var next = {}
    for (var k in lastCapture) next[k] = lastCapture[k]
    next[id] = now
    lastCapture = next

    captureProc.command = notify
      ? root.cmd(["capture", id, nameOf(id)])
      : root.cmd(["--no-notify", "capture", id])
    captureProc.running = true
  }

  Process {
    id: eventsProc
    command: root.cmd(["events", "12"])
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var data = JSON.parse(text)
          root.events = data.events || []
        } catch (e) {
          root.events = []
        }
      }
    }
  }

  function refreshEvents() {
    if (!eventsProc.running) eventsProc.running = true
  }

  property double now: Date.now()

  Timer {
    interval: 10000
    running: root.opened
    repeat: true
    triggeredOnStart: true
    onTriggered: root.now = Date.now()
  }

  function agoOf(ts) {
    var secs = Math.max(0, Math.round((now - ts * 1000) / 1000))
    if (secs < 60) return secs + "s"
    if (secs < 3600) return Math.floor(secs / 60) + "m"
    if (secs < 86400) return Math.floor(secs / 3600) + "h"
    return Math.floor(secs / 86400) + "d"
  }

  function agoLongOf(ts) {
    var secs = Math.max(0, Math.round((now - ts * 1000) / 1000))
    if (secs < 10) return "just now"
    if (secs < 60) return secs + " seconds ago"
    if (secs < 120) return "a minute ago"
    if (secs < 3600) return Math.floor(secs / 60) + " minutes ago"
    if (secs < 7200) return "an hour ago"
    if (secs < 86400) return Math.floor(secs / 3600) + " hours ago"
    if (secs < 172800) return "yesterday"
    return Math.floor(secs / 86400) + " days ago"
  }

  function nameOf(id) {
    var c = cameraById(id)
    return c ? c.name : String(id)
  }

  function isPortrait(id) {
    var c = cameraById(id)
    if (c && Number(c.height) > Number(c.width)) return true
    if (c && c.portrait === true) return true
    var idLower = String(id).toLowerCase()
    var name = nameOf(id).toLowerCase()
    for (var i = 0; i < portraitCameraIds.length; i++) {
      if (portraitCameraIds[i] === idLower || portraitCameraIds[i] === name) return true
    }
    return false
  }

  function nativeW(id) {
    var c = cameraById(id)
    var w = c ? Number(c.width) : 0
    return w > 0 ? w : 9
  }

  function nativeH(id) {
    var c = cameraById(id)
    var h = c ? Number(c.height) : 0
    return h > 0 ? h : 16
  }

  // ------------------------------------------------------------------ popout / pin

  Process {
    id: popoutProc
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var data = JSON.parse(text)
          var open = data.popout === true || data.pinned === true
          if (data.ok && open) root.popoutId = data.camera || root.selectedId
          else if (data.ok && !open) root.popoutId = ""
        } catch (e) {}
      }
    }
  }

  Timer {
    id: popoutStatusTimer
    interval: 700
    running: root.popoutId !== ""
    repeat: true
    onTriggered: {
      if (popoutProc.running) return
      popoutProc.command = root.cmd(["popout-status"])
      popoutProc.running = true
    }
  }

  function popoutSelected() {
    var id = root.reviewing ? root.reviewCamera : root.selectedId
    if (id === "" || popoutProc.running) return
    if (root.dockId !== "") root.dockClose()
    root.popoutId = id
    var url = root.streamFor(id)
    var args = ["popout", id]
    if (url !== "") args.push(url)
    if (root.isPortrait(id)) args.push("--portrait")
    popoutProc.command = root.cmd(args)
    popoutProc.running = true
    root.forceClose()
  }

  function dockOpen(id) {
    if (!id) id = root.reviewing ? root.reviewCamera : root.selectedId
    if (id === "") return
    root.dockId = id
    root.selectedId = id
    if (root.popoutId !== "") root.popoutClose()
    if (!root.frames[id]) root.grab(mainShot, id)
    root.forceClose()
  }

  function dockClose() {
    root.dockId = ""
  }

  function toggleDock() {
    var id = root.reviewing ? root.reviewCamera : root.selectedId
    if (id === "") return
    if (root.dockId !== "" && root.dockId === id) root.dockClose()
    else root.dockOpen(id)
  }

  function dockSelectByDelta(delta) {
    if (root.cameras.length === 0 || delta === 0) return
    var i = 0
    for (var n = 0; n < root.cameras.length; n++) {
      if (root.cameras[n].id === root.dockId) {
        i = n
        break
      }
    }
    var next = (i + delta) % root.cameras.length
    if (next < 0) next += root.cameras.length
    var id = root.cameras[next].id
    root.dockId = id
    root.selectedId = id
    if (!root.frames[id]) root.grab(mainShot, id)
  }

  function popoutClose() {
    if (popoutProc.running) return
    root.popoutId = ""
    popoutProc.command = root.cmd(["popout-close"])
    popoutProc.running = true
  }

  function togglePanelPin() {
    root.panelPinned = !root.panelPinned
  }

  function cameraIndex() {
    for (var i = 0; i < root.cameras.length; i++)
      if (root.cameras[i].id === root.selectedId) return i
    return 0
  }

  function selectCamera(id) {
    if (id === "" || !root.cameraById(id)) return
    root.selectedId = id
    root.reviewPath = ""
    if (!root.frames[id]) root.grab(mainShot, id)
  }

  function selectCameraAt(index) {
    if (index < 0 || index >= root.cameras.length) return
    root.selectCamera(root.cameras[index].id)
  }

  function selectCameraByDelta(delta) {
    if (root.cameras.length === 0 || delta === 0) return
    var n = root.cameras.length
    var next = (root.cameraIndex() + delta) % n
    if (next < 0) next += n
    root.selectCamera(root.cameras[next].id)
  }

  function togglePopout() {
    var id = root.reviewing ? root.reviewCamera : root.selectedId
    if (id === "") return
    if (root.popoutId !== "" && root.popoutId === id) root.popoutClose()
    else root.popoutSelected()
  }

  function forceClose() {
    root.showHelp = false
    root.panelPinned = false
    root.controller.hide()
  }

  function handleClose() {
    if (root.showHelp) {
      root.showHelp = false
      return
    }
    if (root.reviewing) {
      root.reviewPath = ""
      return
    }
    root.forceClose()
  }

  IpcHandler {
    enabled: root.testIpc
    target: "shawnmarck.frigate-cameras.test"

    function motion(name: string): string {
      for (var i = 0; i < root.cameras.length; i++) {
        var cam = root.cameras[i]
        if (cam.name.toLowerCase() !== name.toLowerCase()
            && cam.id.toLowerCase() !== name.toLowerCase()) continue
        if (!root.alerts(cam.id)) return cam.name + " is not in alertCameras"
        root.onMotion(cam.id)
        return "motion on " + cam.name
      }
      return "no camera named " + name
    }

    function clear(): string {
      root.motionId = ""
      motionTimer.stop()
      return "off"
    }
  }

  // ----------------------------------------------------------------- frigate

  readonly property string eventsUrl: setting("eventsUrl",
    "{scheme}://{host}:{port}/#cameras/{camera}")

  Process {
    id: browserProc
  }

  function isSafeCam(id) {
    return /^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$/.test(id)
  }

  function isSafeHost(h) {
    return /^[A-Za-z0-9][A-Za-z0-9.-]{0,253}$/.test(h) && h.indexOf("..") < 0
  }

  function openFrigate(id) {
    if (!root.isSafeCam(id) || !root.isSafeHost(root.host)) return
    var s = root.scheme === "https" ? "https" : "http"
    var base = s + "://" + root.host + ":" + root.port
    var fallback = base + "/#cameras/" + id
    var url = eventsUrl
      .replace("{scheme}", s)
      .replace("{host}", root.host)
      .replace("{port}", String(root.port))
      .replace("{camera}", id)
    if (url.indexOf(base + "/") !== 0 && url !== base && url.indexOf(base + "#") !== 0)
      url = fallback
    if (url.indexOf(s + "://") !== 0 || /\s/.test(url) || url.indexOf("@") >= 0)
      url = fallback
    browserProc.command = ["xdg-open", url]
    browserProc.running = true
    root.close()
  }

  // --------------------------------------------------------------------- bar

  BarIconButton {
    id: button
    anchors.left: parent.left
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    bar: root.bar
    text: root.iconCamera
    // White when Frigate answers; grey when it does not. Alert still uses
    // `active` so motion can light the icon without looking "offline".
    active: root.reachable && root.motionId !== ""
    dimmed: !root.reachable
    tooltipText: !root.reachable
      ? "Frigate unreachable"
      : (root.motionCamera ? "Alert at " + root.motionCamera.name : "Cameras connected")

    onPressed: function(b) {
      if (b === Qt.MiddleButton) {
        root.openFrigate(root.motionId !== "" ? root.motionId : root.selectedId)
        return
      }
      if (!root.opened && root.motionId !== "") root.selectedId = root.motionId
      root.toggle()
    }
  }

  Text {
    id: label
    anchors.left: button.right
    anchors.leftMargin: Style.space(2)
    anchors.verticalCenter: parent.verticalCenter
    visible: root.hasAlert
    text: root.hasAlert ? root.motionCamera.name : ""
    font.family: root.fontFamily
    font.pixelSize: Style.font.bodySmall
    color: root.bar ? root.bar.urgent : Color.urgent

    MouseArea {
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      onClicked: {
        root.selectedId = root.motionId
        root.toggle()
      }
    }
  }

  // ------------------------------------------------------------------- panel

  KeyboardPanel {
    id: popup
    anchorItem: button
    bar: root.bar
    owner: root
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: popup.fittedContentWidth(Style.space(root.panelWidth))
    contentHeight: popup.fittedContentHeight(content.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onMoveRequested: function(dx, dy) {
        if (dx !== 0) root.selectCameraByDelta(dx)
        else if (dy !== 0) root.selectCameraByDelta(dy)
      }
      onActivateRequested: {
        var id = root.reviewing ? root.reviewCamera : root.selectedId
        if (id !== "") root.openFrigate(id)
      }
      onCloseRequested: root.handleClose()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) {
        if (t === "?") {
          root.showHelp = !root.showHelp
          return
        }
        if (t >= "1" && t <= "9") {
          root.selectCameraAt(parseInt(t, 10) - 1)
          return
        }
        if (t === "p" || t === "P") root.togglePanelPin()
        else if (t === "o" || t === "O") root.togglePopout()
        else if (t === "d" || t === "D") root.toggleDock()
        else if (t === "[") dockNotch.nudgeAlong(-1)
        else if (t === "]") dockNotch.nudgeAlong(1)
        else if (t === "b" || t === "B") root.reviewPath = ""
      }

      Column {
        id: content
        anchors.fill: parent
        spacing: Style.space(8)

      Row {
        width: parent.width
        spacing: Style.space(8)

        PanelSectionHeader {
          width: parent.width - headerChips.width - parent.spacing
          text: root.reviewing
            ? (root.nameOf(root.reviewCamera).toUpperCase() + "  \u00b7  "
               + root.agoLongOf(root.reviewTs))
            : (root.selected ? root.selected.name.toUpperCase() : "CAMERAS")
          foreground: root.foreground
          fontFamily: root.fontFamily
        }

        Row {
          id: headerChips
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(6)

          Rectangle {
            width: helpChipLabel.implicitWidth + Style.space(12)
            height: helpChipLabel.implicitHeight + Style.space(6)
            radius: height / 2
            color: root.showHelp ? Qt.rgba(1, 1, 1, 0.22) : Qt.rgba(0, 0, 0, 0.6)

            Text {
              id: helpChipLabel
              anchors.centerIn: parent
              text: "?"
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              color: root.foreground
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.showHelp = !root.showHelp
            }
          }

          Rectangle {
            id: panelPinChip
            width: panelPinLabel.implicitWidth + Style.space(12)
            height: panelPinLabel.implicitHeight + Style.space(6)
            radius: height / 2
            color: root.panelPinned ? Qt.rgba(1, 1, 1, 0.22) : Qt.rgba(0, 0, 0, 0.6)

            Text {
              id: panelPinLabel
              anchors.centerIn: parent
              text: root.panelPinned ? "Unpin" : "Pin"
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              color: root.foreground
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.togglePanelPin()
            }
          }
        }
      }

      Rectangle {
        width: parent.width
        height: Math.round(width * 9 / 16)
        radius: Style.space(6)
        color: Qt.rgba(0, 0, 0, 0.35)
        clip: true

        CameraView {
          id: mainView
          anchors.fill: parent
          imageSource: root.reviewing
            ? "file://" + root.reviewPath
            : (root.selected ? root.frameFor(root.selected.id) : "")
          streamSource: root.opened && !root.reviewing ? root.selectedStream : ""
          preferLive: !root.reviewing
          portrait: root.isPortrait(root.reviewing ? root.reviewCamera : root.selectedId)
          nativeWidth: root.nativeW(root.reviewing ? root.reviewCamera : root.selectedId)
          nativeHeight: root.nativeH(root.reviewing ? root.reviewCamera : root.selectedId)
        }

        Text {
          anchors.centerIn: parent
          visible: !mainView.ready
          text: root.reachable ? "Connecting" : "Frigate unreachable"
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          color: root.foreground
          opacity: 0.6
        }

        MouseArea {
          anchors.fill: parent
          acceptedButtons: Qt.LeftButton | Qt.RightButton
          cursorShape: Qt.PointingHandCursor
          onClicked: function(mouse) {
            if (mouse.button === Qt.RightButton) {
              root.popoutSelected()
              return
            }
            root.openFrigate(root.reviewing ? root.reviewCamera : root.selectedId)
          }
        }

        Rectangle {
          anchors.left: parent.left
          anchors.top: parent.top
          anchors.margins: Style.space(6)
          visible: root.reviewing
          width: backLabel.implicitWidth + Style.space(12)
          height: backLabel.implicitHeight + Style.space(6)
          radius: height / 2
          color: Qt.rgba(0, 0, 0, 0.6)

          Text {
            id: backLabel
            anchors.centerIn: parent
            text: "\u2190 live"
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            color: root.foreground
          }

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.reviewPath = ""
          }
        }

        Rectangle {
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.margins: Style.space(6)
          visible: !root.reviewing && root.motionId !== "" && root.selected
            && root.motionId === root.selected.id
          width: motionLabel.implicitWidth + Style.space(10)
          height: motionLabel.implicitHeight + Style.space(4)
          radius: height / 2
          color: Qt.rgba(0, 0, 0, 0.55)

          Text {
            id: motionLabel
            anchors.centerIn: parent
            text: "alert"
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            color: root.foreground
          }
        }

        Row {
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          anchors.margins: Style.space(6)
          spacing: Style.space(6)

          Rectangle {
            width: dockLabel.implicitWidth + Style.space(12)
            height: dockLabel.implicitHeight + Style.space(6)
            radius: height / 2
            color: Qt.rgba(0, 0, 0, 0.6)

            Text {
              id: dockLabel
              anchors.centerIn: parent
              text: root.dockId !== "" && root.dockId === (root.reviewing ? root.reviewCamera : root.selectedId)
                ? "Close dock" : "Dock"
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              color: root.foreground
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.toggleDock()
            }
          }

          Rectangle {
            width: popoutLabel.implicitWidth + Style.space(12)
            height: popoutLabel.implicitHeight + Style.space(6)
            radius: height / 2
            color: Qt.rgba(0, 0, 0, 0.6)

            Text {
              id: popoutLabel
              anchors.centerIn: parent
              text: root.popoutId !== "" && root.popoutId === (root.reviewing ? root.reviewCamera : root.selectedId)
                ? "Close popout" : "Popout"
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              color: root.foreground
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.togglePopout()
            }
          }
        }
      }

      Row {
        width: parent.width
        spacing: Style.space(6)
        visible: root.cameras.length > 1

        Repeater {
          model: root.cameras

          Rectangle {
            required property var modelData

            readonly property bool isSelected: modelData.id === root.selectedId
            readonly property bool hasMotion: modelData.id === root.motionId

            width: Math.floor((content.width - Style.space(6) * (root.cameras.length - 1)) / root.cameras.length)
            height: Math.round(width * 9 / 16)
            radius: Style.space(4)
            color: Qt.rgba(0, 0, 0, 0.35)
            clip: true
            border.width: hasMotion ? Style.space(2) : (isSelected ? Style.space(1) : 0)
            border.color: root.foreground
            opacity: isSelected || hasMotion ? 1 : 0.55

            CameraView {
              id: thumbView
              anchors.fill: parent
              anchors.margins: parent.border.width
              imageSource: root.frameFor(modelData.id)
              streamSource: root.opened && root.thumbsMayLive
                && modelData.id !== root.selectedId
                ? root.streamFor(modelData.id) : ""
              preferLive: root.opened && root.thumbsMayLive
                && modelData.id !== root.selectedId
              portrait: root.isPortrait(modelData.id)
              nativeWidth: root.nativeW(modelData.id)
              nativeHeight: root.nativeH(modelData.id)
            }

            Text {
              anchors.left: parent.left
              anchors.bottom: parent.bottom
              anchors.margins: Style.space(4)
              text: modelData.name
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              color: root.foreground
              style: Text.Outline
              styleColor: Qt.rgba(0, 0, 0, 0.7)
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.selectCamera(modelData.id)
            }
          }
        }
      }

      PanelSectionHeader {
        width: parent.width
        visible: root.events.length > 0
        text: "RECENTLY SEEN"
        foreground: root.foreground
        fontFamily: root.fontFamily
      }

      Row {
        width: parent.width
        spacing: Style.space(6)
        visible: root.events.length > 0

        Repeater {
          model: root.events.slice(0, 4)

          Rectangle {
            required property var modelData

            width: Math.floor((content.width - Style.space(6) * 3) / 4)
            height: Math.round(width * 9 / 16)
            radius: Style.space(4)
            color: Qt.rgba(0, 0, 0, 0.35)
            clip: true
            border.width: root.reviewPath === modelData.path ? Style.space(1) : 0
            border.color: root.foreground

            SmoothFrame {
              anchors.centerIn: parent
              width: root.isPortrait(modelData.camera)
                ? Math.round(parent.height * root.nativeW(modelData.camera) / root.nativeH(modelData.camera))
                : parent.width
              height: parent.height
              source: "file://" + modelData.path
              fillMode: root.isPortrait(modelData.camera)
                ? Image.PreserveAspectFit : Image.PreserveAspectCrop
            }

            Text {
              anchors.left: parent.left
              anchors.bottom: parent.bottom
              anchors.margins: Style.space(4)
              text: root.nameOf(modelData.camera) + " \u00b7 " + root.agoOf(modelData.ts)
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              color: root.foreground
              style: Text.Outline
              styleColor: Qt.rgba(0, 0, 0, 0.7)
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                if (root.reviewPath === modelData.path) {
                  root.reviewPath = ""
                } else {
                  root.reviewPath = modelData.path
                  root.selectedId = modelData.camera
                }
              }
            }
          }
        }
      }

      Text {
        width: parent.width
        text: "\u2190 \u2192 camera    p pin    o popout    d dock    [ ] slide    + \u2013 size    ? keys    esc close"
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        color: root.foreground
        opacity: 0.45
        horizontalAlignment: Text.AlignHCenter
      }
    }

    Rectangle {
      visible: root.showHelp
      anchors.fill: parent
      color: Qt.rgba(0, 0, 0, 0.82)
      radius: Style.space(6)
      z: 10

      MouseArea {
        anchors.fill: parent
        onClicked: root.showHelp = false
      }

      Column {
        anchors.centerIn: parent
        spacing: Style.space(10)

        Text {
          text: "KEYS"
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 1
          color: root.foreground
          opacity: 0.55
        }

        Repeater {
          model: [
            { keys: "\u2190 \u2192  h l  j k", action: "Switch camera" },
            { keys: "1 \u2013 9", action: "Jump to camera" },
            { keys: "p", action: "Pin / unpin" },
            { keys: "o", action: "Popout" },
            { keys: "d", action: "Dock to bar" },
            { keys: "[ ]", action: "Slide dock" },
            { keys: "+ \u2013", action: "Resize dock" },
            { keys: "Enter", action: "Open in Frigate" },
            { keys: "Esc", action: "Back / close" },
            { keys: "?", action: "Hide this" }
          ]

          Row {
            required property var modelData
            spacing: Style.space(16)

            Text {
              width: Style.space(110)
              text: modelData.keys
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              color: root.foreground
            }

            Text {
              text: modelData.action
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              color: root.foreground
              opacity: 0.7
            }
          }
        }
      }
    }
    }
  }

  DockNotch {
    id: dockNotch
    bar: root.bar
    anchorItem: button
    open: root.dockId !== ""
    cameraName: root.nameOf(root.dockId)
    imageSource: root.frameFor(root.dockId)
    streamSource: root.dockId !== "" ? root.streamFor(root.dockId) : ""
    portrait: root.isPortrait(root.dockId)
    nativeWidth: root.nativeW(root.dockId)
    nativeHeight: root.nativeH(root.dockId)
    fontFamily: root.fontFamily
    foreground: root.foreground
    canCycle: root.cameras.length > 1
    onCloseRequested: root.dockClose()
    onActivateRequested: {
      if (root.dockId !== "") root.selectedId = root.dockId
      root.controller.show()
    }
    onCycleRequested: function(delta) { root.dockSelectByDelta(delta) }
  }
}
