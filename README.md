<div align="center">

# 🛰️ GitHub Relay

### Send any HTTP request from a GitHub Actions runner — no servers, no proxies, just GitHub.

[![Live demo](https://img.shields.io/badge/▶_live_demo-try_it-0a84ff?style=for-the-badge)](https://30200dotir.github.io/github-relay/)
[![CI](https://img.shields.io/github/actions/workflow/status/30200dotIR/github-relay/ci.yml?branch=main&style=for-the-badge&label=CI)](https://github.com/30200dotIR/github-relay/actions/workflows/ci.yml)
[![License](https://img.shields.io/badge/license-MIT-22c55e?style=for-the-badge)](LICENSE)

![Python](https://img.shields.io/badge/Python-3.10+-3776AB?logo=python&logoColor=white)
![JavaScript](https://img.shields.io/badge/JavaScript-Node_18+-F7DF1E?logo=javascript&logoColor=black)
![PHP](https://img.shields.io/badge/PHP-8.1+-777BB4?logo=php&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-Flutter-0175C2?logo=dart&logoColor=white)
![curl](https://img.shields.io/badge/curl-plain_HTTP-073551?logo=curl&logoColor=white)

**[Test page](https://30200dotir.github.io/github-relay/)** · **[Setup](docs/SETUP.md)** · **[Security](SECURITY.md)** · **[Changelog](CHANGELOG.md)**

</div>

---

## ✨ Why

| | |
|---|---|
| 🌍 **A different IP** | The target sees a GitHub runner, not you. |
| 🧩 **No infrastructure** | One workflow file. No server, no VPS, no proxy. |
| 🔒 **Private in a public repo** | Nothing about the request or the answer appears in the public log. |
| ⚡ **Parallel-safe** | Every request has its own id, so answers never get mixed up. |
| 🧰 **Five ways to call it** | Python · JavaScript · PHP · Dart · plain curl. |

## 🔄 How it works

```mermaid
flowchart LR
    A([📱 Your app]) -->|request| G[🐙 GitHub Actions]
    G -->|curl| T([🌍 Target])
    T -.->|answer| G -.->|answer| A
```

> [!NOTE]
> A request takes about **20–40 seconds** — most of it is the runner starting. Use it where reaching the target
> matters more than speed.

## 🚀 Try it now

Open the **[test page → 30200dotir.github.io/github-relay](https://30200dotir.github.io/github-relay/)**, paste a token,
pick a method and URL, and send. The token stays in your browser; the answer comes back encrypted with a one-time key and
is deleted from the repository once shown.

## 🏁 Quick start

```bash
git clone https://github.com/30200dotIR/github-relay.git && cd github-relay
export GITHUB_TOKEN=github_pat_…   GITHUB_OWNER=your-username
python3 examples/python.py          # → prints the runner's IP
```

> [!TIP]
> Make a [fine-grained token](https://github.com/settings/personal-access-tokens/new) for **this repository only**,
> with **Actions: Read and write** and **Contents: Read and write**. Step by step: [docs/SETUP.md](docs/SETUP.md).

## 🎛️ Features & options

<table>
<tr><th>Feature</th><th>What it does</th><th>Example</th></tr>
<tr><td>📨 <b>Single request</b></td><td>Any method, headers and body.</td><td>

```python
relay.get("https://api.ipify.org?format=json")
```
</td></tr>
<tr><td>📦 <b>Batch</b></td><td>Up to <b>20</b> requests in <b>one</b> runner start, in parallel — about as fast as one.</td><td>

```python
relay.batch([
  {"url": "https://api.ipify.org"},
  {"method": "POST", "url": "https://httpbin.org/post",
   "body": {"a": 1}},
])
```
</td></tr>
<tr><td>📝 <b>JSON bodies</b></td><td>A dict / object body is sent as JSON with the right <code>Content-Type</code>.</td><td>

```python
relay.post(url, body={"hello": "world"})
```
</td></tr>
<tr><td>🏷️ <b>Custom headers</b></td><td>Sent to the target as they are.</td><td>

```python
relay.get(url, headers={"Accept": "text/csv"})
```
</td></tr>
<tr><td>⏱️ <b>Timeout</b></td><td>Seconds the runner waits for the target (1–240, default 30).</td><td>

```python
relay.relay("GET", url, timeout=90)
```
</td></tr>
</table>

### ⚙️ Client options

| Option | Default | Meaning |
|---|---|---|
| `token` | — | your fine-grained GitHub token |
| `owner` | — | the account that owns the relay repository |
| `repo` | `github-relay` | the relay repository's name |
| `poll_interval` / `pollInterval` | 4 s | how often to check whether the run finished |
| `max_wait` / `maxWait` | 120 s | give up after this long |

### 📋 One request

| Field | Example | Meaning |
|---|---|---|
| `method` | `"POST"` | `GET` `POST` `PUT` `PATCH` `DELETE` `HEAD` `OPTIONS` |
| `url` | `"https://api.example.com/v1"` | `http://` or `https://` only |
| `headers` | `{"Authorization": "Bearer …"}` | sent as they are (line breaks are dropped) |
| `body` | `{"a": 1}` or `"text"` | objects become JSON |
| `body_b64` | `"iVBORw0KGgo…"` | a binary body (an image, an upload), base64 — sent byte for byte |
| `timeout` | `30` | seconds, 1–240 |

> [!TIP]
> **Sealed request.** Send `{"id", "deliver": "branch", "sealed": {"iv", "data"}}` instead of the fields above:
> `data` is the request (with its answer `key`, the same `id`, and `exp` — a Unix time it expires at) as JSON,
> encrypted with AES-256-GCM using the repository secret `RELAY_KEY` (12-byte `iv`, tag appended). The address,
> headers and body then never appear in the event payload; a copied or late sealed request is refused.
> Set it once: `gh secret set RELAY_KEY` with a random 32-byte key, base64.

## 🧰 Clients

| | Language | Client | Example | Needs |
|---|---|---|---|---|
| 🐍 | Python 3.10+ | [`github_relay.py`](clients/python/github_relay.py) | [`python.py`](examples/python.py) | standard library |
| 🟨 | JavaScript | [`github_relay.js`](clients/javascript/github_relay.js) | [`node.mjs`](examples/node.mjs) | nothing (Node 18+, browsers, React Native) |
| 🐘 | PHP 8.1+ | [`GitHubRelay.php`](clients/php/GitHubRelay.php) | [`php.php`](examples/php.php) | `curl`, `zip` |
| 🎯 | Dart / Flutter | [`github_relay.dart`](clients/dart/github_relay.dart) | [`dart.dart`](examples/dart.dart) | `http`, `archive` |
| 🌀 | curl | — | [`curl.sh`](examples/curl.sh) | `curl`, `python3` |

<details open>
<summary><b>🐍 Python</b></summary>

```python
from github_relay import GitHubRelay

relay = GitHubRelay(token="github_pat_…", owner="you", repo="github-relay")

resp = relay.get("https://api.ipify.org?format=json")
print(resp.status, resp.json())          # 200 {'ip': '…'}

relay.post("https://httpbin.org/post", body={"hello": "world"})
```
</details>

<details>
<summary><b>🟨 JavaScript</b></summary>

```js
const { GitHubRelay } = require('./clients/javascript/github_relay.js');

const relay = new GitHubRelay({ token: 'github_pat_…', owner: 'you', repo: 'github-relay' });
const resp = await relay.get('https://api.ipify.org?format=json');
console.log(resp.status, resp.json());
```
</details>

<details>
<summary><b>🐘 PHP</b></summary>

```php
require 'clients/php/GitHubRelay.php';

$relay = new GitHubRelay('github_pat_…', 'you', 'github-relay');
$resp  = $relay->get('https://api.ipify.org?format=json');
echo $resp->status, ' ', $resp->text();
```
</details>

<details>
<summary><b>🎯 Dart / Flutter</b></summary>

```dart
final relay = GitHubRelay(token: 'github_pat_…', owner: 'you', repo: 'github-relay');
final resp = await relay.get('https://api.ipify.org?format=json');
print('${resp.status} ${resp.text()}');
```
</details>

<details>
<summary><b>🌀 curl</b></summary>

```bash
GITHUB_TOKEN=github_pat_… GITHUB_OWNER=you bash examples/curl.sh 'https://api.ipify.org?format=json'
# sent 3f9a… → https://api.ipify.org?format=json
# status 200 ok True 31 ms
# {"ip":"20.57.214.146"}
```
</details>

Every client has `get` · `post` · `put` · `patch` · `delete` and `relay(method, url, …)`.

### 📦 The answer — `GitHubRelayResponse`

| Field | Meaning |
|---|---|
| `ok` | ✅ the target answered with a 2xx status |
| `status` | the HTTP status (`0` when there was no answer) |
| `content_type` / `contentType` | the answer's `Content-Type` |
| `headers` | the answer's headers, `[name, value]` pairs in order (`Set-Cookie` may repeat) |
| `duration_ms` / `durationMs` | time spent on the runner |
| `error` | why it failed, when there was no answer at all |
| `text()` · `json()` · `bytes()` | the body |

## 🗂️ Repository layout

```text
📁 .github/workflows/
   ├── relay.yml        ⚙️  the relay itself
   └── ci.yml           ✅  checks every client
📁 clients/             🧰  python · javascript · php · dart
📁 examples/            ▶️  one runnable example per language + curl
📁 docs/
   ├── index.html       🌐  the live test page (GitHub Pages)
   └── SETUP.md         📖  step-by-step setup
```

## 🔒 Security at a glance

```mermaid
flowchart LR
    R([Request]) --> N[🙈 Not in the log] --> D[🗑️ Deleted after reading]
```

Details: [SECURITY.md](SECURITY.md).

## ⚖️ Limits

> [!WARNING]
> GitHub allows Actions for building, testing and shipping software. Using it as a general-purpose proxy can get an
> account restricted — keep it to testing and light use.

- Public repositories run Actions for free; private ones use the 2,000 free minutes a month. One request = one run.
- Each request has a 5-minute limit on the runner; very large answers are slow.

## 📄 License

[MIT](LICENSE) — made with ☕ by [30200dotIR](https://github.com/30200dotIR).
