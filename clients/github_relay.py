"""
GitHub Actions HTTP Relay — Python client (stdlib only)
Routes HTTP requests through GitHub Actions to bypass IP restrictions.
"""

import json
import base64
import time
import zipfile
import io
from urllib import request, error
from urllib.request import Request


class RelayResponse:
    def __init__(self, data: dict):
        self.ok: bool = data.get("ok", False)
        self.status: int = data.get("status") or 0
        self.content_type: str = data.get("content_type") or ""
        self.duration_ms: int = data.get("duration_ms") or 0
        self._body_b64: str = data.get("body_b64") or ""
        self.error: str | None = data.get("error")

    def bytes(self) -> bytes:
        return base64.b64decode(self._body_b64) if self._body_b64 else b""

    def text(self) -> str:
        return self.bytes().decode("utf-8", errors="replace")

    def json(self):
        return json.loads(self.text())

    def __repr__(self):
        return f"<RelayResponse status={self.status} ok={self.ok} duration={self.duration_ms}ms>"


class GitHubRelay:
    def __init__(self, token: str, owner: str, repo: str, poll_interval: int = 4, max_wait: int = 120):
        self.token = token
        self.owner = owner
        self.repo = repo
        self.poll_interval = poll_interval
        self.max_wait = max_wait
        self._api = "https://api.github.com"

    def _headers(self, extra=None):
        h = {
            "Authorization": f"Bearer {self.token}",
            "Accept": "application/vnd.github+json",
            "X-GitHub-Api-Version": "2022-11-28",
            "Content-Type": "application/json",
        }
        if extra:
            h.update(extra)
        return h

    def _gh(self, method: str, path: str, body=None):
        url = f"{self._api}{path}"
        data = json.dumps(body).encode() if body is not None else None
        req = Request(url, data=data, headers=self._headers(), method=method)
        try:
            with request.urlopen(req) as resp:
                return json.loads(resp.read())
        except error.HTTPError as e:
            raise RuntimeError(f"GitHub API {method} {path} failed: {e.status} {e.read().decode()}") from e

    def _dispatch(self, method: str, url: str, body=None, headers=None, timeout: int = 30) -> str:
        payload = {
            "event_type": "relay",
            "client_payload": {
                "method": method.upper(),
                "url": url,
                "headers": headers or {},
                "body": body or "",
                "timeout": timeout,
            },
        }
        self._gh("POST", f"/repos/{self.owner}/{self.repo}/dispatches", payload)
        return str(int(time.time() * 1000))

    def _find_run(self, triggered_after_ms: int) -> dict | None:
        data = self._gh("GET", f"/repos/{self.owner}/{self.repo}/actions/runs?event=repository_dispatch&per_page=10")
        for run in data.get("workflow_runs", []):
            created = run.get("created_at", "")
            if not created:
                continue
            import datetime
            dt = datetime.datetime.strptime(created, "%Y-%m-%dT%H:%M:%SZ").replace(
                tzinfo=datetime.timezone.utc
            )
            run_ms = int(dt.timestamp() * 1000)
            if run_ms >= triggered_after_ms - 5000:
                return run
        return None

    def _wait_for_run(self, triggered_ms: int) -> dict:
        deadline = time.time() + self.max_wait
        time.sleep(2)
        while time.time() < deadline:
            run = self._find_run(triggered_ms)
            if run and run.get("status") == "completed":
                return run
            if run and run.get("status") in ("queued", "in_progress"):
                time.sleep(self.poll_interval)
                continue
            time.sleep(self.poll_interval)
        raise TimeoutError(f"Relay run did not complete within {self.max_wait}s")

    def _download_artifact(self, run_id: int) -> dict:
        artifacts = self._gh("GET", f"/repos/{self.owner}/{self.repo}/actions/runs/{run_id}/artifacts")
        for art in artifacts.get("artifacts", []):
            if art.get("name") == "result":
                zip_url = art["archive_download_url"]
                req = Request(zip_url, headers=self._headers())
                with request.urlopen(req) as resp:
                    zip_bytes = resp.read()
                with zipfile.ZipFile(io.BytesIO(zip_bytes)) as zf:
                    with zf.open("result.json") as jf:
                        return json.loads(jf.read())
        raise RuntimeError("Artifact 'result' not found for run")

    def relay(self, method: str, url: str, body=None, headers=None, timeout: int = 30) -> RelayResponse:
        if isinstance(body, dict):
            body = json.dumps(body)
            if headers is None:
                headers = {}
            headers.setdefault("Content-Type", "application/json")

        triggered_ms = int(time.time() * 1000)
        self._dispatch(method, url, body, headers, timeout)
        run = self._wait_for_run(triggered_ms)
        data = self._download_artifact(run["id"])
        return RelayResponse(data)

    def get(self, url: str, headers=None) -> RelayResponse:
        return self.relay("GET", url, headers=headers)

    def post(self, url: str, body=None, headers=None) -> RelayResponse:
        return self.relay("POST", url, body=body, headers=headers)

    def put(self, url: str, body=None, headers=None) -> RelayResponse:
        return self.relay("PUT", url, body=body, headers=headers)

    def patch(self, url: str, body=None, headers=None) -> RelayResponse:
        return self.relay("PATCH", url, body=body, headers=headers)

    def delete(self, url: str, headers=None) -> RelayResponse:
        return self.relay("DELETE", url, headers=headers)


"""
USAGE EXAMPLE:
==============

import os
from clients.github_relay import GitHubRelay

relay = GitHubRelay(
    token=os.environ["GITHUB_TOKEN"],
    owner=os.environ["GITHUB_OWNER"],
    repo=os.environ.get("GITHUB_REPO", "Relay"),
)

# GET request
resp = relay.get("https://api.ipify.org?format=json")
print(resp.status, resp.text())   # 200, {"ip":"..."}

# POST request with JSON body
resp = relay.post("https://httpbin.org/post", body={"hello": "world"})
print(resp.status, resp.json())

# Custom headers
resp = relay.get("https://httpbin.org/headers", headers={"X-Custom": "value"})
print(resp.json())
"""
