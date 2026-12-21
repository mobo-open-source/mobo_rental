import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_rental/features/login/pages/credentials_screen.dart';
import 'package:mobo_rental/features/login/providers/login_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A [LoginProvider] with no network behind it.
class _TestLoginProvider extends LoginProvider {
  void showError(String message) {
    errorMessage = message;
    notifyListeners();
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  const error = 'Login failed. Please check your credentials.';

  Future<_TestLoginProvider> pumpScreen(WidgetTester tester) async {
    final provider = _TestLoginProvider();
    await tester.pumpWidget(
      MaterialApp(
        home: CredentialsScreen(
          url: 'https://demo.example.com',
          database: 'demo',
          provider: provider,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return provider;
  }

  Future<void> pumpPastFade(WidgetTester tester) async {
    // LoginErrorDisplay fades over 320 ms; go a frame at a time, as a device would.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  group('error line while typing', () {
    testWidgets('clears when the email is edited, and stays gone', (
      tester,
    ) async {
      final provider = await pumpScreen(tester);
      provider.showError(error);
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(error), findsOneWidget);

      final email = find.byType(TextFormField).at(0);
      await tester.enterText(email, 'p');
      await pumpPastFade(tester);
      expect(find.text(error), findsNothing);
      expect(
        provider.errorMessage,
        isNull,
        reason: 'the source of truth, not only the screen\'s copy',
      );

      await tester.enterText(email, 'po');
      await pumpPastFade(tester);
      expect(find.text(error), findsNothing);
      expect(provider.errorMessage, isNull);
    });

    testWidgets('clears when the password is edited, and stays gone', (
      tester,
    ) async {
      final provider = await pumpScreen(tester);
      provider.showError(error);
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(error), findsOneWidget);

      final password = find.byType(TextFormField).at(1);
      await tester.enterText(password, 'x');
      await pumpPastFade(tester);
      expect(find.text(error), findsNothing);
      expect(provider.errorMessage, isNull);

      await tester.enterText(password, 'xy');
      await pumpPastFade(tester);
      expect(find.text(error), findsNothing);
      expect(provider.errorMessage, isNull);
    });

    testWidgets('does not flicker back in on the frames after a keystroke', (
      tester,
    ) async {
      final provider = await pumpScreen(tester);
      provider.showError(error);
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 400));

      await tester.enterText(find.byType(TextFormField).at(0), 'p');
      await tester.pump(const Duration(milliseconds: 400));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(find.text(error), findsNothing, reason: 'frame $i');
      }
    });
  });
}
