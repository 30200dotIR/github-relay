/**
 * GitHub Actions HTTP Relay — JavaScript client
 * Zero dependencies. Works in Node 18+, browser, React Native.
 * Routes HTTP requests through GitHub Actions to bypass IP restrictions.
 */

class GitHubRelayResponse {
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
    return `GitHubRelayResponse { status: ${this.status}, ok: ${this.ok}, duration: ${this.durationMs}ms }`;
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
    return text ? JSON.parse(text) : {};  // DELETE and dispatch answer with an empty body
  }

  async _dispatch(id, method, url, body, headers, timeout, requests = null) {
    const client_payload = requests
      ? { id, requests }
      : { id, method: method.toUpperCase(), url, headers: headers ?? {}, body: body ?? '', timeout: timeout ?? 30 };
    await this._ghRequest('POST', `/repos/${this.owner}/${this.repo}/dispatches`, { event_type: 'relay', client_payload });
  }

  /** Up to 20 requests in one runner start, run in parallel; answers in the same order.
   *  Each item: { method: 'GET', url, headers, body, timeout } (only url is needed). */
  async batch(requests) {
    const items = requests.slice(0, 20).map((r) => {
      const isJson = r.body !== null && typeof r.body === 'object';
      return { ...r, method: (r.method || 'GET').toUpperCase(),
        body: isJson ? JSON.stringify(r.body) : (r.body ?? ''),
        headers: isJson ? { 'Content-Type': 'application/json', ...(r.headers || {}) } : (r.headers || {}) };
    });
    const id = Array.from(globalThis.crypto.getRandomValues(new Uint8Array(8)), (b) => b.toString(16).padStart(2, '0')).join('');
    await this._dispatch(id, '', '', null, null, null, items);
    const run = await this._waitForRun(id);
    const data = await this._downloadArtifact(run.id);
    return (data.results ?? []).map((x) => new GitHubRelayResponse(x));
  }

  // The workflow names each run "relay <id>", so this finds our own run even when others run at the same time.
  async _findRun(id) {
    const data = await this._ghRequest('GET', `/repos/${this.owner}/${this.repo}/actions/runs?event=repository_dispatch&per_page=30`);
    return (data.workflow_runs ?? []).find((run) => run.display_title === `relay ${id}`) ?? null;
  }

  async _waitForRun(id) {
    const deadline = Date.now() + this.maxWait;
    await new Promise(r => setTimeout(r, 2000));
    while (Date.now() < deadline) {
      const run = await this._findRun(id);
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
      // Delete it at once: in a public repository anyone could download it until it expires.
      await this._ghRequest('DELETE', `/repos/${this.owner}/${this.repo}/actions/artifacts/${art.id}`).catch(() => {});
      return JSON.parse(await this._extractFromZip(zipBytes, 'result.json'));
    }
    throw new Error(`Artifact 'result' not found for run ${runId}`);
  }

  // Reads one file from a ZIP through its central directory (the sizes in the local headers can be 0), and inflates it
  // with the built-in DecompressionStream. ZIP data is raw deflate: nothing to strip.
  async _extractFromZip(bytes, filename) {
    const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
    const dec  = new TextDecoder();
    let eocd = -1;
    for (let i = bytes.length - 22; i >= 0; i--) { if (view.getUint32(i, true) === 0x06054b50) { eocd = i; break; } }
    if (eocd < 0) throw new Error('Not a ZIP file');
    let p = view.getUint32(eocd + 16, true);
    const count = view.getUint16(eocd + 10, true);
    for (let n = 0; n < count; n++) {
      const method   = view.getUint16(p + 10, true);
      const compSize = view.getUint32(p + 20, true);
      const nameLen  = view.getUint16(p + 28, true);
      const extraLen = view.getUint16(p + 30, true);
      const commLen  = view.getUint16(p + 32, true);
      const local    = view.getUint32(p + 42, true);
      const name     = dec.decode(bytes.subarray(p + 46, p + 46 + nameLen));
      if (name === filename) {
        const dataOff = local + 30 + view.getUint16(local + 26, true) + view.getUint16(local + 28, true);
        const data = bytes.slice(dataOff, dataOff + compSize);
        if (method === 0) return dec.decode(data);
        const out = new Response(new Blob([data]).stream().pipeThrough(new DecompressionStream('deflate-raw')));
        return dec.decode(new Uint8Array(await out.arrayBuffer()));
      }
      p += 46 + nameLen + extraLen + commLen;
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

    const id  = Array.from(globalThis.crypto.getRandomValues(new Uint8Array(8)), (b) => b.toString(16).padStart(2, '0')).join('');
    await this._dispatch(id, method, url, finalBody, finalHeaders, timeout);
    const run = await this._waitForRun(id);
    const data        = await this._downloadArtifact(run.id);
    return new GitHubRelayResponse(data);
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
  module.exports = { GitHubRelay, GitHubRelayResponse };
}
if (typeof globalThis !== 'undefined') {
  globalThis.GitHubRelay   = GitHubRelay;
  globalThis.GitHubRelayResponse = GitHubRelayResponse;
}

/*
USAGE EXAMPLE:
==============

// Node.js / ESM
const { GitHubRelay } = require('./clients/javascript/github_relay.js');

const relay = new GitHubRelay({
  token: process.env.GITHUB_TOKEN,
  owner: process.env.GITHUB_OWNER,
  repo:  process.env.GITHUB_REPO ?? 'github-relay',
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
const rn = new GitHubRelay({ token: 'ghp_...', owner: 'me', repo: 'github-relay' });
const data = await rn.get('https://api.example.com/restricted-endpoint');
*/
