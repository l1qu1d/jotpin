import QtQuick
import Quickshell
import qs.Commons as Commons

ShellRoot {
  Component.onCompleted: Qt.callLater(function() {
    const owners = {Style: Commons.Style, Color: Commons.Color}
    const members = JSON.parse(Quickshell.env("JOTPIN_LINT_MEMBERS"))
    for (const member of members) {
      const [owner, group, name] = member.split(".")
      const object = owners[owner][group]
      if (!object || typeof object[name] === "undefined") {
        console.error("Missing runtime property " + member)
        Qt.exit(1)
        return
      }
    }
    console.log("JOTPIN_HOST_MEMBERS_OK")
    Qt.quit()
  })
}
