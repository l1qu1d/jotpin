const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const { spawnSync } = require('node:child_process')

const root = path.resolve(__dirname, '..')
const shell = path.join(process.env.OMARCHY_PATH || '/usr/share/omarchy', 'shell')

// Only consider warnings on the exact member of a host object. For example,
// a missing JotPin property elsewhere on a line containing Style.font.body
// must still fail. qmllint columns and JS string offsets both use UTF-16.
function hostMember(warning, line) {
  if (warning.id !== 'missing-property' || warning.type !== 'warning') return null
  const match = /^Member "(\w+)" not found on type "QObject"$/.exec(warning.message)
  if (!match) return null
  const start = warning.column - 1
  if (line.slice(start, start + warning.length) !== match[1]) return null
  const prefix = /(?:^|[^\w$.])((?:Commons\.)?(?:Style|Color)\.\w+)\.$/.exec(line.slice(0, start))
  return prefix ? prefix[1].replace(/^Commons\./, '') + '.' + match[1] : null
}

function lintFiles(directory, imports, files) {
  const lint = spawnSync('/usr/lib/qt6/bin/qmllint',
    ['--ignore-settings', '--json', '-', '-I', imports, ...files],
    { cwd: directory, encoding: 'utf8', maxBuffer: 32 * 1024 * 1024 })
  if (lint.error) throw lint.error
  if (lint.status !== 0) throw Error(lint.stderr || lint.stdout || 'qmllint failed')
  const report = JSON.parse(lint.stdout).files
  if (report.length !== files.length) throw Error('Incomplete qmllint report')
  return report
}

// Qt 6.12 can finish a file's syntax pass and silently skip type analysis.
// A known missing property in each disposable copy must produce a diagnostic.
function checkTypeAnalysis(work, files) {
  const directory = path.join(work, 'type-check')
  fs.mkdirSync(directory)
  for (const entry of fs.readdirSync(root)) {
    if (entry.endsWith('.js')) fs.symlinkSync(path.join(root, entry), path.join(directory, entry))
  }
  const missing = 'jotpinMissingMemberForLintTest'
  for (const file of files) {
    const source = fs.readFileSync(path.join(root, file), 'utf8')
    const instrumented = source.replace(/^([\w.]+\s*\{)/m,
      '$1\n  readonly property int jotpinLintTest: Qt.application.' + missing)
    if (instrumented === source) throw Error(`Could not instrument ${file} for type checking`)
    fs.writeFileSync(path.join(directory, file), instrumented)
  }
  for (const file of lintFiles(directory, work, files)) {
    if (!file.warnings.some(w => w.id === 'missing-property' && w.message.includes('"' + missing + '"')))
      throw Error(`qmllint missed the deliberately invalid property in ${path.basename(file.filename)}`)
  }
}

function run() {
  const work = fs.mkdtempSync(path.join(os.tmpdir(), 'jotpin-qmllint-'))
  try {
    // Quickshell mounts its config as the qs module. Give qmllint the same
    // layout without installing or copying the shell into the plugin.
    const qs = path.join(work, 'qs')
    fs.mkdirSync(qs)
    for (const module of ['Commons', 'Ui'])
      fs.symlinkSync(path.join(shell, module), path.join(qs, module), 'dir')

    const files = fs.readdirSync(root).filter(name => name.endsWith('.qml')).sort()
    checkTypeAnalysis(work, files)
    const members = new Set()
    let hostCount = 0
    let failures = 0
    for (const file of lintFiles(root, work, files)) {
      const lines = fs.readFileSync(file.filename, 'utf8').split('\n')
      for (const w of file.warnings) {
        if (w.type === 'info' || w.type === 'debug') continue
        const member = hostMember(w, lines[w.line - 1] || '')
        if (member) {
          members.add(member)
          hostCount++
        } else {
          console.error(`${path.basename(file.filename)}:${w.line}:${w.column}: ${w.message} [${w.id}]`)
          failures++
        }
      }
      if (!file.success && file.warnings.length === 0)
        throw Error(`qmllint failed to analyze ${file.filename}`)
    }

    if (members.size) {
      fs.copyFileSync(path.join(__dirname, 'isolated/lint_host_members.qml'), path.join(qs, 'shell.qml'))
      const env = { ...process.env, HOME: work, QT_QPA_PLATFORM: 'offscreen',
        JOTPIN_LINT_MEMBERS: JSON.stringify([...members].sort()) }
      for (const key of ['DISPLAY', 'WAYLAND_DISPLAY', 'QT_QPA_PLATFORMTHEME']) delete env[key]
      for (const key of ['XDG_CONFIG_HOME', 'XDG_CACHE_HOME', 'XDG_DATA_HOME', 'XDG_STATE_HOME', 'XDG_RUNTIME_DIR']) {
        env[key] = path.join(work, key)
        fs.mkdirSync(env[key], { mode: 0o700 })
      }
      const probe = spawnSync('timeout', ['--kill-after=1s', '15s', 'quickshell', '--no-duplicate',
        '--path', path.join(qs, 'shell.qml')], { env, encoding: 'utf8' })
      if (probe.error) throw probe.error
      const log = probe.stdout + probe.stderr
      if (probe.status !== 0 || !log.includes('JOTPIN_HOST_MEMBERS_OK')) throw Error(log)
      console.log(`Verified ${members.size} Omarchy theme properties at runtime (${hostCount} static type warnings).`)
    }
    if (failures) throw Error(`${failures} unresolved JotPin lint diagnostics`)
    console.log(`PASS: qmllint checked ${files.length} JotPin QML files`)
  } finally {
    fs.rmSync(work, { recursive: true, force: true })
  }
}

try { run() } catch (error) {
  console.error(error.message)
  process.exitCode = 1
}
