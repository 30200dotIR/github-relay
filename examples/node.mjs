// Run: node examples/node.mjs
// Expected: prints GitHub runner's IP (not your local IP), status 200

import { readFileSync, existsSync } from 'node:fs';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';

const __dirname = dirname(fileURLToPath(import.meta.url));

// Load .env
const envPath = join(__dirname, '..', '.env');
if (existsSync(envPath)) {
  for (const line of readFileSync(envPath, 'utf8').split('\n')) {
    const l = line.trim();
    if (!l || l.startsWith('#') || !l.includes('=')) continue;
    const [k, ...rest] = l.split('=');
    process.env[k.trim()] ??= rest.join('=').trim();
  }
}

const { GitHubRelay } = await import('../clients/javascript/github_relay.js');

const token = process.env.GITHUB_TOKEN ?? '';
const owner = process.env.GITHUB_OWNER ?? '';
const repo  = process.env.GITHUB_REPO  ?? 'github-relay';

if (!token || !owner) {
  console.error('ERROR: Set GITHUB_TOKEN and GITHUB_OWNER in .env or environment');
  process.exit(1);
}

const relay = new GitHubRelay({ token, owner, repo });

const sep = '='.repeat(50);

console.log(sep);
console.log('TEST 1 — GET https://api.ipify.org?format=json');
console.log(sep);
try {
  const resp = await relay.get('https://api.ipify.org?format=json');
  const data = resp.json();
  if (resp.ok && resp.status === 200 && data.ip) {
    console.log(`PASS  status=${resp.status}  ip=${data.ip}  duration=${resp.durationMs}ms`);
  } else {
    console.log(`FAIL  status=${resp.status}  body=${resp.text().slice(0, 200)}`);
  }
} catch (e) {
  console.log(`FAIL  error=${e.message}`);
}

console.log('');
console.log(sep);
console.log('TEST 2 — POST https://httpbin.org/post');
console.log(sep);
try {
  const resp = await relay.post('https://httpbin.org/post', { test: true });
  const data = resp.json();
  if (resp.ok && resp.status === 200 && data?.json?.test === true) {
    console.log(`PASS  status=${resp.status}  echo=${JSON.stringify(data.json)}  duration=${resp.durationMs}ms`);
  } else {
    console.log(`FAIL  status=${resp.status}  body=${resp.text().slice(0, 200)}`);
  }
} catch (e) {
  console.log(`FAIL  error=${e.message}`);
}
