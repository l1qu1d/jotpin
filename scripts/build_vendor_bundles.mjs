#!/usr/bin/env node

import {execFileSync} from 'node:child_process'
import {createHash} from 'node:crypto'
import {mkdirSync, readFileSync, writeFileSync} from 'node:fs'
import {basename, resolve} from 'node:path'
import {buildDirectory, bundleWorker, checkNoticeLink, packageVersions,
  replaceExactlyOnce, root, writeLicense, writeVersions} from './vendor/build-support.mjs'

const scriptDirectory = resolve(root, 'scripts')
const spellDirectory = resolve(root, 'spellcheck')
const syntaxDirectory = resolve(root, 'syntax')

const highlightFunction = 'function _highlight(languageName, codeToHighlight, ignoreIllegals, continuation) {'
const highlightRewrites = {
  'core.js': [
    [highlightFunction, highlightFunction + '\n' +
      '    var language, md, result, top, continuations, emitter, modeBuffer, relevance, index, iterations, resumeScanAtSamePosition;'],
    ['    const language = getLanguage(languageName);', '    language = getLanguage(languageName);'],
    ['    const md = compileLanguage(language);', '    md = compileLanguage(language);'],
    ["    let result = '';", "    result = '';"],
    ['    let top = continuation || md;', '    top = continuation || md;'],
    ['    const continuations = {}; // keep continuations for sub-languages',
      '    continuations = {}; // keep continuations for sub-languages'],
    ['    const emitter = new options.__emitter(options);', '    emitter = new options.__emitter(options);'],
    ["    let modeBuffer = '';", "    modeBuffer = '';"],
    ['    let relevance = 0;', '    relevance = 0;'],
    ['    let index = 0;', '    index = 0;'],
    ['    let iterations = 0;', '    iterations = 0;'],
    ['    let resumeScanAtSamePosition = false;', '    resumeScanAtSamePosition = false;'],
    ["if ((type === 'object' || type === 'function') && !Object.isFrozen(prop)) {",
      "if (prop !== null && (type === 'object' || type === 'function') && !Object.isFrozen(prop)) {"],
    ['if (typeof MODES[key] === "object") {', 'if (MODES[key] !== null && typeof MODES[key] === "object") {']
  ],
  // QJSEngine does not support the Python grammar's Unicode identifier escapes.
  'python.js': [['const IDENT_RE = /[\\p{XID_Start}_]\\p{XID_Continue}*/u;',
    'const IDENT_RE = /[A-Za-z_][A-Za-z0-9_]*/;']]
}

const highlightCompatibility = {
  name: 'qml-highlight-compatibility',
  setup(build) {
    const pending = new Set(Object.keys(highlightRewrites))
    build.onLoad({filter: /highlight\.js\/lib\/(core|languages\/python)\.js$/}, ({path}) => {
      const file = basename(path)
      let contents = readFileSync(path, 'utf8')
      for (const [before, after] of highlightRewrites[file])
        contents = replaceExactlyOnce(contents, before, after, `Highlight.js ${file} Qt rewrite`)
      pending.delete(file)
      return {contents, loader: 'js'}
    })
    build.onEnd(({errors}) => {
      if (errors.length === 0 && pending.size > 0)
        throw new Error(`Highlight.js Qt rewrites did not run for ${[...pending].join(', ')}`)
    })
  }
}

mkdirSync(spellDirectory, {recursive: true})
mkdirSync(syntaxDirectory, {recursive: true})

const [highlight, nspell] = await Promise.all([
  bundleWorker('highlight-entry.cjs', 'JotPinHighlight', {plugins: [highlightCompatibility]}),
  bundleWorker('nspell-entry.cjs', 'JotPinNSpell')
])
const highlightWorker = `var JOTPIN_HIGHLIGHT_BUNDLE = ${JSON.stringify(highlight.bundle)}
var jotpinHighlightEngine = null

function jotpinEnsureHighlightEngine() {
  if (!jotpinHighlightEngine)
    jotpinHighlightEngine = Function(JOTPIN_HIGHLIGHT_BUNDLE +
      '\\n; return JotPinHighlight;')()
  return jotpinHighlightEngine
}

WorkerScript.onMessage = function(message) {
  if (String(message.type || '') !== 'highlight') return
  var engine = jotpinEnsureHighlightEngine()
  WorkerScript.sendMessage({
    type: 'highlighted',
    key: String(message.key || ''),
    markup: engine.highlight(
      String(message.code || ''),
      String(message.language || ''),
      message.dark !== false)
  })
}
`

function verifiedBytes(contents, checksum, label) {
  if (createHash('sha256').update(contents).digest('hex') !== checksum)
    throw new Error(`${label} does not match the pinned SHA-256 hash`)
  return contents
}

const dictionaryDirectory = resolve(buildDirectory, 'dictionary-en-us')
const dictionary = JSON.parse(readFileSync(resolve(dictionaryDirectory, 'source.json'), 'utf8'))
const dictionaryLicense = 'esdb-en-US.txt'
const archive = resolve(dictionaryDirectory, basename(new URL(dictionary.archive.url).pathname))
verifiedBytes(readFileSync(archive), dictionary.archive.sha256, archive)
verifiedBytes(readFileSync(resolve(root, 'vendor/licenses', dictionaryLicense)),
  dictionary.sha256[dictionaryLicense], dictionaryLicense)
checkNoticeLink(dictionaryLicense)

function dictionaryMember(name) {
  const bytes = execFileSync('unzip', ['-p', archive, name])
  return verifiedBytes(bytes, dictionary.sha256[name], name).toString('utf8')
}

const aff = dictionaryMember('en_US.aff')
const dic = dictionaryMember('en_US.dic')
const spellcheckRuntime = readFileSync(resolve(scriptDirectory,
  'SpellcheckWorkerRuntime.js'), 'utf8')
const dictionaryNotice = '// Generated from ESDB en_US. Copyright 2000-2026 by Kevin Atkinson.\n' +
  '// See vendor/licenses/esdb-en-US.txt.\n'

// Keep dictionary data readable and below the marketplace's 512 KiB file limit.
// Join the original lines exactly, including the final newline and Hunspell flags.
const dictionaryLines = dic.split('\n')
const dictionaryMiddle = Math.ceil(dictionaryLines.length / 2)
const dictionaryParts = [dictionaryLines.slice(0, dictionaryMiddle),
  dictionaryLines.slice(dictionaryMiddle)]
const dictionaryModules = dictionaryParts.map((lines, index) => {
  const data = dictionaryNotice +
    'export default [\n' + lines.map(line => JSON.stringify(line)).join(',\n') +
    '\n].join("\\n")' + (index === 0 ? ' + "\\n"' : '') + '\n'
  if (Buffer.byteLength(data) > 512 * 1024)
    throw new Error('Generated dictionary part exceeds the marketplace file limit')
  return data
})

const spellcheckWorker = `${dictionaryNotice}import dictionaryPart1 from './DictionaryPart1.mjs'
import dictionaryPart2 from './DictionaryPart2.mjs'
var JOTPIN_NSPELL_BUNDLE = ${JSON.stringify(nspell.bundle)}
var JOTPIN_AFF = ${JSON.stringify(aff)}
var JOTPIN_DIC = dictionaryPart1 + dictionaryPart2
${spellcheckRuntime}`
const licenseFiles = {
  '@exercism/highlightjs-gdscript': 'highlightjs-gdscript.txt',
  'highlight.js': 'highlight.js-BSD-3-Clause.txt',
  'is-buffer': 'is-buffer-MIT.txt',
  nspell: 'nspell-MIT.txt'
}
const packages = new Map([...highlight.packages, ...nspell.packages])
if (packages.size !== Object.keys(licenseFiles).length ||
    [...packages.keys()].some(name => !Object.hasOwn(licenseFiles, name)))
  throw new Error(`Review the notices for the bundled packages: ${[...packages.keys()].join(', ')}`)
for (const [name, {license}] of packages)
  writeLicense(licenseFiles[name], license)

writeFileSync(resolve(syntaxDirectory, 'HighlightWorker.js'), highlightWorker)
for (const [index, data] of dictionaryModules.entries())
  writeFileSync(resolve(spellDirectory, `DictionaryPart${index + 1}.mjs`), data)
writeFileSync(resolve(spellDirectory, 'SpellcheckWorker.mjs'), spellcheckWorker)
writeVersions({
  highlighting: packageVersions(highlight.packages),
  spellcheck: {...packageVersions(nspell.packages), [dictionary.name]: dictionary.version}
})
