pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Io

Item {
  id: remoteImage
  property url source: ""
  readonly property int maxBytes: 5 * 1024 * 1024
  readonly property int timeoutSeconds: 10
  property bool fetching: false
  property int transferGeneration: 0
  property string failureKind: ""
  readonly property int status: failureKind !== "" ? Image.Error
    : fetching ? Image.Loading : decodedImage.status
  readonly property size sourceSize: decodedImage.sourceSize

  function finish(generation, payload, reason) {
    if (!fetching || generation !== transferGeneration) return
    if (payload) decodedImage.source = "data:application/octet-stream;base64," + payload
    else failureKind = reason || "unavailable"
    fetching = false
  }

  function retry() {
    if (fetching || failureKind !== "timeout" || source.toString() === "") return false
    transferGeneration++
    fetching = true
    failureKind = ""
    return true
  }

  onSourceChanged: {
    transferGeneration++
    fetching = false
    failureKind = ""
    decodedImage.source = ""
    if (source.toString() !== "") fetching = true
  }

  Image {
    id: decodedImage
    anchors.fill: parent
    asynchronous: true
    // Keep the decoded image only for this delegate, not in the shared Qt cache.
    cache: false
    fillMode: Image.PreserveAspectFit
  }

  Loader {
    active: remoteImage.fetching
    sourceComponent: Item {
      id: transfer
      readonly property int generation: remoteImage.transferGeneration
      property bool finishing: false
      property var exitCode: null
      property bool streamDone: false

      function settle() {
        if (finishing || exitCode === null || (exitCode === 0 && !streamDone)) return
        finishing = true
        const result = exitCode === 0
          ? /^([A-Za-z0-9+/=]*)\n([0-9]+) ([0-9]+) ([0-9]+)\n?$/.exec(stdout.text)
          : null
        const payload = result ? result[1] : ""
        const padding = payload.endsWith("==") ? 2 : payload.endsWith("=") ? 1 : 0
        const byteCount = payload.length * 3 / 4 - padding
        const curlCode = result ? Number(result[2]) : -1
        const complete = result && curlCode === 0 && result[3] === "0" &&
          result[4] === "0" && byteCount > 0
        const reason = byteCount > remoteImage.maxBytes || curlCode === 63
          ? "too-large" : curlCode === 28 ? "timeout" : "unavailable"
        Qt.callLater(remoteImage.finish, transfer.generation,
          complete && byteCount <= remoteImage.maxBytes ? payload : "", reason)
      }

      Process {
        running: true
        stdinEnabled: true
        // The bridge caps output even without a Content-Length header. The
        // first stdin line is curl config; the open pipe then owns the job.
        // If the delegate dies, EOF lets a separate watcher stop only this
        // transfer group, even if Quickshell killed the bridge itself.
        command: ["bash", "-c",
          'IFS= read -r config || exit 1; set -m; ' +
          '(curl -q --silent --fail --globoff --location --max-redirs 5' +
          ' --proto "=http,https" --proto-redir "$1" --max-time "$2"' +
          ' --max-filesize "$3" --config - <<< "$config"' +
          ' | head -c "$(($3 + 1))" | base64 -w0' +
          ' ; printf "\\n%s %s %s\\n" "${PIPESTATUS[@]}") & worker=$!; ' +
          '(IFS= read -r ignored; kill -TERM -- "-$worker" 2>/dev/null || :)' +
          ' <&0 >/dev/null 2>&1 & observer=$!; ' +
          'status=0; wait "$worker" || status=$?; ' +
          'kill "$observer" 2>/dev/null || :; wait "$observer" 2>/dev/null || :; exit "$status"',
          "jotpin-image", /^https:/i.test(remoteImage.source.toString())
            ? "=https" : "=http,https",
          String(remoteImage.timeoutSeconds), String(remoteImage.maxBytes)]
        onStarted: write("url = " + JSON.stringify(remoteImage.source.toString()) + "\n")

        stdout: StdioCollector {
          id: stdout
          onStreamFinished: {
            transfer.streamDone = true
            transfer.settle()
          }
        }
        onExited: function(code) {
          transfer.exitCode = code
          transfer.settle()
        }
      }

      // Fail closed if the process cannot start or fails to report a result.
      Timer {
        interval: (remoteImage.timeoutSeconds + 1) * 1000
        running: true
        onTriggered: Qt.callLater(remoteImage.finish, transfer.generation, "", "unavailable")
      }
    }
  }
}
