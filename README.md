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
sequenceDiagram
    autonumber
    participant App as 📱 Your app
    participant GH as 🐙 GitHub API
    participant Run as ⚙️ Actions runner
    participant T as 🌍 Target

    App->>GH: POST /dispatches {id, method, url, headers, body}
    GH->>Run: start workflow "relay <id>"
    Run->>T: curl method url
    T-->>Run: status · headers · body
    Run->>GH: upload artifact "result"
    loop every few seconds
        App->>GH: run "relay <id>" finished?
    end
    App->>GH: download "result", then delete it
    GH-->>App: GitHubRelayResponse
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
    A[Request] -->|read from the event file| B(Runner)
    B -->|nothing printed| L[(Public log)]
    B -->|result artifact| C{Who reads it?}
    C -->|client| D[downloads, then deletes it]
    C -->|test page| E[AES-256-GCM with a one-time key]
    style L fill:#fee2e2,stroke:#ef4444,color:#991b1b
    style D fill:#dcfce7,stroke:#22c55e,color:#14532d
    style E fill:#dcfce7,stroke:#22c55e,color:#14532d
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
