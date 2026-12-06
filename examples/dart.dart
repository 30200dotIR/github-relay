// Run: cd clients/dart && dart pub get && cd ../.. && dart examples/dart.dart
// Expected: prints GitHub runner's IP (not your local IP), status 200

import 'dart:io';
import '../clients/dart/github_relay.dart';

Future<void> main() async {
  // Load .env
  final fromFile = <String, String>{};
  final envFile = File('${Directory.current.path}/.env');
  if (envFile.existsSync()) {
    for (final line in envFile.readAsLinesSync()) {
      final l = line.trim();
      if (l.isEmpty || l.startsWith('#') || !l.contains('=')) continue;
      final idx = l.indexOf('=');
      final k   = l.substring(0, idx).trim();
      final v   = l.substring(idx + 1).trim();
      fromFile[k] = v; // Platform.environment is read-only: keep them here
    }
  }

  final env   = {...fromFile, ...Platform.environment};
  final token = env['GITHUB_TOKEN'] ?? '';
  final owner = env['GITHUB_OWNER'] ?? '';
  final repo  = env['GITHUB_REPO']  ?? 'github-relay';

  if (token.isEmpty || owner.isEmpty) {
    stderr.writeln('ERROR: Set GITHUB_TOKEN and GITHUB_OWNER in environment');
    exit(1);
  }

  final relay = GitHubRelay(token: token, owner: owner, repo: repo);
  final sep   = '=' * 50;

  print(sep);
  print('TEST 1 — GET https://api.ipify.org?format=json');
  print(sep);
  try {
    final resp = await relay.get('https://api.ipify.org?format=json');
    final data = resp.json() as Map<String, dynamic>;
    if (resp.ok && resp.status == 200 && data.containsKey('ip')) {
      print('PASS  status=${resp.status}  ip=${data["ip"]}  duration=${resp.durationMs}ms');
    } else {
      print('FAIL  status=${resp.status}  body=${resp.text().substring(0, 200)}');
    }
  } catch (e) {
    print('FAIL  error=$e');
  }

  print('');
  print(sep);
  print('TEST 2 — POST https://httpbin.org/post');
  print(sep);
  try {
    final resp   = await relay.post('https://httpbin.org/post', body: {'test': true});
    final data   = resp.json() as Map<String, dynamic>;
    final posted = data['json'] as Map<String, dynamic>? ?? {};
    if (resp.ok && resp.status == 200 && posted['test'] == true) {
      print('PASS  status=${resp.status}  echo=$posted  duration=${resp.durationMs}ms');
    } else {
      print('FAIL  status=${resp.status}  body=${resp.text().substring(0, 200)}');
    }
  } catch (e) {
    print('FAIL  error=$e');
  }
}
