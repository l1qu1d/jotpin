#!/usr/bin/env bash
set -euo pipefail
readonly ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
readonly TEST_TMP_DIR="$(mktemp -d /tmp/jotpin-remote-preferences.XXXXXX)"
trap 'rm -rf -- "$TEST_TMP_DIR"' EXIT
for command in quickshell timeout rg node; do command -v "$command" >/dev/null; done
mkdir -p "$TEST_TMP_DIR"/{config/jotpin,home,cache,data,runtime}
chmod 700 "$TEST_TMP_DIR/runtime"
ln -s /usr/share/omarchy/shell/Commons "$TEST_TMP_DIR/config/Commons"
ln -s /usr/share/omarchy/shell/Ui "$TEST_TMP_DIR/config/Ui"
cp "$ROOT_DIR/"{JotPin.qml,JotPinButton.qml,HostIntegration.qml,NativeMarkdownDisplay.qml,BoundedRemotePreview.qml,EditorModel.js,HtmlEntities.js,SpellcheckModel.js,SyntaxHighlight.js} "$TEST_TMP_DIR/config/jotpin/"
cp -r "$ROOT_DIR/"{markdown,spellcheck,syntax,assets} "$TEST_TMP_DIR/config/jotpin/"
cp "$ROOT_DIR/tests/isolated/remote_image_preferences.qml" "$TEST_TMP_DIR/config/shell.qml"
cat > "$TEST_TMP_DIR/image.svg" <<'SVG'
<svg xmlns="http://www.w3.org/2000/svg" width="160" height="80"><rect width="160" height="80" fill="#3080c0"/></svg>
SVG
cat > "$TEST_TMP_DIR/note.md" <<'MD'
# Road trip

![In flight](https://preview.invalid/loading.png)

![Loaded](https://preview.invalid/ready.png)

![Local image](image.svg)
MD
run_profile() {
  local mode="$1" profile="$2"
  local note_path="$TEST_TMP_DIR/$profile.md"
  mkdir -p "$TEST_TMP_DIR/$profile"
  cp "$TEST_TMP_DIR/note.md" "$note_path"
  if ! env -u DISPLAY -u WAYLAND_DISPLAY -u QT_QPA_PLATFORMTHEME \
    HOME="$TEST_TMP_DIR/$profile" XDG_CONFIG_HOME="$TEST_TMP_DIR/config" \
    XDG_STATE_HOME="$TEST_TMP_DIR/$profile" XDG_CACHE_HOME="$TEST_TMP_DIR/cache" \
    XDG_DATA_HOME="$TEST_TMP_DIR/data" XDG_RUNTIME_DIR="$TEST_TMP_DIR/runtime" \
    JOTPIN_PREF_MODE="$mode" QT_QPA_PLATFORM=offscreen JOTPIN_TEST_NOTE="$note_path" \
    timeout --kill-after=1s 10s quickshell --no-duplicate --path "$TEST_TMP_DIR/config/shell.qml" > "$TEST_TMP_DIR/output.log" 2>&1; then
    cat "$TEST_TMP_DIR/output.log" >&2
    exit 1
  fi
  if rg -q 'PREF_FAIL:|TypeError:|ReferenceError:|Binding loop detected|QQmlApplicationEngine' "$TEST_TMP_DIR/output.log" || ! rg -q "PREF_RESULT: $mode passed" "$TEST_TMP_DIR/output.log"; then
    cat "$TEST_TMP_DIR/output.log" >&2
    exit 1
  fi
  rg 'PREF_(PASS|RESULT):' "$TEST_TMP_DIR/output.log"
}
check_disk() {
  node -e 'const fs=require("node:fs"), assert=require("node:assert/strict");
    const data=JSON.parse(fs.readFileSync(process.argv[1],"utf8"));
    assert.equal(data.version, 12);
    assert.deepEqual(data.fileTabRowBreaks, []);
    assert.equal(data.fileTabRowsMerged, false);
    assert.equal(data.showRemoteImages, JSON.parse(process.argv[2]));
    if (process.argv[3]) assert.equal(data.fileTabRows, Number(process.argv[3]));' \
    "$TEST_TMP_DIR/$1/.local/state/jotpin/settings.json" "$2" "${3:-}"
}
run_profile keep keep
check_disk keep true
run_profile restoredOn keep
run_profile turnOff turnOff
check_disk turnOff false
run_profile restoredOff turnOff
run_profile close close
check_disk close null
run_profile keep close
check_disk close true
run_profile hostClose hostClose
check_disk hostClose null
seed_legacy() {
  mkdir -p "$TEST_TMP_DIR/$1/.local/state/jotpin"
  printf '%s\n' "$2" > "$TEST_TMP_DIR/$1/.local/state/jotpin/settings.json"
}
seed_legacy legacy '{"version":10,"fileTabRows":4}'
seed_legacy prior '{"version":11,"fileTabRows":2,"showRemoteImages":true}'
run_profile restoredOn prior
check_disk prior true 2
run_profile close legacy
check_disk legacy null 4
seed_legacy oldOn '{"version":10,"showRemoteImages":true,"remoteImageOnboardingSeen":true}'
run_profile turnOff oldOn
check_disk oldOn false
run_profile restoredOff oldOn
seed_legacy oldOff '{"version":10,"showRemoteImages":false,"remoteImageOnboardingSeen":true}'
run_profile restoredOff oldOff
check_disk oldOff false
seed_legacy oldPending '{"version":10,"showRemoteImages":true,"remoteImageOnboardingSeen":false}'
run_profile close oldPending
check_disk oldPending null
seed_legacy malformed '{"version":11,"showRemoteImages":"yes"}'
run_profile close malformed
check_disk malformed null
run_profile switch switch
check_disk switch true
