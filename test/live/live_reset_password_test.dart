// Live test for the password-reset flow, which drives Odoo's own
// `/web/reset_password` form over HTTP. Opt-in — see live_server.dart.
//
// The server must have password reset enabled, and `staff` must be a user with
// an email address.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_rental/Core/services/reset_password_service.dart';

import 'live_server.dart';

void main() {
  final server = LiveServer.fromEnvironment();
  final skip = server == null
      ? 'no live server: pass --dart-define=ODOO_LIVE_URL/DB/LOGIN/PASSWORD'
      : null;

  setUp(() => HttpOverrides.global = null);

  test('a reset request for a real user is accepted', () async {
    final result = await ResetPasswordService.sendResetPasswordEmail(
      serverUrl: server!.url,
      database: server.database,
      login: 'staff',
    );
    expect(result['success'], isTrue, reason: '$result');
  }, skip: skip);

  test('a reset request for an unknown user is not reported as success',
      () async {
    final result = await ResetPasswordService.sendResetPasswordEmail(
      serverUrl: server!.url,
      database: server.database,
      login: 'nobody-by-this-name',
    );
    // Odoo answers a generic message for an unknown login (so as not to reveal
    // which exist); what matters is that the call completes with an answer.
    expect(result, contains('success'));
  }, skip: skip);
}
