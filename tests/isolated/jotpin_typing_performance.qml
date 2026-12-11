import QtQuick
import QtQuick.Window
import QtTest
import Quickshell
import "./jotpin" as JotPin

// Measure delivery through the focused production TextEdit, then observe
// asynchronous preview and spelling work in the same offscreen editor.
ShellRoot {
  id: shell

  property var pad: null
  property var editor: null
  property var renderer: null
  property var sample: null
  property int bursts: 0

  QtObject {
    id: fakeShell
    property var barConfig: ({position: "top"})
    property var bar: null
    function firstPartyServiceFor(pluginId) { return null }
    function hide(pluginId) {}
  }

  JotPin.JotPin {
    shell: fakeShell
    manifest: ({id: "dev.jotpin", version: "1.0.0"})
    presentationMode: "window"
    Component.onCompleted: {
      shell.pad = this
      shell.editor = editorItemForTests()
      opened = true
    }
  }

  Connections {
    target: shell.renderer
    function onParseDispatchCountChanged() {
      if (!shell.sample) return
      shell.sample.parseDispatchedAt = Date.now()
      shell.sample.parseDispatches++
    }
    function onParseCompletionCountChanged() {
      if (!shell.sample) return
      shell.sample.parseReturnedAt = Date.now()
      shell.sample.parseRoundTripMs.push(
        shell.sample.parseReturnedAt - shell.sample.parseDispatchedAt)
    }
    function onLayoutUpdated() {
      if (!shell.sample ||
          shell.renderer.optimisticEditCount !== shell.sample.optimisticCount)
        return
      shell.sample.authoritativeLayoutAt = Date.now()
    }
  }

  Connections {
    target: shell.pad
    function onSpellcheckDispatchCountChanged() {
      if (shell.sample) shell.sample.spellDispatchedAt = Date.now()
    }
    function onSpellcheckLastMetricsChanged() {
      if (shell.sample) shell.sample.spellAcceptedAt = Date.now()
    }
    function onSpellingUnderlinePublishCountChanged() {
      if (shell.sample) shell.sample.underlinePublishedAt = Date.now()
    }
  }

  TestCase {
    name: "JotPinTypingPerformance"
    parent: shell.editor
    visible: false
    when: Boolean(shell.editor)

    function verify(condition, message) {
      if (!condition) {
        console.error("JOTPIN_TYPING_FAIL: " + message)
        Qt.exit(1)
        throw new Error(message)
      }
    }

    function waitFor(predicate, description) {
      var deadline = Date.now() + 15000
      while (!predicate() && Date.now() < deadline) wait(10)
      verify(predicate(), description)
    }

    function findRenderer(item) {
      if (typeof item.layoutMatchesCurrentInput === "function") return item
      var children = item.children || []
      for (var childIndex = 0; childIndex < children.length; childIndex++) {
        var renderer = findRenderer(children[childIndex])
        if (renderer) return renderer
      }
      return null
    }

    function sourceForSize(targetBytes) {
      var source = "# Scratch notes\n\nType into this ordinary paragraph.\n\n"
      var section = "## An example\n\n" +
        "A missspelled word alongside **bold text**, *emphasis*, " +
        "`inline code`, and a [link](https://example.com).\n\n" +
        "- [ ] A checklisst item\n- [x] A completed task\n\n" +
        "> A quotation with ordinary text.\n\n" +
        "| Column | Value |\n| --- | --- |\n| One | Two |\n\n"
      while (source.length + section.length <= targetBytes) source += section
      while (source.length < targetBytes) source += " More text."
      return source.slice(0, targetBytes)
    }

    function summary(samples) {
      var sorted = samples.slice().sort(function(a, b) { return a - b })
      return {count: sorted.length,
        p50: sorted[Math.ceil(sorted.length * 0.5) - 1],
        p95: sorted[Math.ceil(sorted.length * 0.95) - 1],
        max: sorted[sorted.length - 1]}
    }

    function prepareEditor(source, spellcheckEnabled) {
      shell.pad.setSpellcheckEnabled(spellcheckEnabled)
      shell.pad.setEditorText(source)
      waitFor(function() {
        return shell.renderer.initialLayoutReady &&
          shell.renderer.layoutSourceText === source &&
          shell.renderer.pendingStyledReconcileRequestId < 0
      }, "the workload finishes native rendering")
      if (spellcheckEnabled) {
        waitFor(function() {
          return shell.pad.spellcheckHasCheckedCandidates &&
            !shell.pad.spellingGeometryDeferred &&
            shell.pad.spellingUnderlineModel.length > 0
        }, "the workload has visible spelling underlines before editing")
      }
      shell.editor.Window.window.requestActivate()
      shell.editor.forceActiveFocus()
      waitFor(function() { return shell.editor.activeFocus },
        "the production editor receives focus")
    }

    function sendEdit(key, expected, expectedCursor, sample, metric) {
      var startedAt = Date.now()
      keyClick(key, Qt.NoModifier, 0)
      sample.lastKeyAt = Date.now()
      sample[metric].push(sample.lastKeyAt - startedAt)
      verify(shell.editor.text === expected,
        "the focused editor received each native key")
      verify(shell.editor.cursorPosition === expectedCursor &&
        shell.editor.selectionStart === shell.editor.selectionEnd,
        "each key keeps the caret at the edited source position")
      verify(shell.renderer.layoutSourceText === expected &&
        shell.renderer.layoutMatchesCurrentInput(),
        "each ordinary edit immediately updates the Live Preview projection")
      var paragraph = expected.split("\n", 4)[2]
      verify(shell.renderer.documentPlainText.indexOf(paragraph) >= 0,
        "the native text displays each typed or deleted character")
      verify(shell.renderer.optimisticEditCount > sample.optimisticCount,
        "each ordinary edit uses the optimistic projection")
      sample.optimisticCount = shell.renderer.optimisticEditCount
      wait(25)
    }

    function runBurst(bytes, spellcheckEnabled) {
      var source = sourceForSize(bytes)
      prepareEditor(source, spellcheckEnabled)
      var position = source.indexOf("ordinary") + "ordinary".length
      shell.editor.cursorPosition = position
      var prefix = source.slice(0, position)
      var suffix = source.slice(position)
      var sample = {typingMs: [], backspaceMs: [], parseRoundTripMs: [],
        parseDispatches: 0, parseDispatchedAt: 0, parseReturnedAt: 0,
        authoritativeLayoutAt: 0, spellDispatchedAt: 0, spellAcceptedAt: 0,
        underlinePublishedAt: 0,
        optimisticCount: shell.renderer.optimisticEditCount}
      var dispatchedBefore = shell.pad.spellcheckDispatchCount
      shell.sample = sample
      var typed = "abcdefghijk"
      for (var index = 0; index < typed.length; index++)
        sendEdit(typed.charAt(index), prefix + typed.slice(0, index + 1) +
          suffix, position + index + 1, sample, "typingMs")
      for (var remaining = typed.length - 1; remaining > 0; remaining--)
        sendEdit(Qt.Key_Backspace, prefix + typed.slice(0, remaining) + suffix,
          position + remaining, sample, "backspaceMs")
      var finalSource = prefix + typed.charAt(0) + suffix
      waitFor(function() {
        return sample.authoritativeLayoutAt >= sample.lastKeyAt &&
          shell.renderer.initialLayoutReady &&
          shell.renderer.layoutSourceText === finalSource &&
          shell.renderer.pendingStyledReconcileRequestId < 0
      }, "the authoritative preview reconciles the final edit")
      verify(shell.editor.activeFocus && shell.editor.text === finalSource &&
        shell.pad.liveCursorSourcePosition === position + 1,
        "reconciliation preserves the Markdown, editor focus and visible caret position")
      if (spellcheckEnabled) {
        waitFor(function() {
          return sample.spellAcceptedAt >= sample.spellDispatchedAt &&
            sample.underlinePublishedAt >= sample.spellAcceptedAt &&
            sample.spellAcceptedAt > 0
        }, "the worker reply and underline publication settle")
      }
      verify(shell.pad.spellcheckDispatchCount - dispatchedBefore ===
        (spellcheckEnabled ? 1 : 0),
        "a typing burst debounces to one spelling request when enabled")
      verify(sample.parseRoundTripMs.length > 0,
        "the parser worker returned during or after the burst")
      shell.sample = null
      shell.bursts++
      console.log("JOTPIN_TYPING_RESULT: " + JSON.stringify({
        sourceBytes: bytes, spellcheckEnabled: spellcheckEnabled,
        typingMs: summary(sample.typingMs),
        backspaceMs: summary(sample.backspaceMs),
        parserRoundTripMs: summary(sample.parseRoundTripMs),
        parseDispatches: sample.parseDispatches,
        // This includes the idle timer before the styled repaint.
        finalReconcileMs: sample.authoritativeLayoutAt - sample.parseReturnedAt,
        finalPreviewMs: sample.authoritativeLayoutAt - sample.lastKeyAt,
        spellcheckAfterKeyMs: spellcheckEnabled
          ? sample.spellDispatchedAt - sample.lastKeyAt : null,
        spellcheckRoundTripAndAcceptMs: spellcheckEnabled
          ? sample.spellAcceptedAt - sample.spellDispatchedAt : null,
        spellcheckUnderlineAfterAcceptMs: spellcheckEnabled
          ? sample.underlinePublishedAt - sample.spellAcceptedAt : null,
        spellcheckMetrics: spellcheckEnabled ? shell.pad.spellcheckLastMetrics : null
      }))
    }

    function checkContinuousTyping() {
      var source = sourceForSize(25 * 1024)
      prepareEditor(source, false)
      var cursor = source.indexOf("ordinary")
      shell.editor.cursorPosition = cursor
      var firstDispatch = shell.renderer.parseDispatchCount
      var characters = 0
      var deadline = Date.now() + 10000
      // Keep keys arriving through a stale worker reply. The next parse must
      // start even if the user never pauses long enough for the idle timer.
      while (shell.renderer.parseDispatchCount < firstDispatch + 2 &&
          Date.now() < deadline) {
        keyClick("x", Qt.NoModifier, 0)
        characters++
        wait(20)
      }
      verify(shell.renderer.parseDispatchCount >= firstDispatch + 2,
        "continuous typing cannot postpone fresh Markdown parses indefinitely")
      var expected = source.slice(0, cursor) + "x".repeat(characters) +
        source.slice(cursor)
      waitFor(function() {
        return shell.renderer.initialLayoutReady &&
          shell.renderer.pendingStyledReconcileRequestId < 0 &&
          shell.renderer.layoutSourceText === expected
      }, "continuous typing reconciles the latest source when input stops")
      verify(shell.editor.text === expected &&
        shell.pad.liveCursorSourcePosition === cursor + characters,
        "continuous typing leaves the source and rendered caret together")
    }

    function test_typing_and_backspace() {
      waitFor(function() {
        return shell.pad.presentationSettingsLoaded && !shell.pad.loadingFromFile
      }, "the production editor loads its isolated settings")
      shell.pad.rawMode = false
      shell.renderer = findRenderer(shell.editor.parent)
      verify(shell.renderer, "the production Markdown renderer is available")
      for (var bytes of [1024, 10 * 1024, 25 * 1024]) {
        runBurst(bytes, false)
        runBurst(bytes, true)
      }
      checkContinuousTyping()
      console.log("JOTPIN_TYPING_SUMMARY: " + shell.bursts)
      Qt.exit(0)
    }
  }
}
