const assert = require("node:assert/strict")
const http = require("node:http")
const { spawn } = require("node:child_process")
const { once } = require("node:events")

const png = Buffer.from(
  "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNgYAAAAAMAASsJTYQAAAAASUVORK5CYII=",
  "base64",
)
const counts = Object.create(null)
let slowFinishedAfterMs = null
let cancelledAfterMs = null

const server = http.createServer((request, response) => {
  const path = request.url
  counts[path] = (counts[path] || 0) + 1
  if (path === "/image") {
    response.writeHead(200, { "Content-Type": "image/png", "Content-Length": png.length })
    response.end(png)
  } else if (path === "/redirect") {
    response.writeHead(302, { Location: "/image" })
    response.end()
  } else if (path === "/large") {
    response.writeHead(200, { "Content-Type": "image/png" })
    // A genuine PNG with enough trailing bytes to pass the transfer limit.
    // The image is valid even without the padding; decoding alone is not a gate.
    response.write(png)
    const bytes = Buffer.alloc(64 * 1024)
    let remaining = 81
    function send() {
      while (remaining > 0 && !response.destroyed) {
        remaining--
        if (!response.write(bytes)) {
          response.once("drain", send)
          return
        }
      }
      response.end()
    }
    send()
  } else if (path === "/declared-large") {
    response.writeHead(200, { "Content-Type": "image/png", "Content-Length": 6 * 1024 * 1024 })
    response.end(png)
  } else if (path === "/slow" && counts[path] === 2) {
    response.writeHead(200, { "Content-Type": "image/png", "Content-Length": png.length })
    response.end(png)
  } else if (path === "/slow" || path === "/cancelled") {
    const startedAt = Date.now()
    response.writeHead(200, { "Content-Type": "image/png" })
    response.flushHeaders()
    response.on("close", () => {
      if (path === "/slow") slowFinishedAfterMs = Date.now() - startedAt
      else cancelledAfterMs = Date.now() - startedAt
    })
  } else {
    response.writeHead(404).end()
  }
})

async function run() {
  server.listen(0, "127.0.0.1")
  await once(server, "listening")
  const child = spawn("timeout", ["--kill-after=1s", "23s", "quickshell",
    "--no-duplicate", "--path", process.argv[2]], {
    env: { ...process.env,
      JOTPIN_PREVIEW_TEST_ORIGIN: "http://127.0.0.1:" + server.address().port,
      NO_PROXY: "127.0.0.1", no_proxy: "127.0.0.1" },
    stdio: "inherit",
  })
  try {
    const [status] = await once(child, "close")
    assert.equal(status, 0)
    assert.deepEqual({ ...counts }, { "/image": 2, "/redirect": 1, "/large": 1, "/slow": 2, "/declared-large": 1, "/missing": 1, "/cancelled": 1 })
    assert.ok(cancelledAfterMs !== null && cancelledAfterMs < 4000,
      "disabling previews must close the stalled transfer before its timeout: " + cancelledAfterMs)
    assert.ok(slowFinishedAfterMs >= 8000 && slowFinishedAfterMs < 11000,
      "slow transfer should close within its 10-second transport deadline: " + slowFinishedAfterMs)
  } finally {
    server.closeAllConnections()
    server.close()
  }
}

run().catch(error => {
  server.close()
  console.error(error)
  process.exitCode = 1
})
