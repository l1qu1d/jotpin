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
      property size sourceSize: first && shell.finishFirst ? Qt.size(160, 120)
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
      remoteImageRequestComponent: noNetworkImage
      sourceText: shell.source
    }
  }

  function require(condition, message) {
    if (condition) return true
    console.error("NATIVE_REMOTE_FAIL: " + message)
    Qt.exit(1)
    return false
  }

  function composite(color, under) {
    return Qt.rgba(color.r * color.a + under.r * (1 - color.a),
      color.g * color.a + under.g * (1 - color.a),
      color.b * color.a + under.b * (1 - color.a), 1)
  }

  function luminance(color) {
    function linear(value) {
      return value <= 0.04045 ? value / 12.92 : Math.pow((value + 0.055) / 1.055, 2.4)
    }
    return linear(color.r) * 0.2126 + linear(color.g) * 0.7152 +
      linear(color.b) * 0.0722
  }

  function spinnerContrast(spinner, widget) {
    var ink = luminance(spinner.contentItem.strokeColor)
    var canvas = luminance(composite(widget.color,
      composite(display.background, display.surfaceBackground)))
    return (Math.max(ink, canvas) + 0.05) /
      (Math.min(ink, canvas) + 0.05)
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
        var newWidget = child(newImage, "nativeImageLoadingWidget")
        if (!require(newImage && newSpinner && newWidget,
            "switched tab should create its own image delegate")) return
        if (shell.phase === 8) {
          if (!require(!newImage.visible && !newImage.requestSource &&
              !newSpinner.running && shell.requests.length === 2,
              "hidden preview should not load any image after switching tabs")) return
          // Exercise the very same widget using a light note palette.
          display.foreground = "#202428"
          display.background = "#eceef0"
          display.surfaceBackground = "#f6f7f9"
          display.visible = true
        } else {
          if (!require(shell.requests.join("|") ===
              shell.first + "|" + shell.second + "|" + shell.third &&
              newSpinner.running && newWidget.visible,
              "showing switched tab should load its visible image")) return
          if (!require(newWidget.width === 168 && newWidget.height === 95 &&
              newWidget.width < display.width / 2 && spinnerContrast(newSpinner, newWidget) >= 4.5,
              "the light loading widget must have bounded default dimensions and contrast")) return
          console.log("NATIVE_REMOTE_PASS: bounded image widget, light/dark contrast, viewport only")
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
      var firstWidget = child(first, "nativeImageLoadingWidget")
      var secondWidget = child(second, "nativeImageLoadingWidget")
      if (!require(firstSpinner && secondSpinner && firstWidget && secondWidget,
          "image loading controls missing")) return
      if (shell.phase === 0) {
        if (!require(display.imagesReady && shell.requests.length === 0 &&
            !firstWidget.visible && display.imageLoadStateAt(0) === "deferred" &&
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
        if (!require(firstWidget.visible && !secondWidget.visible &&
            firstWidget.width === 96 && firstWidget.height === 54 &&
            firstWidget.width < display.width / 2 &&
            firstSpinner.x > 0 && firstSpinner.y > 0 &&
            Math.abs(firstSpinner.x + firstSpinner.width / 2 - firstWidget.width / 2) < 1 &&
            Math.abs(firstSpinner.y + firstSpinner.height / 2 - firstWidget.height / 2) < 1 &&
            spinnerContrast(firstSpinner, firstWidget) >= 4.5,
            "dark loading widget should honor requested width and center a legible spinner")) return
        shell.finishFirst = true
      } else if (shell.phase === 3) {
        if (!require(display.imageLoadStateAt(0) === "ready" && !firstSpinner.running &&
            display.imageRectangleAt(0).width === 96 &&
            display.imageRectangleAt(0).height === 72 && !firstWidget.visible &&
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
            !secondSpinner.running && !secondWidget.visible &&
            !display.imageRectangleAt(1) &&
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
