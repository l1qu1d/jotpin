import {existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync} from 'node:fs'
import {createRequire} from 'node:module'
import {dirname, resolve} from 'node:path'
import {fileURLToPath} from 'node:url'

export const buildDirectory = dirname(fileURLToPath(import.meta.url))
export const root = resolve(buildDirectory, '../..')
const vendorDirectory = resolve(root, 'vendor')
const require = createRequire(import.meta.url)
const {build} = require('esbuild')
const lockfile = JSON.parse(readFileSync(resolve(buildDirectory, 'package-lock.json'), 'utf8'))

export async function bundleWorker(entryPoint, globalName, {conditions, plugins} = {}) {
  const result = await build({
    absWorkingDir: buildDirectory,
    entryPoints: [entryPoint],
    bundle: true,
    format: 'iife',
    globalName,
    platform: 'browser',
    conditions,
    target: 'es2015',
    minify: true,
    legalComments: 'none',
    charset: 'utf8',
    write: false,
    metafile: true,
    plugins
  })
  return {
    bundle: result.outputFiles[0].text,
    packages: bundledPackages(Object.values(result.metafile.outputs)[0].inputs)
  }
}

export function replaceExactlyOnce(source, before, after, label) {
  const index = source.indexOf(before)
  if (index < 0 || source.indexOf(before, index + before.length) >= 0)
    throw new Error(`${label}: expected one occurrence of ${JSON.stringify(before.trim())}`)
  return source.replace(before, () => after)
}

function bundledPackages(inputs) {
  const directories = new Set()
  for (const [input, {bytesInOutput}] of Object.entries(inputs)) {
    const parts = input.split('/')
    const packageStart = parts.lastIndexOf('node_modules') + 1
    if (packageStart === 0 || bytesInOutput === 0) continue
    const packageLength = parts[packageStart].startsWith('@') ? 2 : 1
    directories.add(parts.slice(0, packageStart + packageLength).join('/'))
  }
  const packages = new Map()
  for (const relativeDirectory of [...directories].sort()) {
    const directory = resolve(buildDirectory, relativeDirectory)
    const {name, version} = JSON.parse(readFileSync(resolve(directory, 'package.json'), 'utf8'))
    if (lockfile.packages[relativeDirectory]?.version !== version)
      throw new Error(`${relativeDirectory}: installed ${name}@${version} does not match the lockfile`)
    if (packages.has(name))
      throw new Error(`Multiple bundled copies of ${name}; review their versions and notices`)
    const licenses = readdirSync(directory).filter(file => /^licen[cs]e(?:[.-]|$)/i.test(file))
    if (licenses.length !== 1)
      throw new Error(`${name}@${version}: expected one packaged license, found ${licenses.join(', ')}`)
    packages.set(name, {version, license: readFileSync(resolve(directory, licenses[0]))})
  }
  return packages
}

export function packageVersions(packages) {
  return Object.fromEntries([...packages.keys()].sort().map(name => [name, packages.get(name).version]))
}

export function checkNoticeLink(filename) {
  const notice = readFileSync(resolve(root, 'THIRD_PARTY_NOTICES.md'), 'utf8')
  if (!notice.includes(`](vendor/licenses/${filename})`))
    throw new Error(`THIRD_PARTY_NOTICES.md must link to vendor/licenses/${filename}`)
}

export function writeLicense(filename, contents) {
  checkNoticeLink(filename)
  const directory = resolve(vendorDirectory, 'licenses')
  mkdirSync(directory, {recursive: true})
  writeFileSync(resolve(directory, filename), contents)
}

export function writeVersions(updates) {
  const path = resolve(vendorDirectory, 'VERSIONS.json')
  const previous = existsSync(path) ? JSON.parse(readFileSync(path, 'utf8')) : {}
  mkdirSync(vendorDirectory, {recursive: true})
  writeFileSync(path, JSON.stringify({
    generatedBy: 'scripts/build_vendor_bundles.mjs',
    markdownGeneratedBy: 'scripts/build_markdown_bundle.mjs',
    highlighting: previous.highlighting,
    spellcheck: previous.spellcheck,
    markdown: previous.markdown,
    ...updates
  }, null, 2) + '\n')
}
