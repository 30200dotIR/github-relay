/// GitHub Actions HTTP Relay — Dart/Flutter client
/// Dependencies: http: ^1.2.0, archive: ^3.4.0
///
/// Add to pubspec.yaml:
///   dependencies:
///     http: ^1.2.0
///     archive: ^3.4.0

import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:archive/archive.dart';

class RelayResponse {
  final bool ok;
  final int status;
  final String contentType;
  final int durationMs;
  final String? error;
  final String _bodyB64;

  const RelayResponse({
    required this.ok,
    required this.status,
    required this.contentType,
    required this.durationMs,
    required this.error,
    required String bodyB64,
  }) : _bodyB64 = bodyB64;

  factory RelayResponse.fromJson(Map<String, dynamic> data) {
    return RelayResponse(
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
  String toString() => 'RelayResponse(status=$status, ok=$ok, duration=${durationMs}ms)';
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
      default:
        throw ArgumentError('Unsupported method: $method');
    }

    if (resp.statusCode >= 400) {
      throw Exception('GitHub API $method $path failed: ${resp.statusCode} ${resp.body}');
    }

    if (resp.body.isEmpty) return {};
    return jsonDecode(resp.body) as Map<String, dynamic>;
  }

  Future<int> _dispatch(
    String method,
    String url, {
    String? body,
    Map<String, String> headers = const {},
    int timeout = 30,
  }) async {
    final triggered = DateTime.now().millisecondsSinceEpoch;
    await _ghRequest('POST', '/repos/$owner/$repo/dispatches', body: {
      'event_type': 'relay',
      'client_payload': {
        'method':  method.toUpperCase(),
        'url':     url,
        'headers': headers,
        'body':    body ?? '',
        'timeout': timeout,
      },
    });
    return triggered;
  }

  Future<Map<String, dynamic>?> _findRun(int triggeredAfterMs) async {
    final data = await _ghRequest('GET', '/repos/$owner/$repo/actions/runs?event=repository_dispatch&per_page=10');
    for (final run in (data['workflow_runs'] as List? ?? [])) {
      final created = run['created_at'] as String?;
      if (created == null) continue;
      final ts = DateTime.parse(created).millisecondsSinceEpoch;
      if (ts >= triggeredAfterMs - 5000) return run as Map<String, dynamic>;
    }
    return null;
  }

  Future<Map<String, dynamic>> _waitForRun(int triggeredMs) async {
    final deadline = DateTime.now().add(maxWait);
    await Future.delayed(const Duration(seconds: 2));

    while (DateTime.now().isBefore(deadline)) {
      final run = await _findRun(triggeredMs);
      if (run != null && run['status'] == 'completed') return run;
      await Future.delayed(pollInterval);
    }
    throw TimeoutException('Relay run did not complete within ${maxWait.inSeconds}s');
  }

  Future<Map<String, dynamic>> _downloadArtifact(int runId) async {
    final artifacts = await _ghRequest('GET', '/repos/$owner/$repo/actions/runs/$runId/artifacts');

    for (final art in (artifacts['artifacts'] as List? ?? [])) {
      if (art['name'] != 'result') continue;

      final zipUrl = art['archive_download_url'] as String;
      final resp   = await http.get(Uri.parse(zipUrl), headers: _headers);

      if (resp.statusCode >= 400) {
        throw Exception('Failed to download artifact: ${resp.statusCode}');
      }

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

  Future<RelayResponse> relay(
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

    final triggeredMs = await _dispatch(method, url, body: bodyStr, headers: finalHeaders, timeout: timeout);
    final run         = await _waitForRun(triggeredMs);
    final data        = await _downloadArtifact(run['id'] as int);
    return RelayResponse.fromJson(data);
  }

  Future<RelayResponse> get(String url, {Map<String, String> headers = const {}}) =>
      relay('GET', url, headers: headers);

  Future<RelayResponse> post(String url, {dynamic body, Map<String, String> headers = const {}}) =>
      relay('POST', url, body: body, headers: headers);

  Future<RelayResponse> put(String url, {dynamic body, Map<String, String> headers = const {}}) =>
      relay('PUT', url, body: body, headers: headers);

  Future<RelayResponse> patch(String url, {dynamic body, Map<String, String> headers = const {}}) =>
      relay('PATCH', url, body: body, headers: headers);

  Future<RelayResponse> delete(String url, {Map<String, String> headers = const {}}) =>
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

import 'package:your_app/clients/github_relay.dart';

void main() async {
  final relay = GitHubRelay(
    token: Platform.environment['GITHUB_TOKEN']!,
    owner: Platform.environment['GITHUB_OWNER']!,
    repo:  Platform.environment['GITHUB_REPO'] ?? 'Relay',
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
