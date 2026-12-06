<div align="center">

# GitHub Relay

**Send HTTP requests from GitHub Actions runners — no servers, no proxies, just GitHub.**

[![Live demo](https://img.shields.io/badge/demo-try%20it-0a84ff)](https://30200dotir.github.io/github-relay/)
[![CI](https://github.com/30200dotIR/github-relay/actions/workflows/ci.yml/badge.svg)](https://github.com/30200dotIR/github-relay/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](LICENSE)

Python · JavaScript · PHP · Dart/Flutter

</div>

---

## How it works

```
your app ──POST /dispatches {id, method, url, …}──► GitHub
                                                     │  runs .github/workflows/relay.yml
                                                     │  curl <url> from the runner
                                                     ▼
your app ◄── answer (status, type, body) ── artifact "result"  (deleted right after reading)
```

1. The client sends a `repository_dispatch` with a random request **id**.
2. The workflow runs as `relay <id>`, makes the request with `curl`, and stores the answer as an artifact.
3. The client finds its run by that id, downloads the answer, and deletes the artifact.

A request takes about **20–40 seconds** (runner start-up). Use it where reaching the target matters more than speed.

## Try it

**Test page:** https://30200dotir.github.io/github-relay/

Paste a token (kept only in your browser), pick a method and URL, and send. The answer comes back encrypted with a
one-time key and is deleted from the repository once shown.

## Quick start

```bash
git clone https://github.com/30200dotIR/github-relay.git
cd github-relay
cp .env.example .env          # add your token and username
python examples/python.py     # prints the runner's IP
```

Token: a [fine-grained token](https://github.com/settings/personal-access-tokens/new) for this repository with
**Actions: Read and write** and **Contents: Read and write**. Full steps: [docs/SETUP.md](docs/SETUP.md).

## Clients

| Language | File | Needs |
|---|---|---|
| Python 3.10+ | [`clients/python/github_relay.py`](clients/python/github_relay.py) | standard library |
| JavaScript (Node 18+, browsers, React Native) | [`clients/javascript/github_relay.js`](clients/javascript/github_relay.js) | nothing |
| PHP 8.1+ | [`clients/php/GitHubRelay.php`](clients/php/GitHubRelay.php) | `curl`, `zip` extensions |
| Dart / Flutter | [`clients/dart/github_relay.dart`](clients/dart/github_relay.dart) | `http`, `archive` ([pubspec](clients/dart/pubspec.yaml)) |

```python
from github_relay import GitHubRelay

relay = GitHubRelay(token="github_pat_…", owner="you", repo="github-relay")
resp = relay.get("https://api.ipify.org?format=json")
print(resp.status, resp.json())          # 200 {'ip': '…'}
relay.post("https://httpbin.org/post", body={"hello": "world"})
```

```js
const { GitHubRelay } = require('./clients/javascript/github_relay.js');
const relay = new GitHubRelay({ token: 'github_pat_…', owner: 'you', repo: 'github-relay' });
const resp = await relay.get('https://api.ipify.org?format=json');
```

```php
require 'clients/php/GitHubRelay.php';
$relay = new GitHubRelay('github_pat_…', 'you', 'github-relay');
echo $relay->get('https://api.ipify.org?format=json')->text();
```

```dart
final relay = GitHubRelay(token: 'github_pat_…', owner: 'you', repo: 'github-relay');
final resp = await relay.get('https://api.ipify.org?format=json');
```

Every client has `get`, `post`, `put`, `patch`, `delete` and `relay(method, url, …)`. Runnable examples, plus the
whole flow with plain **curl**: [`examples/`](examples) (`curl.sh`, `node.mjs`, `python.py`, `php.php`, `dart.dart`).

### The answer (`GitHubRelayResponse`)

| Field | Meaning |
|---|---|
| `ok` | the target answered with a 2xx status |
| `status` | the HTTP status (0 when the request failed) |
| `content_type` / `contentType` | the answer's `Content-Type` |
| `duration_ms` / `durationMs` | time on the runner |
| `error` | why it failed (no answer at all), else null |
| `text()`, `json()`, `bytes()` | the body |

## Repository layout

```
.github/workflows/relay.yml   the relay itself
.github/workflows/ci.yml      syntax checks for every client
clients/<language>/           one file per client
examples/                     one runnable example per language
docs/                         the live test page (GitHub Pages) and the setup guide
```

## Limits

- Public repositories run Actions for free; private ones use the 2,000 free minutes a month. Each request is one run.
- Each request has a 5-minute limit on the runner; very large answers are slow.
- GitHub allows Actions for building, testing and shipping software. Using it as a general-purpose proxy can get an
  account restricted — keep it to testing and light use.

## Security

See [SECURITY.md](SECURITY.md). In short: requests and answers never appear in the public log; answers are deleted
right after they are read; the test page's answers are encrypted with a one-time key.

## License

[MIT](LICENSE)
