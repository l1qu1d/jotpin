pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Window
import "SyntaxHighlight.js" as SyntaxHighlight
import "EditorModel.js" as EditorModel

// Production Live renderer: micromark/mdast owns parsing and canonical source
// offsets, while Qt's native QTextDocument owns rich-text layout.
Item {
  id: root

  property string sourceText: ""
  property color foreground: "white"
  property color background: "black"
  property color surfaceBackground: "black"
  property color accent: "white"
  property string fontFamily: "monospace"
  property url baseUrl: ""
  property string homePath: ""
  property bool interactiveEditsEnabled: true
  property bool controlKeyHeld: false
  property int bodyPixelSize: 16
  property real taskCheckboxSize: Math.max(11,
    Math.round(bodyPixelSize * 0.7))
  property int horizontalPadding: 16
  property int verticalPadding: 16
  property int cursorPosition: -1
  property real bodyCaretHeight: bodyPixelSize
  property int selectionStart: 0
  property int selectionEnd: 0
  property color selectionFill: "transparent"
  property bool selectionRenderingEnabled: true
  property var selectionRects: []
  property var selectionTargets: selectionRects
  property int selectionRevision: 0
  property int selectionGeometrySourceStart: 0
  property int selectionGeometrySourceEnd: 0
  property bool nativeSelectAllActive: false
  property int sourceRevision: 0
  property int layoutRevision: 0
  property string layoutSourceText: ""
  property int layoutCursorPosition: -1
  property bool layoutReady: false
  readonly property bool viewportGeometrySettled: layoutReady
  property bool viewportRenderingEnabled: false
  property real viewportY: 0
  property real viewportHeight: height
  property real viewportOverscan: Math.max(256, viewportHeight)
  // The editor sets this only once the preview is actually revealed.
  property bool remoteImageLoadingEnabled: false
  // Unlike transient preview visibility, disabling this preference releases
  // active remote loaders and removes their pixels without touching local images.
  property bool remoteImagePreferenceEnabled: true
  // Narrow image backend interface (source, status, sourceSize), also used by
  // the offscreen regression without opening any network connection.
  property Component imageRequestComponent: nativeImageRequest
  property Component remoteImageRequestComponent: unavailableRemoteImageRequest
  readonly property string transparentImageSlot:
    "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNgYAAAAAMAASsJTYQAAAAASUVORK5CYII="
  property int tableToolbarSourceStart: -1
  property real tableToolbarGap: 0
  readonly property string tableToolbarSlotMarker: "\u2063"
  readonly property string emptyListItemSlotMarker: "\u2064"

  property var syntaxTree: null
  property string renderedHtml: ""
  property var codeBlocks: []
  property var codeHighlightResults: []
  property var images: []
  property var imageLoadStates: []
  property var imageLoadCache: ({})
  property var imageSizeCache: ({})
  property var imageRects: []
  property var quoteRailRects: []
  property var taskCheckboxRects: []
  property int taskCheckboxGeometryRevision: 0
  property int quoteRailGeometryRevision: 0
  property int imageGeometryRevision: 0
  property int selectedImageIndex: -1
  property int previewImageIndex: -1
  property int previewImageWidth: 0
  property bool imageResizeActive: false
  property string imageResizeCorner: ""
  property real imageResizeStartPointerX: 0
  property real imageResizeStartPointerY: 0
  property real imageResizeStartWidth: 0
  property real imageResizeStartHeight: 0
  property int pendingImageResizeWidth: 0
  readonly property real imageHandleSize: Math.max(8, bodyPixelSize * 0.65)
  property int codeHighlightPendingCount: 0
  property bool codeHighlightDispatchPending: false
  property int codeFallbackPaintCount: 0
  property int codeHighlightedPaintCount: 0
  property string codePaintState: "none"
  property int pendingStyledReconcileRequestId: -1
  property var sourceToDocument: []
  property var documentToSource: []
  property var tableSourceRegions: []
  property string documentPlainText: ""
  property string documentSourceText: ""
  property var inlineCodeSourceRanges: []
  property int parseRequestId: 0
  property int settledRequestId: -1
  property bool parsePending: false
  property bool parseInFlight: false
  // Readiness for the first reveal, not for hiding subsequent edits.
  readonly property bool initialLayoutReady: layoutReady &&
    settledRequestId === parseRequestId && !parsePending && !parseInFlight &&
    codeHighlightPendingCount === 0 && !codeHighlightDispatchPending &&
    layoutSourceText === sourceText
  readonly property bool imagesReady: {
    for (let index = 0; index < images.length; index++) {
      // A remote image must not delay initial reveal: the user has to be able
      // to see the preview before it can start loading.
      if (images[index].kind === "local" &&
          imageLoadStateAt(index) === "loading") return false
    }
    return true
  }
  property bool immediateParseRequested: false
  property int parseDispatchCount: 0
  property int parseCompletionCount: 0
  property int optimisticEditCount: 0
  property int parseIdleDelayMs: 40
  property double lastLayoutRequestAt: 0
  property int mouseSelectionAnchor: -1
  property bool mouseSelectionActive: false
  property bool mouseSelectionUpdatePending: false
  property real pendingMouseSelectionX: 0
  property real pendingMouseSelectionY: 0
  property int mouseClickCount: 0
  property string mouseClickKey: ""
  property double mouseClickTimestamp: 0
  property string pendingLinkActivationTarget: ""
  property real pendingLinkPressX: 0
  property real pendingLinkPressY: 0
  property bool pendingLinkPressMoved: false
  readonly property int mouseDoubleClickInterval: Math.max(1,
    Number(Application.styleHints.mouseDoubleClickInterval) || 400)
  readonly property real linkActivationDragThreshold: Math.max(4,
    Number(Application.styleHints.startDragDistance) || 10)
  readonly property int pointerCursorShape: pointerArea.cursorShape
  readonly property string hoveredLinkTarget: pointerArea.containsMouse
    ? linkTargetForPoint(pointerArea.mouseX, pointerArea.mouseY) : ""
  readonly property bool linkPointerMarkerVisible: controlKeyHeld &&
    hoveredLinkTarget !== ""
  readonly property point linkPointerMarkerCenter: Qt.point(
    linkPointerMarker.x + linkPointerMarker.width / 2,
    linkPointerMarker.y + linkPointerMarker.height / 2)

  // QTextEdit.contentHeight excludes its top and bottom padding even though
  // cursor rectangles are offset by the top padding. Include both edges in
  // the scroll extent so the final rendered row can rise fully above the
  // viewport boundary with the same inset as the first row.
  implicitHeight: Math.max(bodyPixelSize + verticalPadding * 2,
    nativeDocument.contentHeight + verticalPadding * 2)

  signal layoutUpdated()
  signal heightIndexAdjusted(real delta, real blockTop)
  signal taskToggled(int sourcePosition)
  signal sourcePositionRequested(int sourcePosition)
  signal sourceSelectionRequested(int anchorPosition, int sourcePosition)
  signal imageResizeRequested(int sourceStart, int sourceEnd, int width)
  signal linkActivated(string target)

  function clampSourcePosition(value) {
    return Math.max(0, Math.min(Number(value) || 0, sourceText.length))
  }

  function clampDocumentPosition(value) {
    return Math.max(0, Math.min(Number(value) || 0, nativeDocument.length))
  }

  function requestLayout() {
    lastLayoutRequestAt = Date.now()
    styledReconcileTimer.stop()
    pendingStyledReconcileRequestId = -1
    sourceRevision++
    parseRequestId++
    immediateParseRequested = false
    var optimistic = interactiveEditsEnabled &&
      tryApplyOptimisticPlainEdit(String(sourceText || ""))
    if (!optimistic) {
      layoutReady = false
      layoutSourceText = ""
      layoutCursorPosition = -1
      if (!interactiveEditsEnabled) clearProjectedDocumentForLoad()
    }
    parsePending = true
    if (immediateParseRequested && !parseInFlight) {
      parseDelayTimer.stop()
      dispatchParse()
    } else if (staleRetryDeadline.running && optimistic) {
      staleRetryQuietTimer.restart()
    } else if (!interactiveEditsEnabled || (!syntaxTree && !parseInFlight))
      dispatchParse()
    else scheduleDeferredParse()
  }

  function scheduleDeferredParse() {
    // A restart-on-every-edit debounce never fires while a key is repeating.
    // Keep the first deadline so authoritative parsing advances at a bounded
    // cadence even during a continuous Enter/Backspace stream.
    if (!parseDelayTimer.running) parseDelayTimer.start()
  }

  function clearProjectedDocumentForLoad() {
    renderedHtml = ""
    inlineCodeSourceRanges = []
    codeBlocks = []
    codeHighlightResults = []
    codeHighlightPendingCount = 0
    images = []
    imageDelegateRows.clear()
    imageLoadStates = []
    imageRects = []
    quoteRailRects = []
    taskCheckboxRects = []
    selectedImageIndex = -1
    selectionRects = []
    sourceToDocument = []
    documentToSource = []
    tableSourceRegions = []
    documentPlainText = ""
    documentSourceText = ""
    nativeDocument.text = styledDocumentHtml("")
  }

  function sourceRangeTouchesImageResizeMetadata(sourceValue, startValue,
      endValue) {
    var source = String(sourceValue || "")
    var start = Math.max(0, Math.min(source.length,
      Number(startValue) || 0))
    var end = Math.max(start, Math.min(source.length,
      Number(endValue) || start))
    var metadataPattern =
      /<!--[ \t]*jotpin:image[ \t]+width[ \t]*=[ \t]*[0-9]{1,5}[ \t]*-->/ig
    var match = null
    while ((match = metadataPattern.exec(source)) !== null) {
      const metadataStart = Number(match.index)
      const metadataEnd = metadataStart + String(match[0]).length
      if ((end > start && start < metadataEnd && end > metadataStart) ||
          (end === start && start >= metadataStart &&
            start <= metadataEnd)) return true
    }
    return false
  }

  function sourceRangeTouchesImageProjection(startValue, endValue) {
    var start = Math.max(0, Number(startValue) || 0)
    var end = Math.max(start, Number(endValue) || start)

    function touchesRange(rangeStartValue, rangeEndValue) {
      var rangeStart = Math.max(0, Number(rangeStartValue) || 0)
      var rangeEnd = Math.max(rangeStart, Number(rangeEndValue) || rangeStart)
      if (rangeEnd <= rangeStart) return false
      if (end > start) return start < rangeEnd && end > rangeStart
      // A point edit at the range's outer boundary is adjacent source text,
      // while a point strictly inside changes the projected structure.
      return start > rangeStart && start < rangeEnd
    }

    var imageModels = Array.isArray(images) ? images : []
    for (let imageIndex = 0; imageIndex < imageModels.length; imageIndex++) {
      const image = imageModels[imageIndex] || {}
      if (touchesRange(image.sourceStart, image.sourceEnd)) return true
    }

    return false
  }

  function sourceRangeTouchesCodeFenceHeader(startValue, endValue) {
    var start = Math.max(0, Number(startValue) || 0)
    var end = Math.max(start, Number(endValue) || start)
    var blocks = Array.isArray(codeBlocks) ? codeBlocks : []
    for (let index = 0; index < blocks.length; index++) {
      const block = blocks[index] || {}
      const headerStart = Math.max(0, Number(block.sourceStart) || 0)
      const headerEnd = Math.max(headerStart, Number(block.codeStart) || 0)
      if (headerEnd <= headerStart) continue
      if ((end > start && start < headerEnd && end > headerStart) ||
          (end === start && start > headerStart && start < headerEnd))
        return true
    }
    return false
  }

  function sourceRangeTouchesTaskMarker(sourceValue, startValue, endValue) {
    var source = String(sourceValue || "")
    var start = Math.max(0, Math.min(source.length,
      Number(startValue) || 0))
    var end = Math.max(start, Math.min(source.length,
      Number(endValue) || start))
    var taskPattern = /(^|\n)[ \t]*(?:[-+*]|\d+[.)])[ \t]+\[([ xX])\]/g
    var match
    while ((match = taskPattern.exec(source)) !== null) {
      const statePosition = Number(match.index) + String(match[0]).length - 2
      if ((end > start && start <= statePosition && end > statePosition) ||
          (end === start && start === statePosition)) return true
    }
    return false
  }

  function sourceRangeTouchesListMarker(sourceValue, startValue, endValue) {
    var source = String(sourceValue || "")
    var start = Math.max(0, Math.min(source.length,
      Number(startValue) || 0))
    var end = Math.max(start, Math.min(source.length,
      Number(endValue) || start))
    var listPattern = /(^|\n)[ \t]*(?:[-+*]|\d+[.)])[ \t]+/g
    var match
    while ((match = listPattern.exec(source)) !== null) {
      const linePrefixLength = String(match[1] || "").length
      const markerStart = Number(match.index) + linePrefixLength
      const markerEnd = Number(match.index) + String(match[0]).length
      if ((end > start && start < markerEnd && end > markerStart) ||
          (end === start && start >= markerStart && start <= markerEnd))
        return true
    }
    return false
  }

  function headingLevelForOptimisticInsertion(sourceValue, positionValue) {
    var source = String(sourceValue || "")
    var position = Math.max(0, Math.min(source.length,
      Number(positionValue) || 0))
    var lineStart = position > 0
      ? source.lastIndexOf("\n", position - 1) + 1 : 0
    var lineEnd = source.indexOf("\n", position)
    if (lineEnd < 0) lineEnd = source.length
    var line = source.slice(lineStart, lineEnd).replace(/\r$/, "")
    var heading = /^ {0,3}(#{1,6})[ \t]+/.exec(line)
    if (!heading || position < lineStart + String(heading[0]).length ||
        !/\S/.test(line.slice(String(heading[0]).length))) return 0
    return String(heading[1]).length
  }

  function fallbackOptimisticHeadingFormat(levelValue) {
    var level = Math.max(0, Number(levelValue) || 0)
    if (level === 1)
      return {valid: true, pixelSize: Math.round(bodyPixelSize * 2), bold: true}
    if (level === 2)
      return {valid: true, pixelSize: Math.round(bodyPixelSize * 1.5), bold: true}
    if (level === 3)
      return {valid: true, pixelSize: Math.round(bodyPixelSize * 1.17), bold: true}
    if (level === 4)
      return {valid: true, pixelSize: bodyPixelSize, bold: true}
    if (level === 5)
      return {valid: true, pixelSize: Math.round(bodyPixelSize * 0.83), bold: true}
    // Qt's rich-text implementation treats h6 as body-style text under the
    // current shared h4-h6 rule. Preserve that authoritative presentation.
    if (level === 6)
      return {valid: true, pixelSize: Math.round(bodyPixelSize * 1.15), bold: false}
    return ({valid: false})
  }

  function optimisticHeadingFormat(sourceValue, sourcePosition,
      previousSourceValue, previousEndValue, oldSourceToDocumentValue) {
    var level = headingLevelForOptimisticInsertion(
      sourceValue, sourcePosition)
    if (level <= 0) return ({valid: false})
    var previousSource = String(previousSourceValue || "")
    var previousEnd = Math.max(0, Math.min(previousSource.length,
      Number(previousEndValue) || 0))
    var lineStart = sourcePosition > 0
      ? previousSource.lastIndexOf("\n", sourcePosition - 1) + 1 : 0
    var lineEnd = previousSource.indexOf("\n", previousEnd)
    if (lineEnd < 0) lineEnd = previousSource.length
    var previousLine = previousSource.slice(lineStart, lineEnd)
      .replace(/\r$/, "")
    var heading = /^ {0,3}(#{1,6})[ \t]+/.exec(previousLine)
    var contentStart = heading
      ? lineStart + String(heading[0]).length : lineStart
    var candidates = []
    for (let left = Math.min(sourcePosition - 1, lineEnd - 1);
        left >= contentStart; left--)
      candidates.push(left)
    for (let right = Math.max(previousEnd, contentStart);
        right < lineEnd; right++)
      candidates.push(right)
    var map = Array.isArray(oldSourceToDocumentValue)
      ? oldSourceToDocumentValue : []
    for (let index = 0; index < candidates.length; index++) {
      const candidate = candidates[index]
      if (/\s/.test(previousSource.charAt(candidate))) continue
      const documentStart = Number(map[candidate])
      const documentEnd = Number(map[candidate + 1])
      if (!isFinite(documentStart) || !isFinite(documentEnd) ||
          documentEnd <= documentStart) continue
      nativeDocument.select(documentStart, documentEnd)
      const referenceFont = nativeDocument.cursorSelection.font
      const result = {valid: true,
        pixelSize: Number(referenceFont.pixelSize),
        bold: Boolean(referenceFont.bold)}
      nativeDocument.deselect()
      if (result.pixelSize > 0) return result
    }
    return fallbackOptimisticHeadingFormat(level)
  }

  function applyOptimisticHeadingFormat(formatValue, documentStartValue,
      documentLengthValue) {
    var format = formatValue || {}
    var length = Math.max(0, Number(documentLengthValue) || 0)
    if (!format.valid || length <= 0) return
    var start = clampDocumentPosition(documentStartValue)
    var end = clampDocumentPosition(start + length)
    if (end <= start) return
    nativeDocument.select(start, end)
    var headingFont = nativeDocument.cursorSelection.font
    headingFont.pixelSize = Number(format.pixelSize)
    headingFont.bold = Boolean(format.bold)
    nativeDocument.cursorSelection.font = headingFont
    nativeDocument.deselect()
  }

  function tryApplyOptimisticFenceLanguageEdit(previousSourceValue,
      nextSourceValue, prefixValue, previousEndValue, nextEndValue,
      oldSourceToDocumentValue) {
    var previousSource = String(previousSourceValue || "")
    var nextSource = String(nextSourceValue || "")
    var prefix = Math.max(0, Number(prefixValue) || 0)
    var previousEnd = Math.max(prefix, Number(previousEndValue) || prefix)
    var nextEnd = Math.max(prefix, Number(nextEndValue) || prefix)
    var oldSourceToDocument = oldSourceToDocumentValue || []
    var blocks = Array.isArray(codeBlocks) ? codeBlocks : []
    var targetIndex = -1
    for (let index = 0; index < blocks.length; index++) {
      const candidate = blocks[index] || {}
      const candidateLanguageStart = Math.max(0,
        Number(candidate.languageStart) || 0)
      const candidateLanguageEnd = Math.max(candidateLanguageStart,
        Number(candidate.languageEnd) || candidateLanguageStart)
      if (prefix >= candidateLanguageStart &&
          previousEnd <= candidateLanguageEnd) {
        targetIndex = index
        break
      }
    }
    if (targetIndex < 0) return false

    var block = blocks[targetIndex] || {}
    var languageStart = Math.max(0, Number(block.languageStart) || 0)
    var languageEnd = Math.max(languageStart,
      Number(block.languageEnd) || languageStart)
    var sourceDelta = nextSource.length - previousSource.length
    var nextLanguageEnd = languageEnd + sourceDelta
    if (nextLanguageEnd < languageStart || nextLanguageEnd > nextSource.length)
      return false
    var previousLanguage = previousSource.slice(languageStart, languageEnd)
    var nextLanguage = nextSource.slice(languageStart, nextLanguageEnd)
    if (/\s/.test(previousLanguage) || /\s/.test(nextLanguage)) return false

    var previousProjection = codeLanguageProjection(previousLanguage)
    var nextProjection = codeLanguageProjection(nextLanguage)
    var previousLabel = String(previousProjection.label || "")
    var nextLabel = String(nextProjection.label || "")
    var documentStart = Number(oldSourceToDocument[languageStart])
    if (!isFinite(documentStart) || documentStart < 0 ||
        documentStart + previousLabel.length > nativeDocument.length ||
        documentPlainText.slice(documentStart,
          documentStart + previousLabel.length) !== previousLabel)
      return false

    var labelPixelSize = Math.max(1, Math.round(bodyPixelSize * 0.8))
    if (previousLabel.length > 0) {
      nativeDocument.select(documentStart, documentStart + previousLabel.length)
      const previousFont = nativeDocument.cursorSelection.font
      if (Number(previousFont.pixelSize) > 0)
        labelPixelSize = Number(previousFont.pixelSize)
      nativeDocument.deselect()
    }
    if (previousLabel.length > 0)
      nativeDocument.remove(documentStart,
        documentStart + previousLabel.length)
    if (nextLabel.length > 0)
      nativeDocument.insert(documentStart, escapeHtml(nextLabel))
    if (nextLabel.length > 0) {
      nativeDocument.select(documentStart, documentStart + nextLabel.length)
      const nextFont = nativeDocument.cursorSelection.font
      nextFont.pixelSize = labelPixelSize
      nextFont.bold = !nextProjection.placeholder
      nextFont.italic = Boolean(nextProjection.placeholder)
      nativeDocument.cursorSelection.font = nextFont
      nativeDocument.cursorSelection.color = nextProjection.placeholder
        ? Qt.rgba(foreground.r, foreground.g, foreground.b, 0.48)
        : accent
      nativeDocument.deselect()
    }

    var documentDelta = nextLabel.length - previousLabel.length
    var nextSourceToDocument = new Array(nextSource.length + 1)
    for (let before = 0; before < languageStart; before++)
      nextSourceToDocument[before] = oldSourceToDocument[before]
    for (let languageOffset = 0;
        languageOffset <= nextLanguage.length; languageOffset++) {
      nextSourceToDocument[languageStart + languageOffset] = documentStart +
        (nextLanguage.length > 0
          ? Math.round(languageOffset * nextLabel.length /
              nextLanguage.length) : 0)
    }
    for (let nextPosition = nextLanguageEnd + 1;
        nextPosition <= nextSource.length; nextPosition++) {
      const previousPosition = nextPosition - sourceDelta
      nextSourceToDocument[nextPosition] =
        Number(oldSourceToDocument[previousPosition]) + documentDelta
    }

    sourceToDocument = nextSourceToDocument
    documentPlainText = nativeDocument.getText(0, nativeDocument.length)
    documentToSource = new Array(nativeDocument.length + 1)
    mapProjectedRun(documentStart, nextLabel.length,
      languageStart, nextLanguage.length)
    for (let sourcePosition = 0; sourcePosition <= nextSource.length;
        sourcePosition++) {
      const mappedDocumentPosition = Number(sourceToDocument[sourcePosition])
      if (isFinite(mappedDocumentPosition) && mappedDocumentPosition >= 0 &&
          mappedDocumentPosition <= nativeDocument.length &&
          documentToSource[mappedDocumentPosition] === undefined)
        documentToSource[mappedDocumentPosition] = sourcePosition
    }
    fillNearestMappings(documentToSource, nativeDocument.length, 0)

    var nextBlocks = []
    for (let blockIndex = 0; blockIndex < blocks.length; blockIndex++) {
      const previousBlock = blocks[blockIndex] || {}
      const nextBlock = {}
      for (let key in previousBlock) nextBlock[key] = previousBlock[key]
      if (blockIndex === targetIndex) {
        nextBlock.language = nextLanguage
        nextBlock.languageEnd = Number(previousBlock.languageEnd) + sourceDelta
        nextBlock.codeStart = Number(previousBlock.codeStart) + sourceDelta
        nextBlock.sourceEnd = Number(previousBlock.sourceEnd) + sourceDelta
      } else if (blockIndex > targetIndex) {
        nextBlock.sourceStart = Number(previousBlock.sourceStart) + sourceDelta
        nextBlock.sourceEnd = Number(previousBlock.sourceEnd) + sourceDelta
        nextBlock.languageStart = Number(previousBlock.languageStart) + sourceDelta
        nextBlock.languageEnd = Number(previousBlock.languageEnd) + sourceDelta
        nextBlock.codeStart = Number(previousBlock.codeStart) + sourceDelta
      }
      nextBlocks.push(nextBlock)
    }
    codeBlocks = nextBlocks
    documentSourceText = nextSource
    tableSourceRegions = EditorModel.tableRegions(nextSource)
    settledRequestId = parseRequestId
    layoutSourceText = nextSource
    layoutCursorPosition = clampSourcePosition(cursorPosition)
    layoutRevision++
    layoutReady = true
    optimisticEditCount++
    rebuildSelectionRects()
    layoutUpdated()
    return true
  }

  function tryApplyOptimisticPlainEdit(nextSourceValue) {
    var previousSource = String(documentSourceText || "")
    var nextSource = String(nextSourceValue || "")
    if (!layoutReady ||
        previousSource !== String(layoutSourceText || "") ||
        previousSource === nextSource || sourceToDocument.length === 0)
      return false

    var edit = EditorModel.sourceEditBounds(previousSource, nextSource)
    var prefix = edit.start
    var previousEnd = edit.oldEnd
    var nextEnd = edit.newEnd
    var removed = previousSource.slice(prefix, previousEnd)
    var inserted = nextSource.slice(prefix, nextEnd)
    var previousCharacter = previousSource.charAt(prefix - 1)
    if ((previousCharacter === "#" && /^[ \t]/.test(inserted)) ||
        (previousCharacter === ">" && /^[^>\r\n]/.test(inserted))) {
      const markerLine = EditorModel.lineBounds(previousSource, prefix)
      if (prefix === markerLine.lineStart + markerLine.line.length &&
          /^ {0,3}(?:#{1,6}|>+)$/.test(markerLine.line)) {
        // These glyphs were visible while the line held only a marker. A
        // structural repaint replaces them when entering a heading or quote.
        immediateParseRequested = true
        return false
      }
    }
    if (!removed && /^\n+$/.test(inserted)) {
      // Equal newline runs make the insertion offset ambiguous. Place an
      // added break before the existing run, including a fence's hidden
      // closing newline, so the new row gets the first new caret position.
      while (prefix > 0 && previousSource.charAt(prefix - 1) === "\n") prefix--
      previousEnd = prefix
      nextEnd = prefix + inserted.length
    }
    // Image width metadata is intentionally absent from the rich document.
    // This must cover later resizes that replace only the width digits, not
    // just the first resize that inserts the complete metadata comment.
    if (sourceRangeTouchesImageResizeMetadata(previousSource, prefix,
          previousEnd) ||
        sourceRangeTouchesImageResizeMetadata(nextSource, prefix, nextEnd) ||
        sourceRangeTouchesImageProjection(prefix, previousEnd))
      return false
    // A fence language is a styled projection rather than raw document text.
    // Replace that projected label synchronously, preserve its source mapping,
    // and let the worker reconcile the authoritative tree in the background.
    // This keeps every repeated character and Backspace visible without a
    // transient code-body style or a caret jump to the following row.
    if (sourceRangeTouchesCodeFenceHeader(prefix, previousEnd)) {
      if (tryApplyOptimisticFenceLanguageEdit(previousSource, nextSource,
            prefix, previousEnd, nextEnd, sourceToDocument))
        return true
      immediateParseRequested = true
      return false
    }
    // Task state is represented by a dedicated QML control. Echoing the raw
    // source character into QTextDocument would briefly flash an "x" beside
    // the checkbox before the parser catches up.
    if (sourceRangeTouchesTaskMarker(previousSource, prefix, previousEnd) ||
        sourceRangeTouchesTaskMarker(nextSource, prefix, nextEnd)) {
      immediateParseRequested = true
      return false
    }
    // List markers are styled projections. Echoing a generated "- " into the
    // plain document makes the raw Markdown dash flash before the parser
    // replaces it with the themed bullet.
    if (sourceRangeTouchesListMarker(previousSource, prefix, previousEnd) ||
        sourceRangeTouchesListMarker(nextSource, prefix, nextEnd)) {
      immediateParseRequested = true
      return false
    }
    // Ordinary edits and pure line-break runs can be echoed directly into the
    // QTextDocument. This keeps every repeated Enter and newline Backspace
    // visible while the authoritative Markdown parse reconciles styling.
    // Mixed structural transitions (for example a generated list marker or
    // complete fence) still wait for the parser so raw syntax never flashes.
    var touchesLineBreak = removed.indexOf("\n") >= 0 ||
      removed.indexOf("\r") >= 0 || inserted.indexOf("\n") >= 0 ||
      inserted.indexOf("\r") >= 0
    var removedIsLineBreakRun = removed === "" ||
      /^(?:\r\n|\r|\n)+$/.test(removed)
    var insertedIsLineBreakRun = inserted === "" ||
      /^(?:\r\n|\r|\n)+$/.test(inserted)
    if (touchesLineBreak && (!removedIsLineBreakRun || !insertedIsLineBreakRun)) {
      immediateParseRequested = true
      return false
    }

    var oldSourceToDocument = sourceToDocument
    var documentStart = Number(oldSourceToDocument[prefix])
    var documentEnd = Number(oldSourceToDocument[previousEnd])
    if (!isFinite(documentStart) || !isFinite(documentEnd) ||
        documentStart < 0 || documentEnd < documentStart ||
        documentEnd > nativeDocument.length) return false

    // Choose the known semantic color instead of TextEdit's mutable cursor
    // format, which can carry a default or unrelated selection color.
    var insertionColor = foreground
    var insertionLineStart = previousSource.lastIndexOf("\n", Math.max(0, prefix - 1)) + 1
    if (/^[ \t]*>/.test(previousSource.slice(insertionLineStart, prefix)))
      insertionColor = cssColor(Qt.rgba(foreground.r, foreground.g, foreground.b, 0.78))
    for (let colorIndex = 0; colorIndex < inlineCodeSourceRanges.length; colorIndex++) {
      const colorRange = inlineCodeSourceRanges[colorIndex]
      if (prefix > colorRange.start && previousEnd < colorRange.end) {
        insertionColor = accent
        break
      }
    }

    var headingFormat = optimisticHeadingFormat(nextSource, prefix,
      previousSource, previousEnd, oldSourceToDocument)

    if (documentEnd > documentStart)
      nativeDocument.remove(documentStart, documentEnd)
    var recoveredWhitespaceStart = prefix
    var recoveredDocumentPrefix = ""
    var previousInsertionAtLineEnd = prefix >= previousSource.length ||
      previousSource.charAt(prefix) === "\n" ||
      previousSource.charAt(prefix) === "\r"
    if (!touchesLineBreak && removed.length === 0 &&
        inserted.length > 0 && previousInsertionAtLineEnd) {
      while (recoveredWhitespaceStart > 0 &&
          previousSource.charAt(recoveredWhitespaceStart - 1) === " ")
        recoveredWhitespaceStart--
      // An authoritative CommonMark render omits a single trailing source
      // space. If the user pauses after Space, both sides of that source range
      // therefore map to the same QTextDocument position. Restore the missing
      // display columns in the same insertion as the next character; otherwise
      // that character paints beside the preceding word for one frame.
      if (recoveredWhitespaceStart < prefix &&
          Number(oldSourceToDocument[recoveredWhitespaceStart]) ===
            documentStart) {
        recoveredDocumentPrefix = new Array(
          prefix - recoveredWhitespaceStart + 1).join("\u00a0")
      }
    }
    var documentInserted = recoveredDocumentPrefix + inserted
    // QTextDocument visually collapses an ordinary space while it is the last
    // character in a block. Keep that just-typed space visible in the
    // optimistic document so the next character cannot appear to jump back
    // against the preceding word. This is display-only: documentSourceText and
    // the saved Markdown retain the original ASCII space, and NBSP has the same
    // one-character source mapping.
    var insertionEndsAtLineBoundary = nextEnd >= nextSource.length ||
      nextSource.charAt(nextEnd) === "\n" ||
      nextSource.charAt(nextEnd) === "\r"
    if (!touchesLineBreak && insertionEndsAtLineBoundary &&
        / +$/.test(documentInserted)) {
      documentInserted = documentInserted.replace(/ +$/, function(spaces) {
        return new Array(spaces.length + 1).join("\u00a0")
      })
    }
    var insertedDocumentOffsets = null
    if (touchesLineBreak && inserted.length > 0) {
      // QTextDocument collapses a trailing bare newline. Bracket each source
      // line break with the same zero-width anchor used by authoritative blank
      // rows so every held Enter has a distinct immediate document position.
      documentInserted = ""
      insertedDocumentOffsets = new Array(inserted.length + 1)
      insertedDocumentOffsets[0] = 0
      let sourceOffset = 0
      while (sourceOffset < inserted.length) {
        if (inserted.charAt(sourceOffset) === "\r" &&
            inserted.charAt(sourceOffset + 1) === "\n") {
          documentInserted += "\u200b\n\u200b"
          insertedDocumentOffsets[sourceOffset + 1] =
            documentInserted.length - 1
          insertedDocumentOffsets[sourceOffset + 2] = documentInserted.length
          sourceOffset += 2
        } else if (inserted.charAt(sourceOffset) === "\n" ||
            inserted.charAt(sourceOffset) === "\r") {
          documentInserted += "\u200b\n\u200b"
          insertedDocumentOffsets[sourceOffset + 1] = documentInserted.length
          sourceOffset++
        } else {
          documentInserted += inserted.charAt(sourceOffset)
          insertedDocumentOffsets[sourceOffset + 1] = documentInserted.length
          sourceOffset++
        }
      }
    }
    if (documentInserted.length > 0) {
      // RichText insertion treats literal newlines as HTML whitespace. Use
      // a break element for each projected newline so its document offset
      // advances to the next visual row immediately.
      let fragment = escapeHtml(documentInserted)
      if (insertedDocumentOffsets) fragment = fragment.replace(/\n/g, "<br>")
      else if (/[ \t]/.test(documentInserted))
        fragment = '<span style="white-space: pre-wrap">' + fragment + "</span>"
      nativeDocument.insert(documentStart, fragment)
    }
    if (documentInserted.length > 0 &&
        !EditorModel.fencedCodeContext(previousSource, prefix)) {
      nativeDocument.select(documentStart, documentStart + documentInserted.length)
      nativeDocument.cursorSelection.color = insertionColor
      nativeDocument.deselect()
    }
    applyOptimisticHeadingFormat(headingFormat, documentStart,
      documentInserted.length)

    var sourceDelta = inserted.length - removed.length
    inlineCodeSourceRanges = inlineCodeSourceRanges.map(function(range) {
      return {start: range.start >= previousEnd ? range.start + sourceDelta : range.start,
        end: range.end > prefix ? range.end + sourceDelta : range.end}
    })
    var documentDelta = documentInserted.length -
      (documentEnd - documentStart)
    var nextSourceToDocument = new Array(nextSource.length + 1)
    for (let before = 0; before <= prefix; before++)
      nextSourceToDocument[before] = oldSourceToDocument[before]
    for (let recoveredOffset = 1;
        recoveredOffset <= prefix - recoveredWhitespaceStart;
        recoveredOffset++) {
      nextSourceToDocument[recoveredWhitespaceStart + recoveredOffset] =
        documentStart + recoveredOffset
    }
    var recoveredDocumentLength = recoveredDocumentPrefix.length
    for (let insertedOffset = 1; insertedOffset <= inserted.length;
        insertedOffset++)
      nextSourceToDocument[prefix + insertedOffset] =
        documentStart + recoveredDocumentLength + (insertedDocumentOffsets
          ? Number(insertedDocumentOffsets[insertedOffset])
          : insertedOffset)
    for (let nextPosition = nextEnd; nextPosition <= nextSource.length;
        nextPosition++) {
      const previousPosition = nextPosition - sourceDelta
      nextSourceToDocument[nextPosition] =
        Number(oldSourceToDocument[previousPosition]) + documentDelta
    }

    documentPlainText = nativeDocument.getText(0, nativeDocument.length)
    sourceToDocument = nextSourceToDocument
    // Typing only needs source-to-document geometry. Rebuild the reverse
    // map when hit testing or viewport geometry actually reads it.
    documentToSource = []
    documentSourceText = nextSource
    tableSourceRegions = EditorModel.tableRegions(nextSource)
    settledRequestId = parseRequestId
    layoutSourceText = nextSource
    layoutCursorPosition = clampSourcePosition(cursorPosition)
    layoutRevision++
    layoutReady = true
    optimisticEditCount++
    rebuildSelectionRects()
    layoutUpdated()
    return true
  }

  function characterFormatForSourceForTests(sourcePositionValue) {
    if (!layoutMatchesCurrentInput()) return ({valid: false})
    var sourcePosition = clampSourcePosition(sourcePositionValue)
    var documentStart = documentPositionForSource(sourcePosition)
    var documentEnd = documentPositionForSource(sourcePosition + 1)
    if (documentEnd <= documentStart) return ({valid: false})
    return characterFormatForDocumentForTests(documentStart)
  }

  function characterFormatForDocumentForTests(documentPositionValue) {
    var documentStart = clampDocumentPosition(documentPositionValue)
    var documentEnd = clampDocumentPosition(documentStart + 1)
    if (documentEnd <= documentStart) return ({valid: false})
    nativeDocument.select(documentStart, documentEnd)
    var selectedFont = nativeDocument.cursorSelection.font
    var result = {
      valid: true,
      pixelSize: Number(selectedFont.pixelSize),
      bold: Boolean(selectedFont.bold),
      color: String(nativeDocument.cursorSelection.color)
    }
    nativeDocument.deselect()
    return result
  }

  function colorByte(value) {
    var byte = Math.round(Math.max(0, Math.min(1,
      Number(value) || 0)) * 255).toString(16)
    return byte.length < 2 ? "0" + byte : byte
  }

  function compositeColor(value, underValue) {
    var color = value || foreground
    var under = underValue || surfaceBackground
    var alpha = Math.max(0, Math.min(1, Number(color.a)))
    return Qt.rgba(
      Number(color.r) * alpha + Number(under.r) * (1 - alpha),
      Number(color.g) * alpha + Number(under.g) * (1 - alpha),
      Number(color.b) * alpha + Number(under.b) * (1 - alpha), 1)
  }

  function cssColor(value, underValue) {
    var color = compositeColor(value, underValue || surfaceBackground)
    return "#" + colorByte(color.r) + colorByte(color.g) +
      colorByte(color.b)
  }

  function escapeHtml(value) {
    return String(value || "").replace(/&/g, "&amp;")
      .replace(/</g, "&lt;").replace(/>/g, "&gt;")
      .replace(/\"/g, "&quot;")
  }

  function styledDocumentHtml(bodyValue) {
    var foregroundCss = cssColor(foreground)
    var canvasColor = compositeColor(background, surfaceBackground)
    var mutedForeground = Qt.rgba(foreground.r, foreground.g,
      foreground.b, 0.78)
    var subtleBorder = Qt.rgba(foreground.r, foreground.g,
      foreground.b, 0.36)
    var quoteRail = Qt.rgba(foreground.r, foreground.g,
      foreground.b, 0.35)
    var codeBackground = Qt.rgba(foreground.r, foreground.g,
      foreground.b, 0.06)
    var inlineCodeBackground = Qt.rgba(accent.r, accent.g,
      accent.b, 0.16)
    var codeBackgroundCss = cssColor(codeBackground, canvasColor)
    var inlineCodeBackgroundCss = cssColor(
      inlineCodeBackground, canvasColor)
    var family = String(fontFamily || "sans-serif").replace(/'/g, "\\'")
    var paragraphGap = Math.max(4, Math.round(bodyPixelSize * 0.55))
    var blockGap = Math.max(5, Math.round(bodyPixelSize * 0.65))
    var quoteGap = Math.max(4, Math.round(bodyPixelSize * 0.4))
    var codePadding = Math.max(6, Math.round(bodyPixelSize * 0.65))
    var cellVerticalPadding = Math.max(4, Math.round(bodyPixelSize * 0.35))
    var cellHorizontalPadding = Math.max(6, Math.round(bodyPixelSize * 0.55))
    var body = String(bodyValue || "")
      .split("JOTPIN_ACCENT").join(cssColor(accent))
      .split("JOTPIN_INLINE_CODE_BG").join(inlineCodeBackgroundCss)
      .split("JOTPIN_QUOTE_RAIL").join(cssColor(quoteRail))
      .split("JOTPIN_QUOTE_TEXT").join(cssColor(mutedForeground))
      .split("JOTPIN_QUOTE_GAP").join(String(quoteGap))
      .split("JOTPIN_CODE_BG").join(codeBackgroundCss)
    return '<!DOCTYPE html><html><head><meta charset="utf-8"/>' +
      '<style type="text/css">' +
      'body{color:' + foregroundCss + ';font-family:\'' + family +
        '\';font-size:' + bodyPixelSize +
        'px;margin:0;}' +
      'p{margin-top:0;margin-bottom:0;}' +
      'p.jotpin-blank-row{margin:0;padding:0;}' +
      'h1{font-size:' + Math.round(bodyPixelSize * 1.55) +
        'px;margin-top:0;margin-bottom:0;}' +
      'h2{font-size:' + Math.round(bodyPixelSize * 1.3) +
        'px;margin-top:0;margin-bottom:0;}' +
      'h3{font-size:' + Math.round(bodyPixelSize * 1.15) +
        'px;margin-top:0;margin-bottom:0;}' +
      'h4,h5,h6{font-size:' + Math.round(bodyPixelSize * 1.15) +
        'px;margin-top:0;margin-bottom:0;}' +
      'a{color:' + foregroundCss + ';text-decoration:underline;}' +
      'blockquote{color:' + cssColor(mutedForeground) +
        ';margin-left:' + Math.round(bodyPixelSize * 1.2) +
        'px;margin-right:' + cellVerticalPadding +
        'px;border-left:2px solid ' + cssColor(quoteRail) + ';}' +
      '.jotpin-list{margin:0;padding:0;}' +
      '.jotpin-list-item,.jotpin-task-list-item{' +
        'margin:0;padding:0;}' +
      '.jotpin-quote td{border:0;padding:0;}' +
      '.jotpin-code-block td{border:0;}' +
      '.jotpin-image{margin:0;padding:0;}' +
      '.jotpin-image-caption{color:' + cssColor(mutedForeground) + ';}' +
      '.jotpin-image-status{color:' + cssColor(mutedForeground) +
        ';font-style:italic;}' +
      '.jotpin-inline-code{font-family:monospace;}' +
      'code{font-family:monospace;}' +
      'pre{font-family:monospace;background-color:' +
        codeBackgroundCss + ';color:' + foregroundCss +
        ';margin-top:0;margin-bottom:0' +
        'px;padding:' + codePadding + 'px;}' +
      'table{border-collapse:collapse;margin-top:0;margin-bottom:0;}' +
      'table.jotpin-table-helper-space{border:0;margin:0;width:1px;height:' +
        Math.max(0, Math.round(tableToolbarGap)) + 'px;}' +
      'table.jotpin-table-helper-space td{border:0;padding:0;width:1px;height:' +
        Math.max(0, Math.round(tableToolbarGap)) +
        'px;font-size:' + Math.max(1, Math.round(tableToolbarGap)) +
        'px;line-height:' + Math.max(1, Math.round(tableToolbarGap)) +
        'px;color:transparent;}' +
      'th,td{border:1px solid ' + cssColor(subtleBorder) +
        ';padding:' + cellVerticalPadding + 'px ' +
        cellHorizontalPadding + 'px;}' +
      'th{font-weight:bold;background-color:' + codeBackgroundCss + ';}' +
      'hr{height:1px;border-width:0;background-color:' +
        cssColor(Qt.rgba(foreground.r, foreground.g,
          foreground.b, 0.45)) + ';}' +
      '</style></head><body>' + body + '</body></html>'
  }

  function codeLanguageLabel(value) {
    var token = String(value || "").trim().split(/\s+/)[0] || ""
    token = token.replace(/^\./, "")
    if (!token || /^(?:none|plain|text|txt)$/i.test(token)) return ""
    return SyntaxHighlight.languageLabel(token) || token
  }

  function codeLanguageProjection(value) {
    var token = String(value || "").trim().split(/\s+/)[0] || ""
    token = token.replace(/^\./, "")
    return token
      ? {label: codeLanguageLabel(token) || token, placeholder: false}
      : {label: "Language", placeholder: true}
  }


  function imageLoadStateAt(indexValue) {
    var index = Math.max(0, Number(indexValue) || 0)
    var state = index < imageLoadStates.length
      ? String(imageLoadStates[index] || "") : ""
    return state === "ready" || state === "error" || state === "deferred"
      ? state : "loading"
  }

  function imageSourceUrl(model) {
    var raw = String(model && model.url || "")
    if (!raw) return ""
    var encoded = ""
    try {
      encoded = encodeURI(raw).replace(/%25([a-f0-9]{2})/ig, "%$1")
    } catch (error) {
      return ""
    }
    if (model.kind === "remote") return encoded
    if (model.kind !== "local") return ""
    if (raw.indexOf("~/") === 0 && String(homePath || ""))
      return "file://" + encodeURI(String(homePath).replace(/\/+$/, "")) +
        encoded.slice(1)
    if (raw.charAt(0) === "/") return "file://" + encoded
    var localBase = String(baseUrl || "")
    if (localBase && localBase.toLowerCase().indexOf("file://") !== 0) return ""
    return localBase ? localBase.replace(/\/+$/, "") + "/" + encoded
      : String(Qt.resolvedUrl(encoded))
  }

  function reconcileImageDelegates(nextImages) {
    // Keep request ownership stable across ordinary reparses. Source offsets,
    // alt text and dimensions can change without changing the referenced image.
    var rows = nextImages.map(function(image) {
      var kind = String(image && image.kind || "")
      var url = String(image && image.url || "")
      return {imageIdentity: JSON.stringify([kind, url]), imageKind: kind, imageUrl: url}
    })
    var remaining = new Map()
    for (const row of rows)
      remaining.set(row.imageIdentity, (remaining.get(row.imageIdentity) || 0) + 1)
    var discard = []
    for (let old = 0; old < imageDelegateRows.count; old++) {
      const identity = imageDelegateRows.get(old).imageIdentity
      const count = remaining.get(identity) || 0
      if (count) remaining.set(identity, count - 1)
      else discard.push(old)
    }
    for (let drop = discard.length - 1; drop >= 0; drop--)
      imageDelegateRows.remove(discard[drop])
    for (let next = 0; next < rows.length; next++) {
      const row = rows[next]
      let current = next
      while (current < imageDelegateRows.count &&
          imageDelegateRows.get(current).imageIdentity !== row.imageIdentity)
        current++
      if (current >= imageDelegateRows.count) imageDelegateRows.insert(next, row)
      else if (current !== next) imageDelegateRows.move(current, next, 1)
    }
  }

  function remoteFailureKindAt(index) {
    var model = images[index]
    var delegate = imageDelegates.itemAt(index) as ImageDelegate
    return model && model.kind === "remote" && delegate &&
      delegate.ownerUrl === String(model.url || "") ? delegate.failureKind : ""
  }

  function imageHasDocumentObject(index) {
    var model = images[index]
    var state = imageLoadStateAt(index)
    return Boolean(model) &&
      (model.kind !== "remote" || root.remoteImagePreferenceEnabled) &&
      (state === "ready" || model.kind === "remote" &&
        (state !== "error" || remoteFailureKindAt(index) !== ""))
  }

  function imageInViewport(geometry) {
    if (!geometry || geometry.requestId !== parseRequestId ||
        !layoutMatchesCurrentInput() || !visible ||
        !viewportRenderingEnabled || viewportHeight <= 0 ||
        (root.Window.window &&
          root.Window.window.visibility === Window.Minimized)) return false
    return geometry.y < viewportY + viewportHeight &&
      geometry.y + geometry.height > viewportY &&
      geometry.x < width && geometry.x + geometry.width > 0
  }

  function cachedImageLoadState(urlValue) {
    var state = String(imageLoadCache[String(urlValue || "")] || "")
    return state === "ready" || state === "error" ? state : ""
  }

  function imageFallbackText(indexValue, stateValue) {
    var index = Math.max(0, Number(indexValue) || 0)
    var model = index < images.length ? images[index] || {} : {}
    var state = String(stateValue || imageLoadStateAt(index))
    var disabled = model.kind === "remote" && !root.remoteImagePreferenceEnabled
    if (!disabled && state !== "error") return "Loading image..."
    var message = disabled ? "Remote image hidden." : "Image cannot be displayed."
    var alt = String(model.alt || "")
    return Boolean(model.standalone) || !alt
      ? message : message + " " + alt
  }

  function setImageLoadState(indexValue, requestIdValue, urlValue,
      stateValue) {
    var index = Math.max(0, Number(indexValue) || 0)
    if (Number(requestIdValue) !== parseRequestId || index >= images.length)
      return
    var model = images[index] || {}
    if (String(model.url || "") !== String(urlValue || "") ||
        (model.kind === "remote" && !root.remoteImagePreferenceEnabled)) return
    var state = String(stateValue || "loading")
    if (state !== "ready" && state !== "error") state = "loading"
    if (imageLoadStateAt(index) === state) return
    var nextStates = imageLoadStates.slice()
    while (nextStates.length < images.length) nextStates.push("loading")
    nextStates[index] = state
    imageLoadStates = nextStates
    var resolved = imageSourceUrl(model)
    if (model.kind === "local" && resolved) {
      const nextCache = Object.assign({}, imageLoadCache)
      nextCache[resolved] = state
      imageLoadCache = nextCache
    }
    // Rebuild the same native document after the asynchronous load result so
    // a failed QTextDocument image object is never left as Qt's broken-file
    // icon. The canonical Markdown source is unchanged.
    if (refreshStyledDocument()) {
      layoutReady = false
      settleCurrentDocument()
    }
  }

  function effectiveImageSize(index) {
    var model = images[index] || {}
    if (imageLoadStateAt(index) === "error" && remoteFailureKindAt(index)) {
      const cardWidth = Math.min(320, Math.max(48, width - horizontalPadding * 2))
      return {width: cardWidth, height: cardWidth >= 292 ? 85
        : cardWidth >= 190 ? 156 : 198}
    }
    var natural = imageSizeCache[imageSourceUrl(model)]
    if (!natural || natural.width <= 0 || natural.height <= 0) {
      if (model.kind !== "remote") return null
      // Before the real image loads, reserve a compact slot in the document.
      const slotWidth = Math.min(Math.max(48, width - horizontalPadding * 2),
        Number(model.width) || 168)
      return {width: slotWidth, height: Math.max(32, Math.round(slotWidth * 9 / 16))}
    }
    var requested = index === previewImageIndex && previewImageWidth > 0
      ? previewImageWidth : Number(model.width) || natural.width
    var imageWidth = Math.min(Math.max(48, width - horizontalPadding * 2), requested)
    return {width: imageWidth, height: imageWidth * natural.height / natural.width}
  }

  function htmlWithImageLoadStates(value) {
    var index = 0
    return String(value || "").replace(/<img\b(?:[^>"']|"[^"]*"|'[^']*')*>/ig,
      function() {
        var current = index++
        var model = images[current] || {}
        if (!imageHasDocumentObject(current))
          return '<span class="jotpin-image-status">' +
            escapeHtml(imageFallbackText(current)) + '</span>'
        var size = effectiveImageSize(current)
        var source = model.kind === "remote" ? transparentImageSlot : imageSourceUrl(model)
        // Both local paths share this exact approved URL. Remote documents
        // get only the built-in, transparent layout slot.
        var tag = '<img src="' + escapeHtml(source) +
          '" alt="' + escapeHtml(model.alt || "") + '"'
        if (model.title) tag += ' title="' + escapeHtml(model.title) + '"'
        if (size) tag += ' width="' + Math.max(1, Math.round(size.width)) + '"'
        if (size && model.kind === "remote")
          tag += ' height="' + Math.max(1, Math.round(size.height)) + '"'
        return tag + ">"
      }
    )
  }

  function tableOrdinalForSourceStart(sourceStartValue) {
    var target = Number(sourceStartValue)
    if (!isFinite(target) || target < 0 || !syntaxTree) return -1
    var ordinal = 0
    var found = -1

    function visit(node) {
      if (!node || found >= 0) return
      if (String(node.type || "") === "table") {
        if (Number(node.position?.start?.offset) === target) {
          found = ordinal
          return
        }
        ordinal++
      }
      var children = Array.isArray(node.children) ? node.children : []
      // Qt 6.12.1 qmllint skips member checks when a nested JS function
      // declares a block-scoped local. Keep this index function-scoped.
      var index
      for (index = 0; index < children.length; index++)
        visit(children[index])
    }

    visit(syntaxTree)
    return found
  }

  function htmlWithActiveTableGap(value) {
    var html = String(value || "")
    if (tableToolbarGap <= 0) return html
    var targetOrdinal = tableOrdinalForSourceStart(tableToolbarSourceStart)
    if (targetOrdinal < 0) return html
    // The renderer also uses borderless tables to lay out code blocks and
    // blockquotes. Only GFM tables carry border=1, so do not count those
    // internal layout tables when locating the active Markdown table.
    var expression = /<table\b[^>]*>/ig
    var ordinal = 0
    return html.replace(expression, function(match) {
      if (!/\bborder\s*=\s*(?:"1"|'1'|1)(?=\s|\/?\>)/i.test(match))
        return match
      if (ordinal++ !== targetOrdinal) return match
      return '<table class="jotpin-table-helper-space"><tr><td>' +
        '&#8291;</td></tr></table>' + match
    })
  }

  function htmlWithEmptyListItemSlots(value) {
    var html = String(value || "")
    // QTextDocument collapses a paragraph containing only a visible list
    // marker onto the preceding paragraph. Give parsed empty list items an
    // invisible document character so their caret owns a real visual row.
    return html.replace(
      /(<p class="jotpin-list-item">)((?:\u00a0\u00a0)*(?:• |\d+\. ))(<\/p>)/g,
      "$1$2<span class=\"jotpin-empty-list-slot\">&#8292;</span>$3")
  }

  function listItemStyle(prefixLength) {
    var hangingIndent = Math.max(1,
      Number(prefixLength) * bodyPixelSize * 0.58)
    return ' style="margin:0 0 0 ' + hangingIndent +
      'px;padding:0;text-indent:-' + hangingIndent + 'px"'
  }

  function htmlWithListHangingIndents(value) {
    var html = String(value || "")
    html = html.replace(
      /<p class="jotpin-list-item">((?:\u00a0\u00a0)*(?:• |\d+\. ))/g,
      function(match, prefix) {
        return '<p class="jotpin-list-item"' +
          listItemStyle(String(prefix || "").length) + '>' + prefix
      })
    return html.replace(
      /<p class="jotpin-task-list-item">((?:\u00a0\u00a0)*)<span\b/g,
      function(match, indentation) {
        // Checkbox projection occupies three glyph columns and is followed by
        // the source separator before task text, for four columns total.
        return '<p class="jotpin-task-list-item"' +
          listItemStyle(String(indentation || "").length + 4) + '>' +
          indentation + '<span'
      })
  }

  function refreshStyledDocument() {
    if (!renderedHtml) {
      codePaintState = "none"
      nativeDocument.text = styledDocumentHtml("")
      imageGeometryTimer.restart()
      return true
    }
    var body = htmlWithImageLoadStates(
      htmlWithListHangingIndents(htmlWithEmptyListItemSlots(
        htmlWithActiveTableGap(renderedHtml))))
    var blocks = Array.isArray(codeBlocks) ? codeBlocks : []
    var results = Array.isArray(codeHighlightResults)
      ? codeHighlightResults : []
    for (let pendingIndex = 0; pendingIndex < blocks.length;
         pendingIndex++) {
      // Keep the already-painted, optimistically updated code document until
      // Highlight.js has resolved every block for this exact source revision.
      // Painting fallback HTML here and replacing it milliseconds later is the
      // per-character syntax-color flash reported during code-body typing.
      if (results[pendingIndex] === undefined) return false
    }
    var usedCodeFallback = false
    for (let index = 0; index < blocks.length; index++) {
      const block = blocks[index] || {}
      const token = String(block.token || "")
      if (!token) continue
      const highlighted = results[index]
      let replacement = highlighted !== undefined && String(highlighted)
        ? String(highlighted) : String(block.fallbackHtml || "")
      if (highlighted === undefined || !String(highlighted))
        usedCodeFallback = true
      const languageProjection = codeLanguageProjection(block.language)
      const languageLabel = String(languageProjection.label || "")
      const languageColor = languageProjection.placeholder
        ? cssColor(Qt.rgba(foreground.r, foreground.g, foreground.b, 0.48))
        : cssColor(accent)
      const languageMarkup = languageProjection.placeholder
        ? '<i>' + escapeHtml(languageLabel) + '</i>'
        : '<b>' + escapeHtml(languageLabel) + '</b>'
      replacement = '<font color="' + languageColor + '"><small>' +
        languageMarkup + '</small></font><br/>' + replacement
      body = body.split(token).join(replacement)
    }
    if (blocks.length === 0) {
      codePaintState = "none"
    } else if (usedCodeFallback) {
      codePaintState = "fallback"
      codeFallbackPaintCount++
    } else {
      codePaintState = "highlighted"
      codeHighlightedPaintCount++
    }
    nativeDocument.text = styledDocumentHtml(body)
    imageGeometryTimer.restart()
    return true
  }

  function codeHighlightDark() {
    return Number(background.r) * 0.2126 +
      Number(background.g) * 0.7152 + Number(background.b) * 0.0722 < 0.5
  }

  function dispatchCodeHighlights() {
    var blocks = Array.isArray(codeBlocks) ? codeBlocks : []
    codeHighlightPendingCount = blocks.length
    if (blocks.length === 0) {
      codeHighlightDispatchPending = false
      return
    }
    if (!codeHighlightWorker.ready) {
      codeHighlightDispatchPending = true
      return
    }
    codeHighlightDispatchPending = false
    for (let index = 0; index < blocks.length; index++) {
      const block = blocks[index] || {}
      codeHighlightWorker.sendMessage({
        type: "highlight",
        key: String(parseRequestId) + ":" + String(index),
        code: String(block.code || ""),
        language: String(block.language || ""),
        dark: codeHighlightDark()
      })
    }
  }

  function settleCurrentDocument() {
    settleTimer.requestId = parseRequestId
    settleTimer.attempts = 0
    settleTimer.restart()
  }

  function scheduleStyledReconcile(requestIdValue) {
    pendingStyledReconcileRequestId = Number(requestIdValue)
    // Count the work already spent parsing toward the input idle period.
    // The timer still defers repaint to another event even when it has elapsed.
    var elapsed = Math.max(0, Date.now() - lastLayoutRequestAt)
    styledReconcileTimer.interval = Math.max(0,
      Math.max(60, parseIdleDelayMs) - elapsed)
    styledReconcileTimer.restart()
  }

  function reconcileProjectedDocument() {
    var requestId = Number(pendingStyledReconcileRequestId)
    pendingStyledReconcileRequestId = -1
    if (requestId !== parseRequestId || parseInFlight || parsePending ||
        documentSourceText !== String(sourceText || "") ||
        layoutSourceText !== String(sourceText || "") || !layoutReady)
      return false
    if (!refreshStyledDocument()) return false
    // Both documents represent this exact source revision. Rebuild the maps in
    // the same event as the repaint so a newly arriving key can never observe
    // a replaced QTextDocument paired with the prior mapping table.
    rebuildMappings(requestId)
    return true
  }

  function dispatchParse() {
    if (!parserWorker.ready || parseInFlight) {
      parsePending = true
      return
    }
    parseDelayTimer.stop()
    staleRetryQuietTimer.stop()
    staleRetryDeadline.stop()
    parsePending = false
    parseInFlight = true
    parseDispatchCount++
    parserWorker.sendMessage({
      type: "parse",
      key: String(parseRequestId),
      source: String(sourceText || "")
    })
  }

  function collectLeafSegments(node, result, insideTable, imageState) {
    if (!node) return
    var currentImageState = imageState || {}
    var type = String(node.type || "")
    var leafInsideTable = Boolean(insideTable) || type === "table"
    var children = Array.isArray(node.children) ? node.children : []
    if (children.length > 0) {
      for (let childIndex = 0; childIndex < children.length; childIndex++)
        collectLeafSegments(children[childIndex], result, leafInsideTable,
          currentImageState)
      if ((type === "link" || type === "linkReference" || type === "heading" ||
          type === "emphasis" || type === "strong" || type === "delete") &&
          node.position) {
        const last = children[children.length - 1].position
        if (last && last.end.offset < node.position.end.offset)
          result.push({type: "hiddenTail", start: last.end.offset,
            end: node.position.end.offset})
      }
      return
    }
    if (!node.position || !node.position.start || !node.position.end) return
    if (type === "text" || type === "inlineCode" || type === "code" ||
        type === "blank" || type === "placeholder" || type === "thematicBreak") {
      result.push({
        type: type,
        value: String(node.value || ""),
        start: Number(node.position.start.offset),
        end: Number(node.position.end.offset),
        insideTable: leafInsideTable
      })
    } else if (type === "image" || type === "imageReference") {
      const imageIndex = currentImageState[Number(node.position.start.offset)]
      if (imageIndex === undefined) return
      result.push({
        type: "image",
        imageIndex: imageIndex,
        value: String(node.alt || ""),
        start: Number(node.position.start.offset),
        end: Number(node.position.end.offset),
        insideTable: leafInsideTable
      })
    }
  }

  function mapRun(documentMap, sourceMap, documentStart, sourceStart, length) {
    var count = Math.max(0, Number(length) || 0)
    // The maps are sized once per rebuild. Use their bounds for this run so
    // each character lookup stays in JavaScript.
    var documentEnd = documentMap.length - 1
    var sourceEnd = sourceMap.length - 1
    for (let offset = 0; offset <= count; offset++) {
      const documentPosition = Math.max(0, Math.min(documentStart + offset, documentEnd))
      const sourcePosition = Math.max(0, Math.min(sourceStart + offset, sourceEnd))
      documentMap[documentPosition] = sourcePosition
      sourceMap[sourcePosition] = documentPosition
    }
  }

  function mapProjectedRun(documentStart, documentLength,
      sourceStart, sourceLength) {
    var documentMap = documentToSource
    var sourceMap = sourceToDocument
    var documentEnd = documentMap.length - 1
    var sourceEnd = sourceMap.length - 1
    var safeDocumentLength = Math.max(0, Number(documentLength) || 0)
    var safeSourceLength = Math.max(0, Number(sourceLength) || 0)
    for (let documentOffset = 0; documentOffset <= safeDocumentLength;
         documentOffset++) {
      const sourceOffset = safeDocumentLength > 0
        ? Math.round(documentOffset * safeSourceLength / safeDocumentLength) : 0
      documentMap[Math.max(0, Math.min(documentStart + documentOffset, documentEnd))] =
        Math.max(0, Math.min(sourceStart + sourceOffset, sourceEnd))
    }
    for (let sourceOffset = 0; sourceOffset <= safeSourceLength;
         sourceOffset++) {
      const documentOffset = safeSourceLength > 0
        ? Math.round(sourceOffset * safeDocumentLength / safeSourceLength) : 0
      sourceMap[Math.max(0, Math.min(sourceStart + sourceOffset, sourceEnd))] =
        Math.max(0, Math.min(documentStart + documentOffset, documentEnd))
    }
  }

  function mapCodeLanguageLabels() {
    var blocks = Array.isArray(codeBlocks) ? codeBlocks : []
    var documentSearch = 0
    for (let index = 0; index < blocks.length; index++) {
      const block = blocks[index] || {}
      const projection = codeLanguageProjection(block.language)
      const label = String(projection.label || "")
      const languageStart = clampSourcePosition(block.languageStart)
      const languageEnd = clampSourcePosition(block.languageEnd)
      if (!label || languageEnd < languageStart) continue

      const codeStart = clampSourcePosition(block.codeStart)
      const codeDocumentPosition = sourceToDocument[codeStart]
      let labelDocumentPosition = -1
      if (codeDocumentPosition !== undefined &&
          Number(codeDocumentPosition) >= documentSearch) {
        labelDocumentPosition = documentPlainText.lastIndexOf(
          label, Math.max(documentSearch,
            Number(codeDocumentPosition) - 1))
        if (labelDocumentPosition < documentSearch)
          labelDocumentPosition = -1
      }
      if (labelDocumentPosition < 0)
        labelDocumentPosition = documentPlainText.indexOf(label, documentSearch)
      if (labelDocumentPosition < 0) continue

      mapProjectedRun(labelDocumentPosition, label.length,
        languageStart, languageEnd - languageStart)

      // The opening fence is hidden by the styled language header. Anchor its
      // first source boundary to that header instead of leaving it on the end
      // of a preceding synthetic blank row. Without this explicit boundary,
      // the final blank newline and the opening fence can share one caret row,
      // making the blank row impossible to distinguish or select visually.
      const fenceStart = clampSourcePosition(block.sourceStart)
      sourceToDocument[fenceStart] = labelDocumentPosition

      // An empty fenced body has no leaf text for mapLeafSegment() to anchor.
      // Keep its first editable source position on the visual row after the
      // language header instead of letting nearest-neighbor filling collapse
      // it back onto the end of the header label.
      if (String(block.code || "") === "") {
        const emptyCodeDocumentPosition = clampDocumentPosition(
          labelDocumentPosition + label.length + 1)
        sourceToDocument[codeStart] = emptyCodeDocumentPosition
        documentToSource[emptyCodeDocumentPosition] = codeStart
      }
      documentSearch = labelDocumentPosition + label.length
    }
  }

  function mapEmptyListItems() {
    var emptyItems = []
    function collect(node) {
      if (!node) return
      var children = Array.isArray(node.children) ? node.children : []
      if (String(node.type || "") === "listItem" && children.length === 0 &&
          node.position && node.position.start && node.position.end) {
        emptyItems.push({
          start: Number(node.position.start.offset),
          end: Number(node.position.end.offset)
        })
      }
      var index
      for (index = 0; index < children.length; index++)
        collect(children[index])
    }
    collect(syntaxTree)

    var documentSearch = 0
    for (let itemIndex = 0; itemIndex < emptyItems.length; itemIndex++) {
      const item = emptyItems[itemIndex]
      const slot = documentPlainText.indexOf(
        emptyListItemSlotMarker, documentSearch)
      if (slot < 0) break
      const markerText = sourceText.slice(item.start, item.end)
      const markerLength = Math.max(1, markerText.length)
      const markerStart = Math.max(documentSearch, slot - markerLength)
      mapProjectedRun(markerStart, slot - markerStart,
        item.start, item.end - item.start)
      sourceToDocument[clampSourcePosition(item.end)] = slot
      documentToSource[clampDocumentPosition(slot)] =
        clampSourcePosition(item.end)
      documentSearch = slot + 1
    }
  }

  function normalizedDocumentText(value) {
    return String(value || "").replace(/[\u2028\u2029]/g, "\n")
      .replace(/\u00a0/g, " ")
  }

  function exactSegmentDocumentPosition(segment, documentStart, layoutText) {
    if (!segment) return -1
    var value = String(segment.value || "")
    if (!value) return -1
    var start = Math.max(0, Number(documentStart) || 0)
    return segment.type === "code"
      ? normalizedDocumentText(layoutText).indexOf(value, start)
      : layoutText.indexOf(value, start)
  }

  function firstSegmentDocumentPosition(segment, documentStart, layoutText) {
    var exact = exactSegmentDocumentPosition(segment, documentStart, layoutText)
    if (exact >= 0) return exact
    var match = /\S+/.exec(String(segment && segment.value || ""))
    return match ? layoutText.indexOf(
      String(match[0] || ""), Math.max(0, Number(documentStart) || 0)) : -1
  }

  function mapLeafSegment(segment, searchState, layoutSource, layoutText) {
    var value = String(segment.value || "")
    var sourceStart = Math.max(0, Math.min(Number(segment.start) || 0,
      layoutSource.length))
    var sourceEnd = Math.max(0, Math.min(Number(segment.end) || 0,
      layoutSource.length))
    var sourceSlice = layoutSource.slice(sourceStart, sourceEnd)
    var valueOffset = sourceSlice.indexOf(value)
    var contentSourceStart = valueOffset >= 0
      ? sourceStart + valueOffset : sourceStart
    var sourceMap = sourceToDocument
    var documentMap = documentToSource

    if (segment.type === "hiddenTail") {
      const endPosition = sourceMap[sourceStart]
      if (endPosition !== undefined)
        for (let offset = sourceStart + 1; offset <= sourceEnd; offset++)
          sourceMap[offset] = endPosition
      return
    }
    if (segment.type === "placeholder" || segment.type === "blank") {
      const slot = layoutText.indexOf(value, searchState.document)
      if (slot >= 0) {
        mapProjectedRun(slot, 0, sourceStart, sourceEnd - sourceStart)
        if (segment.type === "placeholder") documentMap[slot] = sourceEnd
        searchState.document = slot + 1
      }
      return
    }
    if (segment.type === "thematicBreak") {
      let previous = searchState.document
      while (layoutText.charAt(previous) === "\ufdd1") previous++
      const separator = layoutText.indexOf("\u2029", previous)
      // QTextDocument represents an HR as an empty block. Its first caret
      // position follows the preceding paragraph's separator.
      const rule = searchState.document === 0 && !searchState.leadingRule
        ? 0 : separator >= 0 ? separator + 1 : previous
      mapProjectedRun(rule, 0, sourceStart, sourceEnd - sourceStart)
      documentMap[rule] = sourceEnd
      searchState.document = rule
      searchState.leadingRule = true
      return
    }

    if (segment.type === "image") {
      const imageIndex = Math.max(0, Number(segment.imageIndex) || 0)
      const imageState = imageLoadStateAt(imageIndex)
      const caption = String(segment.value || "")
      if (imageHasDocumentObject(imageIndex)) {
        const imageDocumentPosition = layoutText.indexOf(
          "\ufffc", searchState.document)
        if (imageDocumentPosition >= 0) {
          mapProjectedRun(imageDocumentPosition, 1,
            sourceStart, sourceEnd - sourceStart)
          searchState.document = imageDocumentPosition + 1
        }
      } else {
        const fallback = imageFallbackText(imageIndex, imageState)
        const fallbackPosition = fallback
          ? layoutText.indexOf(fallback, searchState.document) : -1
        if (fallbackPosition >= 0) {
          mapProjectedRun(fallbackPosition, fallback.length,
            sourceStart, sourceEnd - sourceStart)
          searchState.document = fallbackPosition + fallback.length
        }
      }
      const captionPosition = caption
        ? layoutText.indexOf(caption, searchState.document) : -1
      if (captionPosition >= 0) {
        const captionSourceOffset = sourceSlice.indexOf(caption)
        const captionSourceStart = captionSourceOffset >= 0
          ? sourceStart + captionSourceOffset : sourceStart
        mapRun(documentMap, sourceMap, captionPosition, captionSourceStart,
          caption.length)
        if (imageHasDocumentObject(imageIndex)) {
          sourceMap[sourceStart] = captionPosition
          sourceMap[sourceEnd] = captionPosition + caption.length
        }
        documentMap[captionPosition + caption.length] = sourceEnd
        searchState.document = captionPosition + caption.length
      }
      return
    }

    // Code is emitted as one contiguous preformatted run. Map the complete
    // value, including its newlines and otherwise-collapsible whitespace, so
    // every source column in a fence remains directly editable.
    if (segment.type === "code" && valueOffset >= 0) {
      const codeDocumentPosition = normalizedDocumentText(
        layoutText).indexOf(value, searchState.document)
      if (codeDocumentPosition >= 0) {
        mapRun(documentMap, sourceMap, codeDocumentPosition,
          contentSourceStart, value.length)
        searchState.document = codeDocumentPosition + value.length
        return
      }
    }

    var expression = /\S+/g
    var match
    var sourceSearch = Math.max(0, contentSourceStart - sourceStart)
    var lastDocumentEnd = -1
    while ((match = expression.exec(value)) !== null) {
      const token = String(match[0] || "")
      if (!token) continue
      const documentPosition = layoutText.indexOf(token,
        searchState.document)
      if (documentPosition < 0) {
        lastDocumentEnd = -1
        continue
      }
      const localSourcePosition = sourceSlice.indexOf(token, sourceSearch)
      const tokenSourceStart = localSourcePosition >= 0
        ? sourceStart + localSourcePosition
        : Math.min(sourceEnd, contentSourceStart + Number(match.index))
      mapRun(documentMap, sourceMap, documentPosition, tokenSourceStart,
        token.length)
      searchState.document = documentPosition + token.length
      lastDocumentEnd = searchState.document
      sourceSearch = Math.max(sourceSearch,
        tokenSourceStart - sourceStart + token.length)
    }
    // An entity or closing inline-code delimiter can extend beyond the
    // last painted character. Keep that tail at the end of its own row.
    if (lastDocumentEnd >= 0 && sourceSearch < sourceSlice.length &&
        (segment.type === "text" || segment.type === "inlineCode") &&
        !/[\r\n]/.test(sourceSlice.slice(sourceSearch))) {
      for (let tail = sourceStart + sourceSearch + 1; tail <= sourceEnd; tail++)
        sourceMap[tail] = lastDocumentEnd
    }
  }

  function fillNearestMappings(map, maximum, fallback) {
    var previousIndex = -1
    var previousValue = fallback
    for (let index = 0; index <= maximum; index++) {
      const value = Number(map[index])
      if (!(value >= 0)) continue
      // Fill each gap only when both ends are known. Ties use the left end.
      const middle = previousIndex < 0 ? -1 :
        previousIndex + Math.floor((index - previousIndex) / 2)
      for (let offset = previousIndex + 1; offset <= middle; offset++)
        map[offset] = previousValue
      for (let offset = middle + 1; offset < index; offset++)
        map[offset] = value
      previousIndex = index
      previousValue = value
    }
    for (let offset = previousIndex + 1; offset <= maximum; offset++)
      map[offset] = previousValue
  }

  function rebuildMappings(requestId) {
    if (requestId !== parseRequestId || !syntaxTree) return
    var layoutSource = String(sourceText || "")
    var documentLength = nativeDocument.length
    var layoutText = nativeDocument.getText(0, documentLength)
    documentPlainText = layoutText
    documentSourceText = layoutSource
    tableSourceRegions = EditorModel.tableRegions(layoutSource)
    sourceToDocument = new Array(layoutSource.length + 1)
    documentToSource = new Array(documentLength + 1)
    var segments = []
    var imagesBySource = {}
    for (let imageIndex = 0; imageIndex < images.length; imageIndex++)
      imagesBySource[Number(images[imageIndex].sourceStart)] = imageIndex
    collectLeafSegments(syntaxTree, segments, false, imagesBySource)
    inlineCodeSourceRanges = segments.filter(function(segment) {
      return segment.type === "inlineCode"
    }).map(function(segment) { return {start: segment.start, end: segment.end} })
    var searchState = {document: 0}
    for (let segmentIndex = 0; segmentIndex < segments.length; segmentIndex++) {
      const segment = segments[segmentIndex]
      // GFM can discard surplus table cells. Keep their tokens from jumping
      // past the next segment to a later occurrence in the document.
      if (segment.insideTable && segmentIndex + 1 < segments.length) {
        const nextSegment = segments[segmentIndex + 1]
        const documentBoundary = exactSegmentDocumentPosition(
          nextSegment, searchState.document, layoutText)
        if (documentBoundary >= 0 && segment.value !== nextSegment.value &&
            firstSegmentDocumentPosition(segment, searchState.document,
              layoutText) > documentBoundary)
          continue
      }
      mapLeafSegment(segment, searchState, layoutSource, layoutText)
    }
    mapCodeLanguageLabels()
    mapEmptyListItems()

    if (sourceText.length === 0 || nativeDocument.length === 0) {
      sourceToDocument[0] = 0
      documentToSource[0] = 0
    }
    fillNearestMappings(sourceToDocument, sourceText.length, 0)
    fillNearestMappings(documentToSource, nativeDocument.length, 0)
    settledRequestId = requestId
    layoutSourceText = String(sourceText || "")
    layoutCursorPosition = clampSourcePosition(cursorPosition)
    layoutRevision++
    layoutReady = true
    rebuildQuoteRailRects()
    rebuildTaskCheckboxRects()
    rebuildSelectionRects()
    rebuildImageRects()
    layoutUpdated()
  }

  function layoutMatchesCurrentInput() {
    // requestLayout() advances parseRequestId synchronously for every source
    // change. Comparing the complete source strings here made every caret and
    // selection geometry lookup O(note length), turning viewport-sized Ctrl+A
    // painting into quadratic work on large notes.
    return layoutReady && settledRequestId === parseRequestId
  }

  function documentPositionForSource(sourcePosition) {
    if (!layoutMatchesCurrentInput()) return 0
    var position = clampSourcePosition(sourcePosition)
    return clampDocumentPosition(sourceToDocument[position])
  }

  function documentRectangle(documentPosition) {
    var rectangle = nativeDocument.positionToRectangle(
      clampDocumentPosition(documentPosition))
    if (!rectangle) return null
    return Qt.rect(Number(rectangle.x), Number(rectangle.y),
      Number(rectangle.width), Number(rectangle.height))
  }

  function tableToolbarSlotRectangle() {
    if (!layoutMatchesCurrentInput() || tableToolbarGap <= 0) return null
    var documentPosition = documentPlainText.indexOf(tableToolbarSlotMarker)
    if (documentPosition < 0) return null
    var rectangle = documentRectangle(documentPosition)
    if (!rectangle) return null
    return Qt.rect(Number(rectangle.x), Number(rectangle.y),
      Number(rectangle.width), Number(rectangle.height))
  }

  function nativeRectangleForDocumentPositionForTests(documentPosition) {
    return documentRectangle(documentPosition)
  }

  function rebuildImageRects() {
    var models = Array.isArray(images) ? images : []
    var nextRects = new Array(models.length)
    var documentSearch = 0
    for (let index = 0; index < models.length; index++) {
      const model = models[index] || {}
      if (!imageHasDocumentObject(index)) continue
      const documentPosition = documentPlainText.indexOf(
        "\ufffc", documentSearch)
      if (documentPosition < 0) break
      documentSearch = documentPosition + 1
      const start = documentRectangle(documentPosition)
      const after = documentRectangle(documentPosition + 1)
      if (!start || !after) continue
      const size = effectiveImageSize(index)
      const sameRow = Math.abs(Number(after.y) - Number(start.y)) <= 0.75
      // A full-width image can put the following caret on the next row.
      // Its intrinsic aspect ratio still gives us its actual object bounds.
      const imageWidth = size ? size.width : sameRow ? Number(after.x) - Number(start.x) : 0
      const imageHeight = size ? size.height : Number(start.height) - Math.max(1, bodyPixelSize * 0.3)
      if (!isFinite(imageWidth) || !isFinite(imageHeight) ||
          imageWidth < 2 || imageHeight < 2) continue
      nextRects[index] = {
        index: index,
        requestId: settledRequestId,
        x: Number(start.x),
        y: Number(start.y),
        width: imageWidth,
        height: imageHeight,
        sourceStart: Number(model.sourceStart),
        sourceEnd: Number(model.sourceEnd),
        metadataStart: Number(model.metadataStart),
        metadataEnd: Number(model.metadataEnd),
        url: String(model.url || ""),
        alt: String(model.alt || "")
      }
    }
    imageRects = nextRects
    if (selectedImageIndex >= nextRects.length ||
        !nextRects[selectedImageIndex]) selectedImageIndex = -1
    imageGeometryRevision++
  }

  function imageRectangleAt(indexValue) {
    var index = Number(indexValue)
    if (!isFinite(index) || index < 0 || index >= imageRects.length)
      return null
    return imageRects[index] || null
  }

  function selectedImageRectangle() {
    return imageRectangleAt(selectedImageIndex)
  }

  function imageIndexAtPoint(pointX, pointY) {
    var x = Number(pointX)
    var y = Number(pointY)
    if (!isFinite(x) || !isFinite(y)) return -1
    for (let index = imageRects.length - 1; index >= 0; index--) {
      const rect = imageRects[index]
      if (rect && x >= Number(rect.x) &&
          x <= Number(rect.x) + Number(rect.width) &&
          y >= Number(rect.y) && y <= Number(rect.y) + Number(rect.height))
        return index
    }
    return -1
  }

  function rebuildTaskCheckboxRects() {
    if (!layoutMatchesCurrentInput()) {
      taskCheckboxRects = []
      taskCheckboxGeometryRevision++
      return
    }
    var source = String(sourceText || "")
    var layoutText = documentPlainText
    var taskPattern = /(^|\n)([ \t]*(?:[-+*]|\d+[.)])[ \t]+\[([ xX])\][ \t]+)/g
    var match
    var documentSearch = 0
    var nextRects = []
    while ((match = taskPattern.exec(source)) !== null) {
      const sourceStart = Number(match.index) + String(match[1] || "").length
      const contentStart = sourceStart + String(match[2] || "").length
      const checked = String(match[3] || "").toLowerCase() === "x"
      const documentPosition = layoutText.indexOf("☐", documentSearch)
      if (documentPosition < 0) break
      documentSearch = documentPosition + 1

      const glyph = documentRectangle(documentPosition)
      const content = cursorRectangleForSource(contentStart)
      if (!glyph || !content) continue
      const size = Math.max(11, Number(taskCheckboxSize) || 11)
      const lineHeight = Math.max(size, Number(content.height) || bodyPixelSize)
      const boxX = Number(glyph.x)
      const boxY = Number(content.y) + (lineHeight - size) / 2
      const hitX = Math.max(horizontalPadding, boxX - 5)
      const hitRight = Math.max(boxX + size + 5, Number(content.x) - 2)
      nextRects.push({
        sourceStart: sourceStart,
        contentStart: contentStart,
        checked: checked,
        x: boxX,
        y: boxY,
        width: size,
        height: size,
        hitX: hitX,
        hitY: Number(content.y) - 4,
        hitWidth: Math.max(size + 10, hitRight - hitX),
        hitHeight: lineHeight + 8
      })
    }
    taskCheckboxRects = nextRects
    taskCheckboxGeometryRevision++
  }

  function taskCheckboxSourceAtPoint(pointX, pointY) {
    var x = Number(pointX)
    var y = Number(pointY)
    if (!isFinite(x) || !isFinite(y)) return -1
    for (let index = taskCheckboxRects.length - 1; index >= 0; index--) {
      const rect = taskCheckboxRects[index]
      if (rect && x >= Number(rect.hitX) &&
          x <= Number(rect.hitX) + Number(rect.hitWidth) &&
          y >= Number(rect.hitY) &&
          y <= Number(rect.hitY) + Number(rect.hitHeight))
        return Number(rect.sourceStart)
    }
    return -1
  }

  function clearImageSelection() {
    if (imageResizeActive) endImageResize(false)
    selectedImageIndex = -1
  }

  function maximumImageWidth(rectangle) {
    var rect = rectangle || selectedImageRectangle()
    return Math.max(48, Number(width) -
      Number(rect && rect.x || horizontalPadding) - horizontalPadding)
  }

  function beginImageResize(cornerValue, pointX, pointY) {
    var rect = selectedImageRectangle()
    var corner = String(cornerValue || "")
    if (!rect || ["topLeft", "topRight", "bottomLeft", "bottomRight"]
        .indexOf(corner) < 0) return false
    imageResizeActive = true
    imageResizeCorner = corner
    imageResizeStartPointerX = Number(pointX) || 0
    imageResizeStartPointerY = Number(pointY) || 0
    imageResizeStartWidth = Number(rect.width)
    imageResizeStartHeight = Number(rect.height)
    previewImageIndex = selectedImageIndex
    previewImageWidth = Math.max(48, Math.round(imageResizeStartWidth))
    pendingImageResizeWidth = previewImageWidth
    return true
  }

  function imageResizeWidthForPoint(pointX, pointY) {
    if (!imageResizeActive) return 0
    var deltaX = (Number(pointX) || 0) - imageResizeStartPointerX
    var deltaY = (Number(pointY) || 0) - imageResizeStartPointerY
    var horizontal = imageResizeCorner.indexOf("Right") >= 0
      ? deltaX : -deltaX
    var aspect = imageResizeStartHeight > 0
      ? imageResizeStartWidth / imageResizeStartHeight : 1
    var vertical = (imageResizeCorner.indexOf("bottom") === 0
      ? deltaY : -deltaY) * aspect
    var delta = Math.abs(deltaX) < 1 ? vertical
      : Math.abs(deltaY) < 1 ? horizontal : (horizontal + vertical) / 2
    return Math.max(48, Math.min(maximumImageWidth(),
      Math.round(imageResizeStartWidth + delta)))
  }

  function requestImageResize(pointX, pointY) {
    if (!imageResizeActive) return false
    pendingImageResizeWidth = imageResizeWidthForPoint(pointX, pointY)
    if (!imageResizeFrameTimer.running) imageResizeFrameTimer.start()
    return true
  }

  function flushImageResizePreview() {
    if (!imageResizeActive || pendingImageResizeWidth <= 0) return false
    var nextWidth = Number(pendingImageResizeWidth)
    if (previewImageWidth === nextWidth) return true
    previewImageWidth = nextWidth
    refreshStyledDocument()
    return true
  }

  function endImageResize(commit) {
    if (!imageResizeActive) return false
    imageResizeFrameTimer.stop()
    flushImageResizePreview()
    var rect = selectedImageRectangle()
    var width = Math.max(48, Math.round(Number(previewImageWidth) || 0))
    imageResizeActive = false
    imageResizeCorner = ""
    pendingImageResizeWidth = 0
    if (commit && rect && width > 0) {
      imageResizeRequested(Number(rect.sourceStart), Number(rect.sourceEnd), width)
      return true
    }
    previewImageIndex = -1
    previewImageWidth = 0
    refreshStyledDocument()
    return false
  }

  function sourcePositionForDocument(documentPosition) {
    if (!layoutMatchesCurrentInput()) return 0
    if (documentToSource.length === 0) {
      const documentLength = nativeDocument.length
      const sourceMap = sourceToDocument
      const reverseMap = new Array(documentLength + 1)
      for (let sourcePosition = 0; sourcePosition < sourceMap.length;
          sourcePosition++) {
        const mapped = Number(sourceMap[sourcePosition])
        if (isFinite(mapped) && mapped >= 0 && mapped <= documentLength)
          reverseMap[mapped] = sourcePosition
      }
      fillNearestMappings(reverseMap, documentLength, 0)
      documentToSource = reverseMap
    }
    var position = clampDocumentPosition(documentPosition)
    return clampSourcePosition(documentToSource[position])
  }

  function rawCursorRectangleForSource(sourcePosition) {
    var rectangle = nativeDocument.positionToRectangle(
      documentPositionForSource(sourcePosition))
    if (!rectangle) return null
    return Qt.rect(Number(rectangle.x), Number(rectangle.y),
      Math.max(1, Number(rectangle.width) || 1),
      Math.max(1, Number(rectangle.height) || bodyCaretHeight || bodyPixelSize))
  }

  function trailingWhitespaceRun(sourcePosition) {
    var source = sourceText
    var position = Math.max(0, Math.min(sourcePosition, source.length))
    // An ordinary text position cannot be in, or end, trailing whitespace.
    const current = source.charAt(position)
    const previous = source.charAt(position - 1)
    if (current !== " " && current !== "\t" &&
        previous !== " " && previous !== "\t") return null
    var lineStart = position > 0
      ? source.lastIndexOf("\n", position - 1) + 1 : 0
    var lineEnd = source.indexOf("\n", position)
    if (lineEnd < 0) lineEnd = source.length
    var line = source.slice(lineStart, lineEnd)
    var match = /[ \t]+$/.exec(line)
    if (!match) return null
    var whitespaceStart = lineStart + Number(match.index)
    if (position < whitespaceStart || position > lineEnd) return null
    return {start: whitespaceStart, end: lineEnd}
  }

  function whitespaceAdvance(startPosition, endPosition) {
    var text = sourceText.slice(startPosition, endPosition)
    var columns = 0
    for (let index = 0; index < text.length; index++)
      columns += text.charAt(index) === "\t" ? 4 : 1
    return columns * cursorWidth(" ", fontFamily)
  }

  function tableRowContextForSource(sourcePosition) {
    var position = clampSourcePosition(sourcePosition)
    var regions = Array.isArray(tableSourceRegions) ? tableSourceRegions : []
    var regionLow = 0
    var regionHigh = regions.length - 1
    var region = null
    while (regionLow <= regionHigh) {
      const regionIndex = Math.floor((regionLow + regionHigh) / 2)
      const candidateRegion = regions[regionIndex] || {}
      if (position < Number(candidateRegion.sourceStart)) {
        regionHigh = regionIndex - 1
      } else if (position > Number(candidateRegion.sourceEnd)) {
        regionLow = regionIndex + 1
      } else {
        region = candidateRegion
        break
      }
    }
    if (!region || (position >= Number(region.separatorStart) &&
        position <= Number(region.separatorEnd))) return null
    var rows = Array.isArray(region.rows) ? region.rows : []
    var rowLow = 0
    var rowHigh = rows.length - 1
    while (rowLow <= rowHigh) {
      const rowIndex = Math.floor((rowLow + rowHigh) / 2)
      const row = rows[rowIndex] || {}
      if (position < Number(row.lineStart)) rowHigh = rowIndex - 1
      else if (position > Number(row.lineEnd)) rowLow = rowIndex + 1
      else return {region: region, row: row, rowIndex: rowIndex}
    }
    return null
  }

  function tableCellVisibleBounds(spanValue) {
    var span = spanValue || {}
    var start = clampSourcePosition(span.start)
    var end = clampSourcePosition(span.end)
    while (start < end && /[ \t]/.test(sourceText.charAt(start))) start++
    while (end > start && /[ \t]/.test(sourceText.charAt(end - 1))) end--
    return {start: start, end: end}
  }

  function tableCursorRectangleForSource(sourcePosition) {
    var position = clampSourcePosition(sourcePosition)
    var context = tableRowContextForSource(position)
    if (!context) return null
    var row = context.row || {}
    var spans = Array.isArray(row.spans) ? row.spans : []
    if (spans.length === 0) return null
    var anchors = []
    for (let spanIndex = 0; spanIndex < spans.length; spanIndex++) {
      const bounds = tableCellVisibleBounds(spans[spanIndex])
      if (bounds.end <= bounds.start) {
        const emptyPosition = clampSourcePosition(spans[spanIndex].start)
        const emptyRectangle = rawCursorRectangleForSource(emptyPosition)
        if (emptyRectangle)
          anchors.push({source: emptyPosition, rectangle: emptyRectangle})
        continue
      }
      if (position >= bounds.start && position <= bounds.end) return null
      const startRectangle = rawCursorRectangleForSource(bounds.start)
      const endRectangle = rawCursorRectangleForSource(bounds.end)
      if (startRectangle)
        anchors.push({source: bounds.start, rectangle: startRectangle})
      if (endRectangle)
        anchors.push({source: bounds.end, rectangle: endRectangle})
    }
    if (anchors.length === 0) return null
    anchors.sort(function(left, right) {
      return Number(left.source) - Number(right.source)
    })

    var first = anchors[0]
    var last = anchors[anchors.length - 1]
    var spaceWidth = cursorWidth(" ", fontFamily)
    anchors.unshift({
      source: Number(row.lineStart),
      rectangle: Qt.rect(Math.max(horizontalPadding,
        Number(first.rectangle.x) - spaceWidth *
          Math.max(1, Number(first.source) - Number(row.lineStart))),
        Number(first.rectangle.y), Number(first.rectangle.width),
        Number(first.rectangle.height))
    })
    anchors.push({
      source: Number(row.lineEnd),
      rectangle: Qt.rect(Number(last.rectangle.x) + spaceWidth *
          Math.max(1, Number(row.lineEnd) - Number(last.source)),
        Number(last.rectangle.y), Number(last.rectangle.width),
        Number(last.rectangle.height))
    })

    var leftAnchor = anchors[0]
    var rightAnchor = anchors[anchors.length - 1]
    for (let anchorIndex = 0; anchorIndex + 1 < anchors.length;
         anchorIndex++) {
      if (position < Number(anchors[anchorIndex].source) ||
          position > Number(anchors[anchorIndex + 1].source)) continue
      leftAnchor = anchors[anchorIndex]
      rightAnchor = anchors[anchorIndex + 1]
      break
    }
    var leftSource = Number(leftAnchor.source)
    var rightSource = Number(rightAnchor.source)
    if (rightSource <= leftSource) return leftAnchor.rectangle
    var ratio = Math.max(0, Math.min(1,
      (position - leftSource) / (rightSource - leftSource)))
    var leftRectangle = leftAnchor.rectangle
    var rightRectangle = rightAnchor.rectangle
    return Qt.rect(
      Number(leftRectangle.x) +
        (Number(rightRectangle.x) - Number(leftRectangle.x)) * ratio,
      Number(leftRectangle.y) +
        (Number(rightRectangle.y) - Number(leftRectangle.y)) * ratio,
      Math.max(1, Number(leftRectangle.width) || 1),
      Math.max(1, Number(leftRectangle.height) || bodyCaretHeight ||
        bodyPixelSize))
  }

  function cursorRectangleForSource(sourcePosition) {
    if (!layoutMatchesCurrentInput()) return null
    var position = clampSourcePosition(sourcePosition)
    var fenceLanguageRectangle = codeLanguageCursorRectangle(position)
    if (fenceLanguageRectangle) return fenceLanguageRectangle
    var tableRectangle = tableCursorRectangleForSource(position)
    if (tableRectangle) return tableRectangle
    var whitespace = trailingWhitespaceRun(position)
    var mapped = rawCursorRectangleForSource(position)
    if (!whitespace || whitespace.start === position) return mapped
    var base = rawCursorRectangleForSource(whitespace.start)
    // Hidden Markdown prefixes and indentation can map the start of a
    // whitespace run to the previous visual row.
    if (!base || (mapped && Number(mapped.y) !== Number(base.y))) return mapped
    return Qt.rect(Number(base.x) + whitespaceAdvance(
        whitespace.start, position), Number(base.y), Number(base.width),
      Number(base.height))
  }

  function codeLanguageCursorRectangle(sourcePositionValue) {
    var position = clampSourcePosition(sourcePositionValue)
    var blocks = Array.isArray(codeBlocks) ? codeBlocks : []
    for (let index = 0; index < blocks.length; index++) {
      const block = blocks[index] || {}
      const languageStart = clampSourcePosition(block.languageStart)
      const languageEnd = clampSourcePosition(block.languageEnd)
      if (position < languageStart || position > languageEnd) continue
      const projection = codeLanguageProjection(block.language)
      const label = String(projection.label || "")
      if (!label) continue
      const documentStart = Number(sourceToDocument[languageStart])
      if (!isFinite(documentStart) || documentStart < 0) continue
      const base = documentRectangle(documentStart)
      if (!base) continue
      const sourceLength = Math.max(0, languageEnd - languageStart)
      const labelOffset = sourceLength > 0
        ? Math.round((position - languageStart) * label.length / sourceLength)
        : 0
      codeLanguageMetrics.font.bold = !projection.placeholder
      codeLanguageMetrics.font.italic = Boolean(projection.placeholder)
      codeLanguageMetrics.text = label.slice(0, labelOffset)
      return Qt.rect(Number(base.x) + Number(codeLanguageMetrics.advanceWidth),
        Number(base.y), 1, Number(base.height))
    }
    return null
  }

  function followingCursorRectangleForSource(sourcePosition) {
    return cursorRectangleForSource(clampSourcePosition(sourcePosition) + 1)
  }

  function rebuildQuoteRailRects() {
    if (!layoutMatchesCurrentInput() || !syntaxTree) {
      quoteRailRects = []
      quoteRailGeometryRevision++
      return
    }

    var quoteModels = []
    function collectQuotes(node, quoteDepth) {
      if (!node) return
      var type = String(node.type || "")
      var depth = quoteDepth + (type === "blockquote" ? 1 : 0)
      if (type === "blockquote") quoteModels.push({node: node, depth: depth})
      var children = Array.isArray(node.children) ? node.children : []
      var index
      for (index = 0; index < children.length; index++)
        collectQuotes(children[index], depth)
    }
    collectQuotes(syntaxTree, 0)
    if (quoteModels.length === 0 && quoteRailRects.length === 0) return

    var visibleSourceStart = 0
    var visibleSourceEnd = sourceText.length
    if (viewportRenderingEnabled && nativeDocument.length > 0) {
      const viewportTop = Math.max(0,
        Number(viewportY) - Number(viewportOverscan))
      const viewportBottom = Math.max(viewportTop,
        Number(viewportY) + Number(viewportHeight) +
          Number(viewportOverscan))
      const topDocumentPosition = nativeDocument.positionAt(
        horizontalPadding, viewportTop)
      const bottomDocumentPosition = nativeDocument.positionAt(
        horizontalPadding, viewportBottom)
      visibleSourceStart = sourcePositionForDocument(
        Math.min(topDocumentPosition, bottomDocumentPosition))
      visibleSourceEnd = sourcePositionForDocument(
        Math.max(topDocumentPosition, bottomDocumentPosition))
      if (visibleSourceEnd < visibleSourceStart) {
        const visibleSwap = visibleSourceStart
        visibleSourceStart = visibleSourceEnd
        visibleSourceEnd = visibleSwap
      }
    }

    function visibleLeaves(node, quoteDepth, result) {
      if (!node) return
      var type = String(node.type || "")
      var depth = quoteDepth + (type === "blockquote" ? 1 : 0)
      var children = Array.isArray(node.children) ? node.children : []
      var index
      if (children.length > 0) {
        for (index = 0; index < children.length; index++)
          visibleLeaves(children[index], depth, result)
        return
      }
      if (type === "blank" || !node.position || !node.position.start ||
          !node.position.end) return
      var start = Number(node.position.start.offset)
      var end = Number(node.position.end.offset)
      if (!isFinite(start) || !isFinite(end) || end < start) return
      result.push({start: start, end: end, depth: depth})
    }

    var railWidth = Math.max(2, Math.round(bodyPixelSize / 8))
    var levelAdvance = railWidth + Math.max(8,
      Math.round(bodyPixelSize * 0.625))
    var nextRects = []
    for (let quoteIndex = 0; quoteIndex < quoteModels.length; quoteIndex++) {
      const quote = quoteModels[quoteIndex]
      const quotePosition = quote.node.position || {}
      const quoteStart = Number(quotePosition.start &&
        quotePosition.start.offset) || 0
      const quoteEnd = Number(quotePosition.end &&
        quotePosition.end.offset) || quoteStart
      if (viewportRenderingEnabled &&
          (quoteEnd < visibleSourceStart || quoteStart > visibleSourceEnd))
        continue
      const leaves = []
      visibleLeaves(quote.node, quote.depth - 1, leaves)
      if (leaves.length === 0) continue
      const first = leaves[0]
      const last = leaves[leaves.length - 1]
      // Quote endpoints are visible leaf text, so raw document geometry is
      // sufficient and avoids the table-region scan used for editable table
      // delimiters. This keeps notes with hundreds of quotes linear.
      const firstRect = rawCursorRectangleForSource(first.start)
      const lastPosition = last.end > last.start ? last.end - 1 : last.start
      const lastRect = rawCursorRectangleForSource(lastPosition)
      if (!firstRect || !lastRect) continue
      const inheritedLevels = Math.max(1,
        Number(first.depth) - Number(quote.depth) + 1)
      const top = Number(firstRect.y)
      const bottom = Number(lastRect.y) + Math.max(1,
        Number(lastRect.height) || bodyCaretHeight || bodyPixelSize)
      nextRects.push({
        x: Math.max(0, Number(firstRect.x) -
          inheritedLevels * levelAdvance),
        y: top,
        width: railWidth,
        height: Math.max(railWidth, bottom - top),
        depth: Number(quote.depth),
        sourceStart: quoteStart,
        sourceEnd: quoteEnd
      })
    }
    quoteRailRects = nextRects
    quoteRailGeometryRevision++
  }

  function tableSourcePositionForPoint(nativeSourcePosition, pointX, pointY) {
    var context = tableRowContextForSource(nativeSourcePosition)
    if (!context) return -1
    var row = context.row || {}
    var spans = Array.isArray(row.spans) ? row.spans : []
    var bounds = []
    for (let spanIndex = 0; spanIndex < spans.length; spanIndex++) {
      const visible = tableCellVisibleBounds(spans[spanIndex])
      if (visible.end > visible.start) bounds.push(visible)
    }
    if (bounds.length === 0) return -1
    var hiddenRanges = []
    for (let boundsIndex = 0; boundsIndex + 1 < bounds.length;
         boundsIndex++) {
      hiddenRanges.push({start: Number(bounds[boundsIndex].end),
        end: Number(bounds[boundsIndex + 1].start)})
    }

    for (let rangeIndex = 0; rangeIndex < hiddenRanges.length;
         rangeIndex++) {
      const range = hiddenRanges[rangeIndex]
      if (range.end <= range.start) continue
      const leftRectangle = cursorRectangleForSource(range.start)
      const rightRectangle = cursorRectangleForSource(range.end)
      if (!leftRectangle || !rightRectangle) continue
      const top = Math.min(Number(leftRectangle.y),
        Number(rightRectangle.y))
      const bottom = Math.max(Number(leftRectangle.y) +
          Number(leftRectangle.height), Number(rightRectangle.y) +
          Number(rightRectangle.height))
      if (pointY < top || pointY > bottom) continue
      const leftX = Number(leftRectangle.x)
      const rightX = Number(rightRectangle.x)
      const minimumX = Math.min(leftX, rightX)
      const maximumX = Math.max(leftX, rightX)
      if (pointX < minimumX || pointX > maximumX) continue
      if (Math.abs(rightX - leftX) < 0.5) return range.start
      const ratio = Math.max(0, Math.min(1,
        (pointX - leftX) / (rightX - leftX)))
      return clampSourcePosition(Math.round(range.start +
        ratio * (range.end - range.start)))
    }
    return -1
  }

  function sourcePositionForPoint(localX, localY) {
    if (!layoutMatchesCurrentInput()) return 0
    var pointX = Number(localX) || 0
    var pointY = Number(localY) || 0
    var documentPosition = nativeDocument.positionAt(
      pointX, pointY)
    var nativeSourcePosition = sourcePositionForDocument(documentPosition)
    var tableSourcePosition = tableSourcePositionForPoint(
      nativeSourcePosition, pointX, pointY)
    if (tableSourcePosition >= 0) return tableSourcePosition
    // A synthetic blank row is one zero-width document character. Qt places
    // a point on that row after the marker, whose reverse mapping belongs to
    // the following block. Recover only a measured adjacent blank source row
    // so clicks and vertical navigation can actually enter it.
    var blankSourcePosition = blankLineSourcePositionForPoint(
      nativeSourcePosition, pointY)
    if (blankSourcePosition >= 0) return blankSourcePosition
    // Qt already resolved the visual row. Only inspect that source line for
    // synthetic trailing columns; scanning the whole note here makes pointer
    // movement quadratic on large documents.
    var line = sourceLineSelectionRange(nativeSourcePosition)
    var lineText = sourceText.slice(line.start, line.end)
    var match = /[ \t]+$/.exec(lineText)
    if (!match) return nativeSourcePosition
    var whitespaceStart = line.start + Number(match.index)
    var base = rawCursorRectangleForSource(whitespaceStart)
    if (!base || pointY < Number(base.y) ||
        pointY > Number(base.y) + Number(base.height))
      return nativeSourcePosition
    var previousX = Number(base.x)
    for (let position = whitespaceStart; position < line.end; position++) {
      const nextX = Number(base.x) + whitespaceAdvance(
        whitespaceStart, position + 1)
      if (pointX < (previousX + nextX) / 2) return position
      previousX = nextX
    }
    return pointX <= previousX + cursorWidth(" ", fontFamily) / 2
      ? line.end : nativeSourcePosition
  }

  function blankLineSourcePositionForPoint(nativeSourcePositionValue,
      pointYValue) {
    var source = String(sourceText || "")
    var nativePosition = clampSourcePosition(nativeSourcePositionValue)
    var currentStart = nativePosition > 0
      ? source.lastIndexOf("\n", nativePosition - 1) + 1 : 0
    var candidates = [currentStart]
    if (currentStart > 0) {
      const previousEnd = currentStart - 1
      candidates.push(previousEnd > 0
        ? source.lastIndexOf("\n", previousEnd - 1) + 1 : 0)
    }
    var currentEnd = source.indexOf("\n", currentStart)
    if (currentEnd >= 0 && currentEnd < source.length)
      candidates.push(currentEnd + 1)

    var pointY = Number(pointYValue) || 0
    for (let index = 0; index < candidates.length; index++) {
      const candidateStart = Math.max(0, Math.min(source.length,
        Number(candidates[index]) || 0))
      let candidateEnd = source.indexOf("\n", candidateStart)
      if (candidateEnd < 0) candidateEnd = source.length
      const candidateText = source.slice(candidateStart, candidateEnd)
      // Whitespace-bearing rows retain their normal column-aware hit path,
      // including whitespace-only lines inside fenced code.
      if (candidateText !== "" && candidateText !== "\r") continue
      const rectangle = rawCursorRectangleForSource(candidateStart)
      if (!rectangle || pointY < Number(rectangle.y) ||
          pointY > Number(rectangle.y) + Number(rectangle.height)) continue
      return candidateStart
    }
    return -1
  }

  function appendRangeRectangle(rectangles, rectangle, nextRectangle,
      minimumWidth) {
    if (!rectangle) return
    var x = Number(rectangle.x)
    var y = Number(rectangle.y)
    var height = Math.max(1, Number(rectangle.height) || bodyPixelSize)
    var sameLine = nextRectangle &&
      Math.abs(Number(nextRectangle.y) - y) < 0.75 &&
      Number(nextRectangle.x) >= x
    var fallbackWidth = Math.max(2, Number(minimumWidth) || 0,
      Number(rectangle.width) || cursorWidth("x", fontFamily))
    var width = sameLine ? Number(nextRectangle.x) - x : fallbackWidth
    if (width <= 0) width = fallbackWidth
    var previous = rectangles.length > 0
      ? rectangles[rectangles.length - 1] : null
    if (previous && Math.abs(Number(previous.y) - y) < 0.75 &&
        x <= Number(previous.x) + Number(previous.width) + 1) {
      previous.width = Math.max(Number(previous.width),
        x + width - Number(previous.x))
      return
    }
    rectangles.push({x: x, y: y, width: width, height: height,
      underlineY: y + height - 1})
  }

  function sourceRangeRectangles(startValue, endValue) {
    if (!layoutMatchesCurrentInput()) return []
    var sourceStart = clampSourcePosition(Math.min(
      Number(startValue) || 0, Number(endValue) || 0))
    var sourceEnd = clampSourcePosition(Math.max(
      Number(startValue) || 0, Number(endValue) || 0))
    if (sourceEnd <= sourceStart) return []
    var rectangles = []
    for (let position = sourceStart; position < sourceEnd; position++) {
      const rectangle = cursorRectangleForSource(position)
      const nextRectangle = cursorRectangleForSource(position + 1)
      const sourceCharacter = sourceText.charAt(position)
      const minimumWidth = sourceCharacter === "\n" || sourceCharacter === "\r"
        ? cursorWidth(" ", fontFamily) : 0
      appendRangeRectangle(rectangles, rectangle, nextRectangle, minimumWidth)
    }
    return rectangles
  }

  function viewportSourceRange() {
    if (!layoutMatchesCurrentInput() || !viewportRenderingEnabled ||
        nativeDocument.length <= 0)
      return {start: 0, end: sourceText.length}
    var viewportTop = Math.max(0,
      Number(viewportY) - Number(viewportOverscan))
    var viewportBottom = Math.max(viewportTop,
      Number(viewportY) + Number(viewportHeight) +
        Number(viewportOverscan))
    var topDocumentPosition = nativeDocument.positionAt(
      horizontalPadding, viewportTop)
    var bottomDocumentPosition = nativeDocument.positionAt(
      horizontalPadding, viewportBottom)
    var start = sourcePositionForDocument(Math.min(
      topDocumentPosition, bottomDocumentPosition))
    var end = sourcePositionForDocument(Math.max(
      topDocumentPosition, bottomDocumentPosition))
    var startLine = sourceLineSelectionRange(start)
    var endLine = sourceLineSelectionRange(end)
    return {
      start: Math.max(0, Number(startLine.start) || 0),
      end: Math.min(sourceText.length,
        Math.max(Number(endLine.end) || 0, end) +
          (Number(endLine.end) < sourceText.length ? 1 : 0))
    }
  }

  function selectionRangeRectangles() {
    if (!selectionRenderingEnabled) {
      nativeDocument.deselect()
      nativeSelectAllActive = false
      selectionGeometrySourceStart = 0
      selectionGeometrySourceEnd = 0
      return []
    }
    var start = clampSourcePosition(Math.min(selectionStart, selectionEnd))
    var end = clampSourcePosition(Math.max(selectionStart, selectionEnd))
    if (sourceText.length > 0 && start === 0 && end === sourceText.length) {
      // Ctrl+A maps to the complete native document, so let QTextEdit paint
      // that selection in C++ instead of asking QML for one rectangle per
      // source character. Copy/cut still operate on the hidden source editor.
      nativeDocument.select(0, nativeDocument.length)
      nativeSelectAllActive = true
      selectionGeometrySourceStart = 0
      selectionGeometrySourceEnd = 0
      return []
    }
    if (nativeSelectAllActive) nativeDocument.deselect()
    nativeSelectAllActive = false
    if (start === end) {
      // With only a caret, no selection needs clipping. Looking up the
      // viewport here eagerly rebuilt the reverse map on every edit.
      selectionGeometrySourceStart = start
      selectionGeometrySourceEnd = end
      return []
    }
    if (viewportRenderingEnabled) {
      const visible = viewportSourceRange()
      start = Math.max(start, Number(visible.start) || 0)
      end = Math.min(end, Number(visible.end) || 0)
    }
    selectionGeometrySourceStart = start
    selectionGeometrySourceEnd = Math.max(start, end)
    return sourceRangeRectangles(start, end)
  }

  function rebuildSelectionRects() {
    selectionRects = selectionRangeRectangles()
    selectionTargets = selectionRects
    selectionRevision++
  }

  function verticalNavigationTarget(sourcePosition, preferredX, direction) {
    var current = cursorRectangleForSource(sourcePosition)
    if (!current || Number(direction) === 0) return -1
    var step = Math.max(bodyPixelSize,
      Number(current.height) || bodyPixelSize)
    for (let attempt = 1; attempt <= 4; attempt++) {
      const candidate = sourcePositionForPoint(
        Number(preferredX) || Number(current.x),
        Number(current.y) + Number(direction) * step * attempt +
          Number(current.height) / 2)
      if (candidate !== clampSourcePosition(sourcePosition)) return candidate
    }
    return -1
  }

  function topLevelNodeForSource(sourcePosition) {
    var children = syntaxTree && Array.isArray(syntaxTree.children)
      ? syntaxTree.children : []
    var position = clampSourcePosition(sourcePosition)
    for (let index = 0; index < children.length; index++) {
      const node = children[index]
      if (!node.position || !node.position.start || !node.position.end) continue
      if (position >= Number(node.position.start.offset) &&
          position <= Number(node.position.end.offset)) return node
    }
    return null
  }

  function cursorTargetForSource(sourcePosition) {
    var node = topLevelNodeForSource(sourcePosition)
    return {blockType: node ? String(node.type || "none") : "none",
      blockIndex: node && syntaxTree.children
        ? syntaxTree.children.indexOf(node) : -1, itemIndex: -1}
  }

  function previousBlockBottomForSource(sourceStartValue) {
    if (!layoutMatchesCurrentInput()) return -1
    var children = syntaxTree && Array.isArray(syntaxTree.children)
      ? syntaxTree.children : []
    var target = Number(sourceStartValue)
    if (!isFinite(target) || target < 0) return -1
    for (let index = 0; index < children.length; index++) {
      const node = children[index] || {}
      const position = node.position || {}
      const start = position.start || {}
      if (Number(start.offset) !== target) continue
      for (let previousIndex = index - 1; previousIndex >= 0;
           previousIndex--) {
        const previous = children[previousIndex] || {}
        const previousPosition = previous.position || {}
        const previousEnd = previousPosition.end || {}
        const endOffset = Number(previousEnd.offset)
        if (!isFinite(endOffset)) continue
        const rectangle = cursorRectangleForSource(Math.max(0, endOffset - 1))
        if (rectangle) return Number(rectangle.y) + Number(rectangle.height)
      }
      return verticalPadding
    }
    return -1
  }

  function layoutMetricsForTests() {
    var result = []
    var children = syntaxTree && Array.isArray(syntaxTree.children)
      ? syntaxTree.children : []
    for (let index = 0; index < children.length; index++) {
      const node = children[index]
      if (!node.position || !node.position.start || !node.position.end) continue
      const start = Number(node.position.start.offset)
      const end = Number(node.position.end.offset)
      const first = cursorRectangleForSource(start)
      const last = cursorRectangleForSource(end > start ? end - 1 : end)
      result.push({type: String(node.type || ""), sourceStart: start,
        sourceEnd: end, y: first ? Number(first.y) : -1,
        height: first && last
          ? Number(last.y) + Number(last.height) - Number(first.y) : -1,
        contentActive: true})
    }
    return result
  }

  function cursorWidth(value, family) {
    return Math.max(1, String(value || "x").length * bodyPixelSize * 0.58)
  }

  function wordRangeAt(sourcePosition) {
    var position = clampSourcePosition(sourcePosition)
    var start = position
    var end = position
    while (start > 0 && /[A-Za-z0-9_\u00c0-\u024f'-]/.test(
        sourceText.charAt(start - 1)))
      start--
    while (end < sourceText.length &&
        /[A-Za-z0-9_\u00c0-\u024f'-]/.test(sourceText.charAt(end))) end++
    return {start: start, end: end}
  }

  function sourceLineSelectionRange(sourcePosition) {
    var position = clampSourcePosition(sourcePosition)
    var start = position > 0
      ? sourceText.lastIndexOf("\n", position - 1) + 1 : 0
    var end = sourceText.indexOf("\n", position)
    if (end < 0) end = sourceText.length
    return {start: start, end: end}
  }

  function mouseClickKeyForSourcePosition(sourcePosition) {
    var line = sourceLineSelectionRange(sourcePosition)
    var word = wordRangeAt(sourcePosition)
    var wordStart = word.end > word.start ? word.start : sourcePosition
    var wordEnd = word.end > word.start ? word.end : sourcePosition
    return [line.start, line.end, wordStart, wordEnd].join(":")
  }

  function registerRenderedMousePress(sourcePosition) {
    var now = Date.now()
    var key = mouseClickKeyForSourcePosition(sourcePosition)
    var sameSequence = key === mouseClickKey &&
      now - Number(mouseClickTimestamp) <= mouseDoubleClickInterval
    mouseClickCount = sameSequence ? Math.min(3, mouseClickCount + 1) : 1
    mouseClickKey = key
    mouseClickTimestamp = now
    mouseClickResetTimer.restart()
    return mouseClickCount
  }

  function beginMouseSelection() {
    mouseSelectionFrameTimer.stop()
    mouseSelectionUpdatePending = false
    mouseSelectionActive = true
  }

  function requestMouseSelection(pointX, pointY) {
    if (!mouseSelectionActive || mouseSelectionAnchor < 0) return
    pendingMouseSelectionX = Number(pointX) || 0
    pendingMouseSelectionY = Number(pointY) || 0
    mouseSelectionUpdatePending = true
    if (!mouseSelectionFrameTimer.running) mouseSelectionFrameTimer.start()
  }

  function flushMouseSelection() {
    if (!mouseSelectionUpdatePending || mouseSelectionAnchor < 0) return false
    mouseSelectionUpdatePending = false
    sourceSelectionRequested(mouseSelectionAnchor,
      sourcePositionForPoint(pendingMouseSelectionX, pendingMouseSelectionY))
    return true
  }

  function endMouseSelection() {
    if (!mouseSelectionActive) return
    mouseSelectionFrameTimer.stop()
    flushMouseSelection()
    mouseSelectionActive = false
  }

  function linkSourceUrl(value) {
    var raw = String(value || "").trim()
    if (!raw || raw.charAt(0) === "#") return raw
    if (raw.indexOf("~/") === 0 && String(homePath || ""))
      raw = String(homePath).replace(/\/+$/, "") + raw.slice(1)
    if (/^\/\//.test(raw)) raw = "https:" + raw
    if (/^[a-z][a-z0-9+.-]*:/i.test(raw)) return encodeURI(raw)
    if (raw.charAt(0) === "/") return "file://" + encodeURI(raw)
    var base = String(baseUrl || "")
    if (base) {
      if (base.charAt(base.length - 1) !== "/") base += "/"
      return base + encodeURI(raw)
    }
    return encodeURI(raw)
  }

  function linkTargetForPoint(localX, localY) {
    if (!layoutMatchesCurrentInput()) return ""
    var x = Number(localX)
    var y = Number(localY)
    if (!isFinite(x) || !isFinite(y)) return ""
    // Query the painted anchor, never the nearest source caret. Qt's
    // QQuickTextEdit::linkAt adds (topPadding, leftPadding) to its input;
    // positionToRectangle also includes the item's (leftPadding, topPadding).
    // Undo both translations. Independent HTML-layout tests cover zero and
    // asymmetric padding, wrapped labels, formatting and reference links.
    // https://github.com/qt/qtdeclarative/blob/dev/src/quick/items/qquicktextedit.cpp
    return linkSourceUrl(String(nativeDocument.linkAt(
      x - nativeDocument.leftPadding - nativeDocument.topPadding,
      y - nativeDocument.topPadding - nativeDocument.leftPadding) || ""))
  }

  function taskSourceAtPoint(localX, localY, sourcePosition) {
    var renderedTask = taskCheckboxSourceAtPoint(localX, localY)
    if (renderedTask >= 0) return renderedTask
    var anchor = clampSourcePosition(sourcePosition)
    var lineStart = sourceText.lastIndexOf("\n", Math.max(0, anchor - 1)) + 1
    var lineEnd = sourceText.indexOf("\n", anchor)
    if (lineEnd < 0) lineEnd = sourceText.length
    var line = sourceText.slice(lineStart, lineEnd)
    var task = /^(\s*)([-+*]|\d+[.)])([ \t]+)\[([ xX])\]([ \t]+)/.exec(line)
    if (!task) return -1
    var contentStart = lineStart + task[0].length
    var textRectangle = cursorRectangleForSource(contentStart)
    if (!textRectangle) return -1
    var markerRight = Number(textRectangle.x) + 2
    var markerLeft = Math.max(horizontalPadding,
      Number(textRectangle.x) - Math.max(28, bodyPixelSize * 2.25))
    var markerTop = Number(textRectangle.y) - 2
    var markerBottom = Number(textRectangle.y) +
      Math.max(bodyPixelSize, Number(textRectangle.height)) + 2
    return Number(localX) >= markerLeft && Number(localX) <= markerRight &&
        Number(localY) >= markerTop && Number(localY) <= markerBottom
      ? lineStart : -1
  }

  Rectangle {
    anchors.fill: parent
    color: "transparent"
  }

  TextMetrics {
    id: codeLanguageMetrics
    font.family: root.fontFamily
    font.pixelSize: Math.max(1, Math.round(root.bodyPixelSize * 0.8))
  }

  TextEdit {
    id: nativeDocument
    z: 1
    width: root.width
    height: Math.max(contentHeight, root.height)
    readOnly: true
    activeFocusOnPress: false
    selectByMouse: false
    persistentSelection: true
    textFormat: TextEdit.RichText
    wrapMode: TextEdit.Wrap
    color: root.foreground
    selectionColor: root.selectionFill
    selectedTextColor: root.foreground
    baseUrl: root.baseUrl
    font.family: root.fontFamily
    font.pixelSize: root.bodyPixelSize
    leftPadding: root.horizontalPadding
    rightPadding: root.horizontalPadding
    topPadding: root.verticalPadding
    bottomPadding: root.verticalPadding
    onContentHeightChanged: if (root.layoutReady) {
      imageGeometryTimer.restart()
      taskCheckboxGeometryTimer.restart()
    }
  }

  Repeater {
    model: root.selectionRects
    delegate: Rectangle {
      required property var modelData
      z: 0
      x: Number(modelData.x) || 0
      y: Number(modelData.y) || 0
      width: Math.max(1, Number(modelData.width) || 1)
      height: Math.max(1, Number(modelData.height) || 1)
      color: root.selectionFill
    }
  }

  Repeater {
    model: root.quoteRailRects
    delegate: Rectangle {
      required property var modelData
      z: 0
      x: Number(modelData.x) || 0
      y: Number(modelData.y) || 0
      width: Math.max(2, Number(modelData.width) || 2)
      height: Math.max(2, Number(modelData.height) || 2)
      color: Qt.rgba(root.foreground.r, root.foreground.g,
        root.foreground.b, 0.35)
    }
  }

  Repeater {
    model: root.taskCheckboxRects
    delegate: Rectangle {
      id: taskCheckbox
      required property var modelData
      z: 2
      x: Number(modelData.x) || 0
      y: Number(modelData.y) || 0
      width: Math.max(11, Number(modelData.width) || 11)
      height: Math.max(11, Number(modelData.height) || 11)
      radius: Math.max(2, Math.round(width * 0.16))
      color: Boolean(modelData.checked) ? root.accent : "transparent"
      border.width: Math.max(1, root.bodyPixelSize / 12)
      border.color: Boolean(modelData.checked) ? root.accent
        : Qt.rgba(root.foreground.r, root.foreground.g,
            root.foreground.b, 0.72)

      Text {
        anchors.centerIn: parent
        visible: Boolean(taskCheckbox.modelData.checked)
        text: "✓"
        color: Qt.rgba(1, 1, 1, 0.96)
        font.family: root.fontFamily
        font.pixelSize: Math.max(10, root.bodyPixelSize * 0.75)
        font.bold: true
      }
    }
  }

  Component {
    id: nativeImageRequest
    Image {
      asynchronous: true
      cache: true
      fillMode: Image.PreserveAspectFit
    }
  }

  Component {
    id: unavailableRemoteImageRequest
    Item {
      property url source: ""
      readonly property int status: source.toString() ? Image.Error : Image.Null
      readonly property size sourceSize: Qt.size(0, 0)
    }
  }

  component ImageRecoveryButton: Button {
    id: control
    hoverEnabled: true
    font.family: root.fontFamily
    font.pixelSize: 11
    leftPadding: 4
    rightPadding: 4
    background: Rectangle {
      radius: 4
      color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b,
        control.down ? 0.22 : control.hovered ? 0.16 : 0.08)
      border.color: control.visualFocus ? root.accent : Qt.rgba(
        root.foreground.r, root.foreground.g, root.foreground.b, 0.32)
    }
    contentItem: Text {
      text: control.text
      textFormat: Text.PlainText
      font: control.font
      color: root.foreground
      horizontalAlignment: Text.AlignHCenter
      verticalAlignment: Text.AlignVCenter
      elide: Text.ElideRight
    }
  }

  ListModel { id: imageDelegateRows }

  Repeater {
    id: imageDelegates
    model: imageDelegateRows
    delegate: ImageDelegate {}

    component ImageDelegate: Item {
      id: renderedImage
      required property int index
      required property string imageKind
      required property string imageUrl
      readonly property int ownerRequestId: root.parseRequestId
      readonly property string ownerUrl: imageUrl
      objectName: "nativeImage_" + index
      readonly property bool remote: imageKind === "remote"
      readonly property string resolvedSource: root.imageSourceUrl({kind: imageKind, url: imageUrl})
      readonly property string cachedState: !remote
        ? root.cachedImageLoadState(resolvedSource) : ""
      readonly property var geometry: root.imageRectangleAt(index)
      readonly property bool intersectsViewport: Boolean(geometry) && geometry.url === ownerUrl &&
        root.imageInViewport(geometry)
      readonly property bool remotePreferenceEnabled: root.remoteImagePreferenceEnabled
      readonly property bool remoteMayStart: remote && remotePreferenceEnabled &&
        root.remoteImageLoadingEnabled && root.initialLayoutReady &&
        intersectsViewport && resolvedSource !== ""
      property string admittedRemoteUrl: ""
      z: failureCard.visible ? 4 : 1
      // For a remote source, this very Image paints the pixels and supplies
      // natural dimensions; it cannot cause an extra sizing request.
      readonly property string requestSource: remote
        ? (remotePreferenceEnabled && admittedRemoteUrl === resolvedSource
          ? resolvedSource : "")
        : (cachedState ? "" : resolvedSource)
      // Native, bounded remote, and test requests implement the same image API.
      readonly property var request: imageRequest.item
      readonly property int status: request ? request.status : Image.Null
      readonly property size sourceSize: request ? request.sourceSize : Qt.size(0, 0)
      readonly property string failureKind: remote && status === Image.Error &&
        request && request.failureKind !== undefined
        ? (request.failureKind || "unavailable") : ""
      readonly property bool recoveryEnabled: remoteMayStart && failureKind !== "" &&
        /^https?:\/\//i.test(resolvedSource)
      visible: remote && remotePreferenceEnabled && intersectsViewport &&
        (status === Image.Ready || status === Image.Loading || recoveryEnabled)
      x: geometry ? Number(geometry.x) : 0
      y: geometry ? Number(geometry.y) : 0
      width: geometry ? Number(geometry.width) : 0
      height: geometry ? Number(geometry.height) : 0
      function admitRemote() {
        if (remoteMayStart) admittedRemoteUrl = resolvedSource
      }

      function reportStatus() {
        if (!root || !renderedImage || (remote && !requestSource)) return
        if (status === Image.Ready) {
          if (sourceSize.width <= 0 || sourceSize.height <= 0) return
          const sizes = Object.assign({}, root.imageSizeCache)
          sizes[resolvedSource] = {width: sourceSize.width, height: sourceSize.height}
          root.imageSizeCache = sizes
        }
        if (cachedState || status === Image.Ready || status === Image.Error)
          root.setImageLoadState(index, ownerRequestId, ownerUrl,
            cachedState || (status === Image.Ready ? "ready" : "error"))
      }

      function retryRemote() {
        if (!recoveryEnabled || failureKind !== "timeout" ||
            !request.retry()) return false
        root.setImageLoadState(index, ownerRequestId, ownerUrl, "loading")
        return true
      }

      Rectangle {
        id: failureCard
        objectName: "nativeImageFailureCard"
        anchors.fill: parent
        visible: renderedImage.recoveryEnabled
        radius: 6
        color: root.background
        border.color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.35)

        Column {
          anchors.fill: parent
          anchors.margins: 7
          spacing: 4
          Text {
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: root.foreground
            font.pixelSize: 13
            font.bold: true
            text: renderedImage.failureKind === "timeout" ? "Image request timed out."
              : renderedImage.failureKind === "too-large" ? "Image exceeds the 5 MiB preview limit."
              : "Image cannot be displayed."
          }
          Text {
            objectName: "nativeImageOriginalUrl"
            width: parent.width
            textFormat: Text.PlainText
            elide: Text.ElideMiddle
            text: renderedImage.ownerUrl
            color: root.foreground
            font.pixelSize: 12
            Accessible.name: text
          }
          Flow {
            width: parent.width
            spacing: 4
            ImageRecoveryButton {
              objectName: "nativeImageOpenOriginal"
              width: Math.min(105, parent.width)
              height: 29
              text: "Open original"
              onClicked: {
                if (renderedImage.recoveryEnabled)
                  root.linkActivated(renderedImage.resolvedSource)
              }
            }
            ImageRecoveryButton {
              objectName: "nativeImageCopyLink"
              width: Math.min(86, parent.width)
              height: 29
              text: "Copy link"
              onClicked: {
                if (!renderedImage.recoveryEnabled) return
                urlClipboard.selectAll()
                urlClipboard.copy()
                urlClipboard.deselect()
              }
            }
            ImageRecoveryButton {
              objectName: "nativeImageRetry"
              visible: renderedImage.failureKind === "timeout"
              width: Math.min(76, parent.width)
              height: 29
              text: "Retry"
              onClicked: renderedImage.retryRemote()
            }
          }
        }

        TextEdit {
          id: urlClipboard
          visible: false
          readOnly: true
          textFormat: TextEdit.PlainText
          text: renderedImage.ownerUrl
        }
      }

      Rectangle {
        id: imageLoadingWidget
        objectName: "nativeImageLoadingWidget"
        anchors.fill: parent
        visible: renderedImage.visible && renderedImage.status === Image.Loading
        radius: Math.min(8, width / 4, height / 4)
        color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.07)
        border.color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.25)
      }

      Loader {
        id: imageRequest
        anchors.fill: parent
        active: renderedImage.requestSource !== ""
        sourceComponent: renderedImage.remote
          ? root.remoteImageRequestComponent : root.imageRequestComponent
      }

      Binding {
        target: imageRequest.item
        property: "source"
        value: renderedImage.requestSource
        when: imageRequest.item !== null
      }

      BusyIndicator {
        id: imageSpinner
        objectName: "nativeImageSpinner"
        anchors.centerIn: imageLoadingWidget
        width: Math.min(imageLoadingWidget.width, 28)
        height: Math.min(imageLoadingWidget.height, 28)
        padding: 2
        running: imageLoadingWidget.visible
        visible: running
        Accessible.name: "Loading image"

        // Keep the ring legible on either editor theme instead of inheriting
        // the platform control palette, which is independent of JotPin.
        contentItem: Canvas {
          property color strokeColor: root.foreground
          onStrokeColorChanged: requestPaint()
          onWidthChanged: requestPaint()
          onHeightChanged: requestPaint()
          onPaint: {
            var context = getContext("2d")
            context.clearRect(0, 0, width, height)
            context.beginPath()
            context.lineWidth = 2.5
            context.lineCap = "round"
            context.strokeStyle = strokeColor
            context.arc(width / 2, height / 2,
              Math.max(1, Math.min(width, height) / 2 - 2),
              -Math.PI / 2, Math.PI, false)
            context.stroke()
          }
          RotationAnimator on rotation {
            from: 0
            to: 360
            duration: 900
            loops: Animation.Infinite
            running: imageSpinner.running
          }
        }
      }

      onRemotePreferenceEnabledChanged: {
        if (remote && !remotePreferenceEnabled) admittedRemoteUrl = ""
      }
      onRemoteMayStartChanged: admitRemote()
      onResolvedSourceChanged: admitRemote()
      // Qt can update Loader/item bindings as the image status changes.
      // Report only after that chain settles, outside the status binding.
      onStatusChanged: Qt.callLater(renderedImage.reportStatus)
      onSourceSizeChanged: Qt.callLater(renderedImage.reportStatus)
      onOwnerRequestIdChanged: if (!remote) Qt.callLater(renderedImage.reportStatus)
      onCachedStateChanged: Qt.callLater(renderedImage.reportStatus)
      Component.onCompleted: {
        admitRemote()
        Qt.callLater(renderedImage.reportStatus)
      }
    }
  }

  Rectangle {
    id: imageSelectionFrame
    objectName: "imageSelectionFrame"
    readonly property var geometry: root.selectedImageRectangle()
    z: 3
    visible: geometry !== null && geometry !== undefined
    x: visible ? Number(geometry.x) : 0
    y: visible ? Number(geometry.y) : 0
    width: visible ? Math.max(1, Number(geometry.width)) : 1
    height: visible ? Math.max(1, Number(geometry.height)) : 1
    color: "transparent"
    border.width: Math.max(1, root.bodyPixelSize / 12)
    border.color: root.accent

    Repeater {
      model: [
        {name: "topLeft", left: true, top: true},
        {name: "topRight", left: false, top: true},
        {name: "bottomLeft", left: true, top: false},
        {name: "bottomRight", left: false, top: false}
      ]

      delegate: Rectangle {
        id: resizeHandle
        required property var modelData
        objectName: "imageHandle_" + modelData.name
        width: root.imageHandleSize
        height: root.imageHandleSize
        radius: Math.max(1, width * 0.16)
        x: modelData.left ? -width / 2 : imageSelectionFrame.width - width / 2
        y: modelData.top ? -height / 2 : imageSelectionFrame.height - height / 2
        color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 1)
        border.width: Math.max(1, root.bodyPixelSize / 10)
        border.color: root.accent

        MouseArea {
          id: resizeHandleArea
          anchors.fill: parent
          anchors.margins: -Math.max(2, root.imageHandleSize * 0.35)
          acceptedButtons: Qt.LeftButton
          cursorShape: resizeHandle.modelData.name === "topLeft" ||
              resizeHandle.modelData.name === "bottomRight"
            ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor

          onPressed: function(mouse) {
            var point = resizeHandleArea.mapToItem(root, mouse.x, mouse.y)
            root.beginImageResize(resizeHandle.modelData.name, point.x, point.y)
            mouse.accepted = true
          }
          onPositionChanged: function(mouse) {
            if (!pressed) return
            var point = resizeHandleArea.mapToItem(root, mouse.x, mouse.y)
            root.requestImageResize(point.x, point.y)
          }
          onReleased: function(mouse) {
            var point = resizeHandleArea.mapToItem(root, mouse.x, mouse.y)
            root.requestImageResize(point.x, point.y)
            root.endImageResize(true)
            mouse.accepted = true
          }
          onCanceled: root.endImageResize(false)
        }
      }
    }
  }

  MouseArea {
    id: pointerArea
    z: 2
    anchors.fill: parent
    acceptedButtons: Qt.LeftButton
    hoverEnabled: true
    cursorShape: {
      if (root.taskCheckboxSourceAtPoint(mouseX, mouseY) >= 0)
        return Qt.PointingHandCursor
      return root.linkTargetForPoint(mouseX, mouseY)
        ? Qt.PointingHandCursor : Qt.IBeamCursor
    }

    onPressed: function(mouse) {
      root.pendingLinkActivationTarget = ""
      root.pendingLinkPressMoved = false
      if (mouse.modifiers & Qt.ControlModifier) {
        const pressedTarget = root.linkTargetForPoint(mouse.x, mouse.y)
        if (pressedTarget) {
          root.pendingLinkActivationTarget = pressedTarget
          root.pendingLinkPressX = mouse.x
          root.pendingLinkPressY = mouse.y
          root.mouseSelectionAnchor = -1
          mouse.accepted = true
          return
        }
      }
      var imageIndex = root.imageIndexAtPoint(mouse.x, mouse.y)
      if (imageIndex >= 0 && root.imageLoadStateAt(imageIndex) === "ready") {
        root.selectedImageIndex = imageIndex
        const image = imageIndex < root.images.length
          ? root.images[imageIndex] : null
        if (image) root.sourcePositionRequested(Number(image.sourceStart) || 0)
        root.mouseSelectionAnchor = -1
        mouse.accepted = true
        return
      }
      root.clearImageSelection()
      var renderedTaskSource = root.taskCheckboxSourceAtPoint(mouse.x, mouse.y)
      if (renderedTaskSource >= 0) {
        root.taskToggled(renderedTaskSource)
        root.mouseSelectionAnchor = -1
        mouse.accepted = true
        return
      }
      var position = root.sourcePositionForPoint(mouse.x, mouse.y)
      var taskSource = root.taskSourceAtPoint(mouse.x, mouse.y, position)
      if (taskSource >= 0) {
        root.taskToggled(taskSource)
        root.mouseSelectionAnchor = -1
        mouse.accepted = true
        return
      }
      root.mouseSelectionAnchor = position
      root.beginMouseSelection()
      if (mouse.modifiers & Qt.ShiftModifier)
        root.sourceSelectionRequested(root.selectionStart, position)
      else {
        root.sourcePositionRequested(position)
        if (root.registerRenderedMousePress(position) >= 3) {
          const line = root.sourceLineSelectionRange(position)
          root.sourceSelectionRequested(line.start, line.end)
        }
      }
      mouse.accepted = true
    }

    onPositionChanged: function(mouse) {
      if (root.pendingLinkActivationTarget) {
        const deltaX = Number(mouse.x) - root.pendingLinkPressX
        const deltaY = Number(mouse.y) - root.pendingLinkPressY
        if (Math.sqrt(deltaX * deltaX + deltaY * deltaY) >
            root.linkActivationDragThreshold)
          root.pendingLinkPressMoved = true
        return
      }
      if (!(mouse.buttons & Qt.LeftButton) || root.mouseSelectionAnchor < 0) return
      root.requestMouseSelection(mouse.x, mouse.y)
    }

    onReleased: function(mouse) {
      var pendingTarget = root.pendingLinkActivationTarget
      root.pendingLinkActivationTarget = ""
      if (pendingTarget && !root.pendingLinkPressMoved &&
          (mouse.modifiers & Qt.ControlModifier)) {
        if (root.linkTargetForPoint(mouse.x, mouse.y) === pendingTarget)
          root.linkActivated(pendingTarget)
      }
      root.pendingLinkPressMoved = false
      root.endMouseSelection()
      root.mouseSelectionAnchor = -1
    }

    onCanceled: {
      root.pendingLinkActivationTarget = ""
      root.pendingLinkPressMoved = false
      root.endMouseSelection()
      root.mouseSelectionAnchor = -1
    }

    onDoubleClicked: function(mouse) {
      if (root.mouseClickCount >= 3) return
      var range = root.wordRangeAt(
        root.sourcePositionForPoint(mouse.x, mouse.y))
      root.sourceSelectionRequested(range.start, range.end)
    }
  }

  // Some compositors intentionally hide the native pointer after any key
  // press. Keep the Ctrl+click target visible inside JotPin without depending
  // on compositor cursor policy or changing system-wide settings.
  Item {
    id: linkPointerMarker
    z: 3
    enabled: false
    visible: root.linkPointerMarkerVisible
    width: Math.max(14, Math.round(root.bodyPixelSize * 0.9))
    height: width
    x: Math.max(0, Math.min(root.width - width,
      pointerArea.mouseX - width / 2))
    y: Math.max(0, Math.min(root.height - height,
      pointerArea.mouseY - height / 2))

    Rectangle {
      anchors.fill: parent
      radius: width / 2
      color: root.surfaceBackground
      border.width: Math.max(2, Math.round(width * 0.14))
      border.color: root.accent
    }

    Rectangle {
      anchors.centerIn: parent
      width: Math.max(3, Math.round(parent.width * 0.22))
      height: width
      radius: width / 2
      color: root.accent
    }
  }

  WorkerScript {
    id: parserWorker
    source: Qt.resolvedUrl("markdown/MarkdownParserWorker.js")
    onReadyChanged: if (ready && root.parsePending) {
      if (!root.syntaxTree) root.dispatchParse()
      else root.scheduleDeferredParse()
    }
    onMessage: function(message) {
      root.parseInFlight = false
      root.parseCompletionCount++
      if (String(message.key || "") !== String(root.parseRequestId)) {
        root.parsePending = true
        const elapsed = Number(message.elapsedMs) || 0
        const idle = Math.max(0, Date.now() - root.lastLayoutRequestAt)
        if (root.interactiveEditsEnabled && !root.immediateParseRequested &&
            root.layoutMatchesCurrentInput() && elapsed > staleRetryQuietTimer.interval &&
            idle < staleRetryQuietTimer.interval) {
          parseDelayTimer.stop()
          staleRetryQuietTimer.restart()
          staleRetryDeadline.interval = Math.min(1000, elapsed)
          staleRetryDeadline.restart()
        } else if (root.immediateParseRequested || !root.interactiveEditsEnabled ||
            !parseDelayTimer.running) {
          // When the timer already expired during the old parse, the newest
          // source can go out immediately. A running timer keeps its deadline.
          parseDelayTimer.stop()
          root.dispatchParse()
        }
        return
      }
      // A debounce timer can fire while this same revision is in flight and
      // mark it pending again. Its current reply satisfies that request too.
      root.parsePending = false
      parseDelayTimer.stop()
      if (String(message.type || "") === "parseError") {
        console.error("Native Markdown parse failed: " +
          String(message.message || "unknown error"))
        return
      }
      if (String(message.type || "") !== "parsed") return
      root.immediateParseRequested = false
      var projectedCurrent = root.layoutReady &&
        root.documentSourceText === String(root.sourceText || "") &&
        root.layoutSourceText === String(root.sourceText || "")
      root.syntaxTree = message.tree
      root.renderedHtml = String(message.html || "")
      root.codeBlocks = Array.isArray(message.codeBlocks)
        ? message.codeBlocks : []
      // A current optimistic projection remains the interactive document until
      // input has been idle long enough to replace it and its mappings as one
      // operation. Clearing readiness here lets a repeat event land between
      // the authoritative repaint and mapping rebuild.
      if (!projectedCurrent) root.layoutReady = false
      var parsedImages = Array.isArray(message.images) ? message.images : []
      root.images = parsedImages
      root.reconcileImageDelegates(parsedImages)
      var nextImageLoadStates = new Array(parsedImages.length)
      for (let imageIndex = 0; imageIndex < parsedImages.length; imageIndex++) {
        const parsedImage = parsedImages[imageIndex] || {}
        const approvedImageSource = root.imageSourceUrl(parsedImage)
        const delegate = imageDelegates.itemAt(imageIndex) as ImageDelegate
        nextImageLoadStates[imageIndex] = !approvedImageSource ? "error"
          : parsedImage.kind !== "remote"
            ? root.cachedImageLoadState(approvedImageSource) || "loading"
          : delegate && delegate.status === Image.Ready ? "ready"
          : delegate && delegate.status === Image.Error ? "error" : "deferred"
      }
      root.imageLoadStates = nextImageLoadStates
      if (!root.imageResizeActive && root.previewImageIndex >= 0) {
        const previewModel = root.previewImageIndex < root.images.length
          ? root.images[root.previewImageIndex] : null
        if (!previewModel || Number(previewModel.width) ===
            Number(root.previewImageWidth)) {
          root.previewImageIndex = -1
          root.previewImageWidth = 0
        }
      }
      root.codeHighlightResults = new Array(root.codeBlocks.length)
      root.documentSourceText = String(root.sourceText || "")
      root.dispatchCodeHighlights()
      if (root.codeBlocks.length === 0) {
        if (projectedCurrent)
          root.scheduleStyledReconcile(root.parseRequestId)
        else if (root.refreshStyledDocument()) root.settleCurrentDocument()
      }
    }
  }

  Timer {
    id: parseDelayTimer
    interval: root.parseIdleDelayMs
    repeat: false
    onTriggered: root.dispatchParse()
  }

  // The last parse was already out of date when it returned. While edits are
  // painted synchronously, give the next one a brief chance to include the
  // whole burst. The second timer bounds the wait under continuous input.
  Timer {
    id: staleRetryQuietTimer
    interval: Math.max(80, root.parseIdleDelayMs * 2)
    onTriggered: root.dispatchParse()
  }

  Timer {
    id: staleRetryDeadline
    onTriggered: root.dispatchParse()
  }

  Timer {
    id: styledReconcileTimer
    repeat: false
    onTriggered: root.reconcileProjectedDocument()
  }

  Timer {
    id: mouseSelectionFrameTimer
    interval: 8
    repeat: false
    onTriggered: root.flushMouseSelection()
  }

  Timer {
    id: mouseClickResetTimer
    interval: root.mouseDoubleClickInterval
    repeat: false
    onTriggered: {
      root.mouseClickCount = 0
      root.mouseClickKey = ""
    }
  }

  Timer {
    id: imageResizeFrameTimer
    interval: 16
    repeat: false
    onTriggered: root.flushImageResizePreview()
  }

  Timer {
    id: imageGeometryTimer
    interval: 0
    repeat: false
    onTriggered: root.rebuildImageRects()
  }

  Timer {
    id: quoteGeometryTimer
    interval: 0
    repeat: false
    onTriggered: root.rebuildQuoteRailRects()
  }

  Timer {
    id: selectionGeometryTimer
    interval: 0
    repeat: false
    onTriggered: root.rebuildSelectionRects()
  }

  Timer {
    id: taskCheckboxGeometryTimer
    interval: 0
    repeat: false
    onTriggered: root.rebuildTaskCheckboxRects()
  }

  WorkerScript {
    id: codeHighlightWorker
    source: Qt.resolvedUrl("syntax/HighlightWorker.js")
    onReadyChanged: if (ready && root.codeHighlightDispatchPending)
      root.dispatchCodeHighlights()
    onMessage: function(message) {
      if (String(message.type || "") !== "highlighted") return
      var key = String(message.key || "")
      var separator = key.indexOf(":")
      if (separator < 0 || key.slice(0, separator) !==
          String(root.parseRequestId)) return
      var index = Number(key.slice(separator + 1))
      if (!isFinite(index) || index < 0 || index >= root.codeBlocks.length ||
          root.codeHighlightResults[index] !== undefined) return
      var results = root.codeHighlightResults.slice()
      results[index] = String(message.markup || "")
      root.codeHighlightResults = results
      root.codeHighlightPendingCount = Math.max(0,
        root.codeHighlightPendingCount - 1)
      if (root.codeHighlightPendingCount === 0) {
        const projectedCurrent = root.layoutReady &&
          root.documentSourceText === String(root.sourceText || "") &&
          root.layoutSourceText === String(root.sourceText || "")
        if (projectedCurrent)
          root.scheduleStyledReconcile(root.parseRequestId)
        else {
          root.refreshStyledDocument()
          root.settleCurrentDocument()
        }
      }
    }
  }

  Timer {
    id: tableToolbarLayoutTimer
    interval: 0
    repeat: false
    onTriggered: {
      if (!root.renderedHtml) return
      if (root.refreshStyledDocument()) {
        root.layoutReady = false
        root.settleCurrentDocument()
      }
    }
  }

  Timer {
    id: settleTimer
    property int requestId: -1
    property int attempts: 0
    interval: 0
    repeat: false
    onTriggered: {
      if (requestId !== root.parseRequestId) return
      attempts++
      if (root.sourceText.length > 0 && nativeDocument.length === 0 &&
          attempts < 8) {
        interval = 8
        restart()
        return
      }
      interval = 0
      root.rebuildMappings(requestId)
    }
  }

  onRemoteImagePreferenceEnabledChanged: {
    var states = imageLoadStates.slice()
    for (let index = 0; index < images.length; index++) {
      if (images[index].kind === "remote" && imageSourceUrl(images[index]))
        states[index] = "deferred"
    }
    imageLoadStates = states
    // Keep the exact note and unrelated decoded dimensions/caches. Clear
    // stale geometry before re-enabling can admit a visible request.
    if (layoutReady && refreshStyledDocument()) {
      layoutReady = false
      settleCurrentDocument()
    }
  }

  onSourceTextChanged: requestLayout()
  onCursorPositionChanged: {
    // Qt can advance its cursor before publishing the edited text. The
    // editor defers cursor-only moves until both notifications have run.
    // Source layout changes still publish matching geometry immediately.
    layoutCursorPosition = clampSourcePosition(cursorPosition)
  }
  onSelectionStartChanged: selectionGeometryTimer.restart()
  onSelectionEndChanged: selectionGeometryTimer.restart()
  onSelectionRenderingEnabledChanged: selectionGeometryTimer.restart()
  onTableToolbarSourceStartChanged: tableToolbarLayoutTimer.restart()
  onTableToolbarGapChanged: tableToolbarLayoutTimer.restart()
  onViewportYChanged: if (layoutReady) {
    quoteGeometryTimer.restart()
    selectionGeometryTimer.restart()
  }
  onViewportHeightChanged: if (layoutReady) {
    quoteGeometryTimer.restart()
    selectionGeometryTimer.restart()
  }
  onViewportOverscanChanged: if (layoutReady) {
    quoteGeometryTimer.restart()
    selectionGeometryTimer.restart()
  }
  onForegroundChanged: refreshStyledDocument()
  onBackgroundChanged: refreshStyledDocument()
  onSurfaceBackgroundChanged: refreshStyledDocument()
  onAccentChanged: refreshStyledDocument()
  onFontFamilyChanged: refreshStyledDocument()
  onBodyPixelSizeChanged: refreshStyledDocument()
  onWidthChanged: if (layoutReady) Qt.callLater(function() {
    if (root.refreshStyledDocument())
      root.rebuildMappings(root.parseRequestId)
  })
  Component.onCompleted: requestLayout()
}
