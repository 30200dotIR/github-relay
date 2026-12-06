# GitHub Relay

Route any HTTP request through GitHub Actions to bypass IP restrictions — no external servers, no proxies, just GitHub.

## What & Why

Some APIs block requests from cloud providers, VPNs, or restrict to specific IP ranges. GitHub Actions runners have their own clean IPs. This relay uses `repository_dispatch` to trigger a workflow that executes the real HTTP request from a GitHub runner, saves the result as an artifact, and lets your app download it.

## Architecture

```
Your App
   │
   │  POST /repos/{owner}/github-relay/dispatches
   ▼
GitHub API  ──────────────────────────────────────►  GitHub Runner
                                                          │
                                                    curl target URL
                                                          │
                                                    save result.json
                                                          │
                                                    upload artifact
                                                          │
   ◄──────────────────────────────────────────────────────
   │
   │  GET /repos/{owner}/github-relay/actions/runs (poll)
   │  GET artifact ZIP → extract result.json
   ▼
GitHubRelayResponse { ok, status, content_type, body_b64, duration_ms }
```

## Quick Start

1. **Clone the repo**
   ```bash
   git clone https://github.com/30200dotIR/github-relay.git
   cd github-relay
   ```

2. **Create a PAT** (see [PAT Setup](#pat-setup) below)

3. **Configure your environment**
   ```bash
   cp .env.example .env
   # Edit .env with your token and username
   ```

4. **Run a test**
   ```bash
   python tests/test_relay.py
   ```

5. **Integrate** — copy the client for your language from `clients/`

## PAT Setup

1. Go to: https://github.com/settings/tokens?type=beta
2. Click **Generate new token**
3. Name: `github-relay`
4. Expiration: choose your preference
5. Repository access: **Only select repositories** → choose `github-relay`
6. Permissions:
   - **Actions**: Read and Write
   - **Contents**: Read and Write
   - **Metadata**: Read (auto-selected)
7. Click **Generate token** and copy it to your `.env`

## Usage Examples

### Python
```python
from clients.github_relay import GitHubRelay

relay = GitHubRelay(
    token="github_pat_...",
    owner="your-username",
    repo="github-relay",
)

resp = relay.get("https://api.ipify.org?format=json")
print(resp.status, resp.json())   # 200  {"ip": "..."}

resp = relay.post("https://httpbin.org/post", body={"key": "value"})
print(resp.json())
```

### PHP
```php
require_once 'clients/GitHubRelay.php';

$relay = new GitHubRelay('github_pat_...', 'your-username', 'Relay');

$resp = $relay->get('https://api.ipify.org?format=json');
echo $resp->status;   // 200
echo $resp->text();   // {"ip":"..."}

$resp = $relay->post('https://httpbin.org/post', ['key' => 'value']);
print_r($resp->json());
```

### JavaScript (Node / Browser / React Native)
```js
import { GitHubRelay } from './clients/github_relay.js';

const relay = new GitHubRelay({
  token: 'github_pat_...',
  owner: 'your-username',
  repo:  'github-relay',
});

const resp = await relay.get('https://api.ipify.org?format=json');
console.log(resp.status, resp.json());

// Drop-in fetch replacement
const r = await relay.fetch('https://restricted-api.com/data');
console.log(r.json());
```

### Dart / Flutter
```dart
import 'clients/github_relay.dart';

final relay = GitHubRelay(
  token: 'github_pat_...',
  owner: 'your-username',
  repo:  'github-relay',
);

final resp = await relay.get('https://api.ipify.org?format=json');
print(resp.status);    // 200
print(resp.text());    // {"ip":"..."}
```

## Response Object API

| Property       | Type    | Description                            |
|----------------|---------|----------------------------------------|
| `.ok`          | bool    | `true` if the target answered 2xx      |
| `.status`      | int     | HTTP status code (e.g. 200, 404)       |
| `.contentType` | string  | `Content-Type` header of the response  |
| `.durationMs`  | int     | Total request duration in milliseconds |
| `.error`       | string? | Error message if `ok` is false         |
| `.text()`      | string  | Response body as UTF-8 string          |
| `.json()`      | any     | Response body parsed as JSON           |
| `.bytes()`     | bytes   | Response body as raw bytes             |

## Latency Breakdown

| Phase                     | Time         |
|---------------------------|--------------|
| GitHub runner spin-up     | ~25–45s      |
| HTTP request execution    | target-dependent |
| Artifact upload + polling | ~5–10s       |
| **Total**                 | **~30–60s**  |

This relay is designed for **non-latency-sensitive** requests where bypassing IP restrictions matters more than speed.

## GitHub Free Tier Limits

- 2,000 Actions minutes/month on free accounts
- Each relay call uses ~1 minute of runner time
- ~2,000 relay calls/month on the free tier
- Private repos: Actions minutes count against your quota

## Security Notes

- **Never expose your PAT** in client-side code or public repos
- Use a **private repository** for the Relay repo
- Scope your PAT to the `Relay` repo only — minimum required permissions
- Rotate your PAT regularly
- The relay executes arbitrary HTTP requests from GitHub's IP space — only share access with trusted parties
