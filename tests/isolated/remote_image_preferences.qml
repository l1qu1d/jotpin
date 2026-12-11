import QtQuick
import QtTest
import Quickshell
import "./jotpin" as JotPin

ShellRoot {
  id: test
  property string mode: Quickshell.env("JOTPIN_PREF_MODE")
  property int phase: 0
  property int starts: 0
  property int stops: 0
  property bool finished: false
  property var renderer: null
  property string note: ""
  property string localDimensions: ""
  property string finalMessage: ""
  property bool sawBanner: false
  property double phaseStart: Date.now()
  QtObject {
    id: fakeShell
    property var barConfig: ({position: "top"})
    property var bar: null
    function firstPartyServiceFor(pluginId) { return null }
    function hide(pluginId) {}
  }
  TestCase { id: finder; name: "RemoteImagePreferencesLookup"; when: false }
  Component {
    id: inertRequest
    Item {
      property url source: ""
      property string latched: ""
      property int status: !latched ? Image.Null :
        latched.endsWith("/ready.png") ? Image.Ready : Image.Loading
      property size sourceSize: status === Image.Ready ? Qt.size(120, 60) : Qt.size(0, 0)
      onSourceChanged: {
        if (!latched && String(source) !== "") {
          latched = String(source)
          test.starts++
        }
      }
      Component.onDestruction: if (latched) test.stops++
    }
  }
  Loader {
    id: app
    sourceComponent: Component {
      JotPin.JotPin { shell: fakeShell; manifest: ({id: "dev.jotpin"}) }
    }
    onLoaded: {
      test.renderer = finder.findChild(item, "startupRenderer")
      if (!test.renderer) return test.fail("preview surface not installed")
      // Replace the real request backend before passing any image-bearing note.
      test.renderer.remoteImageRequestComponent = inertRequest
      item.open(JSON.stringify({mode: "center", path: Quickshell.env("JOTPIN_TEST_NOTE")}))
    }
  }
  function visualChild(item, name) {
    if (item.objectName === name) return item
    var children = item.children || []
    for (var i = 0; i < children.length; i++) {
      var found = visualChild(children[i], name)
      if (found) return found
    }
    return null
  }
  function fail(message) {
    if (finished) return
    finished = true
    console.error("PREF_FAIL: " + mode + " phase " + phase + ": " + message)
    Qt.exit(1)
  }
  function next(value) { phase = value; phaseStart = Date.now() }
  function pass(message) { console.log("PREF_PASS: " + mode + " " + message) }
  function finish(pad, message) {
    finalMessage = message
    pad.schedulePersistedSettingsSave()
    next(9)
  }
  function button(id) {
    var object = finder.findChild(app.item, id)
    if (!object || !object.enabled || !object.visible)
      return fail(id + " not interactable")
    object.clicked()
  }
  Timer {
    interval: 15
    repeat: true
    running: !test.finished
    onTriggered: {
      var pad = app.item, r = test.renderer
      if (!pad || !r || !pad.presentationSettingsLoaded) return
      var banner = finder.findChild(pad, "remoteImageOnboarding")
      var viewport = finder.findChild(pad, "startupEditorViewport")
      if (!banner || !viewport) return test.fail("missing onboarding or editor surface")
      if (banner.visible) test.sawBanner = true
      var elapsed = Date.now() - test.phaseStart
      if (test.phase === 9) {
        if (elapsed < 800) return
        test.pass(test.finalMessage)
        test.finished = true
        console.log("PREF_RESULT: " + test.mode + " passed")
        Qt.exit(0)
        return
      }
      if (test.phase === 0 && pad.startupContentRevealed && r.initialLayoutReady) {
        if (r.images.length !== 3) return
        test.note = String(pad.markdownSource)
        var restored = test.mode === "restoredOff" || test.mode === "restoredOn"
        if (restored) {
          if (test.sawBanner || pad.remoteImageChoice === null ||
              (pad.showRemoteImages !== (test.mode !== "restoredOff")))
            return test.fail("legacy or restored profile wrongly prompted or lost preference")
          test.next(pad.showRemoteImages ? 2 : 3)
          return
        }
        if (!banner.visible || pad.remoteImageChoice !== null || pad.showRemoteImages ||
            !viewport.enabled || test.starts !== 0 || finder.findChild(pad, "remoteImagePromptDismiss"))
          return test.fail("fresh prompt blocked editor, was absent, or dispatched a request")
        if (test.mode === "keep") {
          test.note += "\nVisible edits before a choice."
          var input = finder.findChild(pad, "editorSourceInput")
          if (!input || !input.enabled || input.readOnly) return test.fail("source input not editable")
          input.insert(input.length, "\nVisible edits before a choice.")
        }
        test.next(1)
      } else if (test.phase === 1 && r.initialLayoutReady && elapsed >= 150) {
        if (!banner.visible || !viewport.enabled || test.starts !== 0 ||
            String(pad.markdownSource) !== test.note)
          return test.fail("prompt stopped an edit, vanished or allowed a request: " + JSON.stringify({banner: banner.visible, enabled: viewport.enabled, starts: test.starts, actual: pad.markdownSource, expected: test.note}))
        if (test.mode === "turnOff") {
          test.button("remoteImagePromptTurnOff")
          test.next(3)
        } else if (test.mode === "close" || test.mode === "hostClose") {
          if (test.mode === "close") pad.dismiss()
          else pad.close()
          if (pad.remoteImageChoice !== null || test.starts !== 0)
            return test.fail("closing recorded a choice or started a transfer")
          pad.open(JSON.stringify({mode: "center", path: Quickshell.env("JOTPIN_TEST_NOTE")}))
          test.next(8)
        } else {
          test.button("remoteImagePromptAllow")
          test.next(2)
        }
      } else if (test.phase === 2 && r.initialLayoutReady && r.images.length === 3) {
        if (elapsed < 200) return
        var readyRemote = test.visualChild(r, "nativeImage_1")
        var loadingRemote = test.visualChild(r, "nativeImage_0")
        if (!readyRemote || !loadingRemote || !readyRemote.visible ||
            loadingRemote.status !== Image.Loading ||
            r.imageLoadStateAt(1) !== "ready" || r.imageLoadStateAt(2) !== "ready") return
        if (test.starts !== 2 || !pad.showRemoteImages || banner.visible ||
            pad.remoteImageChoice === null || String(pad.markdownSource) !== test.note)
          return test.fail("explicit or restored ON failed or dispatched duplicate requests")
        if (test.mode !== "switch")
          return test.finish(pad, "previews on without a repeated prompt and note preserved")
        test.localDimensions = JSON.stringify(r.effectiveImageSize(2))
        pad.openSettings()
        test.next(4)
      } else if (test.phase === 3 && r.initialLayoutReady && r.images.length === 3 && elapsed >= 150) {
        if (test.starts !== 0 || banner.visible || pad.showRemoteImages ||
            pad.remoteImageChoice === null || r.imageLoadStateAt(2) !== "ready" ||
            r.documentPlainText.indexOf("Remote image hidden.") < 0)
          return test.fail("OFF loaded remote images, hid local image, or did not offer a fallback")
        test.finish(pad, "OFF hides remote previews and preserves local images")
      } else if (test.phase === 8 && pad.startupContentRevealed && elapsed >= 150) {
        if (!banner.visible || pad.remoteImageChoice !== null || test.starts !== 0)
          return test.fail("reopening after close did not wait for a choice")
        test.finish(pad, "reopening keeps the prompt and starts no remote requests")
      } else if (test.phase === 4 && elapsed >= 100) {
        var off = finder.findChild(pad, "remoteImagesSwitch")
        if (!off || !off.visible || !off.checked) return test.fail("missing ON Settings switch")
        off.click()
        pad.closeSettings()
        test.next(5)
      } else if (test.phase === 5 && elapsed >= 150 && r.initialLayoutReady) {
        var disabledLoading = test.visualChild(r, "nativeImage_0")
        var disabledReady = test.visualChild(r, "nativeImage_1")
        if (pad.showRemoteImages || banner.visible || test.starts !== 2 || test.stops !== 2 ||
            (disabledLoading && disabledLoading.visible) || (disabledReady && disabledReady.visible) ||
            r.imageLoadStateAt(2) !== "ready" ||
            JSON.stringify(r.effectiveImageSize(2)) !== test.localDimensions ||
            r.documentPlainText.indexOf("Remote image hidden.") < 0 ||
            String(pad.markdownSource) !== test.note)
          return test.fail("OFF did not tear down both loaders, removed local dimensions, or changed note")
        test.pass("Settings OFF releases in-flight and ready loaders; local dimensions and note are unchanged")
        pad.openSettings()
        test.next(6)
      } else if (test.phase === 6 && elapsed >= 100) {
        var on = finder.findChild(pad, "remoteImagesSwitch")
        if (!on || !on.visible || on.checked) return test.fail("missing OFF Settings switch")
        on.click()
        pad.closeSettings()
        test.next(7)
      } else if (test.phase === 7 && elapsed >= 150 && r.initialLayoutReady) {
        if (!pad.showRemoteImages || banner.visible || test.starts !== 4 ||
            r.imageLoadStateAt(1) !== "ready" || r.imageLoadStateAt(2) !== "ready")
          return test.fail("re-enabled images did not load once each or repeated the prompt")
        test.finish(pad, "re-enabling restores only visible previews without repeating onboarding")
      }
    }
  }
  Timer {
    interval: 8000
    running: !test.finished
    onTriggered: {
      var r = test.renderer
      test.fail("deadline; starts=" + test.starts + " stops=" + test.stops +
        " states=" + (r ? JSON.stringify([r.imageLoadStates, r.imageRects, r.viewportY, r.viewportHeight]) : "<none>"))
    }
  }
}
