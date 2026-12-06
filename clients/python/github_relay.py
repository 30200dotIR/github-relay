"""
GitHub Actions HTTP Relay — Python client (stdlib only)
Routes HTTP requests through GitHub Actions to bypass IP restrictions.
"""

import json
import base64
import time
import zipfile
import io
import os
import datetime
from urllib import request, error
from urllib.request import Request


class GitHubRelayResponse:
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
        return f"<GitHubRelayResponse status={self.status} ok={self.ok} duration={self.duration_ms}ms>"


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
                raw = resp.read()
                return json.loads(raw) if raw else {}
        except error.HTTPError as e:
            raise RuntimeError(f"GitHub API {method} {path} failed: {e.status} {e.read().decode()}") from e

    def _download(self, url: str) -> bytes:
        """GitHub answers with a redirect to its file storage, which refuses the GitHub token: follow it without it."""
        class _NoRedirect(request.HTTPRedirectHandler):
            def redirect_request(self, *args, **kwargs):
                return None
        opener = request.build_opener(_NoRedirect)
        try:
            with opener.open(Request(url, headers=self._headers())) as resp:
                return resp.read()
        except error.HTTPError as e:
            if e.code not in (301, 302, 303, 307, 308):
                raise
            with request.urlopen(e.headers["Location"]) as resp:
                return resp.read()

    def _dispatch(self, req_id: str, method: str, url: str, body=None, headers=None, timeout: int = 30,
                  requests=None) -> None:
        payload = {"id": req_id}
        if requests is not None:
            payload["requests"] = requests
        else:
            payload.update({"method": method.upper(), "url": url, "headers": headers or {}, "body": body or "",
                            "timeout": timeout})
        self._gh("POST", f"/repos/{self.owner}/{self.repo}/dispatches", {"event_type": "relay", "client_payload": payload})

    def _find_run(self, req_id: str) -> dict | None:
        # The workflow names each run "relay <id>", so this finds our own run even when others run at the same time.
        data = self._gh("GET", f"/repos/{self.owner}/{self.repo}/actions/runs?event=repository_dispatch&per_page=30")
        for run in data.get("workflow_runs", []):
            if run.get("display_title") == f"relay {req_id}":
                return run
        return None

    def _wait_for_run(self, req_id: str) -> dict:
        deadline = time.time() + self.max_wait
        time.sleep(2)
        while time.time() < deadline:
            run = self._find_run(req_id)
            if run and run.get("status") == "completed":
                return run
            time.sleep(self.poll_interval)
        raise TimeoutError(f"Relay run did not complete within {self.max_wait}s")

    def _download_artifact(self, run_id: int) -> dict:
        artifacts = self._gh("GET", f"/repos/{self.owner}/{self.repo}/actions/runs/{run_id}/artifacts")
        for art in artifacts.get("artifacts", []):
            if art.get("name") == "result":
                zip_bytes = self._download(art["archive_download_url"])
                # Delete it at once: in a public repository anyone could download it until it expires.
                try:
                    self._gh("DELETE", f"/repos/{self.owner}/{self.repo}/actions/artifacts/{art['id']}")
                except RuntimeError:
                    pass
                with zipfile.ZipFile(io.BytesIO(zip_bytes)) as zf:
                    with zf.open("result.json") as jf:
                        return json.loads(jf.read())
        raise RuntimeError("Artifact 'result' not found for run")

    def relay(self, method: str, url: str, body=None, headers=None, timeout: int = 30) -> GitHubRelayResponse:
        if isinstance(body, (dict, list)):
            body = json.dumps(body)
            headers = dict(headers or {})
            headers.setdefault("Content-Type", "application/json")

        req_id = os.urandom(8).hex()
        self._dispatch(req_id, method, url, body, headers, timeout)
        run = self._wait_for_run(req_id)
        return GitHubRelayResponse(self._download_artifact(run["id"]))

    def batch(self, requests: list) -> list:
        """Up to 20 requests in one runner start, run in parallel; answers in the same order.

        Each item: {"method": "GET", "url": "...", "headers": {...}, "body": ..., "timeout": 30} (only url is needed).
        """
        items = []
        for r in requests[:20]:
            r = dict(r)
            if isinstance(r.get("body"), (dict, list)):
                r["body"] = json.dumps(r["body"])
                r["headers"] = {"Content-Type": "application/json", **(r.get("headers") or {})}
            r["method"] = str(r.get("method") or "GET").upper()
            items.append(r)
        req_id = os.urandom(8).hex()
        self._dispatch(req_id, "", "", requests=items)
        run = self._wait_for_run(req_id)
        return [GitHubRelayResponse(x) for x in self._download_artifact(run["id"]).get("results", [])]

    def get(self, url: str, headers=None) -> GitHubRelayResponse:
        return self.relay("GET", url, headers=headers)

    def post(self, url: str, body=None, headers=None) -> GitHubRelayResponse:
        return self.relay("POST", url, body=body, headers=headers)

    def put(self, url: str, body=None, headers=None) -> GitHubRelayResponse:
        return self.relay("PUT", url, body=body, headers=headers)

    def patch(self, url: str, body=None, headers=None) -> GitHubRelayResponse:
        return self.relay("PATCH", url, body=body, headers=headers)

    def delete(self, url: str, headers=None) -> GitHubRelayResponse:
        return self.relay("DELETE", url, headers=headers)


"""
USAGE EXAMPLE:
==============

import os
from github_relay import GitHubRelay  # clients/python on sys.path

relay = GitHubRelay(
    token=os.environ["GITHUB_TOKEN"],
    owner=os.environ["GITHUB_OWNER"],
    repo=os.environ.get("GITHUB_REPO", "github-relay"),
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
