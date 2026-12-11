#!/usr/bin/env node

import {mkdirSync, readFileSync, writeFileSync} from "node:fs"
import {resolve} from "node:path"
import {bundleWorker, packageVersions, replaceExactlyOnce, root,
  writeLicense, writeVersions} from "./vendor/build-support.mjs"

const outputDirectory = resolve(root, "markdown")
const workerPath = resolve(outputDirectory, "MarkdownParserWorker.js")

let editMapPatched = false
const markdown = await bundleWorker("markdown-entry.mjs", "JotPinMarkdownParser", {
  // Prefer packages' worker exports. In particular, this keeps the named
  // character decoder from selecting its DOM implementation (`document` is
  // unavailable in QML WorkerScript).
  conditions: ["worker"],
  plugins: [{
    name: "micromark-edit-map",
    setup(build) {
      build.onLoad({filter: /[\\/]micromark-util-edit-map[\\/]index\.js$/}, ({path}) => {
        // The reverse edit pass already leaves the unchanged prefix in the
        // dense event array. Append the edited tail in the same order.
        // Repeated prefix copies during container closure scale quadratically.
        const contents = replaceExactlyOnce(readFileSync(path, "utf8"),
          "    vecs.push(events.slice());\n    events.length = 0;\n", "",
          "micromark edit map prefix")
        editMapPatched = true
        return {contents, loader: "js"}
      })
    }
  }]
})
if (!editMapPatched || markdown.packages.get("micromark-util-edit-map")?.version !== "1.0.0")
  throw new Error("Review the edit map optimization for this version of micromark-util-edit-map")

function unicodePunctuationAndSymbolClass() {
  const matches = /[\p{P}\p{S}]/u
  const ranges = []
  let rangeStart = null
  let previous = null
  for (let code = 0; code <= 0xffff; code++) {
    if (matches.test(String.fromCharCode(code))) {
      if (rangeStart === null) rangeStart = code
      previous = code
    } else if (rangeStart !== null) {
      ranges.push([rangeStart, previous])
      rangeStart = null
    }
  }
  if (rangeStart !== null) ranges.push([rangeStart, previous])
  const escapeCode = code => `\\u${code.toString(16).padStart(4, "0")}`
  return "[" + ranges.map(range => range[0] === range[1]
    ? escapeCode(range[0])
    : escapeCode(range[0]) + "-" + escapeCode(range[1])).join("") + "]"
}

// QJSEngine accepts Unicode regexes but not Unicode property escapes. The
// upstream micromark predicate converts one UTF-16 code unit with
// String.fromCharCode, so an exact generated BMP class preserves its behavior.
const bundle = replaceExactlyOnce(markdown.bundle, "\\\\p{P}|\\\\p{S}",
  unicodePunctuationAndSymbolClass(), "micromark punctuation Qt rewrite")
const worker = `var JOTPIN_MARKDOWN_PARSER_BUNDLE = ${JSON.stringify(bundle)}
var jotpinMarkdownParserEngine = null

function jotpinEnsureMarkdownParser() {
  if (!jotpinMarkdownParserEngine)
    jotpinMarkdownParserEngine = Function("var globalThis=this;var self=this;\\n" +
      JOTPIN_MARKDOWN_PARSER_BUNDLE +
      "\\n; return JotPinMarkdownParser;")()
  return jotpinMarkdownParserEngine
}

WorkerScript.onMessage = function(message) {
  if (String(message.type || "") !== "parse") return
  var key = String(message.key || "")
  var source = String(message.source || "")
  var startedAt = Date.now()
  try {
    var rendered = jotpinEnsureMarkdownParser().render(source)
    WorkerScript.sendMessage({
      type: "parsed",
      key: key,
      tree: rendered.tree,
      html: rendered.html,
      codeBlocks: rendered.codeBlocks,
      images: rendered.images,
      elapsedMs: Date.now() - startedAt
    })
  } catch (error) {
    WorkerScript.sendMessage({
      type: "parseError",
      key: key,
      message: String(error && error.name ? error.name + ": " : "") +
        String(error && error.message ? error.message : error) +
        String(error && error.stack ? "\\n" + error.stack : "")
    })
  }
}
`

// Group byte-identical license texts while preserving upstream attribution.
const licenseGroups = new Map()
for (const [name, {version, license}] of markdown.packages) {
  const contents = license.toString("base64")
  if (!licenseGroups.has(contents)) licenseGroups.set(contents, [])
  licenseGroups.get(contents).push(`${name}@${version}`)
}
const licenseSections = []
for (const [contents, packages] of licenseGroups) {
  licenseSections.push(Buffer.from(`\n${packages.join("\n")}\n\n`),
    Buffer.from(contents, "base64"), Buffer.from("\n"))
}
writeLicense("markdown-dependencies.txt", Buffer.concat([
  Buffer.from("License notices for dependencies bundled in MarkdownParserWorker.js\n"),
  ...licenseSections
]))
mkdirSync(outputDirectory, {recursive: true})
writeFileSync(workerPath, worker)
writeVersions({markdown: packageVersions(markdown.packages)})
console.log(`${workerPath} ${Buffer.byteLength(worker)} bytes`)
