import QtQuick
import QtQuick.Window
import QtTest
import Quickshell

ShellRoot {
  id: shell
  TestCase { id: pointer; when: false }
  property int editPhase: 0
  property int testPhase: 0
  property int cancellationTicks: 0
  property bool previewEnabled: true
  property string openedUrl: ""
  function child(item, name) {
    if (item.objectName === name) return item
    for (const c of item.children) {
      const hit = child(c, name)
      if (hit) return hit
    }
    return null
  }
  function require(condition, message) {
    if (condition) return true
    console.error("NATIVE_TRANSFER_FAIL: " + message)
    Qt.exit(1)
    return false
  }
  readonly property string origin: Quickshell.env("JOTPIN_PREVIEW_TEST_ORIGIN")

  Window {
    width: 180
    height: 1450
    visible: true

    TextEdit { id: pasteProbe; visible: false }

    NativeMarkdownDisplay {
      id: display
      anchors.fill: parent
      viewportRenderingEnabled: true
      remoteImageRequestComponent: Component { BoundedRemotePreview {} }
      remoteImageLoadingEnabled: shell.previewEnabled
      remoteImagePreferenceEnabled: shell.testPhase !== 4
      onLinkActivated: function(url) { shell.openedUrl = url }
      sourceText: (shell.editPhase ? "Unrelated edit " + shell.editPhase + "\n\n" : "") +
        (shell.editPhase === 2 ? ["redirect", "image", "large", "slow", "declared-large", "missing"]
          : ["image", "redirect", "large", "slow", "declared-large", "missing"]).map(function(name) {
          return "![" + name + "](" + shell.origin + "/" + name + ")"
        }).join("\n\n") + (shell.testPhase >= 3
          ? "\n\n![cancelled](" + shell.origin + "/cancelled)" : "")
    }
  }

  Timer {
    interval: 30
    running: true
    repeat: true
    onTriggered: {
      if (shell.testPhase === 4) {
        if (!display.initialLayoutReady || ++shell.cancellationTicks < 15) return
        if (!require(display.documentPlainText.includes("Remote image hidden.") &&
              shell.child(display, "nativeImage_6").requestSource === "",
              "turning off remote images must disarm the original request")) return
        console.log("NATIVE_TRANSFER_PASS: limits, URL actions, retry, reuse and cancellation")
        Qt.exit(0)
        return
      }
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
      if (shell.testPhase < 2 && [2, 3, 4, 5].some(
          i => display.imageLoadStateAt(i) !== "error")) return
      if (shell.editPhase === 1) {
        shell.editPhase = 2
        return
      }
      const large = shell.child(display, "nativeImage_2")
      const slow = shell.child(display, "nativeImage_3")
      const declaredLarge = shell.child(display, "nativeImage_4")
      const missing = shell.child(display, "nativeImage_5")
      if (shell.testPhase === 0) {
        if (!require(large?.failureKind === "too-large" &&
              declaredLarge?.failureKind === "too-large" &&
              slow?.failureKind === "timeout" && missing?.failureKind === "unavailable",
            "oversize, timeout and generic failures must be distinct")) return
        const url = shell.child(large, "nativeImageOriginalUrl")
        const open = shell.child(large, "nativeImageOpenOriginal")
        const copy = shell.child(large, "nativeImageCopyLink")
        const retry = shell.child(slow, "nativeImageRetry")
        if (!require(url?.visible && url.text === shell.origin + "/large" &&
              open.visible && copy.visible && retry.visible &&
              !shell.child(large, "nativeImageRetry").visible &&
              !shell.child(missing, "nativeImageRetry").visible,
            "URL and buttons must match the failure and remain visible")) return
        const point = retry.mapToItem(slow, 0, retry.height)
        if (!require(point.y <= slow.height && shell.openedUrl === "",
            "actions must fit the compact card and must not auto-open")) return
        pointer.mouseClick(open)
        pointer.mouseClick(copy)
        pasteProbe.paste()
        if (!require(shell.openedUrl === shell.origin + "/large" &&
            pasteProbe.text === shell.origin + "/large",
            "open and copy must deliver the exact original URL")) return
        shell.previewEnabled = false
        shell.testPhase = 1
        return
      }
      if (shell.testPhase === 1) {
        if (!require(!slow.retryRemote(), "inactive preview must reject retry")) return
        shell.previewEnabled = true
        shell.testPhase = 2
        Qt.callLater(function() {
          pointer.mouseClick(shell.child(slow, "nativeImageRetry"))
          if (!shell.require(display.imageLoadStateAt(3) === "loading" &&
                !slow.retryRemote(), "Retry must start once and reject duplicate clicks")) return
        })
        return
      }
      if (display.imageLoadStateAt(3) !== "ready") return
      if (!require(!shell.child(slow, "nativeImageFailureCard").visible,
          "successful retry must remove the failure card")) return
      if (shell.testPhase === 2) {
        shell.testPhase = 3
        return
      }
      const cancelled = shell.child(display, "nativeImage_6")
      if (!cancelled || cancelled.status !== Image.Loading) return
      if (++shell.cancellationTicks < 27) return
      shell.cancellationTicks = 0
      shell.testPhase = 4
    }
  }

  Timer {
    interval: 20000
    running: true
    onTriggered: {
      console.error("NATIVE_TRANSFER_FAIL: " + JSON.stringify(display.imageLoadStates))
      Qt.exit(1)
    }
  }
}
