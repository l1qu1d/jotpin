import QtQuick
import QtQuick.Window
import Quickshell

ShellRoot {
  id: shell
  readonly property string origin: Quickshell.env("JOTPIN_PREVIEW_TEST_ORIGIN")

  Window {
    width: 500
    height: 1000
    visible: true

    NativeMarkdownDisplay {
      id: display
      anchors.fill: parent
      viewportRenderingEnabled: true
      remoteImageRequestComponent: Component { BoundedRemotePreview {} }
      remoteImageLoadingEnabled: true
      sourceText: ["image", "redirect", "large", "slow"].map(function(name) {
        return "![" + name + "](" + shell.origin + "/" + name + ")"
      }).join("\n\n")
    }
  }

  Timer {
    interval: 30
    running: true
    repeat: true
    onTriggered: {
      if (display.imageLoadStateAt(0) !== "ready" ||
          display.imageLoadStateAt(1) !== "ready" ||
          display.imageLoadStateAt(2) !== "error" ||
          display.imageLoadStateAt(3) !== "error") return
      console.log("NATIVE_TRANSFER_PASS: real image and redirect decoded; limits use the fallback")
      Qt.exit(0)
    }
  }

  Timer {
    interval: 15000
    running: true
    onTriggered: {
      console.error("NATIVE_TRANSFER_FAIL: " + JSON.stringify(display.imageLoadStates))
      Qt.exit(1)
    }
  }
}
