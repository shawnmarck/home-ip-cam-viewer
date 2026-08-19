import QtQuick

// A picture that swaps to a new file without blinking.
Item {
  id: root

  property string source: ""
  property int fillMode: Image.PreserveAspectCrop

  readonly property bool ready: shown.status === Image.Ready

  Image {
    id: shown
    anchors.fill: parent
    fillMode: root.fillMode
    sourceSize.width: Math.round(root.width)
    asynchronous: true
    cache: true
  }

  Image {
    id: incoming
    source: root.source
    visible: false
    asynchronous: true
    cache: true
    sourceSize.width: Math.round(root.width)
    onStatusChanged: if (status === Image.Ready) shown.source = source
  }
}
