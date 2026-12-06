#!/usr/bin/env bash
# The whole relay with plain curl: send, wait for the run, download the answer, delete it.
# Run: GITHUB_TOKEN=github_pat_… GITHUB_OWNER=you bash examples/curl.sh
# Needs: curl, python3 (only to read JSON and unzip).
set -euo pipefail
: "${GITHUB_TOKEN:?set GITHUB_TOKEN}" "${GITHUB_OWNER:?set GITHUB_OWNER}"
REPO="${GITHUB_REPO:-github-relay}"
API="https://api.github.com/repos/$GITHUB_OWNER/$REPO"
H=(-H "Authorization: Bearer $GITHUB_TOKEN" -H "Accept: application/vnd.github+json" -H "X-GitHub-Api-Version: 2022-11-28")
TARGET="${1:-https://api.ipify.org?format=json}"
ID=$(python3 -c 'import secrets;print(secrets.token_hex(8))')

# 1. Send: the workflow runs as "relay <id>".
curl -sS -X POST "${H[@]}" "$API/dispatches" \
  -d "{\"event_type\":\"relay\",\"client_payload\":{\"id\":\"$ID\",\"method\":\"GET\",\"url\":\"$TARGET\",\"headers\":{},\"body\":\"\",\"timeout\":30}}"
echo "sent $ID → $TARGET"

# 2. Wait for our run to finish.
RUN=""
for _ in $(seq 1 45); do
  sleep 4
  RUN=$(curl -sS "${H[@]}" "$API/actions/runs?event=repository_dispatch&per_page=30" | python3 -c "
import json,sys
for r in json.load(sys.stdin)['workflow_runs']:
    if r['display_title']=='relay $ID' and r['status']=='completed': print(r['id']); break")
  [ -n "$RUN" ] && break
done
[ -n "$RUN" ] || { echo "no answer within 3 minutes"; exit 1; }

# 3. Download the answer. GitHub redirects to its file storage, which must get no token: so no -L with the token.
ART=$(curl -sS "${H[@]}" "$API/actions/runs/$RUN/artifacts" | python3 -c "import json,sys;a=[x for x in json.load(sys.stdin)['artifacts'] if x['name']=='result'][0];print(a['id'])")
LOC=$(curl -sS -o /dev/null -w '%{redirect_url}' "${H[@]}" "$API/actions/artifacts/$ART/zip")
curl -sS -o /tmp/relay-$ID.zip "$LOC"

# 4. Delete it at once (the repository is public), then show it.
curl -sS -X DELETE "${H[@]}" "$API/actions/artifacts/$ART"
python3 - "/tmp/relay-$ID.zip" <<'PY'
import base64, json, sys, zipfile
r = json.loads(zipfile.ZipFile(sys.argv[1]).read('result.json'))
print('status', r['status'], 'ok', r['ok'], f"{r['duration_ms']} ms")
print(r['error'] or base64.b64decode(r['body_b64'] or '').decode('utf-8', 'replace'))
PY
rm -f "/tmp/relay-$ID.zip"
