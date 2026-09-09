import QtQuick
import QtMultimedia

// Live video + still, letterboxed when the camera is portrait.
// Landscape cams keep the old 16:9 crop. Portrait cams (720x1280)
// get a 9:16 viewport so they are not cropped into a fake zoom.
Item {
  id: root

  property string imageSource: ""
  property string streamSource: ""
  property bool portrait: false
  property int nativeWidth: 9
  property int nativeHeight: 16
  property bool preferLive: true

  readonly property bool playing: player.playbackState === MediaPlayer.PlayingState
  readonly property bool ready: live.visible || still.ready

  readonly property int frameW: {
    if (!root.portrait) return width
    var nw = nativeWidth > 0 ? nativeWidth : 9
    var nh = nativeHeight > 0 ? nativeHeight : 16
    return Math.max(1, Math.round(height * nw / nh))
  }

  Item {
    id: frame
    anchors.centerIn: parent
    width: Math.min(root.width, root.frameW)
    height: parent.height
    clip: true

    SmoothFrame {
      id: still
      anchors.fill: parent
      source: root.imageSource
      fillMode: root.portrait ? Image.PreserveAspectFit : Image.PreserveAspectCrop
      visible: ready && !live.visible
    }

    VideoOutput {
      id: live
      anchors.fill: parent
      fillMode: root.portrait ? VideoOutput.PreserveAspectFit : VideoOutput.PreserveAspectCrop
      visible: root.preferLive && player.playbackState === MediaPlayer.PlayingState
    }

    MediaPlayer {
      id: player
      videoOutput: live
      source: root.preferLive ? root.streamSource : ""
      onSourceChanged: if (source != "") play()
      onErrorOccurred: function(err, str) {
        console.log("shawnmarck.frigate-cameras: stream error", err, str)
      }
    }
  }
}
