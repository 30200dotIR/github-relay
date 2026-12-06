"""
Run: python examples/python.py
Expected: prints GitHub runner's IP (not your local IP), status 200
"""

import os
import sys

# Load .env if present
env_path = os.path.join(os.path.dirname(__file__), '..', '.env')
if os.path.exists(env_path):
    with open(env_path) as f:
        for line in f:
            line = line.strip()
            if line and not line.startswith('#') and '=' in line:
                k, v = line.split('=', 1)
                os.environ.setdefault(k.strip(), v.strip())

sys.path.insert(0, os.path.join(os.path.dirname(__file__), '..', 'clients', 'python'))
from github_relay import GitHubRelay

TOKEN = os.environ.get('GITHUB_TOKEN', '')
OWNER = os.environ.get('GITHUB_OWNER', '')
REPO  = os.environ.get('GITHUB_REPO', 'github-relay')

if not TOKEN or not OWNER:
    print('ERROR: Set GITHUB_TOKEN and GITHUB_OWNER in .env or environment')
    sys.exit(1)

relay = GitHubRelay(token=TOKEN, owner=OWNER, repo=REPO)

print('=' * 50)
print('TEST 1 — GET https://api.ipify.org?format=json')
print('=' * 50)
try:
    resp = relay.get('https://api.ipify.org?format=json')
    data = resp.json()
    if resp.ok and resp.status == 200 and 'ip' in data:
        print(f'PASS  status={resp.status}  ip={data["ip"]}  duration={resp.duration_ms}ms')
    else:
        print(f'FAIL  status={resp.status}  body={resp.text()}')
except Exception as e:
    print(f'FAIL  error={e}')

print()
print('=' * 50)
print('TEST 2 — POST https://httpbin.org/post')
print('=' * 50)
try:
    resp = relay.post('https://httpbin.org/post', body={'test': True})
    data = resp.json()
    posted = data.get('json', {})
    if resp.ok and resp.status == 200 and posted.get('test') is True:
        print(f'PASS  status={resp.status}  echo={posted}  duration={resp.duration_ms}ms')
    else:
        print(f'FAIL  status={resp.status}  body={resp.text()[:200]}')
except Exception as e:
    print(f'FAIL  error={e}')
