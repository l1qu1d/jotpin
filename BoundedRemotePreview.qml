import QtQuick
import Quickshell.Io

Item {
  id: remoteImage
  property url source: ""
  readonly property int maxBytes: 5 * 1024 * 1024
  readonly property int timeoutSeconds: 10
  property bool fetching: false
  property bool failed: false
  readonly property int status: failed ? Image.Error
    : fetching ? Image.Loading : decodedImage.status
  readonly property size sourceSize: decodedImage.sourceSize

  function finish(payload) {
    if (!fetching) return
    if (payload) decodedImage.source = "data:application/octet-stream;base64," + payload
    else failed = true
    fetching = false
  }

  onSourceChanged: fetching = source.toString() !== ""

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
      property var exitCode: null
      property bool streamDone: false

      function settle() {
        if (exitCode === null || (exitCode === 0 && !streamDone)) return
        const payload = exitCode === 0 ? stdout.text : ""
        const padding = payload.endsWith("==") ? 2 : payload.endsWith("=") ? 1 : 0
        const byteCount = payload.length * 3 / 4 - padding
        Qt.callLater(remoteImage.finish,
          byteCount > 0 && byteCount <= remoteImage.maxBytes ? payload : "")
      }

      Process {
        running: true
        stdinEnabled: true
        // A fixed pipeline caps bytes even when the server omits length.
        // Send a quoted URL on stdin to keep it out of shell source and the
        // process list. Qt decodes the result without another request.
        command: ["bash", "-o", "pipefail", "-c",
          'curl -q --silent --fail --globoff --location --max-redirs 5' +
          ' --proto "=http,https" --proto-redir "$1" --max-time "$2"' +
          ' --max-filesize "$3" --config - | head -c "$(($3 + 1))" | base64 -w0',
          "jotpin-image", /^https:/i.test(remoteImage.source.toString())
            ? "=https" : "=http,https",
          String(remoteImage.timeoutSeconds), String(remoteImage.maxBytes)]
        onStarted: {
          write("url = " + JSON.stringify(remoteImage.source.toString()) + "\n")
          stdinEnabled = false
        }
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
        onTriggered: Qt.callLater(remoteImage.finish, "")
      }
    }
  }
}
