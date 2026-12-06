> The prompt this project was first generated from, kept for reference. The current code differs; see the README.

# GitHub Relay — Claude Code Setup Prompt

> Paste everything below this line into Claude Code

---

I want you to fully set up a GitHub HTTP relay system from scratch. This relay routes any HTTP request through GitHub Actions to bypass IP restrictions. No external servers needed — just GitHub.

---

## Context

- GitHub repo name: **Relay**
- GitHub owner: **[YOUR_GITHUB_USERNAME]**
- GitHub PAT token: **[YOUR_GITHUB_PAT]**
- My primary language/stack: **[PHP / Python / Flutter / JavaScript / All]**
- Branch: **main**

---

## What the relay does

```
My app
  → POST https://api.github.com/repos/[OWNER]/Relay/dispatches
    → GitHub runner executes the real HTTP request
      → saves result as artifact (result.json)
        → my app polls until done
          → downloads artifact and gets the response
```

The result JSON schema:
```json
{
  "ok": true,
  "status": 200,
  "content_type": "application/json",
  "body_b64": "<base64 encoded response body>",
  "duration_ms": 342,
  "error": null
}
```

---

## Task 1 — GitHub Actions Workflow

Create `.github/workflows/relay.yml`:

- Trigger: `repository_dispatch` with event type `relay`
- Runner: `ubuntu-latest`, timeout 5 minutes
- Input via `github.event.client_payload`:
  - `method` — HTTP method (GET, POST, PUT, PATCH, DELETE)
  - `url` — target URL
  - `headers` — JSON object of headers
  - `body` — request body string (optional)
  - `timeout` — seconds before curl gives up (default 30)
- Steps:
  1. Run the HTTP request using `curl` with all provided headers/body
  2. Capture: HTTP status code, content-type, response body (base64 encoded), duration in ms
  3. On curl failure: write `{ok: false, error: "..."}` to result
  4. On success: write `{ok: true, status, content_type, body_b64, duration_ms}` to result
  5. Upload `/tmp/relay-result/result.json` as artifact named `result`, retention 1 day (always runs even on failure)

---

## Task 2 — Repository Setup

1. Initialize git if not already done
2. Set remote origin to `https://github.com/[YOUR_GITHUB_USERNAME]/Relay.git`
3. Create the repo on GitHub using the API:
   ```
   POST https://api.github.com/user/repos
   { "name": "Relay", "private": true, "description": "GitHub Actions HTTP relay" }
   ```
   Use Authorization: Bearer [YOUR_GITHUB_PAT]
4. Commit all files with message `feat: initial GitHub relay setup`
5. Push to main

---

## Task 3 — Client Libraries

Create a `clients/` folder. For each language below, create a fully working client.

### clients/github_relay.py (Python)
- No third-party dependencies — stdlib only (`urllib`, `zipfile`, `base64`, `json`)
- Class: `GitHubRelay(token, owner, repo, poll_interval=4, max_wait=120)`
- Methods: `get(url, headers)`, `post(url, body, headers)`, `put(url, body, headers)`, `patch(url, body, headers)`, `delete(url, headers)`, `relay(method, url, body, headers, timeout)`
- Response class `GitHubRelayResponse`: `.ok`, `.status`, `.content_type`, `.duration_ms`, `.text()`, `.json()`, `.bytes()`
- Auto JSON-encode dict bodies, auto set Content-Type: application/json
- Trigger → sleep 2s → poll runs API → find run created after trigger time → wait for completed → download artifact zip → extract result.json → return GitHubRelayResponse

### clients/GitHubRelay.php (PHP)
- No composer dependencies — pure PHP with curl and ZipArchive
- Class: `GitHubRelay(string $token, string $owner, string $repo, int $pollInterval=4, int $maxWait=120)`
- Methods: `get`, `post`, `put`, `patch`, `delete`, `relay`
- Response class `GitHubRelayResponse`: `$ok`, `$status`, `$contentType`, `$durationMs`, `text()`, `json()`, `bytes()`
- Auto JSON-encode array/object bodies

### clients/github_relay.dart (Dart/Flutter)
- Dependencies: `http: ^1.2.0`, `archive: ^3.4.0`
- Class: `GitHubRelay({required token, required owner, required repo, pollInterval, maxWait})`
- Methods: `get`, `post`, `put`, `patch`, `delete`, `relay`
- Response class `GitHubRelayResponse`: `.ok`, `.status`, `.contentType`, `.durationMs`, `.text()`, `.json()`, `.bytes()`

### clients/github_relay.js (JavaScript)
- Zero dependencies — works in Node 18+, browser, React Native
- Class: `GitHubRelay({token, owner, repo, pollInterval=4000, maxWait=120000})`
- Methods: `fetch(url, options)` (drop-in for global fetch), `get`, `post`, `put`, `patch`, `delete`
- Response class `GitHubRelayResponse`: `.ok`, `.status`, `.contentType`, `.durationMs`, `.text()`, `.json()`, `.bytes()`
- Unzip artifact using native `DecompressionStream` (no libraries)
- CommonJS export + ESM export

All clients must:
- Use the same algorithm: dispatch → poll → artifact download → decode base64 body
- Handle errors gracefully (timeout, curl failure, artifact not found)
- Include a working usage example in a comment block at the bottom of the file

---

## Task 4 — Environment Config

Create `.env.example`:
```
GITHUB_TOKEN=github_pat_xxxx
GITHUB_OWNER=your-username
GITHUB_REPO=github-relay
RELAY_POLL_INTERVAL=4
RELAY_MAX_WAIT=120
```

Create `.gitignore`:
```
.env
*.pyc
__pycache__/
node_modules/
.DS_Store
vendor/
```

---

## Task 5 — Test Scripts

Create `tests/` folder with one test per language:

### tests/test_relay.py
```python
# Run: python tests/test_relay.py
# Expected: prints GitHub's IP (not your local IP), status 200
```
- Load token/owner/repo from `.env` file or environment variables
- Call `https://api.ipify.org?format=json` via relay
- Also test a POST to `https://httpbin.org/post` with body `{"test": true}`
- Print: status, IP, duration

### tests/test_relay.php
```php
// Run: php tests/test_relay.php
```
Same tests as Python version.

### tests/test_relay.js
```js
// Run: node tests/test_relay.js
```
Same tests.

### tests/test_relay.dart
```dart
// Run: dart tests/test_relay.dart
```
Same tests.

Each test should clearly print PASS or FAIL with the result.

---

## Task 6 — Documentation

### README.md (root)

Include:
- What this is and why (bypass IP restrictions via GitHub Actions)
- Architecture diagram in ASCII
- Quick start (5 steps)
- PAT setup instructions with exact URL and permissions needed:
  - Go to: https://github.com/settings/tokens?type=beta
  - Fine-grained token, scoped to `Relay` repo only
  - Permissions: Actions (Read & Write), Contents (Read), Metadata (Read)
- Usage examples for all 4 languages
- Full response object API table
- Latency breakdown table:
  | Phase | Time |
  |---|---|
  | GitHub runner spin-up | ~25–45s |
  | HTTP request execution | depends on target |
  | Artifact upload + polling | ~5–10s |
  | **Total** | **~30–60s** |
- GitHub free tier limits (2,000 min/month, ~2,000 relay calls/month)
- Security notes (keep PAT private, use private repo, never expose token client-side)

### RELAY_SETUP.md

Step-by-step guide:
1. Fork or clone this repo
2. Create the PAT (with screenshots description)
3. Set your `.env`
4. Run a test
5. Integrate into your project

---

## Task 7 — Final Checklist

After all files are created, do the following:

1. Verify `.github/workflows/relay.yml` is valid YAML (no syntax errors)
2. Verify all 4 client files exist in `clients/`
3. Verify all 4 test files exist in `tests/`
4. Verify `.env.example`, `.gitignore`, `README.md`, `RELAY_SETUP.md` exist
5. Create the GitHub repo via API (Task 2 step 3)
6. Commit everything: `git add -A && git commit -m "feat: full GitHub relay system"`
7. Push: `git push -u origin main`
8. Confirm the workflow appears at: `https://github.com/[OWNER]/Relay/actions`

---

## Final output

When done, print a summary like this:

```
✅ GitHub repo created:   https://github.com/[OWNER]/Relay
✅ Workflow live at:      https://github.com/[OWNER]/Relay/actions
✅ Clients ready:         Python, PHP, Dart, JavaScript
✅ Tests ready:           tests/test_relay.{py,php,js,dart}
✅ Docs:                  README.md, RELAY_SETUP.md

To test now:
  python tests/test_relay.py
  php    tests/test_relay.php
  node   tests/test_relay.js
  dart   tests/test_relay.dart
```

---

Start with Task 1. Ask me before doing anything that requires credentials I haven't provided.
