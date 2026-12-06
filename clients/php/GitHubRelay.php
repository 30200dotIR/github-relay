<?php
/**
 * GitHub Actions HTTP Relay — PHP client (pure PHP, no Composer)
 * Routes HTTP requests through GitHub Actions to bypass IP restrictions.
 */

class GitHubRelayResponse
{
    public bool    $ok;
    public int     $status;
    public string  $contentType;
    public int     $durationMs;
    public ?string $error;
    private string $bodyB64;

    public function __construct(array $data)
    {
        $this->ok          = (bool)  ($data['ok']           ?? false);
        $this->status      = (int)   ($data['status']       ?? 0);
        $this->contentType = (string)($data['content_type'] ?? '');
        $this->durationMs  = (int)   ($data['duration_ms']  ?? 0);
        $this->bodyB64     = (string)($data['body_b64']     ?? '');
        $this->error       = $data['error'] ?? null;
    }

    public function bytes(): string
    {
        return $this->bodyB64 !== '' ? base64_decode($this->bodyB64) : '';
    }

    public function text(): string
    {
        return $this->bytes();
    }

    public function json(): mixed
    {
        return json_decode($this->text(), true);
    }
}

class GitHubRelay
{
    private string $token;
    private string $owner;
    private string $repo;
    private int    $pollInterval;
    private int    $maxWait;
    private string $api = 'https://api.github.com';

    public function __construct(
        string $token,
        string $owner,
        string $repo,
        int $pollInterval = 4,
        int $maxWait = 120
    ) {
        $this->token        = $token;
        $this->owner        = $owner;
        $this->repo         = $repo;
        $this->pollInterval = $pollInterval;
        $this->maxWait      = $maxWait;
    }

    private function ghRequest(string $method, string $path, ?array $body = null): array
    {
        $url     = $this->api . $path;
        $json    = $body !== null ? json_encode($body) : null;
        $headers = [
            'Authorization: Bearer ' . $this->token,
            'Accept: application/vnd.github+json',
            'X-GitHub-Api-Version: 2022-11-28',
            'Content-Type: application/json',
            'User-Agent: GitHubRelay-PHP/1.0',
        ];

        $ch = curl_init();
        curl_setopt_array($ch, [
            CURLOPT_URL            => $url,
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_HTTPHEADER     => $headers,
            CURLOPT_CUSTOMREQUEST  => $method,
            CURLOPT_POSTFIELDS     => $json, // null for GET / DELETE: no body sent
        ]);

        $response = curl_exec($ch);
        $httpCode = curl_getinfo($ch, CURLINFO_HTTP_CODE);
        curl_close($ch);

        if ($response === false) {
            throw new RuntimeException("cURL error for $method $path");
        }

        $data = json_decode($response, true) ?? [];
        if ($httpCode >= 400) {
            throw new RuntimeException("GitHub API $method $path failed: HTTP $httpCode");
        }

        return $data;
    }

    private function dispatch(string $id, string $method, string $url, mixed $body, array $headers, int $timeout, ?array $requests = null): void
    {
        $payload = [
            'event_type'     => 'relay',
            'client_payload' => $requests !== null ? ['id' => $id, 'requests' => $requests] : [
                'id'      => $id,
                'method'  => strtoupper($method),
                'url'     => $url,
                'headers' => (object) $headers,
                'body'    => $body ?? '',
                'timeout' => $timeout,
            ],
        ];
        $this->ghRequest('POST', "/repos/{$this->owner}/{$this->repo}/dispatches", $payload);
    }

    /** The workflow names each run "relay <id>", so this finds our own run even when others run at the same time. */
    private function findRun(string $id): ?array
    {
        $data = $this->ghRequest('GET', "/repos/{$this->owner}/{$this->repo}/actions/runs?event=repository_dispatch&per_page=30");
        foreach ($data['workflow_runs'] ?? [] as $run) {
            if (($run['display_title'] ?? '') === "relay $id") return $run;
        }
        return null;
    }

    private function waitForRun(string $id): array
    {
        $deadline = time() + $this->maxWait;
        sleep(2);
        while (time() < $deadline) {
            $run = $this->findRun($id);
            if ($run && $run['status'] === 'completed') {
                return $run;
            }
            sleep($this->pollInterval);
        }
        throw new RuntimeException("Relay run did not complete within {$this->maxWait}s");
    }

    private function downloadArtifact(int $runId): array
    {
        $artifacts = $this->ghRequest('GET', "/repos/{$this->owner}/{$this->repo}/actions/runs/$runId/artifacts");
        foreach ($artifacts['artifacts'] ?? [] as $art) {
            if ($art['name'] !== 'result') continue;

            $ch = curl_init($art['archive_download_url']);
            curl_setopt_array($ch, [
                CURLOPT_RETURNTRANSFER => true,
                CURLOPT_FOLLOWLOCATION => true,
                CURLOPT_HTTPHEADER     => [
                    'Authorization: Bearer ' . $this->token,
                    'User-Agent: GitHubRelay-PHP/1.0',
                ],
            ]);
            $zipData = curl_exec($ch);
            curl_close($ch);
            if ($zipData === false || $zipData === '') throw new RuntimeException('Failed to download artifact');
            // Delete it at once: in a public repository anyone could download it until it expires.
            try { $this->ghRequest('DELETE', "/repos/{$this->owner}/{$this->repo}/actions/artifacts/{$art['id']}"); } catch (RuntimeException) {}

            $tmpZip = tempnam(sys_get_temp_dir(), 'relay_') . '.zip';
            file_put_contents($tmpZip, $zipData);

            $zip = new ZipArchive();
            if ($zip->open($tmpZip) !== true) {
                throw new RuntimeException("Failed to open artifact ZIP");
            }
            $json = $zip->getFromName('result.json');
            $zip->close();
            unlink($tmpZip);

            return json_decode($json, true) ?? [];
        }
        throw new RuntimeException("Artifact 'result' not found for run $runId");
    }

    public function relay(string $method, string $url, mixed $body = null, array $headers = [], int $timeout = 30): GitHubRelayResponse
    {
        if (is_array($body) || is_object($body)) {
            $body    = json_encode($body);
            $headers = array_merge(['Content-Type' => 'application/json'], $headers);
        }
        $id  = bin2hex(random_bytes(8));
        $this->dispatch($id, $method, $url, $body, $headers, $timeout);
        $run = $this->waitForRun($id);
        $data        = $this->downloadArtifact((int) $run['id']);
        return new GitHubRelayResponse($data);
    }

    /**
     * Up to 20 requests in one runner start, run in parallel; answers in the same order.
     * Each item: ['method' => 'GET', 'url' => '…', 'headers' => [...], 'body' => …] (only url is needed).
     * @return GitHubRelayResponse[]
     */
    public function batch(array $requests): array
    {
        $items = [];
        foreach (array_slice($requests, 0, 20) as $r) {
            $headers = $r['headers'] ?? [];
            $body    = $r['body'] ?? '';
            if (is_array($body) || is_object($body)) {
                $body    = json_encode($body);
                $headers = array_merge(['Content-Type' => 'application/json'], $headers);
            }
            $items[] = ['method' => strtoupper($r['method'] ?? 'GET'), 'url' => $r['url'], 'headers' => (object) $headers,
                        'body' => $body, 'timeout' => $r['timeout'] ?? 30];
        }
        $id = bin2hex(random_bytes(8));
        $this->dispatch($id, '', '', null, [], 30, $items);
        $run  = $this->waitForRun($id);
        $data = $this->downloadArtifact((int) $run['id']);
        return array_map(fn($x) => new GitHubRelayResponse($x), $data['results'] ?? []);
    }

    public function get(string $url, array $headers = []): GitHubRelayResponse
    {
        return $this->relay('GET', $url, null, $headers);
    }

    public function post(string $url, mixed $body = null, array $headers = []): GitHubRelayResponse
    {
        return $this->relay('POST', $url, $body, $headers);
    }

    public function put(string $url, mixed $body = null, array $headers = []): GitHubRelayResponse
    {
        return $this->relay('PUT', $url, $body, $headers);
    }

    public function patch(string $url, mixed $body = null, array $headers = []): GitHubRelayResponse
    {
        return $this->relay('PATCH', $url, $body, $headers);
    }

    public function delete(string $url, array $headers = []): GitHubRelayResponse
    {
        return $this->relay('DELETE', $url, null, $headers);
    }
}

/*
USAGE EXAMPLE:
==============

require_once 'clients/php/GitHubRelay.php';

$relay = new GitHubRelay(
    token: getenv('GITHUB_TOKEN'),
    owner: getenv('GITHUB_OWNER'),
    repo:  getenv('GITHUB_REPO') ?: 'github-relay',
);

// GET request
$resp = $relay->get('https://api.ipify.org?format=json');
echo $resp->status . "\n";  // 200
echo $resp->text() . "\n";  // {"ip":"..."}

// POST with JSON body
$resp = $relay->post('https://httpbin.org/post', ['hello' => 'world']);
print_r($resp->json());

// Custom headers
$resp = $relay->get('https://httpbin.org/headers', ['X-Custom' => 'value']);
print_r($resp->json());
*/
