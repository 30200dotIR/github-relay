<?php
// Run: php examples/php.php
// Expected: prints GitHub runner's IP (not your local IP), status 200

$envFile = __DIR__ . '/../.env';
if (file_exists($envFile)) {
    foreach (file($envFile) as $line) {
        $line = trim($line);
        if ($line === '' || str_starts_with($line, '#') || !str_contains($line, '=')) continue;
        [$k, $v] = explode('=', $line, 2);
        $_ENV[trim($k)] = trim($v);
        putenv(trim($k) . '=' . trim($v));
    }
}

require_once __DIR__ . '/../clients/php/GitHubRelay.php';

$token = getenv('GITHUB_TOKEN') ?: '';
$owner = getenv('GITHUB_OWNER') ?: '';
$repo  = getenv('GITHUB_REPO')  ?: 'github-relay';

if (!$token || !$owner) {
    echo "ERROR: Set GITHUB_TOKEN and GITHUB_OWNER in .env or environment\n";
    exit(1);
}

$relay = new GitHubRelay($token, $owner, $repo);

echo str_repeat('=', 50) . "\n";
echo "TEST 1 — GET https://api.ipify.org?format=json\n";
echo str_repeat('=', 50) . "\n";
try {
    $resp = $relay->get('https://api.ipify.org?format=json');
    $data = $resp->json();
    if ($resp->ok && $resp->status === 200 && isset($data['ip'])) {
        echo "PASS  status={$resp->status}  ip={$data['ip']}  duration={$resp->durationMs}ms\n";
    } else {
        echo "FAIL  status={$resp->status}  body=" . substr($resp->text(), 0, 200) . "\n";
    }
} catch (Exception $e) {
    echo "FAIL  error=" . $e->getMessage() . "\n";
}

echo "\n";
echo str_repeat('=', 50) . "\n";
echo "TEST 2 — POST https://httpbin.org/post\n";
echo str_repeat('=', 50) . "\n";
try {
    $resp = $relay->post('https://httpbin.org/post', ['test' => true]);
    $data = $resp->json();
    $posted = $data['json'] ?? [];
    if ($resp->ok && $resp->status === 200 && ($posted['test'] ?? false) === true) {
        echo "PASS  status={$resp->status}  echo=" . json_encode($posted) . "  duration={$resp->durationMs}ms\n";
    } else {
        echo "FAIL  status={$resp->status}  body=" . substr($resp->text(), 0, 200) . "\n";
    }
} catch (Exception $e) {
    echo "FAIL  error=" . $e->getMessage() . "\n";
}
