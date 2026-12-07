import 'dart:io';

/// Global HTTP client defaults (timeouts and connection limits).
///
/// TLS certificates are verified normally; servers must present a certificate
/// that the device trusts.
class CustomHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..connectionTimeout = const Duration(seconds: 12)
      ..idleTimeout = const Duration(seconds: 10)
      ..maxConnectionsPerHost = 5;
  }
}
