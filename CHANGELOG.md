# Changelog

## 1.4.0 — 2026-12-08
- **Response headers**: every answer now has `headers` (`[name, value]` pairs, `Set-Cookie` kept per line).
- **Binary bodies**: `body_b64` sends a body byte for byte (uploads, images).
- **Sealed requests**: `sealed` carries the whole request (address, headers, body, answer key) encrypted with the
  repository secret `RELAY_KEY` (AES-256-GCM), so nothing of it is in the event payload. Optional; plain requests
  work as before.

## 1.3.0 — 2026-12-07
- **Batch mode**: up to 20 requests in one runner start, in parallel — `batch()` in every client.
- Test page: Single / Batch switch.

## 1.2.0 — 2026-12-07
- `examples/curl.sh`: the whole relay with plain curl.
- Test page requests no longer leave a result artifact behind.
- Removed the original generation prompt (`docs/claude-code-prompt.md`).

## 1.1.0 — 2026-12-07
- Renamed to **GitHub Relay** (`github-relay`); `RelayResponse` is now `GitHubRelayResponse`.
- Requests and answers no longer appear in the public Actions log.
- Each request has a random id; runs are matched by it, so parallel requests never mix up answers.
- Clients delete the result artifact right after reading it.
- Artifact downloads no longer send the GitHub token to GitHub's file storage (Python, Dart).
- JavaScript: reads the ZIP through its central directory; no more broken decompression.
- Compressed (gzip) answers come back decoded; `ok` now means a 2xx answer.
- Live test page on GitHub Pages, with answers encrypted by a one-time key.
- New layout: `clients/<language>/`, `examples/`, `docs/`; CI syntax checks; MIT license.

## 1.0.0
- First version: workflow and clients for Python, PHP, JavaScript and Dart.
