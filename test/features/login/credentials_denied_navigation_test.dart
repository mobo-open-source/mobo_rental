import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_rental/Core/services/rental_access_service.dart';
import 'package:mobo_rental/features/login/pages/credentials_screen.dart';
import 'package:mobo_rental/features/login/providers/login_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A [LoginProvider] whose sign-in is refused the way [LoginProvider.login]
/// refuses it, with no network behind it.
class _RefusingLoginProvider extends LoginProvider {
  _RefusingLoginProvider({this.moduleIsMissing = false});

  final bool moduleIsMissing;

  @override
  Future<bool> login(BuildContext context) async {
    if (moduleIsMissing) {
      moduleMissing = true;
      errorMessage = RentalAccessService.moduleMissingMessage;
    } else {
      accessDenied = true;
      errorMessage = RentalAccessService.portalUserMessage;
    }
    return false;
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  const urlScreen = 'URL screen';

  /// A stand-in for the server-setup screen, which builds its own real
  /// [LoginProvider] for the credentials screen and so cannot be given a
  /// refusing one. Opens the credentials screen the way it does.
  Future<void> openCredentials(
    WidgetTester tester,
    LoginProvider provider, {
    required bool fromServerSetup,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Column(
              children: [
                const Text(urlScreen),
                TextButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<String>(
                      builder: (_) => CredentialsScreen(
                        url: 'https://demo.example.com',
                        database: 'demo',
                        provider: provider,
                        fromServerSetup: fromServerSetup,
                      ),
                    ),
                  ),
                  child: const Text('open'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> signIn(WidgetTester tester) async {
    await tester.enterText(find.byType(TextFormField).at(0), 'portal');
    await tester.enterText(find.byType(TextFormField).at(1), 'secret');
    await tester.tap(
      find.descendant(
        of: find.byType(CredentialsScreen),
        matching: find.widgetWithText(ElevatedButton, 'Sign In'),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('after a refused sign-in', () {
    testWidgets('Access Denied: OK goes back to the URL screen', (
      tester,
    ) async {
      await openCredentials(
        tester,
        _RefusingLoginProvider(),
        fromServerSetup: true,
      );
      await signIn(tester);

      expect(find.text('Access Denied'), findsOneWidget);
      expect(find.byType(CredentialsScreen), findsOneWidget);

      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(find.text('Access Denied'), findsNothing);
      expect(find.byType(CredentialsScreen), findsNothing);
      expect(find.text(urlScreen), findsOneWidget);
    });

    testWidgets('Module Missing: the button goes back to the URL screen', (
      tester,
    ) async {
      await openCredentials(
        tester,
        _RefusingLoginProvider(moduleIsMissing: true),
        fromServerSetup: true,
      );
      await signIn(tester);

      expect(find.text('Module Missing'), findsOneWidget);
      expect(find.byType(CredentialsScreen), findsOneWidget);

      await tester.tap(find.text('Back to Login'));
      await tester.pumpAndSettle();

      expect(find.text('Module Missing'), findsNothing);
      expect(find.byType(CredentialsScreen), findsNothing);
      expect(find.text(urlScreen), findsOneWidget);
    });

    testWidgets(
      'opened from anywhere else there is no URL screen to return to, '
      'so the dialog just closes',
      (tester) async {
        await openCredentials(
          tester,
          _RefusingLoginProvider(),
          fromServerSetup: false,
        );
        await signIn(tester);

        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();

        expect(find.text('Access Denied'), findsNothing);
        expect(find.byType(CredentialsScreen), findsOneWidget);
      },
    );
  });
}
