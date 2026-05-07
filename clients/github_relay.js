/**
 * GitHub Actions HTTP Relay — JavaScript client
 * Zero dependencies. Works in Node 18+, browser, React Native.
 * Routes HTTP requests through GitHub Actions to bypass IP restrictions.
 */

class RelayResponse {
  constructor(data) {
    this.ok          = data.ok           ?? false;
    this.status      = data.status       ?? 0;
    this.contentType = data.content_type ?? '';
    this.durationMs  = data.duration_ms  ?? 0;
    this.error       = data.error        ?? null;
    this._bodyB64    = data.body_b64     ?? '';
  }

  bytes() {
    if (!this._bodyB64) return new Uint8Array(0);
    const bin = atob(this._bodyB64);
    const buf = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) buf[i] = bin.charCodeAt(i);
    return buf;
  }

  text() {
    return new TextDecoder().decode(this.bytes());
  }

  json() {
    return JSON.parse(this.text());
  }

  toString() {
    return `RelayResponse { status: ${this.status}, ok: ${this.ok}, duration: ${this.durationMs}ms }`;
  }
}

class GitHubRelay {
  constructor({ token, owner, repo, pollInterval = 4000, maxWait = 120000 } = {}) {
    this.token        = token;
    this.owner        = owner;
    this.repo         = repo;
    this.pollInterval = pollInterval;
    this.maxWait      = maxWait;
    this._api         = 'https://api.github.com';
  }

  _headers() {
    return {
      'Authorization':        `Bearer ${this.token}`,
      'Accept':               'application/vnd.github+json',
      'X-GitHub-Api-Version': '2022-11-28',
      'Content-Type':         'application/json',
    };
  }

  async _ghRequest(method, path, body = null) {
    const url  = `${this._api}${path}`;
    const opts = { method, headers: this._headers() };
    if (body !== null) opts.body = JSON.stringify(body);

    const resp = await globalThis.fetch(url, opts);
    const text = await resp.text();
    if (!resp.ok) {
      throw new Error(`GitHub API ${method} ${path} failed: ${resp.status} ${text}`);
    }
    return text ? JSON.parse(text) : {};
  }

  async _dispatch(method, url, body, headers, timeout) {
    const triggered = Date.now();
    await this._ghRequest('POST', `/repos/${this.owner}/${this.repo}/dispatches`, {
      event_type: 'relay',
      client_payload: {
        method:  method.toUpperCase(),
        url,
        headers: headers ?? {},
        body:    body    ?? '',
        timeout: timeout ?? 30,
      },
    });
    return triggered;
  }

  async _findRun(triggeredAfterMs) {
    const data = await this._ghRequest('GET', `/repos/${this.owner}/${this.repo}/actions/runs?event=repository_dispatch&per_page=10`);
    for (const run of (data.workflow_runs ?? [])) {
      const ts = new Date(run.created_at).getTime();
      if (ts >= triggeredAfterMs - 5000) return run;
    }
    return null;
  }

  async _waitForRun(triggeredMs) {
    const deadline = Date.now() + this.maxWait;
    await new Promise(r => setTimeout(r, 2000));

    while (Date.now() < deadline) {
      const run = await this._findRun(triggeredMs);
      if (run?.status === 'completed') return run;
      await new Promise(r => setTimeout(r, this.pollInterval));
    }
    throw new Error(`Relay run did not complete within ${this.maxWait / 1000}s`);
  }

  async _downloadArtifact(runId) {
    const artifacts = await this._ghRequest('GET', `/repos/${this.owner}/${this.repo}/actions/runs/${runId}/artifacts`);

    for (const art of (artifacts.artifacts ?? [])) {
      if (art.name !== 'result') continue;

      const resp = await globalThis.fetch(art.archive_download_url, { headers: this._headers() });
      if (!resp.ok) throw new Error(`Failed to download artifact: ${resp.status}`);

      const zipBytes = new Uint8Array(await resp.arrayBuffer());
      const jsonStr  = await this._extractFromZip(zipBytes, 'result.json');
      return JSON.parse(jsonStr);
    }
    throw new Error(`Artifact 'result' not found for run ${runId}`);
  }

  async _extractFromZip(bytes, filename) {
    // Use native DecompressionStream — no libraries needed
    const view     = new DataView(bytes.buffer);
    const textDec  = new TextDecoder();

    // Walk the ZIP local file headers (sig = 0x04034b50)
    let offset = 0;
    while (offset < bytes.length - 4) {
      const sig = view.getUint32(offset, true);
      if (sig !== 0x04034b50) { offset++; continue; }

      const fnLen    = view.getUint16(offset + 26, true);
      const extraLen = view.getUint16(offset + 28, true);
      const fn       = textDec.decode(bytes.slice(offset + 30, offset + 30 + fnLen));
      const dataOff  = offset + 30 + fnLen + extraLen;
      const compSize = view.getUint32(offset + 18, true);
      const method   = view.getUint16(offset + 8, true);

      if (fn === filename) {
        const compressed = bytes.slice(dataOff, dataOff + compSize);
        if (method === 0) {
          return textDec.decode(compressed);
        }
        // method 8 = deflate — strip 2-byte zlib header then decompress
        const raw    = compressed.slice(2);
        const ds     = new DecompressionStream('deflate-raw');
        const writer = ds.writable.getWriter();
        const reader = ds.readable.getReader();
        writer.write(raw);
        writer.close();

        const chunks = [];
        let done = false;
        while (!done) {
          const { value, done: d } = await reader.read();
          if (value) chunks.push(value);
          done = d;
        }
        const total  = chunks.reduce((s, c) => s + c.length, 0);
        const result = new Uint8Array(total);
        let pos = 0;
        for (const c of chunks) { result.set(c, pos); pos += c.length; }
        return textDec.decode(result);
      }

      offset = dataOff + compSize;
    }
    throw new Error(`${filename} not found in ZIP`);
  }

  async relay(url, { method = 'GET', headers = null, body = null, timeout = 30 } = {}) {
    let finalBody    = body;
    let finalHeaders = headers ?? {};

    if (body !== null && typeof body === 'object') {
      finalBody    = JSON.stringify(body);
      finalHeaders = { 'Content-Type': 'application/json', ...finalHeaders };
    }

    const triggeredMs = await this._dispatch(method, url, finalBody, finalHeaders, timeout);
    const run         = await this._waitForRun(triggeredMs);
    const data        = await this._downloadArtifact(run.id);
    return new RelayResponse(data);
  }

  /** Drop-in for global fetch — same signature */
  async fetch(url, options = {}) {
    return this.relay(url, options);
  }

  get(url, headers = null)               { return this.relay(url, { method: 'GET',    headers }); }
  post(url, body = null, headers = null)  { return this.relay(url, { method: 'POST',   body, headers }); }
  put(url, body = null, headers = null)   { return this.relay(url, { method: 'PUT',    body, headers }); }
  patch(url, body = null, headers = null) { return this.relay(url, { method: 'PATCH',  body, headers }); }
  delete(url, headers = null)            { return this.relay(url, { method: 'DELETE', headers }); }
}

// CommonJS + ESM dual export
if (typeof module !== 'undefined' && module.exports) {
  module.exports = { GitHubRelay, RelayResponse };
}
if (typeof globalThis !== 'undefined') {
  globalThis.GitHubRelay   = GitHubRelay;
  globalThis.RelayResponse = RelayResponse;
}

/*
USAGE EXAMPLE:
==============

// Node.js / ESM
import { GitHubRelay } from './clients/github_relay.js';

const relay = new GitHubRelay({
  token: process.env.GITHUB_TOKEN,
  owner: process.env.GITHUB_OWNER,
  repo:  process.env.GITHUB_REPO ?? 'Relay',
});

// GET request
const resp = await relay.get('https://api.ipify.org?format=json');
console.log(resp.status, resp.text());  // 200  {"ip":"..."}

// POST with JSON body
const post = await relay.post('https://httpbin.org/post', { hello: 'world' });
console.log(post.status, post.json());

// Drop-in fetch replacement
const r = await relay.fetch('https://api.ipify.org?format=json');
console.log(r.text());

// React Native example
const rn = new GitHubRelay({ token: 'ghp_...', owner: 'me', repo: 'Relay' });
const data = await rn.get('https://api.example.com/restricted-endpoint');
*/
