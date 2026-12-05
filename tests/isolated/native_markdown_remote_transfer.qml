import QtQuick
import QtQuick.Window
import Quickshell

ShellRoot {
  id: shell
  property int editPhase: 0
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
      sourceText: (shell.editPhase ? "Unrelated edit " + shell.editPhase + "\n\n" : "") +
        (shell.editPhase === 2 ? ["redirect", "image", "large", "slow"]
          : ["image", "redirect", "large", "slow"]).map(function(name) {
          return "![" + name + "](" + shell.origin + "/" + name + ")"
        }).join("\n\n")
    }
  }

  Timer {
    interval: 30
    running: true
    repeat: true
    onTriggered: {
      if (!display.initialLayoutReady ||
          display.imageLoadStateAt(0) !== "ready" ||
          display.imageLoadStateAt(1) !== "ready") return
      // Reparse once while the slow transfer is in flight, and again after it
      // finishes, when the same images are also reordered. Server-side request
      // counts must not change.
      if (shell.editPhase === 0) {
        shell.editPhase = 1
        return
      }
      if (display.imageLoadStateAt(2) !== "error" ||
          display.imageLoadStateAt(3) !== "error") return
      if (shell.editPhase === 1) {
        shell.editPhase = 2
        return
      }
      console.log("NATIVE_TRANSFER_PASS: images decode, limits use the fallback, reparses do not retry")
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
