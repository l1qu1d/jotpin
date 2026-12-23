#!/usr/bin/env bash
set -euo pipefail

readonly ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
readonly TEST_TMP_DIR="$(mktemp -d /tmp/jotpin-link-keys.XXXXXX)"
readonly CONFIG_DIR="$TEST_TMP_DIR/config"
readonly OUTPUT_PATH="$TEST_TMP_DIR/quickshell.log"

cleanup() {
  rm -rf -- "$TEST_TMP_DIR"
}
trap cleanup EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  if [[ -f "$OUTPUT_PATH" ]]; then
    rg -v 'qt.qml.usedbeforedeclared:' "$OUTPUT_PATH" | tail -n 100 >&2 || true
  fi
  exit 1
}

for command in quickshell gio jq timeout mktemp mkdir cp ln rg sed; do
  command -v "$command" >/dev/null 2>&1 || fail "$command is missing"
done

[[ -s "$ROOT_DIR/JotPin.qml" ]] || fail "JotPin.qml is missing"
[[ -s "$ROOT_DIR/NativeMarkdownDisplay.qml" ]] || \
  fail "NativeMarkdownDisplay.qml is missing"
[[ -s "$ROOT_DIR/markdown/MarkdownParserWorker.js" ]] || \
  fail "the Markdown parser worker is missing"
[[ -s "$ROOT_DIR/syntax/HighlightWorker.js" ]] || \
  fail "the syntax worker is missing"

mkdir -m 700 -p -- "$CONFIG_DIR/jotpin/markdown" \
  "$CONFIG_DIR/jotpin/spellcheck" "$CONFIG_DIR/jotpin/syntax" \
  "$TEST_TMP_DIR/home" "$TEST_TMP_DIR/runtime" "$TEST_TMP_DIR/cache" \
  "$TEST_TMP_DIR/state" "$TEST_TMP_DIR/data"
mkdir -p "$TEST_TMP_DIR/home/Documents/Notes" "$CONFIG_DIR/jotpin/assets"
notes="$TEST_TMP_DIR/home/Documents/Notes"
mkdir "$notes/folder.md"
printf 'other note' > "$notes/two words & more.md"
cp "$ROOT_DIR/tests/fixtures/persistence-base.md" "$TEST_TMP_DIR/home/Documents/Notes/welcome.md"
cp "$ROOT_DIR/tests/fixtures/markdown-image.svg" "$TEST_TMP_DIR/home/Documents/Notes/markdown-image.svg"
sed 's/width="96" height="48"/width="1200" height="400"/' "$ROOT_DIR/tests/fixtures/markdown-image.svg" > "$TEST_TMP_DIR/home/Documents/Notes/large-image.svg"
cp "$ROOT_DIR/assets/jotpin-icon.png" "$CONFIG_DIR/jotpin/assets/"

cp -- "$ROOT_DIR/tests/isolated/jotpin_link_keys.qml" \
  "$CONFIG_DIR/shell.qml"
cp -- "$ROOT_DIR/JotPin.qml" "$ROOT_DIR/JotPinButton.qml" \
  "$ROOT_DIR/HostIntegration.qml" "$ROOT_DIR/NativeMarkdownDisplay.qml" "$ROOT_DIR/BoundedRemotePreview.qml" \
  "$ROOT_DIR/EditorModel.js" "$ROOT_DIR/HtmlEntities.js" \
  "$ROOT_DIR/SpellcheckModel.js" "$ROOT_DIR/SyntaxHighlight.js" \
  "$CONFIG_DIR/jotpin/"
cp -- "$ROOT_DIR/markdown/MarkdownParserWorker.js" \
  "$CONFIG_DIR/jotpin/markdown/"
cp -- "$ROOT_DIR/spellcheck/SpellcheckWorker.mjs" "$ROOT_DIR/spellcheck/DictionaryPart1.mjs" "$ROOT_DIR/spellcheck/DictionaryPart2.mjs" \
  "$CONFIG_DIR/jotpin/spellcheck/"
cp -- "$ROOT_DIR/syntax/HighlightWorker.js" \
  "$CONFIG_DIR/jotpin/syntax/"
ln -s /usr/share/omarchy/shell/Commons "$CONFIG_DIR/Commons"
ln -s /usr/share/omarchy/shell/Ui "$CONFIG_DIR/Ui"

set +e
env -u QT_QPA_PLATFORMTHEME -u WAYLAND_DISPLAY -u DISPLAY \
    HOME="$TEST_TMP_DIR/home" XDG_CONFIG_HOME="$CONFIG_DIR" \
    XDG_STATE_HOME="$TEST_TMP_DIR/state" \
    XDG_DATA_HOME="$TEST_TMP_DIR/data" \
    XDG_RUNTIME_DIR="$TEST_TMP_DIR/runtime" \
    XDG_CACHE_HOME="$TEST_TMP_DIR/cache" \
    GIO_USE_VFS=local QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software \
    timeout --kill-after=1s 60s quickshell --no-duplicate \
      --path "$CONFIG_DIR/shell.qml" >"$OUTPUT_PATH" 2>&1
status=$?
set -e

if [[ "$status" -ne 0 ]]; then
  fail "JotPin Ctrl-key integration regression failed (Quickshell status $status)"
fi
if rg -q 'JOTPIN_LINK_KEYS_FAIL:|FAIL!|QFATAL|ReferenceError:|TypeError:|SyntaxError:|Binding loop|QQmlApplicationEngine|Failed to load' \
    "$OUTPUT_PATH"; then
  fail "JotPin Ctrl-key integration regression reported a failure or runtime error"
fi
[[ "$(rg -c 'JOTPIN_LINK_KEYS_RESULT: pass' "$OUTPUT_PATH" || true)" == 1 ]] || \
  fail "JotPin Ctrl-key integration regression did not report a clean result"

trash="$TEST_TMP_DIR/data/Trash/files"
[[ -d "$notes/folder.md" && ! -e "$notes/two words & more.md" &&
   ! -e "$notes/x.md" && ! -e "$notes/welcome.md" &&
   -f "$trash/x.md" && "$(<"$trash/x.md")" == "other note" &&
   -f "$trash/welcome.md" && "$(<"$trash/welcome.md")" == "latest unsaved text" ]] ||
  fail "unexpected note or Trash contents after delete"
snapshot="$(sed -n 's/.*INACTIVE_RECOVERY_PATH: //p' "$OUTPUT_PATH")"
[[ "$snapshot" == "$TEST_TMP_DIR/home/.local/state/jotpin/recovery/"* && -f "$snapshot" ]] &&
  jq -e --arg path "$notes/x.md" '.version == 1 and .notePath == $path and
    .source == "unread crash edits"' "$snapshot" >/dev/null ||
  fail "moving the inactive note to Trash lost its unread recovery snapshot"
jq -e '.openFiles == [.notePath] and .generatedUntitledPaths == [.notePath]
  and .recentFiles == [.notePath]' "$TEST_TMP_DIR/home/.local/state/jotpin/settings.json" >/dev/null ||
  fail "deleted tabs persisted in saved session"
printf '%s\n' 'PASS: tab drag, context menu, select-all rename and confirmed Trash preserve note contents'

printf '%s\n' \
  'PASS: synthetic Qt Ctrl press/release reaches JotPin and controls the renderer marker' \
  'PASS: blank-space Ctrl hover stays marker-free' \
  'PASS: real product clicks dispatch one exact URL only with Ctrl' \
  'PASS: native focus loss clears the held Ctrl state and marker' \
  'PASS: Settings dismisses outside, keeps inside clicks, and changes text size without editing notes'

printf 'PASS: typing on the blank row after a checklist preserves paragraphs and undo\n'
printf 'PASS: wide file tabs wrap independently and respond to wheel and scrollbar input\n'
printf 'PASS: Enter advances the Live Preview caret before Markdown parsing completes\n'
printf 'PASS: rapid Backspace keeps the Live Preview caret on its row as it empties\n'
printf 'PASS: structural edits keep the viewport steady and reveal the settled Live Preview caret\n'
printf 'PASS: optimistic preview insertion keeps literal punctuation and whitespace\n'
printf 'PASS: a typed dash starts a bullet below prose and saved Setext headings still render\n'
printf 'PASS: standalone hashes stay visible and editable until the heading separator\n'
printf 'PASS: standalone quote, list, and inline markers stay editable while typing\n'
printf 'PASS: empty, nested, and consecutive quotes align their rails and carets with source rows\n'
printf 'PASS: the painted caret stays on its row throughout the quote Space transition\n'
printf 'PASS: live Markdown typing and Backspace cover headings, inline formatting, lists, links, and rules\n'
printf 'PASS: blank tasks stay clickable and empty table cells and row delimiters stay editable\n'
printf 'PASS: reference links and fenced-code input preserve their source and rendered rows\n'
printf 'PASS: caret transitions are stable during typing, selection replacement, Enter, Backspace, and wrapped movement\n'
printf 'PASS: emoji navigation, selection, Backspace, and undo keep valid source text\n'
