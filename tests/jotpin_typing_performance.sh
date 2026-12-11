#!/usr/bin/env bash
set -euo pipefail

readonly ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
readonly TEST_TMP_DIR="$(mktemp -d /tmp/jotpin-typing-performance.XXXXXX)"
readonly CONFIG_DIR="$TEST_TMP_DIR/config"
readonly OUTPUT_PATH="$TEST_TMP_DIR/quickshell.log"
trap 'rm -rf -- "$TEST_TMP_DIR"' EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  if [[ -f "$OUTPUT_PATH" ]]; then
    sed -n '1,160p' "$OUTPUT_PATH" >&2
  fi
  exit 1
}

for command in quickshell timeout mktemp mkdir cp ln rg sed; do
  command -v "$command" >/dev/null 2>&1 || fail "$command is missing"
done

mkdir -m 700 -p -- "$CONFIG_DIR/jotpin" "$TEST_TMP_DIR/home/Documents/Notes" \
  "$TEST_TMP_DIR/runtime" "$TEST_TMP_DIR/cache" "$TEST_TMP_DIR/state" \
  "$TEST_TMP_DIR/data"
cp -- "$ROOT_DIR/tests/fixtures/persistence-base.md" \
  "$TEST_TMP_DIR/home/Documents/Notes/welcome.md"
cp -- "$ROOT_DIR/tests/isolated/jotpin_typing_performance.qml" \
  "$CONFIG_DIR/shell.qml"
cp -- "$ROOT_DIR/"{JotPin.qml,JotPinButton.qml,HostIntegration.qml} \
  "$ROOT_DIR/"{NativeMarkdownDisplay.qml,BoundedRemotePreview.qml} \
  "$ROOT_DIR/"{EditorModel.js,HtmlEntities.js,SpellcheckModel.js,SyntaxHighlight.js} \
  "$CONFIG_DIR/jotpin/"
cp -r -- "$ROOT_DIR/"{assets,markdown,spellcheck,syntax} "$CONFIG_DIR/jotpin/"
ln -s /usr/share/omarchy/shell/Commons "$CONFIG_DIR/Commons"
ln -s /usr/share/omarchy/shell/Ui "$CONFIG_DIR/Ui"

if ! env -u QT_QPA_PLATFORMTHEME -u WAYLAND_DISPLAY -u DISPLAY \
    HOME="$TEST_TMP_DIR/home" XDG_CONFIG_HOME="$CONFIG_DIR" \
    XDG_STATE_HOME="$TEST_TMP_DIR/state" XDG_DATA_HOME="$TEST_TMP_DIR/data" \
    XDG_RUNTIME_DIR="$TEST_TMP_DIR/runtime" XDG_CACHE_HOME="$TEST_TMP_DIR/cache" \
    QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software \
    QT_LOGGING_RULES='qt.qml.usedbeforedeclared=false;qt.core.qobject.connect=false' \
    timeout --kill-after=1s 90s quickshell --no-duplicate \
      --path "$CONFIG_DIR/shell.qml" >"$OUTPUT_PATH" 2>&1; then
  fail "JotPin typing performance fixture failed"
fi
if rg -q 'JOTPIN_TYPING_FAIL:|FAIL!|QFATAL|ReferenceError:|TypeError:|SyntaxError:|Binding loop|QQmlApplicationEngine|Failed to load' \
    "$OUTPUT_PATH"; then
  fail "JotPin typing performance fixture reported a failure or runtime error"
fi
for size in 1024 10240 25600; do
  for enabled in false true; do
    [[ "$(rg -cF "JOTPIN_TYPING_RESULT: {\"sourceBytes\":$size,\"spellcheckEnabled\":$enabled," "$OUTPUT_PATH" || true)" == 1 ]] ||
      fail "expected one workload for $size bytes with spellcheck $enabled"
  done
done
[[ "$(rg -c 'JOTPIN_TYPING_SUMMARY: 6$' "$OUTPUT_PATH" || true)" == 1 ]] ||
  fail "JotPin typing performance fixture did not complete all six workloads"
sed -n 's/^.*\(JOTPIN_TYPING_RESULT: .*\)$/\1/p' "$OUTPUT_PATH"
