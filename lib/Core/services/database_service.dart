import 'dart:convert';
import 'dart:io';

/// Service for fetching database lists from Odoo servers.
///
/// Uses an HttpClient with normal TLS certificate verification.
class DatabaseService {
  /// Fetch the list of available databases from an Odoo server.
  ///
  /// [url] - The Odoo server URL (can be with or without http/https prefix)
  ///
  /// Returns a list of database names available on the server.
  /// Throws an Exception if the request fails.
  static Future<List<String>> fetchDatabaseList(String url) async {
    // Normalize the URL
    String normalizedUrl = url.trim();
    if (!normalizedUrl.startsWith('http://') &&
        !normalizedUrl.startsWith('https://')) {
      normalizedUrl = 'https://$normalizedUrl';
    }
    if (normalizedUrl.endsWith('/')) {
      normalizedUrl = normalizedUrl.substring(0, normalizedUrl.length - 1);
    }
    final uri = Uri.parse('$normalizedUrl/web/database/list');

    // Some hosted servers are slow to accept the *first* TCP connection after
    // being idle (11–15 s has been measured against mobo.easyinstance.com)
    // and then answer in well under a second. One 12 s attempt reported that
    // as "Could not reach the server", so a stalled or dropped connection is
    // retried once before giving up. Errors that a retry cannot fix (DNS,
    // TLS, 403, bad JSON) are rethrown straight away.
    const maxAttempts = 2;
    for (var attempt = 1; ; attempt++) {
      try {
        return await _requestDatabaseList(uri);
      } on SocketException catch (e) {
        if (attempt >= maxAttempts || !_isTransient(e)) rethrow;
      } on HttpException {
        if (attempt >= maxAttempts) rethrow;
      }
    }
  }

  static bool _isTransient(SocketException e) {
    final text = '${e.message} ${e.osError?.message ?? ''}'.toLowerCase();
    // A name that does not resolve will not resolve on a second try either.
    return !(text.contains('failed host lookup') ||
        text.contains('no address associated') ||
        text.contains('name or service not known') ||
        text.contains('nodename nor servname'));
  }

  static Future<List<String>> _requestDatabaseList(Uri uri) async {
    // Certificates are verified normally.
    final HttpClient httpClient = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..idleTimeout = const Duration(seconds: 10)
      ..maxConnectionsPerHost = 5;

    try {
      final request = await httpClient.postUrl(uri);
      request.headers.set('Content-Type', 'application/json');
      request.write(
        jsonEncode({'jsonrpc': '2.0', 'method': 'call', 'params': {}, 'id': 1}),
      );

      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      final responseBody = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 20));

      // Odoo answers a hidden database list (`list_db = False`, the usual
      // setting on hosted and production servers) with a bare 403 and the
      // text "Forbidden" — not JSON, so decoding it below would fail with a
      // format error that says nothing about the cause.
      if (response.statusCode == 403) {
        throw const DatabaseListForbiddenException();
      }

      final jsonResponse = jsonDecode(responseBody);
      if (jsonResponse['result'] is List) {
        return (jsonResponse['result'] as List)
            .map((db) => db.toString())
            .toList();
      }
      return [];
    } finally {
      // Errors are rethrown as they came (not wrapped) so the login screen's
      // classifier can tell a DNS failure from a refused connection.
      httpClient.close(force: true);
    }
  }
}

/// The server refused to list its databases (HTTP 403).
class DatabaseListForbiddenException implements Exception {
  const DatabaseListForbiddenException();

  @override
  String toString() => 'Database list forbidden (HTTP 403)';
}
