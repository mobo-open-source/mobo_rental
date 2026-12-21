import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_bottom_action_bar.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_submit_button.dart';

/// A form as long as the real ones: far taller than the test surface, so the
/// last field is well off-screen.
Widget _form({required VoidCallback? onSave, bool loading = false}) {
  return MaterialApp(
    // NoSplash: the ink-sparkle shader cannot be decoded under flutter test.
    theme: ThemeData(
      primaryColor: const Color(0xFFC03355),
      splashFactory: NoSplash.splashFactory,
    ),
    home: Scaffold(
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          for (var i = 0; i < 40; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: TextField(key: ValueKey('field$i')),
            ),
        ],
      ),
      bottomNavigationBar: MoboBottomActionBar(
        child: MoboSubmitButton(
          label: 'Create Customer',
          isLoading: loading,
          onPressed: onSave,
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('the button sits at the bottom of the screen without scrolling', (
    tester,
  ) async {
    await tester.pumpWidget(_form(onSave: () {}));

    final screen = tester.getRect(find.byType(Scaffold));
    final button = tester.getRect(find.byType(ElevatedButton));

    expect(button.bottom, lessThanOrEqualTo(screen.bottom));
    // Within one bar's height of the bottom edge, not floating mid-screen.
    expect(screen.bottom - button.bottom, lessThan(40));
    // The last field is off-screen, so this is a long form that really scrolls.
    expect(find.byKey(const ValueKey('field39')).hitTestable(), findsNothing);
  });

  testWidgets('the button does not move when the form is scrolled', (
    tester,
  ) async {
    await tester.pumpWidget(_form(onSave: () {}));
    final before = tester.getTopLeft(find.byType(ElevatedButton));

    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('field39')).hitTestable(), findsOneWidget);
    expect(tester.getTopLeft(find.byType(ElevatedButton)), before);
  });

  testWidgets('the form scrolls to its end above the bar, not behind it', (
    tester,
  ) async {
    await tester.pumpWidget(_form(onSave: () {}));

    await tester.drag(find.byType(ListView), const Offset(0, -5000));
    await tester.pumpAndSettle();

    final lastField = tester.getRect(find.byKey(const ValueKey('field39')));
    final bar = tester.getRect(find.byType(MoboBottomActionBar));
    expect(lastField.bottom, lessThanOrEqualTo(bar.top));
  });

  testWidgets('tapping the pinned button saves', (tester) async {
    var saved = 0;
    await tester.pumpWidget(_form(onSave: () => saved++));

    await tester.tap(find.text('Create Customer'));
    expect(saved, 1);
  });

  testWidgets('a null handler disables it, and loading blocks a second tap', (
    tester,
  ) async {
    var saved = 0;
    await tester.pumpWidget(_form(onSave: null));
    await tester.tap(find.text('Create Customer'), warnIfMissed: false);
    expect(saved, 0);

    await tester.pumpWidget(_form(onSave: () => saved++, loading: true));
    await tester.pump();
    await tester.tap(find.byType(ElevatedButton), warnIfMissed: false);
    expect(saved, 0);
    expect(
      find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == 'StaggeredDotsWave',
      ),
      findsOneWidget,
    );
  });
}
