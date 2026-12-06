/// GitHub Actions HTTP Relay — Dart/Flutter client
/// Dependencies: http: ^1.2.0, archive: ^3.4.0
///
/// Add to pubspec.yaml:
///   dependencies:
///     http: ^1.2.0
///     archive: ^3.4.0

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:archive/archive.dart';

class GitHubRelayResponse {
  final bool ok;
  final int status;
  final String contentType;
  final int durationMs;
  final String? error;
  final String _bodyB64;

  const GitHubRelayResponse({
    required this.ok,
    required this.status,
    required this.contentType,
    required this.durationMs,
    required this.error,
    required String bodyB64,
  }) : _bodyB64 = bodyB64;

  factory GitHubRelayResponse.fromJson(Map<String, dynamic> data) {
    return GitHubRelayResponse(
      ok:          data['ok']           as bool?   ?? false,
      status:      data['status']       as int?    ?? 0,
      contentType: data['content_type'] as String? ?? '',
      durationMs:  data['duration_ms']  as int?    ?? 0,
      error:       data['error']        as String?,
      bodyB64:     data['body_b64']     as String? ?? '',
    );
  }

  Uint8List bytes() {
    if (_bodyB64.isEmpty) return Uint8List(0);
    return base64Decode(_bodyB64);
  }

  String text() => utf8.decode(bytes(), allowMalformed: true);

  dynamic json() => jsonDecode(text());

  @override
  String toString() => 'GitHubRelayResponse(status=$status, ok=$ok, duration=${durationMs}ms)';
}

class GitHubRelay {
  final String token;
  final String owner;
  final String repo;
  final Duration pollInterval;
  final Duration maxWait;

  static const _api = 'https://api.github.com';

  GitHubRelay({
    required this.token,
    required this.owner,
    required this.repo,
    Duration? pollInterval,
    Duration? maxWait,
  })  : pollInterval = pollInterval ?? const Duration(seconds: 4),
        maxWait      = maxWait      ?? const Duration(seconds: 120);

  Map<String, String> get _headers => {
        'Authorization':        'Bearer $token',
        'Accept':               'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
        'Content-Type':         'application/json',
      };

  Future<Map<String, dynamic>> _ghRequest(
    String method,
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final uri = Uri.parse('$_api$path');
    http.Response resp;

    switch (method) {
      case 'GET':
        resp = await http.get(uri, headers: _headers);
        break;
      case 'POST':
        resp = await http.post(uri, headers: _headers, body: body != null ? jsonEncode(body) : null);
        break;
      case 'DELETE':
        resp = await http.delete(uri, headers: _headers);
        break;
      default:
        throw ArgumentError('Unsupported method: $method');
    }

    if (resp.statusCode >= 400) {
      throw Exception('GitHub API $method $path failed: ${resp.statusCode} ${resp.body}');
    }

    if (resp.body.isEmpty) return {};
    return jsonDecode(resp.body) as Map<String, dynamic>;
  }

  Future<void> _dispatch(
    String id,
    String method,
    String url, {
    String? body,
    Map<String, String> headers = const {},
    int timeout = 30,
    List<Map<String, dynamic>>? requests,
  }) async {
    await _ghRequest('POST', '/repos/$owner/$repo/dispatches', body: {
      'event_type': 'relay',
      'client_payload': requests != null
          ? {'id': id, 'requests': requests}
          : {
              'id':      id,
              'method':  method.toUpperCase(),
              'url':     url,
              'headers': headers,
              'body':    body ?? '',
              'timeout': timeout,
            },
    });
  }

  /// Up to 20 requests in one runner start, run in parallel; answers in the same order.
  /// Each item: {'method': 'GET', 'url': '…', 'headers': {...}, 'body': …} (only 'url' is needed).
  Future<List<GitHubRelayResponse>> batch(List<Map<String, dynamic>> requests) async {
    final items = requests.take(20).map((r) {
      final body = r['body'];
      final isJson = body is Map || body is List;
      return {
        'method': (r['method'] as String? ?? 'GET').toUpperCase(),
        'url': r['url'],
        'headers': {if (isJson) 'Content-Type': 'application/json', ...?(r['headers'] as Map?)},
        'body': isJson ? jsonEncode(body) : (body ?? ''),
        'timeout': r['timeout'] ?? 30,
      };
    }).toList();
    final rnd = Random.secure();
    final id = List.generate(8, (_) => rnd.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    await _dispatch(id, '', '', requests: items);
    final run = await _waitForRun(id);
    final data = await _downloadArtifact(run['id'] as int);
    return [for (final x in (data['results'] as List? ?? [])) GitHubRelayResponse.fromJson(x as Map<String, dynamic>)];
  }

  /// The workflow names each run "relay <id>", so this finds our own run even when others run at the same time.
  Future<Map<String, dynamic>?> _findRun(String id) async {
    final data = await _ghRequest('GET', '/repos/$owner/$repo/actions/runs?event=repository_dispatch&per_page=30');
    for (final run in (data['workflow_runs'] as List? ?? [])) {
      if (run['display_title'] == 'relay $id') return run as Map<String, dynamic>;
    }
    return null;
  }

  Future<Map<String, dynamic>> _waitForRun(String id) async {
    final deadline = DateTime.now().add(maxWait);
    await Future.delayed(const Duration(seconds: 2));

    while (DateTime.now().isBefore(deadline)) {
      final run = await _findRun(id);
      if (run != null && run['status'] == 'completed') return run;
      await Future.delayed(pollInterval);
    }
    throw TimeoutException('Relay run did not complete within ${maxWait.inSeconds}s');
  }

  Future<Map<String, dynamic>> _downloadArtifact(int runId) async {
    final artifacts = await _ghRequest('GET', '/repos/$owner/$repo/actions/runs/$runId/artifacts');

    for (final art in (artifacts['artifacts'] as List? ?? [])) {
      if (art['name'] != 'result') continue;

      // GitHub answers with a redirect to its file storage, which refuses the GitHub token: follow it without it.
      final zipUrl = art['archive_download_url'] as String;
      final first  = http.Request('GET', Uri.parse(zipUrl))
        ..headers.addAll(_headers)
        ..followRedirects = false;
      final head = await http.Response.fromStream(await first.send());
      final location = head.headers['location'];
      final resp = location != null ? await http.get(Uri.parse(location)) : head;

      if (resp.statusCode >= 400) {
        throw Exception('Failed to download artifact: ${resp.statusCode}');
      }

      // Delete it at once: in a public repository anyone could download it until it expires.
      try {
        await _ghRequest('DELETE', '/repos/$owner/$repo/actions/artifacts/${art['id']}');
      } catch (_) {}

      final archive = ZipDecoder().decodeBytes(resp.bodyBytes);
      for (final file in archive) {
        if (file.name == 'result.json') {
          final content = utf8.decode(file.content as List<int>);
          return jsonDecode(content) as Map<String, dynamic>;
        }
      }
    }
    throw Exception("Artifact 'result' not found for run $runId");
  }

  Future<GitHubRelayResponse> relay(
    String method,
    String url, {
    dynamic body,
    Map<String, String> headers = const {},
    int timeout = 30,
  }) async {
    String? bodyStr;
    Map<String, String> finalHeaders = Map.from(headers);

    if (body is Map || body is List) {
      bodyStr = jsonEncode(body);
      finalHeaders.putIfAbsent('Content-Type', () => 'application/json');
    } else if (body is String) {
      bodyStr = body;
    }

    final rnd = Random.secure();
    final id  = List.generate(8, (_) => rnd.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    await _dispatch(id, method, url, body: bodyStr, headers: finalHeaders, timeout: timeout);
    final run = await _waitForRun(id);
    final data        = await _downloadArtifact(run['id'] as int);
    return GitHubRelayResponse.fromJson(data);
  }

  Future<GitHubRelayResponse> get(String url, {Map<String, String> headers = const {}}) =>
      relay('GET', url, headers: headers);

  Future<GitHubRelayResponse> post(String url, {dynamic body, Map<String, String> headers = const {}}) =>
      relay('POST', url, body: body, headers: headers);

  Future<GitHubRelayResponse> put(String url, {dynamic body, Map<String, String> headers = const {}}) =>
      relay('PUT', url, body: body, headers: headers);

  Future<GitHubRelayResponse> patch(String url, {dynamic body, Map<String, String> headers = const {}}) =>
      relay('PATCH', url, body: body, headers: headers);

  Future<GitHubRelayResponse> delete(String url, {Map<String, String> headers = const {}}) =>
      relay('DELETE', url, headers: headers);
}

class TimeoutException implements Exception {
  final String message;
  TimeoutException(this.message);
  @override
  String toString() => 'TimeoutException: $message';
}

/*
USAGE EXAMPLE:
==============

import 'package:your_app/clients/dart/github_relay.dart';

void main() async {
  final relay = GitHubRelay(
    token: Platform.environment['GITHUB_TOKEN']!,
    owner: Platform.environment['GITHUB_OWNER']!,
    repo:  Platform.environment['GITHUB_REPO'] ?? 'github-relay',
  );

  // GET request
  final resp = await relay.get('https://api.ipify.org?format=json');
  print(resp.status);  // 200
  print(resp.text());  // {"ip":"..."}

  // POST with JSON body
  final post = await relay.post('https://httpbin.org/post', body: {'hello': 'world'});
  print(post.json());

  // Custom headers
  final headers = await relay.get(
    'https://httpbin.org/headers',
    headers: {'X-Custom': 'value'},
  );
  print(headers.json());
}
*/
