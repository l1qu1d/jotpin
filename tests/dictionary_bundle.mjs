import assert from 'node:assert/strict'
import {createHash} from 'node:crypto'
import {readFileSync} from 'node:fs'
import dictionaryPart1 from '../spellcheck/DictionaryPart1.mjs'
import dictionaryPart2 from '../spellcheck/DictionaryPart2.mjs'

// This is independent of the generator and requires no npm install or network.
const sourceDir = new URL('../scripts/vendor/dictionary-en-us/', import.meta.url)
const pin = JSON.parse(readFileSync(new URL('source.json', sourceDir), 'utf8'))

function sha256(data) {
  return createHash('sha256').update(data).digest('hex')
}

const archiveName = new URL(pin.archive.url).pathname.split('/').at(-1)
assert.equal(sha256(readFileSync(new URL(archiveName, sourceDir))),
  pin.archive.sha256, 'upstream archive')

const workerSource = readFileSync(new URL('../spellcheck/SpellcheckWorker.mjs',
  import.meta.url), 'utf8')
const affixLiteral = workerSource.match(/^var JOTPIN_AFF = (.+)$/m)
assert(affixLiteral, 'worker contains the pinned Hunspell affix rules')
assert.equal(sha256(JSON.parse(affixLiteral[1])), pin.sha256['en_US.aff'],
  'worker affix data')
assert.equal(sha256(dictionaryPart1 + dictionaryPart2), pin.sha256['en_US.dic'],
  'dictionary modules, including flags and trailing newline')
assert.equal(sha256(readFileSync(new URL('../vendor/licenses/esdb-en-US.txt',
  import.meta.url))), pin.sha256['esdb-en-US.txt'], 'upstream attribution')
console.log('PASS: bundled dictionary, affix rules, and attribution match the pinned release')
