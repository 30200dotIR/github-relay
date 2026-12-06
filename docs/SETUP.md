# GitHub Relay — setup

Step-by-step instructions to get the GitHub HTTP Relay running.

---

## Step 1 — Fork or Clone

```bash
git clone https://github.com/30200dotIR/github-relay.git
cd github-relay
```

Or fork it on GitHub and clone your fork.

---

## Step 2 — Create a Personal Access Token (PAT)

You need a fine-grained PAT scoped to this repo.

1. Open: https://github.com/settings/tokens?type=beta
2. Click **"Generate new token"**
3. Fill in:
   - **Token name**: `github-relay`
   - **Expiration**: 90 days (or custom)
   - **Resource owner**: your personal account
4. Under **Repository access**, select **"Only select repositories"** and choose `github-relay`
5. Under **Permissions**, set:
   - `Actions` → **Read and Write**
   - `Contents` → **Read and Write**
   - `Metadata` → Read (required, auto-enabled)
6. Click **"Generate token"**
7. Copy the token immediately — you won't see it again

---

## Step 3 — Configure Your Environment

Set two environment variables (a `.env` file in the repository root works too; it is gitignored):

```bash
export GITHUB_TOKEN=github_pat_YOUR_TOKEN_HERE
export GITHUB_OWNER=your-github-username
# optional: GITHUB_REPO=github-relay  RELAY_POLL_INTERVAL=4  RELAY_MAX_WAIT=120
```

---

## Step 4 — Run a Test

Make sure the workflow is enabled on GitHub (it is by default after first push).

**Python:**
```bash
python examples/python.py
```

**PHP:**
```bash
php examples/php.php
```

**JavaScript:**
```bash
node examples/node.mjs
```

**Dart:**
```bash
cd clients/dart && dart pub get && cd ../.. && dart examples/dart.dart
```

Expected output:
```
==================================================
TEST 1 — GET https://api.ipify.org?format=json
==================================================
PASS  status=200  ip=4.xxx.xxx.xxx  duration=38420ms

==================================================
TEST 2 — POST https://httpbin.org/post
==================================================
PASS  status=200  echo={"test":true}  duration=41200ms
```

The IP shown should be a GitHub Actions runner IP, not your local IP.

---

## Step 5 — Integrate Into Your Project

Copy the relevant client file to your project:

| Language   | File                        |
|------------|-----------------------------|
| Python     | `clients/python/github_relay.py`   |
| PHP        | `clients/php/GitHubRelay.php`   |
| JavaScript | `clients/javascript/github_relay.js`   |
| Dart/Flutter | `clients/dart/github_relay.dart` |

Then import and use:

```python
# Python
from github_relay import GitHubRelay
relay = GitHubRelay(token="...", owner="...", repo="github-relay")
resp = relay.get("https://restricted-api.com/endpoint")
data = resp.json()
```

Load your token from environment variables or a secrets manager — never hardcode it.

---

## Troubleshooting

**"Resource not accessible by integration"**
- Your PAT doesn't have Actions write permission. Re-create it with `Actions: Read and Write`.

**Timeout after 120s**
- The runner took too long to spin up or the request timed out. Increase `RELAY_MAX_WAIT` or check the Actions tab for errors: https://github.com/30200dotIR/github-relay/actions

**Artifact not found**
- The workflow may have failed. Check the run logs at https://github.com/30200dotIR/github-relay/actions

**403 on dispatch**
- Your PAT may be expired or scoped to the wrong repo. Regenerate it.
