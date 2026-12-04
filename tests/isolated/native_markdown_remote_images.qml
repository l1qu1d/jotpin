import QtQuick
import QtQuick.Window
import Quickshell

ShellRoot {
  id: shell
  readonly property string first: "https://preview.invalid/first.png"
  readonly property string second: "https://preview.invalid/second.png"
  readonly property string third: "https://preview.invalid/new-tab.png"
  property var requests: []
  property bool finishFirst: false
  property bool failSecond: false
  property int phase: 0
  readonly property string source: "![First](" + first +
    ")<!-- jotpin:image width=96 -->\n\n" +
    Array.from({length: 20}, function(_, index) {
      return "A paragraph " + index + "\n\n"
    }).join("") +
    "![Second][image-ref]\n\n[image-ref]: " + second + "\n\n" +
    "![Unsupported](data:image/png;base64,AAAA)\n"

  // A real QML delegate still owns admission, layout, status, and spinner.
  // Its backend only records source assignments and supplies synthetic states.
  Component {
    id: noNetworkImage
    Item {
      property url source: ""
      readonly property bool first: source.toString() === shell.first
      readonly property bool second: source.toString() === shell.second
      property size sourceSize: first && shell.finishFirst ? Qt.size(160, 90)
        : Qt.size(0, 0)
      property int status: !source.toString() ? Image.Null
        : first && shell.finishFirst ? Image.Ready
        : second && shell.failSecond ? Image.Error : Image.Loading
      onSourceChanged: {
        if (source.toString())
          shell.requests = shell.requests.concat([source.toString()])
      }
    }
  }

  Window {
    visible: true
    width: 420
    height: 120
    NativeMarkdownDisplay {
      id: display
      width: 420
      height: 1600
      viewportRenderingEnabled: true
      viewportHeight: 120
      viewportOverscan: 5000 // Overscan is for layout, not image requests.
      imageRequestComponent: noNetworkImage
      sourceText: shell.source
    }
  }

  function require(condition, message) {
    if (condition) return true
    console.error("NATIVE_REMOTE_FAIL: " + message)
    Qt.exit(1)
    return false
  }

  function child(item, name) {
    if (!item) return null
    if (item.objectName === name) return item
    for (var c of item.children) {
      var hit = child(c, name)
      if (hit) return hit
    }
    return null
  }

  Timer {
    interval: 20
    repeat: true
    running: true
    onTriggered: {
      if (!display.initialLayoutReady) return
      if (shell.phase >= 8) {
        var newImage = child(display, "nativeImage_0")
        var newSpinner = child(newImage, "nativeImageSpinner")
        if (!require(newImage && newSpinner,
            "switched tab should create its own image delegate")) return
        if (shell.phase === 8) {
          if (!require(!newImage.visible && !newImage.requestSource &&
              !newSpinner.running && shell.requests.length === 2,
              "hidden preview should not load any image after switching tabs")) return
          display.visible = true
        } else {
          if (!require(shell.requests.join("|") ===
              shell.first + "|" + shell.second + "|" + shell.third &&
              newSpinner.running, "showing switched tab should load its visible image")) return
          console.log("NATIVE_REMOTE_PASS: viewed sources only, no hidden-tab requests, native slot only")
          Qt.exit(0)
        }
        shell.phase++
        return
      }
      var first = child(display, "nativeImage_0")
      var second = child(display, "nativeImage_1")
      if (!require(first && second, "image delegates missing")) return
      var firstSpinner = child(first, "nativeImageSpinner")
      var secondSpinner = child(second, "nativeImageSpinner")
      if (!require(firstSpinner && secondSpinner, "spinner controls missing")) return
      if (shell.phase === 0) {
        if (!require(display.imagesReady && shell.requests.length === 0 &&
            display.imageLoadStateAt(0) === "deferred" &&
            display.imageLoadStateAt(2) === "error" && !firstSpinner.running,
            "unrevealed preview should not request sources or spin")) return
        var nativeHtml = display.htmlWithImageLoadStates(display.renderedHtml)
        if (!require(!nativeHtml.includes("preview.invalid") &&
            !nativeHtml.includes("base64,AAAA"), "native HTML leaked input URL")) return
        if (!require(display.imageInViewport(display.imageRectangleAt(0)) &&
            !display.imageInViewport(display.imageRectangleAt(1)),
            "first/second viewport geometry wasn't established")) return
        display.visible = false
        display.remoteImageLoadingEnabled = true
      } else if (shell.phase === 1) {
        if (!require(!first.visible && !first.requestSource && !firstSpinner.running &&
            !shell.requests.length, "active but hidden preview must not load")) return
        display.visible = true
      } else if (shell.phase === 2) {
        if (!require(shell.requests.join("|") === shell.first &&
            firstSpinner.visible && firstSpinner.running && !secondSpinner.running,
            "first visible image should request once and show its spinner: " +
            JSON.stringify({requests: shell.requests, visible: display.visible,
              inViewport: first.intersectsViewport, mayStart: first.remoteMayStart,
              source: first.requestSource, status: first.status,
              spinner: firstSpinner.running}))) return
        shell.finishFirst = true
      } else if (shell.phase === 3) {
        if (!require(display.imageLoadStateAt(0) === "ready" && !firstSpinner.running &&
            display.imageRectangleAt(0).width === 96 &&
            shell.requests.join("|") === shell.first,
            "one loader should supply pixels and natural size without another request")) return
        display.viewportY = display.imageRectangleAt(1).y
      } else if (shell.phase === 4) {
        if (!require(shell.requests.join("|") === shell.first + "|" + shell.second &&
            secondSpinner.visible && secondSpinner.running && !firstSpinner.running &&
            first.status === Image.Ready && !first.visible,
            "scroll should hide the ready image and load the second with a spinner")) return
        shell.failSecond = true
      } else if (shell.phase === 5) {
        if (!require(display.imageLoadStateAt(1) === "error" &&
            !secondSpinner.running && !display.imageRectangleAt(1) &&
            display.documentPlainText.includes("Image cannot be displayed."),
            "failed image should dismiss the spinner and leave readable fallback")) return
        display.viewportY = 0
      } else if (shell.phase === 6) {
        if (!require(shell.requests.length === 2 && first.visible &&
            !second.visible && !firstSpinner.running,
            "scrolling back must only show the ready image without re-request")) return
        display.visible = false
      } else {
        display.clearProjectedDocumentForLoad()
        display.sourceText = "![New tab](" + shell.third + ")"
      }
      shell.phase++
    }
  }

  Timer {
    interval: 5000
    running: true
    onTriggered: shell.require(false, "test did not settle at phase " + shell.phase)
  }
}
