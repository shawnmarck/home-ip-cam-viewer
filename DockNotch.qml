import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons

// Mini live view glued to the Omarchy bar. Hyprland layer-shell does not
// deliver a reliable mouse grab to this overlay, so slide tracking reads
// `hyprctl cursorpos` while the pointer is down. Keyboard uses the same
// Exclusive-then-OnDemand prime as KeyboardPanel so arrows work without
// hovering (click another window to give keys back; click the dock to
// take them again).
PanelWindow {
  id: root

  required property Item anchorItem
  required property QtObject bar

  property bool open: false
  property string cameraName: ""
  property string imageSource: ""
  property string streamSource: ""
  property bool portrait: false
  property int nativeWidth: 9
  property int nativeHeight: 16
  property string fontFamily: Style.font.family
  property color foreground: Color.foreground
  property bool canCycle: false
  property real along: 0.5
  property real sizeScale: 1
  property bool focusPrimed: false
  property bool grabReady: false
  property bool resizing: false
  property real grabOffset: 0
  property real resizeStartScale: 1

  signal closeRequested()
  signal activateRequested()
  signal cycleRequested(int delta)

  readonly property var anchorWindow: anchorItem && anchorItem.QsWindow
    ? anchorItem.QsWindow.window : null
  readonly property string barPos: bar ? bar.position : "top"
  readonly property bool fromBottom: barPos === "bottom"
  readonly property bool fromLeft: barPos === "left"
  readonly property bool fromRight: barPos === "right"
  readonly property bool slideHorizontal: !fromLeft && !fromRight
  readonly property int barSize: bar ? bar.barSize : Style.bar.sizeHorizontal
  readonly property int overlap: 2
  readonly property real minScale: 0.55
  readonly property real maxScale: 2.4
  readonly property int baseW: portrait ? Style.space(148) : Style.space(320)
  readonly property int baseH: portrait ? Style.space(228) : Style.space(180)
  readonly property int notchW: Math.max(80, Math.round(baseW * sizeScale))
  readonly property int notchH: Math.max(80, Math.round(baseH * sizeScale))
  readonly property int corner: Style.space(16)
  readonly property int alongMax: slideHorizontal
    ? Math.max(0, Math.round(width - notchW))
    : Math.max(0, Math.round(height - notchH))
  readonly property int alongPx: alongMax > 0
    ? Math.round(Math.max(0, Math.min(1, along)) * alongMax)
    : 0
  readonly property color fill: {
    if (bar && bar.background && bar.background.a > 0.35)
      return bar.background
    return Qt.rgba(0, 0, 0, 0.92)
  }
  readonly property string alongPath: {
    var state = Quickshell.env("XDG_STATE_HOME")
    if (!state || state === "")
      state = Quickshell.env("HOME") + "/.local/state"
    return state + "/omarchy/frigate-cam-dock.json"
  }

  function setAlongFromPixel(px) {
    var max = root.alongMax
    if (max <= 0) return
    var next = Math.max(0, Math.min(1, px / max))
    if (Math.abs(next - root.along) < 0.0005) return
    root.along = next
  }

  function saveAlong() {
    alongFile.setText(JSON.stringify({ along: root.along, scale: root.sizeScale }) + "\n")
  }

  function resetAlong() {
    root.along = 0.5
    root.saveAlong()
  }

  function setScale(next) {
    var lo = root.minScale
    var hi = root.maxScale
    next = Math.max(lo, Math.min(hi, next))
    if (Math.abs(next - root.sizeScale) < 0.001) return
    var center = root.alongPx + (root.slideHorizontal ? root.notchW : root.notchH) / 2
    var newAlongSpan = root.slideHorizontal
      ? Math.round(root.baseW * next)
      : Math.round(root.baseH * next)
    root.sizeScale = next
    var newMax = root.slideHorizontal
      ? Math.max(0, Math.round(root.width - Math.round(root.baseW * next)))
      : Math.max(0, Math.round(root.height - Math.round(root.baseH * next)))
    if (newMax > 0)
      root.along = Math.max(0, Math.min(1, (center - newAlongSpan / 2) / newMax))
  }

  function nudgeScale(dir) {
    if (dir === 0) return
    root.setScale(root.sizeScale * (dir > 0 ? 1.12 : 1 / 1.12))
    saveTimer.restart()
  }

  function resetScale() {
    root.setScale(1)
    root.saveAlong()
  }

  function growLocal(gx, gy) {
    var sx = root.screen ? root.screen.x : 0
    var sy = root.screen ? root.screen.y : 0
    if (root.fromBottom) return -(gy - sy)
    if (root.fromLeft) return gx - sx
    if (root.fromRight) return -(gx - sx)
    return gy - sy
  }

  function inResizeGrip(mx, my) {
    var zone = Style.space(22)
    if (root.fromBottom) return my <= zone
    if (root.fromLeft) return mx >= root.notchW - zone
    if (root.fromRight) return mx <= zone
    return my >= root.notchH - zone
  }

  function nudgeAlong(dir) {
    if (dir === 0 || root.alongMax <= 0) return
    var step = Math.max(48, Math.round(root.alongMax * 0.08))
    root.setAlongFromPixel(root.alongPx + dir * step)
    saveTimer.restart()
  }

  function beginFocusPrime() {
    if (root.open && root.visible) focusPrimeTimer.restart()
  }

  function applyCursor(gx, gy) {
    if (!slideArea.pressed) return
    if (root.resizing) {
      var g = root.growLocal(gx, gy)
      if (!root.grabReady) {
        root.grabOffset = g
        root.resizeStartScale = root.sizeScale
        root.grabReady = true
        return
      }
      var base = root.slideHorizontal ? root.baseH : root.baseW
      var startDim = root.resizeStartScale * base
      root.setScale((startDim + (g - root.grabOffset)) / base)
      return
    }
    var origin = root.slideHorizontal
      ? (root.screen ? root.screen.x : 0)
      : (root.screen ? root.screen.y : 0)
    var local = (root.slideHorizontal ? gx : gy) - origin
    if (!root.grabReady) {
      root.grabOffset = local - root.alongPx
      root.grabReady = true
      return
    }
    root.setAlongFromPixel(local - root.grabOffset)
  }

  screen: anchorWindow ? anchorWindow.screen : null
  visible: open || notch.opacity > 0
  color: "transparent"
  exclusionMode: ExclusionMode.Ignore
  surfaceFormat.opaque: false

  WlrLayershell.namespace: "frigate-cam-dock"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: open
    ? (focusPrimed ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.Exclusive)
    : WlrKeyboardFocus.None

  anchors {
    top: true
    bottom: true
    left: true
    right: true
  }

  mask: Region { item: notch }

  onOpenChanged: {
    if (open) {
      focusPrimed = false
      beginFocusPrime()
      Qt.callLater(function() {
        if (root.open) notch.forceActiveFocus()
      })
    } else {
      focusPrimeTimer.stop()
      focusPrimed = false
    }
  }

  onBackingWindowVisibleChanged: if (open) beginFocusPrime()

  Timer {
    id: focusPrimeTimer
    interval: 75
    onTriggered: if (root.open) root.focusPrimed = true
  }

  FileView {
    id: alongFile
    path: root.alongPath
    watchChanges: false
    printErrors: false
    onLoaded: {
      try {
        var data = JSON.parse(text())
        var n = Number(data.along)
        if (isFinite(n) && n >= 0 && n <= 1) root.along = n
        var s = Number(data.scale)
        if (isFinite(s) && s >= root.minScale && s <= root.maxScale) root.sizeScale = s
      } catch (e) {}
    }
  }

  Timer {
    id: saveTimer
    interval: 250
    onTriggered: root.saveAlong()
  }

  Process {
    id: cursorProc
    command: ["hyprctl", "-j", "cursorpos"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var data = JSON.parse(text)
          root.applyCursor(Number(data.x), Number(data.y))
        } catch (e) {}
      }
    }
  }

  Timer {
    id: dragTimer
    interval: 16
    repeat: true
    running: slideArea.pressed
    triggeredOnStart: true
    onTriggered: {
      if (!cursorProc.running) cursorProc.running = true
    }
  }

  Item {
    id: notch
    width: root.notchW
    height: root.notchH
    x: {
      if (root.fromLeft) return root.barSize - root.overlap
      if (root.fromRight) return root.width - root.barSize - width + root.overlap
      return root.alongPx
    }
    y: {
      if (root.fromBottom) return root.height - root.barSize - height + root.overlap
      if (root.fromLeft || root.fromRight) return root.alongPx
      return root.barSize - root.overlap
    }
    opacity: root.open ? 1 : 0
    clip: true
    focus: root.open

    Behavior on opacity {
      NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
    }

    HoverHandler { id: hover }

    Keys.onPressed: function(event) {
      if (event.key === Qt.Key_Left || event.key === Qt.Key_H) {
        root.nudgeAlong(-1)
        event.accepted = true
      } else if (event.key === Qt.Key_Right || event.key === Qt.Key_L) {
        root.nudgeAlong(1)
        event.accepted = true
      } else if (event.key === Qt.Key_Home) {
        root.resetAlong()
        event.accepted = true
      } else if (event.key === Qt.Key_Plus || event.key === Qt.Key_Equal) {
        root.nudgeScale(1)
        event.accepted = true
      } else if (event.key === Qt.Key_Minus) {
        root.nudgeScale(-1)
        event.accepted = true
      } else if (event.key === Qt.Key_0) {
        root.resetScale()
        event.accepted = true
      } else if (event.key === Qt.Key_Escape) {
        root.closeRequested()
        event.accepted = true
      } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
        root.activateRequested()
        event.accepted = true
      }
    }

    Rectangle {
      id: body
      anchors.fill: parent
      color: root.fill
      radius: root.corner
      border.width: 1
      border.color: Qt.rgba(1, 1, 1, 0.1)
    }

    Rectangle {
      visible: !root.fromBottom && !root.fromLeft && !root.fromRight
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      height: root.corner
      color: root.fill
    }
    Rectangle {
      visible: root.fromBottom
      anchors.bottom: parent.bottom
      anchors.left: parent.left
      anchors.right: parent.right
      height: root.corner
      color: root.fill
    }
    Rectangle {
      visible: root.fromLeft
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      anchors.left: parent.left
      width: root.corner
      color: root.fill
    }
    Rectangle {
      visible: root.fromRight
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      anchors.right: parent.right
      width: root.corner
      color: root.fill
    }

    CameraView {
      id: live
      anchors.fill: parent
      anchors.margins: 1
      imageSource: root.imageSource
      streamSource: root.open ? root.streamSource : ""
      preferLive: root.open
      portrait: root.portrait
      nativeWidth: root.nativeWidth
      nativeHeight: root.nativeHeight
      layer.enabled: true
    }

    Text {
      anchors.centerIn: parent
      visible: !live.ready
      text: "Connecting"
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      color: root.foreground
      opacity: 0.6
    }

    Rectangle {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      height: nameLabel.implicitHeight + Style.space(10)
      gradient: Gradient {
        GradientStop { position: 0; color: "transparent" }
        GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.55) }
      }

      Text {
        id: nameLabel
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.margins: Style.space(8)
        text: root.cameraName
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        color: root.foreground
      }
    }

    Rectangle {
      id: grabber
      width: Style.space(36)
      height: Style.space(4)
      radius: height / 2
      color: Qt.rgba(1, 1, 1, hover.hovered || slideArea.pressed ? 0.55 : 0.28)
      z: 3
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.top: root.fromBottom ? undefined : parent.top
      anchors.bottom: root.fromBottom ? parent.bottom : undefined
      anchors.topMargin: Style.space(5)
      anchors.bottomMargin: Style.space(5)
    }

    // Pull-to-resize on the edge away from the bar. Right-click-drag
    // anywhere also resizes; this mark is the visible affordance.
    Rectangle {
      id: resizeGrip
      width: Style.space(40)
      height: Style.space(5)
      radius: height / 2
      z: 3
      color: Qt.rgba(1, 1, 1, hover.hovered || root.resizing ? 0.5 : 0.22)
      anchors.horizontalCenter: root.slideHorizontal ? parent.horizontalCenter : undefined
      anchors.verticalCenter: root.slideHorizontal ? undefined : parent.verticalCenter
      anchors.bottom: !root.fromBottom && root.slideHorizontal ? parent.bottom : undefined
      anchors.top: root.fromBottom ? parent.top : undefined
      anchors.right: root.fromLeft ? parent.right : undefined
      anchors.left: root.fromRight ? parent.left : undefined
      anchors.margins: Style.space(5)
    }

    MouseArea {
      id: slideArea
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      hoverEnabled: true
      preventStealing: true
      cursorShape: {
        if (pressed && root.resizing)
          return root.slideHorizontal ? Qt.SizeVerCursor : Qt.SizeHorCursor
        if (pressed) return Qt.ClosedHandCursor
        if (containsMouse && root.inResizeGrip(mouseX, mouseY))
          return root.slideHorizontal ? Qt.SizeVerCursor : Qt.SizeHorCursor
        return root.slideHorizontal ? Qt.SizeHorCursor : Qt.SizeVerCursor
      }

      onPressed: function(mouse) {
        root.resizing = mouse.button === Qt.RightButton || root.inResizeGrip(mouse.x, mouse.y)
        root.grabReady = false
        notch.forceActiveFocus()
        if (!cursorProc.running) cursorProc.running = true
      }
      onReleased: {
        root.grabReady = false
        root.resizing = false
        root.saveAlong()
      }
      onCanceled: {
        root.grabReady = false
        root.resizing = false
        root.saveAlong()
      }
      onDoubleClicked: function(mouse) {
        if (mouse.button === Qt.LeftButton) root.activateRequested()
      }
    }

    WheelHandler {
      acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
      onWheel: function(event) {
        if (event.modifiers & Qt.ControlModifier) {
          var grow = event.angleDelta.y !== 0 ? event.angleDelta.y : event.angleDelta.x
          root.nudgeScale(grow > 0 ? 1 : -1)
          saveTimer.restart()
          event.accepted = true
          return
        }
        var pixels = 0
        if (event.pixelDelta && (event.pixelDelta.x !== 0 || event.pixelDelta.y !== 0))
          pixels = root.slideHorizontal
            ? (event.pixelDelta.x !== 0 ? event.pixelDelta.x : -event.pixelDelta.y)
            : (event.pixelDelta.y !== 0 ? event.pixelDelta.y : event.pixelDelta.x)
        else {
          var ax = event.angleDelta.x
          var ay = event.angleDelta.y
          var ticks = ax !== 0 ? ax / 120 : -ay / 120
          pixels = ticks * 48
        }
        root.setAlongFromPixel(root.alongPx + pixels)
        saveTimer.restart()
        event.accepted = true
      }
    }

    Rectangle {
      anchors.verticalCenter: parent.verticalCenter
      anchors.left: parent.left
      anchors.leftMargin: Style.space(6)
      visible: hover.hovered && root.canCycle && !slideArea.pressed
      width: Style.space(22)
      height: Style.space(22)
      radius: width / 2
      color: Qt.rgba(0, 0, 0, 0.55)
      z: 4

      Text {
        anchors.centerIn: parent
        text: "\u2039"
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        color: root.foreground
      }

      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: root.cycleRequested(-1)
      }
    }

    Rectangle {
      anchors.verticalCenter: parent.verticalCenter
      anchors.right: parent.right
      anchors.rightMargin: Style.space(6)
      visible: hover.hovered && root.canCycle && !slideArea.pressed
      width: Style.space(22)
      height: Style.space(22)
      radius: width / 2
      color: Qt.rgba(0, 0, 0, 0.55)
      z: 4

      Text {
        anchors.centerIn: parent
        text: "\u203a"
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        color: root.foreground
      }

      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: root.cycleRequested(1)
      }
    }

    Row {
      anchors.top: parent.top
      anchors.right: parent.right
      anchors.margins: Style.space(6)
      spacing: Style.space(4)
      visible: hover.hovered && !slideArea.pressed
      z: 4

      Rectangle {
        width: openLabel.implicitWidth + Style.space(10)
        height: Style.space(20)
        radius: height / 2
        color: Qt.rgba(0, 0, 0, 0.55)

        Text {
          id: openLabel
          anchors.centerIn: parent
          text: "Open"
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          color: root.foreground
        }

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: root.activateRequested()
        }
      }

      Rectangle {
        width: Style.space(20)
        height: Style.space(20)
        radius: width / 2
        color: Qt.rgba(0, 0, 0, 0.55)

        Text {
          anchors.centerIn: parent
          text: "\u00d7"
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          color: root.foreground
        }

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: root.closeRequested()
        }
      }
    }
  }
}
